/**
 * MeshDrop Web Engine store (Zustand).
 */

import { useEffect } from 'react'
import { create } from 'zustand'
import i18n from '../i18n'
import {
  MESHDROP_DEVICES,
  MESHDROP_HISTORY_BY_DAY,
  MESHDROP_TRANSFERS,
  MESHDROP_CLIPBOARD,
  MESHDROP_ME,
  MESHDROP_PENDING_OFFER,
  MESHDROP_PENDING_PAIRING,
  MESHDROP_VPN_STATUS,
  type ClipboardItem,
  type HistoryDay,
  type HistoryEntry,
  type MeIdentity,
  type MeshDevice,
  type PendingOffer,
  type PendingPairing,
  type TransferRow,
  type VpnStatusInfo,
} from '../lib/mockData'
import {
  adaptClipboard,
  adaptDevice,
  adaptHistory,
  adaptHistoryTransfer,
  adaptMe,
  adaptOffer,
  adaptPairing,
  adaptTransfer,
  getClient,
  type EngineConnState,
  type WireVpnStatus,
} from '../lib/engine'
import { formatBytes, formatClock } from '../lib/format'
import { linkHistoryToCachedFile, registerSentFile } from '../lib/mediaCache'
import { autoAcceptEnabled, notificationsEnabled } from '../lib/settings'

const VPN_PEERS_STORAGE_KEY = 'meshdrop.vpnPeers'

function loadStoredVpnPeers(): string[] {
  if (typeof localStorage === 'undefined') return []
  try {
    const raw = localStorage.getItem(VPN_PEERS_STORAGE_KEY)
    if (!raw) return []
    const parsed = JSON.parse(raw)
    return Array.isArray(parsed) ? parsed.filter((x) => typeof x === 'string') : []
  } catch {
    return []
  }
}

function saveStoredVpnPeers(peers: string[]): void {
  if (typeof localStorage === 'undefined') return
  try {
    localStorage.setItem(VPN_PEERS_STORAGE_KEY, JSON.stringify(peers))
  } catch {
    /* ignore */
  }
}

export function normalizeHostPort(raw: string): string {
  const trimmed = raw.trim().replace(/^https?:\/\//i, '').replace(/\/.*$/, '')
  if (!trimmed) throw new Error(i18n.t('vpn.invalidHost'))
  // IPv6 [addr]:port or [addr]
  if (trimmed.startsWith('[')) {
    const m = /^\[([a-fA-F0-9:]+)\](?::(\d+))?$/.exec(trimmed)
    if (!m) throw new Error(i18n.t('vpn.invalidHost'))
    return `[${m[1]}]:${m[2] ?? '7384'}`
  }
  const m = /^([A-Za-z0-9.-]+)(?::(\d+))?$/.exec(trimmed)
  if (!m) throw new Error(i18n.t('vpn.invalidHost'))
  const port = m[2] ? Number(m[2]) : 7384
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw new Error(i18n.t('vpn.invalidHost'))
  }
  return `${m[1]}:${port}`
}

function adaptVpn(v?: WireVpnStatus, fallbackPeers: string[] = []): VpnStatusInfo {
  const merged = Array.from(new Set([...(v?.peers ?? []), ...fallbackPeers]))
  return {
    enabled: Boolean(v?.enabled || v?.ip || merged.length > 0),
    interfaceName: v?.interfaceName,
    ip: v?.ip,
    peers: merged,
  }
}

export interface EngineState {
  mode: 'live' | 'mock'
  conn: EngineConnState

  me: MeIdentity
  devices: MeshDevice[]
  transfers: TransferRow[]
  history: HistoryDay[]
  clipboardInbox: ClipboardItem[]
  vpnStatus: VpnStatusInfo
  uploadBars: number[]
  downBars: number[]
  pendingOffer?: PendingOffer
  pendingPairing?: PendingPairing
  selectedPeerId?: string

  selectPeer: (id?: string) => void
  setPendingOffer: (o?: PendingOffer) => void
  setPendingPairing: (p?: PendingPairing) => void

  sendText: (peerId: string, text: string) => Promise<void>
  pushClipboard: (peerId: string, content: string, kind?: ClipboardItem['kind']) => Promise<void>
  sendFiles: (peerId: string, files: File[], opts?: { noteText?: string }) => Promise<void>
  acceptOffer: () => Promise<void>
  rejectOffer: () => Promise<void>
  acceptPairing: (trust?: boolean) => Promise<void>
  rejectPairing: () => Promise<void>
  pair: (code: string) => Promise<boolean>
  forgetSession: () => void
  cancelTransfer: (transferId: string) => Promise<void>
  retryTransfer: (transferId: string) => Promise<void>
  deleteHistoryItem: (itemId: string) => Promise<void>
  clearHistory: (scope?: 'all' | 'sent' | 'received') => Promise<void>
  addVpnPeer: (hostPort: string) => Promise<string>
  removeVpnPeer: (hostPort: string) => Promise<void>
  downloadURL: (historyId: string) => string | undefined
  sampleThroughput: () => void
}

function isMock(): boolean {
  if (typeof window === 'undefined') return true
  const q = new URLSearchParams(window.location.search).get('mock')
  return q === '1' || q === 'true'
}

function buildHistoryDays(items: HistoryEntry[]): HistoryDay[] {
  if (!items.length) return []
  return [{ dayKey: 'today', count: items.length, items }]
}

function prependHistoryEntries(prev: HistoryDay[], added: HistoryEntry[]): HistoryDay[] {
  if (!added.length) return prev
  const addedIds = new Set(added.map((a) => a.id))
  if (!prev.length) return [{ dayKey: 'today', count: added.length, items: added }]
  const [first, ...rest] = prev
  if (first.dayKey === 'today') {
    const filtered = first.items.filter((x) => !addedIds.has(x.id))
    const nextItems = [...added, ...filtered]
    return [{ ...first, count: nextItems.length, items: nextItems }, ...rest]
  }
  return [{ dayKey: 'today', count: added.length, items: added }, ...prev]
}

function notifyIncoming(title: string, body: string) {
  if (typeof window === 'undefined' || !('Notification' in window)) return
  if (!notificationsEnabled()) return
  if (Notification.permission !== 'granted') return
  try { new Notification(title, { body: body.slice(0, 120) }) } catch { /* ignore */ }
}

export function clipKind(content: string): ClipboardItem['kind'] {
  const t = content.trim()
  if ((t.startsWith('http://') || t.startsWith('https://')) && !/\s/.test(t)) return 'link'
  if (t.includes('\n') && /[{};=<>/]/.test(t)) return 'code'
  return 'text'
}

export const useEngine = create<EngineState>((set, get) => ({
  mode: isMock() ? 'mock' : 'live',
  conn: 'idle',

  me: isMock() ? MESHDROP_ME : adaptMe(undefined),
  devices: isMock() ? MESHDROP_DEVICES : [],
  transfers: isMock() ? MESHDROP_TRANSFERS : [],
  history: isMock() ? MESHDROP_HISTORY_BY_DAY : [],
  clipboardInbox: isMock() ? MESHDROP_CLIPBOARD : [],
  vpnStatus: isMock() ? MESHDROP_VPN_STATUS : adaptVpn(undefined, loadStoredVpnPeers()),
  uploadBars: [],
  downBars: [],
  pendingOffer: undefined,
  pendingPairing: undefined,
  selectedPeerId: isMock() ? 'jiawei' : undefined,

  selectPeer: (id) => set({ selectedPeerId: id }),
  setPendingOffer: (o) => set({ pendingOffer: o }),
  setPendingPairing: (p) => set({ pendingPairing: p }),

  sendText: async (peerId, text) => {
    if (get().mode === 'live') {
      await getClient().sendText(peerId, text)
      return
    }
    const peer = get().devices.find((d) => d.id === peerId)
    const peerName = peer?.who ?? peerId
    const id = `msg-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`
    const entry: HistoryEntry = {
      id,
      dir: 'outgoing',
      peer: peerName,
      peerId,
      time: formatClock(),
      kind: 'text',
      content: text,
      status: 'done',
    }
    const row: TransferRow = {
      id,
      name: text.length > 32 ? `${text.slice(0, 32)}…` : text,
      size: formatBytes(new Blob([text]).size),
      ext: 'txt',
      from: '我',
      to: peerName,
      peerId,
      progress: 100,
      state: 'done',
    }
    set({
      history: prependHistoryEntries(get().history, [entry]),
      transfers: [row, ...get().transfers],
    })
  },

  pushClipboard: async (peerId, content, kind) => {
    const k = kind ?? clipKind(content)
    if (get().mode === 'live') {
      await getClient().sendClipboard(peerId, content, k)
      return
    }
    const item: ClipboardItem = {
      id: `cb-${Date.now()}`,
      who: '我',
      kind: k,
      body: content,
      ago: '刚刚',
    }
    set({ clipboardInbox: [item, ...get().clipboardInbox].slice(0, 50) })
  },

  sendFiles: async (peerId, files, opts) => {
    if (!files.length) return
    if (get().mode === 'live') {
      const c = getClient()
      for (const f of files) {
        registerSentFile(f)
        const ack = await c.sendFile(peerId, f, opts)
        const maybeId = typeof ack?.result?.id === 'string' ? ack.result.id
          : typeof ack?.result?.historyId === 'string' ? ack.result.historyId
          : undefined
        if (maybeId) registerSentFile(f, maybeId)
      }
      return
    }
    const peer = get().devices.find((d) => d.id === peerId)
    const peerName = peer?.who ?? peerId
    const now = Date.now()
    const entries: HistoryEntry[] = []
    const rows: TransferRow[] = []
    files.forEach((f, idx) => {
      const id = `f-${now}-${idx}`
      const ext = f.name.includes('.') ? (f.name.split('.').pop()?.toLowerCase() ?? '') : ''
      registerSentFile(f, id)
      entries.push({
        id,
        dir: 'outgoing',
        peer: peerName,
        peerId,
        time: formatClock(),
        kind: 'file',
        name: f.name,
        size: formatBytes(f.size),
        sizeBytes: f.size,
        ext,
        mime: f.type || undefined,
        status: 'done',
      })
      rows.push({
        id,
        name: f.name,
        size: formatBytes(f.size),
        ext,
        from: '我',
        to: peerName,
        peerId,
        progress: 100,
        state: 'done',
        totalBytes: f.size,
      })
    })
    set({
      history: prependHistoryEntries(get().history, entries),
      transfers: [...rows, ...get().transfers],
    })
  },

  acceptOffer: async () => {
    const offer = get().pendingOffer
    if (!offer) return
    if (get().mode === 'live') {
      await getClient().acceptOffer(offer.id)
    }
    set({ pendingOffer: undefined })
  },

  rejectOffer: async () => {
    const offer = get().pendingOffer
    if (!offer) return
    if (get().mode === 'live') {
      await getClient().rejectOffer(offer.id)
    }
    set({ pendingOffer: undefined })
  },

  acceptPairing: async (trust = true) => {
    const p = get().pendingPairing
    if (!p) return
    if (get().mode === 'live') {
      await getClient().acceptPairing(p.id, trust)
    }
    set({ pendingPairing: undefined })
  },

  rejectPairing: async () => {
    const p = get().pendingPairing
    if (!p) return
    if (get().mode === 'live') {
      await getClient().rejectPairing(p.id)
    }
    set({ pendingPairing: undefined })
  },

  pair: async (code) => {
    if (get().mode !== 'live') return true
    const ok = await getClient().pair(code)
    if (ok) await getClient().connect()
    return ok
  },

  forgetSession: () => {
    getClient().forgetSession()
    set({ conn: 'unpaired' })
  },

  cancelTransfer: async (transferId) => {
    if (get().mode === 'live') {
      await getClient().cancelTransfer(transferId)
      return
    }
    set({
      transfers: get().transfers.map((t) =>
        t.id === transferId ? { ...t, state: 'failed', statusDetail: i18n.t('transfer.canceled') } : t,
      ),
      history: get().history.map((day) => ({
        ...day,
        items: day.items.map((item) =>
          item.id === transferId ? { ...item, status: 'failed' as const, error: i18n.t('transfer.canceled') } : item,
        ),
      })),
    })
  },

  retryTransfer: async (transferId) => {
    if (get().mode === 'live') {
      await getClient().retryTransfer(transferId)
      return
    }
    set({
      transfers: get().transfers.map((t) =>
        t.id === transferId ? { ...t, state: 'sending', progress: 15, statusDetail: undefined } : t,
      ),
      history: get().history.map((day) => ({
        ...day,
        items: day.items.map((item) =>
          item.id === transferId ? { ...item, status: 'transferring' as const, progress: 15, error: undefined } : item,
        ),
      })),
    })
  },

  deleteHistoryItem: async (itemId) => {
    if (get().mode === 'live') {
      await getClient().deleteHistoryItem(itemId)
    }
    const nextDays = get().history
      .map((day) => {
        const items = day.items.filter((x) => x.id !== itemId)
        return { ...day, count: items.length, items }
      })
      .filter((day) => day.items.length > 0)
    set({
      history: nextDays,
      transfers: get().transfers.filter((t) => t.id !== itemId),
    })
  },

  clearHistory: async (scope = 'all') => {
    if (get().mode === 'live') {
      await getClient().clearHistory(scope)
    }
    const keep = (item: HistoryEntry) => {
      if (scope === 'sent') return item.dir !== 'outgoing'
      if (scope === 'received') return item.dir !== 'incoming'
      return false
    }
    const nextDays = get().history
      .map((day) => {
        const items = day.items.filter(keep)
        return { ...day, count: items.length, items }
      })
      .filter((day) => day.items.length > 0)
    set({ history: nextDays })
  },

  addVpnPeer: async (hostPort) => {
    const normalized = normalizeHostPort(hostPort)
    const state = get()
    if (state.mode === 'live') {
      await getClient().addVpnPeer(normalized)
    }
    const nextPeers = Array.from(new Set([normalized, ...state.vpnStatus.peers]))
    saveStoredVpnPeers(nextPeers)

    if (state.mode === 'mock') {
      const id = `vpn-${normalized.replace(/[^a-zA-Z0-9]/g, '-')}`
      const hostOnly = normalized.split(':')[0]
      const exists = state.devices.some((d) => d.id === id || d.endpoint === normalized)
      const nextDevices = exists
        ? state.devices
        : [
            ...state.devices,
            {
              id,
              name: `${hostOnly} · VPN`,
              who: hostOnly,
              kind: 'linux' as const,
              dist: 0.68,
              angle: (state.devices.length * 67 + 25) % 360,
              color: '#C4B5FD',
              initials: 'VP',
              os: normalized,
              rtt: 34,
              online: true,
              paired: true,
              isVpn: true,
              endpoint: normalized,
            },
          ]
      set({
        vpnStatus: { ...state.vpnStatus, enabled: true, peers: nextPeers },
        devices: nextDevices,
        selectedPeerId: id,
      })
      return normalized
    }

    set({
      vpnStatus: { ...state.vpnStatus, enabled: true, peers: nextPeers },
    })
    return normalized
  },

  removeVpnPeer: async (hostPort) => {
    const clean = hostPort.trim()
    const state = get()
    if (state.mode === 'live') {
      await getClient().removeVpnPeer(clean).catch(() => { /* ignore if host lacks cmd */ })
    }
    const nextPeers = state.vpnStatus.peers.filter((p) => p !== clean)
    saveStoredVpnPeers(nextPeers)

    if (state.mode === 'mock') {
      const nextDevices = state.devices.filter((d) => d.endpoint !== clean)
      set({
        vpnStatus: { ...state.vpnStatus, peers: nextPeers },
        devices: nextDevices,
        selectedPeerId:
          state.devices.find((d) => d.id === state.selectedPeerId && d.endpoint !== clean)?.id ??
          nextDevices[0]?.id,
      })
      return
    }

    set({ vpnStatus: { ...state.vpnStatus, peers: nextPeers } })
  },

  downloadURL: (historyId) => {
    if (get().mode !== 'live') return undefined
    try {
      return getClient().downloadURL(historyId)
    } catch {
      return undefined
    }
  },

  sampleThroughput: () => {
    let up = 0
    let down = 0
    for (const t of get().transfers) {
      if (t.state === 'sending') up += t.speedBps ?? 0
      else if (t.state === 'receiving') down += t.speedBps ?? 0
    }
    const cap = 32
    set({
      uploadBars: [...get().uploadBars, up].slice(-cap),
      downBars: [...get().downBars, down].slice(-cap),
    })
  },
}))

export function useEngineConnection() {
  useEffect(() => {
    if (useEngine.getState().mode !== 'live') return
    const c = getClient()
    const unsub = c.subscribe({
      onConn: (conn) => useEngine.setState({ conn }),
      onState: (snap) => {
        const off = snap.pendingOffers?.[0]
        const pp = snap.pendingPairings?.[0]
        const mappedDevices = (snap.devices ?? []).map(adaptDevice)
        const mappedHistory = (snap.history ?? []).map((h) => {
          const item = adaptHistory(h)
          if (item.dir === 'outgoing') linkHistoryToCachedFile(item.id, item.name, item.sizeBytes)
          return item
        })
        const prevSelected = useEngine.getState().selectedPeerId
        const nextSelected = prevSelected && mappedDevices.some((d) => d.id === prevSelected)
          ? prevSelected
          : (mappedDevices.find((d) => d.online)?.id ?? mappedDevices[0]?.id)
        useEngine.setState({
          me: adaptMe(snap.me),
          devices: mappedDevices,
          selectedPeerId: nextSelected,
          history: buildHistoryDays(mappedHistory),
          vpnStatus: adaptVpn(snap.vpn, loadStoredVpnPeers()),
          transfers: [
            ...(snap.transfers ?? []).map((t) => adaptTransfer(t)),
            ...(snap.history ?? []).filter((h) => !snap.transfers?.some((t) => t.id === h.id)).map(adaptHistoryTransfer),
          ],
          pendingOffer: off ? adaptOffer(off) : undefined,
          pendingPairing: pp ? adaptPairing(pp) : undefined,
        })
      },
      onVpnStatus: (vpn) => {
        useEngine.setState({ vpnStatus: adaptVpn(vpn, loadStoredVpnPeers()) })
      },
      onDevicesSnapshot: (list) => {
        const mapped = list.map(adaptDevice)
        const prevSelected = useEngine.getState().selectedPeerId
        const nextSelected = prevSelected && mapped.some((d) => d.id === prevSelected)
          ? prevSelected
          : (mapped.find((d) => d.online)?.id ?? mapped[0]?.id)
        useEngine.setState({ devices: mapped, selectedPeerId: nextSelected })
      },
      onDeviceAdded: (d) => {
        const state = useEngine.getState()
        const adapted = adaptDevice(d)
        const next = [...state.devices.filter((x) => x.id !== d.id), adapted]
        useEngine.setState({
          devices: next,
          selectedPeerId: state.selectedPeerId ?? (adapted.online ? adapted.id : undefined),
        })
      },
      onDeviceUpdated: (d) => {
        const next = useEngine.getState().devices.map((x) => x.id === d.id ? adaptDevice(d) : x)
        useEngine.setState({ devices: next })
      },
      onDeviceRemoved: (id) => {
        const state = useEngine.getState()
        const next = state.devices.filter((x) => x.id !== id)
        useEngine.setState({
          devices: next,
          selectedPeerId: state.selectedPeerId === id ? (next.find((d) => d.online)?.id ?? next[0]?.id) : state.selectedPeerId,
        })
      },
      onPairingPending: (p) => useEngine.setState({ pendingPairing: adaptPairing(p) }),
      onPairingResolved: () => useEngine.setState({ pendingPairing: undefined }),
      onOfferPending: (o) => {
        useEngine.setState({ pendingOffer: adaptOffer(o) })
        if (autoAcceptEnabled()) { void useEngine.getState().acceptOffer() }
      },
      onOfferResolved: () => useEngine.setState({ pendingOffer: undefined }),
      onTransferProgress: (t) => {
        const state = useEngine.getState()
        const next = state.transfers.map((r) =>
          r.id === t.id ? adaptTransfer(t, r.to === '我' ? 'receiving' : 'sending') : r
        )
        if (!next.some((r) => r.id === t.id)) next.unshift(adaptTransfer(t))
        const pct = t.totalBytes > 0 ? Math.round((t.bytesSent / t.totalBytes) * 100) : 0
        const nextHistory = state.history.map((day) => ({
          ...day,
          items: day.items.map((item) =>
            item.id === t.id ? { ...item, progress: pct, status: 'transferring' as const } : item
          ),
        }))
        useEngine.setState({ transfers: next, history: nextHistory })
      },
      onTransferDone: (id, ok, error) => {
        const state = useEngine.getState()
        const next = state.transfers.map((r) =>
          r.id === id ? { ...r, state: ok ? ('done' as const) : ('failed' as const), progress: ok ? 100 : r.progress, statusDetail: error } : r
        )
        const nextHistory = state.history.map((day) => ({
          ...day,
          items: day.items.map((item) =>
            item.id === id ? { ...item, status: ok ? ('done' as const) : ('failed' as const), progress: ok ? 100 : item.progress, error } : item
          ),
        }))
        useEngine.setState({ transfers: next, history: nextHistory })
      },
      onHistoryAdded: (h) => {
        const item = adaptHistory(h)
        if (item.dir === 'outgoing') linkHistoryToCachedFile(item.id, item.name, item.sizeBytes)
        const day = useEngine.getState().history[0]
        const items = [item, ...(day?.items ?? []).filter((x) => x.id !== h.id)]
        useEngine.setState({
          history: buildHistoryDays(items),
          transfers: [adaptHistoryTransfer(h), ...useEngine.getState().transfers.filter((r) => r.id !== h.id)],
        })
        if (h.direction === 'received') {
          const body = h.kind === 'text' ? (h.text ?? '') : (h.files?.[0]?.name ?? i18n.t('notify.fileFallback'))
          notifyIncoming(i18n.t('notify.from', { who: h.peerName }), body)
        }
      },
      onHistoryUpdated: (h) => {
        const state = useEngine.getState()
        const adapted = adaptHistory(h)
        if (adapted.dir === 'outgoing') linkHistoryToCachedFile(adapted.id, adapted.name, adapted.sizeBytes)
        const existing = state.history.flatMap((day) => day.items)
        const items = existing.some((item) => item.id === h.id)
          ? existing.map((item) => item.id === h.id ? adapted : item)
          : [adapted, ...existing]
        const row = adaptHistoryTransfer(h)
        const transfers = state.transfers.some((r) => r.id === h.id)
          ? state.transfers.map((r) => r.id === h.id ? row : r) : [row, ...state.transfers]
        useEngine.setState({ history: buildHistoryDays(items), transfers })
      },
      onClipboardReceived: (c) => {
        const inbox = useEngine.getState().clipboardInbox
        useEngine.setState({ clipboardInbox: [adaptClipboard(c), ...inbox].slice(0, 50) })
        notifyIncoming(i18n.t('notify.clipboardPushed', { who: c.peerName }), c.content)
      },
    })
    c.connect()
    const tpTimer = window.setInterval(() => useEngine.getState().sampleThroughput(), 1000)
    return () => { unsub(); window.clearInterval(tpTimer) }
  }, [])
}

export function devSeedPending() {
  useEngine.setState({
    pendingOffer: MESHDROP_PENDING_OFFER,
    pendingPairing: MESHDROP_PENDING_PAIRING,
  })
}
