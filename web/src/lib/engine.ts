/**
 * MeshDrop Web Gateway 客户端 —— companion-bridges §4.3
 *
 * 通过 host 端（macOS / Windows / Linux GUI 上的 native client）的 Web Gateway
 * 间接收发，本端不直接挂 LAN。协议：
 *   - WS  /api/v1/control  双向命令 / 事件（companion-bridges §1, §2）
 *   - POST /api/v1/pair    用 6 字符代码换 session cookie
 *   - POST /api/v1/upload  multipart 上传，返回 token 作为 send_file_ref.fileRef
 *   - GET  /api/v1/download/<offerId> 接受 offer 后下载文件
 */

import i18n from '../i18n'
import type { ClipboardItem, DeviceKind, HistoryEntry, MeIdentity, MeshDevice, PendingOffer, PendingPairing, TransferRow, TransferState } from './mockData'

// ---------- wire types (protocol/companion-bridges.md §3) ----------

export interface WireDevice {
  id: string
  displayName: string
  kind: DeviceKind
  model?: string
  ip?: string
  endpoint?: string
  hostPort?: string
  route?: 'lan' | 'vpn' | 'direct'
  vpn?: boolean
  rttMs?: number
  online: boolean
  trusted: boolean
  busy?: boolean
}

export interface WireVpnStatus {
  enabled?: boolean
  interfaceName?: string
  ip?: string
  peers?: string[]
}

export interface WirePairing {
  id: string
  peerName: string
  code: string
  fingerprint: string
  createdAt: number
}

export interface WireOffer {
  id: string
  peerId: string
  peerName: string
  kind: 'text' | 'file' | 'files'
  files?: Array<{ name: string; sizeBytes: number; mime?: string }>
  noteText?: string
  createdAt: number
}

export interface WireHistoryItem {
  id: string
  direction: 'sent' | 'received'
  peerId?: string
  peerName: string
  kind: 'text' | 'file' | 'files'
  text?: string
  files?: Array<{ name: string; sizeBytes: number; mime?: string }>
  bytesTransferred?: number
  ok: boolean
  status?: 'queued' | 'waiting' | 'sending' | 'receiving' | 'done' | 'failed' | 'canceled'
  error?: string
  completedAt: number
}

export interface WireClipboardItem {
  id: string
  peerName: string
  kind: 'text' | 'link' | 'code'
  content: string
  /** 发送方 Unix 秒时间戳 */
  ts: number
}

export interface WireTransferProgress {
  id: string
  peerName?: string
  fileName?: string
  bytesSent: number
  totalBytes: number
  speedBps: number
  /** 剩余时间秒数；host 端无法估算时不发。 */
  etaSeconds?: number
}

export interface StateSnapshot {
  v: 1
  type: 'state_snapshot'
  payload: {
    devices: WireDevice[]
    history: WireHistoryItem[]
    // 各 gateway 实现对这些字段的发送并不一致（Linux 当前不发，macOS 不发 transfers），
    // 故标为可选并在消费端兜底，避免对 undefined 调用 .map()/[] 崩溃。
    pendingPairings?: WirePairing[]
    pendingOffers?: WireOffer[]
    transfers?: WireTransferProgress[]
    me?: {
      displayName: string
      fingerprint: string
      ip: string
      hostIp: string
    }
    vpn?: WireVpnStatus
  }
}

type WsEvent =
  | StateSnapshot
  | { v: 1; type: 'device_added' | 'device_updated'; payload: WireDevice }
  | { v: 1; type: 'device_removed'; payload: { id: string } }
  | { v: 1; type: 'device_snapshot'; payload: WireDevice[] }
  | { v: 1; type: 'pairing_pending'; payload: WirePairing }
  | { v: 1; type: 'pairing_resolved'; payload: { id: string } }
  | { v: 1; type: 'offer_pending'; payload: WireOffer }
  | { v: 1; type: 'offer_resolved'; payload: { id: string } }
  | { v: 1; type: 'transfer_progress'; payload: WireTransferProgress }
  | { v: 1; type: 'transfer_done'; payload: { id: string; ok: boolean; error?: string } }
  | { v: 1; type: 'history_added' | 'history_updated'; payload: WireHistoryItem }
  | { v: 1; type: 'clipboard_received'; payload: WireClipboardItem }
  | { v: 1; type: 'vpn_status' | 'vpn_updated'; payload: WireVpnStatus }

type CmdAck = {
  v: 1
  id: string
  ok: boolean
  error?: string | null
  result?: any
}

// ---------- adapters: wire -> UI shape (lib/mockData.ts) ----------

const PALETTE = ['#7DD3FC', '#6EE7B7', '#A5B4FC', '#67E8F9', '#93C5FD', '#C4B5FD', '#5EEAD4']

function colorFor(id: string): string {
  let h = 0
  for (let i = 0; i < id.length; i++) h = ((h << 5) - h + id.charCodeAt(i)) | 0
  return PALETTE[Math.abs(h) % PALETTE.length]
}

function initialsFor(name?: string): string {
  const parts = name?.split(/[\s·]+/).filter(Boolean) ?? []
  if (!parts.length) return '?'
  if (parts.length === 1) return parts[0].slice(0, 2).toUpperCase()
  return (parts[0][0] + parts[1][0]).toUpperCase()
}

function adaptKind(k: WireDevice['kind']): DeviceKind {
  // tv / vision / watch / wear 现已有独立 glyph，直接透传，不再坍缩成 mac。
  return k as DeviceKind
}

function isCgnatVpnIp(ip?: string): boolean {
  if (!ip) return false
  // Tailscale / WireGuard CGNAT 100.64.0.0/10
  return /^100\.(?:6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.\d+\.\d+$/.test(ip)
}

export function adaptDevice(w: WireDevice): MeshDevice {
  const id = w.id
  const isVpn = Boolean(w.vpn || w.route === 'vpn' || w.route === 'direct' || isCgnatVpnIp(w.ip))
  return {
    id,
    name: w.model ? `${w.displayName} · ${w.model}` : w.displayName,
    who: w.displayName,
    kind: adaptKind(w.kind),
    dist: Math.min(0.92, Math.max(0.25, (w.rttMs ?? 40) / 80)),
    angle: (parseInt(id.replace(/\D/g, '').slice(-3) || '0', 10) * 137) % 360,
    color: colorFor(id),
    initials: initialsFor(w.displayName),
    os: w.model ?? '',
    rtt: w.rttMs ?? 0,
    online: w.online,
    paired: w.trusted,
    isVpn,
    endpoint: w.hostPort ?? w.endpoint ?? w.ip,
  }
}

function formatBytes(b?: number): string {
  if (b == null) return ''
  if (b < 1024) return `${b} B`
  if (b < 1024 * 1024) return `${(b / 1024).toFixed(1)} KB`
  if (b < 1024 * 1024 * 1024) return `${(b / 1024 / 1024).toFixed(1)} MB`
  return `${(b / 1024 / 1024 / 1024).toFixed(2)} GB`
}

function extOf(name?: string): string {
  if (!name) return ''
  const dot = name.lastIndexOf('.')
  return dot > 0 ? name.slice(dot + 1).toLowerCase() : ''
}

function timeOf(ts: number): string {
  const d = new Date(ts * 1000)
  return d.toLocaleTimeString('zh-CN', { hour: '2-digit', minute: '2-digit', hour12: false })
}

export function adaptHistory(h: WireHistoryItem): HistoryEntry {
  const first = h.files?.[0]
  const dir = h.direction === 'sent' ? 'outgoing' : 'incoming'
  const status: HistoryEntry['status'] = h.status === 'queued' || h.status === 'waiting' ? 'queued'
    : h.status === 'sending' || h.status === 'receiving' ? 'transferring'
    : h.ok ? 'done' : 'failed'
  const total = first?.sizeBytes ?? 0
  const progress = status === 'transferring' && total > 0
    ? Math.min(100, Math.round(((h.bytesTransferred ?? 0) / total) * 100))
    : undefined
  if (h.kind === 'text') {
    return {
      id: h.id, dir, peer: h.peerName, peerId: h.peerId, time: timeOf(h.completedAt),
      kind: 'text', content: h.text ?? '', status, error: h.error,
    }
  }
  if (h.kind === 'files' && (h.files?.length ?? 0) > 1) {
    return {
      id: h.id, dir, peer: h.peerName, peerId: h.peerId, time: timeOf(h.completedAt),
      kind: 'image', name: first?.name, size: formatBytes(first?.sizeBytes), sizeBytes: first?.sizeBytes,
      ext: extOf(first?.name), mime: first?.mime, files: h.files, count: h.files!.length,
      progress, status, error: h.error,
    }
  }
  return {
    id: h.id, dir, peer: h.peerName, peerId: h.peerId, time: timeOf(h.completedAt),
    kind: 'file',
    name: first?.name, size: formatBytes(first?.sizeBytes), sizeBytes: first?.sizeBytes,
    ext: extOf(first?.name), mime: first?.mime, files: h.files,
    progress, status, error: h.error,
  }
}

export function adaptHistoryTransfer(h: WireHistoryItem): TransferRow {
  const file = h.files?.[0]
  const state: TransferState = h.status === 'waiting' || h.status === 'queued' ? 'queued'
    : h.status === 'sending' || h.status === 'receiving' ? h.status
    : h.ok ? 'done' : 'failed'
  const total = file?.sizeBytes ?? 0
  return {
    id: h.id, name: file?.name ?? h.text ?? '', size: formatBytes(total), ext: extOf(file?.name),
    from: h.direction === 'sent' ? '我' : h.peerName,
    to: h.direction === 'sent' ? h.peerName : '我',
    peerId: h.peerId,
    state,
    progress: h.ok ? 100 : total > 0 ? Math.min(100, Math.round((h.bytesTransferred ?? 0) / total * 100)) : 0,
    totalBytes: total,
    statusDetail: h.status === 'waiting' ? i18n.t('transfer.waitingApproval')
      : h.status === 'canceled' ? i18n.t('transfer.canceled') : h.error,
  }
}

export function adaptOffer(o: WireOffer): PendingOffer {
  const f = o.files?.[0]
  return {
    id: o.id,
    peer: o.peerName,
    peerId: o.peerId,
    deviceName: o.peerName,
    fileName: f?.name ?? i18n.t('engine.textPayload'),
    fileSize: formatBytes(f?.sizeBytes),
    ext: extOf(f?.name),
    mime: f?.mime,
    files: o.files,
    note: o.noteText,
    receivedAt: 'just now',
  }
}

export function adaptPairing(p: WirePairing): PendingPairing {
  return {
    id: p.id,
    peer: p.peerName,
    deviceName: p.peerName,
    fingerprint: p.fingerprint,
    receivedAt: timeOf(p.createdAt),
  }
}

function formatSpeed(bps: number): string {
  if (bps < 1024) return `${Math.round(bps)} B/s`
  if (bps < 1024 * 1024) return `${(bps / 1024).toFixed(1)} KB/s`
  return `${(bps / 1024 / 1024).toFixed(1)} MB/s`
}

function formatEta(secs?: number): string | undefined {
  if (secs == null || !isFinite(secs) || secs < 0) return undefined
  if (secs < 1) return '<1s'
  if (secs >= 3600) return '>1h'
  const s = Math.round(secs)
  return `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`
}

export function adaptTransfer(t: WireTransferProgress, state: TransferState = 'sending'): TransferRow {
  const pct = t.totalBytes > 0 ? Math.round((t.bytesSent / t.totalBytes) * 100) : 0
  return {
    id: t.id,
    name: t.fileName ?? t.id,
    size: formatBytes(t.totalBytes),
    ext: extOf(t.fileName),
    from: state === 'receiving' ? (t.peerName ?? '') : '我',
    to: state === 'receiving' ? '我' : (t.peerName ?? ''),
    progress: pct,
    state,
    speed: t.speedBps > 0 ? formatSpeed(t.speedBps) : undefined,
    speedBps: t.speedBps > 0 ? t.speedBps : undefined,
    totalBytes: t.totalBytes > 0 ? t.totalBytes : undefined,
    eta: formatEta(t.etaSeconds),
  }
}

function formatAgo(tsSeconds: number): string {
  const sec = Math.max(0, Math.floor(Date.now() / 1000) - tsSeconds)
  if (sec < 60) return `${sec}s`
  if (sec < 3600) return `${Math.floor(sec / 60)}m`
  if (sec < 86400) return `${Math.floor(sec / 3600)}h`
  return `${Math.floor(sec / 86400)}d`
}

export function adaptClipboard(c: WireClipboardItem): ClipboardItem {
  return {
    id: c.id,
    who: c.peerName,
    kind: c.kind,
    body: c.content,
    ago: formatAgo(c.ts),
  }
}

/** 从 UA 粗判「浏览器 · 系统」串，作为本机资料卡的 os 字段。 */
function detectBrowserOS(): string {
  if (typeof navigator === 'undefined') return 'Web'
  const ua = navigator.userAgent
  let browser = 'Browser'
  if (/Edg\//.test(ua)) browser = 'Edge'
  else if (/OPR\//.test(ua)) browser = 'Opera'
  else if (/Firefox\//.test(ua)) browser = 'Firefox'
  else if (/Chrome\//.test(ua)) browser = 'Chrome'
  else if (/Safari\//.test(ua)) browser = 'Safari'
  let os = 'Web'
  if (/Windows/.test(ua)) os = 'Windows'
  else if (/Mac OS X|Macintosh/.test(ua)) os = 'macOS'
  else if (/Android/.test(ua)) os = 'Android'
  else if (/iPhone|iPad|iPod/.test(ua)) os = 'iOS'
  else if (/Linux/.test(ua)) os = 'Linux'
  return `${browser} · ${os}`
}

/**
 * live 模式本机身份。host 端在握手快照里带 me 字段（displayName / fingerprint /
 * ip / hostIp）。浏览器出于隐私沙箱限制拿不到本机 LAN IP，所以 ip 完全依赖 host
 * 上报；host 未提供时退化为占位串，但仍来自 engine 状态而非硬编码常量。os 用浏览
 * 器 UA 推断；pairingCode 当前协议未在 me 字段里下发，host 补发后可在此映射。
 */
export function adaptMe(me?: StateSnapshot['payload']['me']): MeIdentity {
  return {
    name: me?.displayName || i18n.t('engine.thisDevice'),
    fingerprint: me?.fingerprint || '—',
    ip: me?.ip || i18n.t('engine.lanNotReported'),
    hostIp: me?.hostIp || '—',
    os: detectBrowserOS(),
    visibility: i18n.t('discovery.visibleStatus'),
    pairingCode: '—',
  }
}

// ---------- client ----------

export type EngineConnState = 'idle' | 'connecting' | 'open' | 'closed' | 'unpaired'

export interface EngineListener {
  onState?(snap: StateSnapshot['payload']): void
  onDeviceAdded?(d: WireDevice): void
  onDeviceRemoved?(id: string): void
  onDeviceUpdated?(d: WireDevice): void
  onDevicesSnapshot?(list: WireDevice[]): void
  onPairingPending?(p: WirePairing): void
  onPairingResolved?(id: string): void
  onOfferPending?(o: WireOffer): void
  onOfferResolved?(id: string): void
  onTransferProgress?(t: WireTransferProgress): void
  onTransferDone?(id: string, ok: boolean, error?: string): void
  onHistoryAdded?(h: WireHistoryItem): void
  onHistoryUpdated?(h: WireHistoryItem): void
  onClipboardReceived?(c: WireClipboardItem): void
  onVpnStatus?(v: WireVpnStatus): void
  onConn?(s: EngineConnState): void
}

const CMD_TIMEOUT_MS = 10_000

function gatewayOrigin(raw: string): string {
  let url: URL
  try {
    url = new URL(raw)
  } catch {
    throw new Error(i18n.t('pairing.gateway.urlInvalid'))
  }
  if (url.protocol !== 'https:') {
    throw new Error(i18n.t('pairing.gateway.urlScheme'))
  }
  // Require a literal origin before URL can normalize away path segments or userinfo.
  const authority = /^https:\/\/(\[[a-f\d:]+\]|[a-z\d.-]+)(?::\d+)?\/?$/i.exec(raw)
  if (!authority || url.port === '0' ||
      (!url.hostname.startsWith('[') && authority[1].toLowerCase() !== url.hostname)) {
    throw new Error(i18n.t('pairing.gateway.urlInvalid'))
  }
  if (url.origin !== window.location.origin && !isLocalGatewayHost(url.hostname)) {
    throw new Error(i18n.t('pairing.gateway.urlLocal'))
  }
  return url.origin
}

function isLocalGatewayHost(host: string): boolean {
  if (host === 'localhost' || host === '[::1]' || /^\[f[cd][0-9a-f]{2}:/.test(host)) return true
  if (!/^\d+\.\d+\.\d+\.\d+$/.test(host)) return false
  const [a, b] = host.split('.').map(Number)
  return a === 127 || a === 10 || (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168)
}

export class GatewayClient {
  private ws?: WebSocket
  private listeners = new Set<EngineListener>()
  private pending = new Map<string, { resolve: (r: CmdAck) => void; reject: (e: Error) => void; timer: number }>()
  private state: EngineConnState = 'idle'
  private retryTimer?: number
  private connectionTimer?: number
  private gateway: string
  private session?: string
  private generation = 0

  constructor(gateway: string) {
    this.gateway = gateway ? gatewayOrigin(gateway) : ''
    this.restoreSession()
  }

  private get sessionKey(): string { return `meshdrop.session:${this.gateway}` }

  private restoreSession(): void {
    this.session = undefined
    try {
      // Legacy tokens have no recorded origin, so they cannot be safely reused.
      localStorage.removeItem('meshdrop.session')
      if (this.gateway) this.session = localStorage.getItem(this.sessionKey) ?? undefined
    } catch {
      // ignore
    }
  }

  setGateway(gateway: string): void {
    const origin = gateway ? gatewayOrigin(gateway) : ''
    if (origin === this.gateway) return
    this.disconnect()
    this.gateway = origin
    this.restoreSession()
    this.setState(this.session ? 'idle' : 'unpaired')
  }

  private endpoint(path: string): string {
    if (!this.gateway) throw new Error(i18n.t('pairing.gateway.needGateway'))
    return `${this.gateway}${path}`
  }

  subscribe(l: EngineListener): () => void {
    this.listeners.add(l)
    l.onConn?.(this.state)
    return () => { this.listeners.delete(l) }
  }

  /** 用 6 字符配对代码换 session cookie。返回 true 表示已配对。 */
  async pair(code: string): Promise<boolean> {
    const url = this.endpoint('/api/v1/pair')
    const generation = this.generation
    const controller = new AbortController()
    const timer = window.setTimeout(() => controller.abort(), CMD_TIMEOUT_MS)
    try {
      const r = await fetch(url, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ code: code.replace(/[\s·-]/g, '').toUpperCase() }),
        credentials: 'same-origin',
        redirect: 'error',
        signal: controller.signal,
      })
      if (!r.ok) return false
      const body = await r.json().catch(() => null) as { token?: string } | null
      if (generation !== this.generation) return false
      if (typeof body?.token === 'string' && body.token) {
        this.disconnect()
        this.session = body.token
        try { localStorage.setItem(this.sessionKey, body.token) } catch { /* ignore */ }
        return true
      }
      return false
    } finally {
      clearTimeout(timer)
    }
  }

  hasSession(): boolean {
    return !!this.session
  }

  downloadURL(offerId: string): string {
    if (!/^[a-zA-Z0-9_-]+$/.test(offerId)) throw new Error('Invalid offer ID')
    return this.endpoint(`/api/v1/download/${encodeURIComponent(offerId)}`)
  }

  async downloadFile(offerId: string): Promise<Blob> {
    if (!this.session) throw new Error('gateway disconnected')
    const generation = this.generation
    const response = await fetch(this.downloadURL(offerId), {
      credentials: 'same-origin', redirect: 'error', headers: { 'x-meshdrop-token': this.session },
    })
    if (!response.ok) throw new Error(`HTTP ${response.status}`)
    const file = await response.blob()
    if (this.generation !== generation) throw new Error('gateway disconnected')
    return file
  }

  forgetSession(): void {
    this.disconnect()
    this.session = undefined
    try { localStorage.removeItem(this.sessionKey) } catch { /* ignore */ }
    this.setState('unpaired')
  }

  async connect(): Promise<void> {
    if (this.ws && (this.ws.readyState === WebSocket.CONNECTING || this.ws.readyState === WebSocket.OPEN)) return
    if (this.retryTimer) { clearTimeout(this.retryTimer); this.retryTimer = undefined }
    if (!this.gateway || !this.session) {
      this.setState('unpaired')
      return
    }
    this.setState('connecting')
    const url = new URL(this.endpoint('/api/v1/control'))
    url.protocol = 'wss:'
    const ws = this.gateway === window.location.origin
      ? new WebSocket(url.toString())
      : new WebSocket(url.toString(), ['meshdrop.v1', `meshdrop.auth.${this.session}`])
    this.ws = ws
    let opened = false
    this.connectionTimer = window.setTimeout(() => {
      if (this.ws !== ws || opened) return
      this.disconnect()
      this.forgetSession()
      this.setState('unpaired')
    }, CMD_TIMEOUT_MS)

    ws.addEventListener('open', () => {
      if (this.ws !== ws) return
      opened = true
      clearTimeout(this.connectionTimer)
      this.connectionTimer = undefined
      this.setState('open')
    })
    ws.addEventListener('close', () => {
      if (this.ws !== ws) return
      this.ws = undefined
      clearTimeout(this.connectionTimer)
      this.connectionTimer = undefined
      if (!opened) {
        this.forgetSession()
        this.setState('unpaired')
      } else {
        this.setState('closed')
        this.scheduleRetry()
      }
    })
    ws.addEventListener('error', () => { /* close handler will retry */ })
    ws.addEventListener('message', (e) => { if (this.ws === ws) this.onMessage(e.data) })
  }

  disconnect(): void {
    this.generation++
    if (this.retryTimer) { clearTimeout(this.retryTimer); this.retryTimer = undefined }
    clearTimeout(this.connectionTimer)
    this.connectionTimer = undefined
    const ws = this.ws
    this.ws = undefined
    ws?.close()
    for (const p of this.pending.values()) {
      clearTimeout(p.timer)
      p.reject(new Error('gateway disconnected'))
    }
    this.pending.clear()
    this.setState('closed')
  }

  // -------- commands --------

  sendText(peerId: string, text: string): Promise<CmdAck> {
    return this.cmd('send_text', { peerId, text })
  }

  /** 显式剪贴板推送（非后台同步）。kind ∈ text|link|code。见 protocol/messages.md §0x11。 */
  sendClipboard(peerId: string, content: string, kind: string): Promise<CmdAck> {
    return this.cmd('send_clipboard', { peerId, content, kind })
  }

  async sendFile(peerId: string, file: File, opts?: { noteText?: string }): Promise<CmdAck> {
    if (!this.ws || this.ws.readyState !== WebSocket.OPEN) throw new Error('gateway not connected')
    const generation = this.generation
    const fd = new FormData()
    fd.append('file', file, file.name)
    const r = await fetch(this.endpoint('/api/v1/upload'), {
      method: 'POST', body: fd, credentials: 'same-origin',
      redirect: 'error',
      headers: this.session ? { 'x-meshdrop-token': this.session } : undefined,
    })
    if (!r.ok) throw new Error(`upload failed: HTTP ${r.status}`)
    const { token } = await r.json() as { token: string }
    if (generation !== this.generation) throw new Error('gateway disconnected')
    if (typeof token !== 'string' || !token) throw new Error('upload did not return a file reference')
    return this.cmd('send_file_ref', {
      peerId, fileRef: token, name: file.name, sizeBytes: file.size, mime: file.type,
      noteText: opts?.noteText,
    })
  }

  acceptOffer(offerId: string): Promise<CmdAck> { return this.cmd('accept_offer', { offerId }) }
  rejectOffer(offerId: string): Promise<CmdAck> { return this.cmd('reject_offer', { offerId }) }
  acceptPairing(pairingId: string, trust = true): Promise<CmdAck> { return this.cmd('accept_pairing', { pairingId, trust }) }
  rejectPairing(pairingId: string): Promise<CmdAck> { return this.cmd('reject_pairing', { pairingId }) }
  clearHistory(scope: 'all' | 'sent' | 'received' = 'all'): Promise<CmdAck> { return this.cmd('clear_history', { scope }) }
  deleteHistoryItem(itemId: string): Promise<CmdAck> { return this.cmd('delete_history_item', { itemId }) }
  /** 取消进行中的传输（发送 / 接收均可）；server 端解析 itemId 后调 engine.cancelTransfer。 */
  cancelTransfer(itemId: string): Promise<CmdAck> { return this.cmd('cancel_transfer', { itemId }) }
  /** 重发失败 / 取消的发送项；server 端解析 itemId 后调 engine.retryTransfer（源文件不可用时返回 ok:false）。 */
  retryTransfer(itemId: string): Promise<CmdAck> { return this.cmd('retry_transfer', { itemId }) }
  addVpnPeer(hostPort: string): Promise<CmdAck> {
    const clean = hostPort.trim()
    return this.cmd('add_vpn_peer', { hostPort: clean, address: clean })
  }
  removeVpnPeer(hostPort: string): Promise<CmdAck> {
    const clean = hostPort.trim()
    return this.cmd('remove_vpn_peer', { hostPort: clean, address: clean })
  }
  getState(): Promise<CmdAck> { return this.cmd('get_state', {}) }

  // -------- internals --------

  private setState(s: EngineConnState) {
    if (this.state === s) return
    this.state = s
    for (const l of this.listeners) l.onConn?.(s)
  }

  private scheduleRetry() {
    if (this.retryTimer || !this.session) return
    this.retryTimer = window.setTimeout(() => {
      this.retryTimer = undefined
      this.connect()
    }, 2500)
  }

  private cmd(type: string, payload: unknown): Promise<CmdAck> {
    if (!this.ws || this.ws.readyState !== WebSocket.OPEN) {
      return Promise.reject(new Error('gateway not connected'))
    }
    const id = `cmd-${crypto.randomUUID()}`
    const frame = { v: 1, id, type, ts: Math.floor(Date.now() / 1000), payload }
    return new Promise<CmdAck>((resolve, reject) => {
      const timer = window.setTimeout(() => {
        this.pending.delete(id)
        reject(new Error('timeout'))
      }, CMD_TIMEOUT_MS)
      this.pending.set(id, { resolve, reject, timer })
      this.ws!.send(JSON.stringify(frame))
    })
  }

  private onMessage(raw: unknown) {
    if (typeof raw !== 'string') return
    let msg: WsEvent | CmdAck
    try { msg = JSON.parse(raw) as WsEvent | CmdAck } catch { return }

    // cmd ack 有 ok 字段，事件没有
    if ('ok' in msg && 'id' in msg && typeof msg.ok === 'boolean') {
      const p = this.pending.get(msg.id)
      if (p) {
        clearTimeout(p.timer)
        this.pending.delete(msg.id)
        if (msg.ok) p.resolve(msg as CmdAck)
        else p.reject(new Error(msg.error || 'command failed'))
      }
      return
    }

    const ev = msg as WsEvent
    for (const l of this.listeners) {
      switch (ev.type) {
        case 'state_snapshot': l.onState?.(ev.payload); break
        case 'device_added': l.onDeviceAdded?.(ev.payload); break
        case 'device_updated': l.onDeviceUpdated?.(ev.payload); break
        case 'device_removed': l.onDeviceRemoved?.(ev.payload.id); break
        case 'device_snapshot': l.onDevicesSnapshot?.(ev.payload); break
        case 'pairing_pending': l.onPairingPending?.(ev.payload); break
        case 'pairing_resolved': l.onPairingResolved?.(ev.payload.id); break
        case 'offer_pending': l.onOfferPending?.(ev.payload); break
        case 'offer_resolved': l.onOfferResolved?.(ev.payload.id); break
        case 'transfer_progress': l.onTransferProgress?.(ev.payload); break
        case 'transfer_done': l.onTransferDone?.(ev.payload.id, ev.payload.ok, ev.payload.error); break
        case 'history_added': l.onHistoryAdded?.(ev.payload); break
        case 'history_updated': l.onHistoryUpdated?.(ev.payload); break
        case 'clipboard_received': l.onClipboardReceived?.(ev.payload); break
        case 'vpn_status':
        case 'vpn_updated': l.onVpnStatus?.(ev.payload); break
      }
    }
  }
}

// ---------- single shared instance ----------

function detectGateway(): string {
  // Only explicit settings may select a different origin; links cannot redirect sessions.
  try {
    const stored = localStorage.getItem('meshdrop.gateway')
    if (stored) return gatewayOrigin(stored)
  } catch { /* ignore */ }
  // 2) gateway 把 web fallback 嵌在自己进程里：当前 origin 就是 gateway
  try {
    const page = new URL(window.location.origin)
    const localDev = ['localhost', '127.0.0.1', '[::1]'].includes(page.hostname)
      && ['5173', '4173'].includes(page.port)
    if (!localDev) return gatewayOrigin(page.origin)
  } catch { /* no HTTP(S) page origin */ }
  // 3) dev 模式默认占位
  return ''
}

let _client: GatewayClient | undefined
export function getClient(): GatewayClient {
  if (!_client) _client = new GatewayClient(detectGateway())
  return _client
}

export function isGatewayConfigured(): boolean {
  return !!detectGateway()
}

export function getGatewayEndpoint(): string {
  return detectGateway()
}

export function setGatewayEndpoint(raw: string): void {
  const value = raw.trim()
  if (!value) {
    try { localStorage.removeItem('meshdrop.gateway') } catch { /* ignore */ }
    _client?.setGateway(detectGateway())
    return
  }
  const origin = gatewayOrigin(value)
  try { localStorage.setItem('meshdrop.gateway', origin) } catch { /* ignore */ }
  _client?.setGateway(origin)
}
