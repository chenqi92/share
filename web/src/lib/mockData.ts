/* MeshDrop UI data types & demo fixtures (used in ?mock=1 mode). */

export type DeviceKind = 'mac' | 'ios' | 'ipad' | 'android' | 'win' | 'linux' | 'web' | 'tv' | 'vision' | 'watch' | 'wear'

export interface MeshDevice {
  id: string
  name: string
  who: string
  kind: DeviceKind
  dist: number
  angle: number
  color: string
  initials: string
  os: string
  rtt: number
  online?: boolean
  paired?: boolean
  isVpn?: boolean
  endpoint?: string
}

export interface VpnStatusInfo {
  enabled: boolean
  interfaceName?: string
  ip?: string
  peers: string[]
}

export const MESHDROP_VPN_STATUS: VpnStatusInfo = {
  enabled: true,
  interfaceName: 'utun4 · Tailscale',
  ip: '100.84.12.2',
  peers: ['100.84.12.9:7384'],
}

export const MESHDROP_DEVICES: MeshDevice[] = [
  { id: 'jiawei',     name: 'Jiawei · iPad Pro',     who: '嘉伟',     kind: 'ipad',    dist: 0.40, angle: 205, color: '#7DD3FC', initials: 'JW', os: 'iPadOS 18',  rtt: 14, online: true,  paired: true },
  { id: 'lily',       name: "Lily's MacBook Air",    who: '李莉',     kind: 'mac',     dist: 0.55, angle: 38,  color: '#6EE7B7', initials: 'LL', os: 'macOS 15',   rtt: 18, online: true,  paired: true },
  { id: 'mengxi',     name: 'Meng Xi · iPhone',      who: '孟茜',     kind: 'ios',     dist: 0.62, angle: 268, color: '#A5B4FC', initials: 'MX', os: 'iOS 18',     rtt: 26, online: true,  paired: true },
  { id: 'studio-vpn', name: 'Studio Mac · Tailscale', who: '远程工作站', kind: 'mac',     dist: 0.72, angle: 152, color: '#C4B5FD', initials: 'SM', os: 'macOS 15',   rtt: 38, online: true,  paired: true, isVpn: true, endpoint: '100.84.12.9:7384' },
  { id: 'kun',        name: 'Kun · Pixel 9',         who: '坤',       kind: 'android', dist: 0.78, angle: 112, color: '#67E8F9', initials: 'K',  os: 'Android 15', rtt: 32, online: true,  paired: true },
  { id: 'dev01',      name: 'DEV-01 · Studio',       who: '工位机',   kind: 'win',     dist: 0.88, angle: 322, color: '#93C5FD', initials: 'D1', os: 'Windows 11', rtt: 41, online: false, paired: false },
]

export interface HistoryEntry {
  id: string
  dir: 'incoming' | 'outgoing'
  peer: string
  peerId?: string
  time: string
  kind: 'image' | 'file' | 'text'
  status: 'done' | 'transferring' | 'queued' | 'failed'
  name?: string
  size?: string
  sizeBytes?: number
  ext?: string
  mime?: string
  files?: Array<{ name: string; sizeBytes: number; mime?: string }>
  count?: number
  content?: string
  progress?: number
  error?: string
}

const RICH_TECH_NOTE = `### 局域网与 VPN 吞吐模型

> [!TIP] 自适应并发窗口
> 当队列时延满足 $Q(t) \\le 8\\text{ms}$ 时，流控窗口自动扩展以跑满千兆链路。

吞吐上界由有效窗口与往返时延决定：

$$
R_{\\text{eff}}(t) = \\frac{W_{\\text{opt}}(t)}{\\text{RTT} + \\Delta_{\\text{tls}}} \\cdot \\left(1 - \\varepsilon\\right)
$$

\`\`\`mermaid
flowchart LR
  A[浏览器端] -->|WSS 控制流| B(本地网关)
  B -->|LAN / VPN| C{目标设备}
  C -->|自动接收| D[直出内联预览]
\`\`\`

| 通道类型 | 典型延迟 | 校验算法 | 状态 |
| :--- | :---: | :---: | ---: |
| LAN Wi-Fi 6 | 12 ms | SHA-256 | 在线 |
| Tailscale VPN | 38 ms | Ed25519 | 已直连 |`

export const MESHDROP_HISTORY: HistoryEntry[] = [
  {
    id: 'h9',
    dir: 'incoming',
    peer: '嘉伟',
    peerId: 'jiawei',
    time: '14:26',
    kind: 'text',
    content: RICH_TECH_NOTE,
    status: 'done',
  },
  {
    id: 'h8',
    dir: 'incoming',
    peer: '嘉伟',
    peerId: 'jiawei',
    time: '14:24',
    kind: 'file',
    name: 'meeting-notes.md',
    size: '4.2 KB',
    sizeBytes: 4300,
    ext: 'md',
    mime: 'text/markdown',
    status: 'done',
  },
  {
    id: 'h7',
    dir: 'outgoing',
    peer: '嘉伟',
    peerId: 'jiawei',
    time: '14:21',
    kind: 'file',
    name: 'spec_PRD_2026Q1.pdf',
    size: '1.8 MB',
    sizeBytes: 1_887_436,
    ext: 'pdf',
    mime: 'application/pdf',
    status: 'done',
  },
  {
    id: 'h6',
    dir: 'incoming',
    peer: '嘉伟',
    peerId: 'jiawei',
    time: '14:18',
    kind: 'image',
    name: 'glacier-keynote-cover.svg',
    size: '184 KB',
    sizeBytes: 188_416,
    ext: 'svg',
    mime: 'image/svg+xml',
    count: 1,
    status: 'done',
  },
  {
    id: 'h5',
    dir: 'incoming',
    peer: '嘉伟',
    peerId: 'jiawei',
    time: '14:15',
    kind: 'file',
    name: 'voice-memo.wav',
    size: '312 KB',
    sizeBytes: 319_488,
    ext: 'wav',
    mime: 'audio/wav',
    status: 'done',
  },
  {
    id: 'h4',
    dir: 'incoming',
    peer: '嘉伟',
    peerId: 'jiawei',
    time: '14:12',
    kind: 'text',
    content: '冰川玻璃版视觉规范和接口说明发你了，可以直接在气泡里展开看。',
    status: 'done',
  },
  {
    id: 't3',
    dir: 'outgoing',
    peer: '嘉伟',
    peerId: 'jiawei',
    time: '14:25',
    kind: 'file',
    name: 'iOS-mocks-final.zip',
    size: '48.6 MB',
    sizeBytes: 50_960_793,
    ext: 'zip',
    progress: 67,
    status: 'transferring',
  },
  {
    id: 'h3',
    dir: 'outgoing',
    peer: '孟茜',
    peerId: 'mengxi',
    time: '14:10',
    kind: 'file',
    name: 'design-tokens.json',
    size: '3.6 KB',
    sizeBytes: 3686,
    ext: 'json',
    mime: 'application/json',
    status: 'done',
  },
  {
    id: 'h2',
    dir: 'incoming',
    peer: '坤',
    peerId: 'kun',
    time: '13:58',
    kind: 'file',
    name: 'IMG_4821~38.heic',
    size: '128 MB',
    sizeBytes: 134_217_728,
    ext: 'heic',
    progress: 24,
    status: 'transferring',
  },
  {
    id: 'h1',
    dir: 'outgoing',
    peer: '李莉',
    peerId: 'lily',
    time: '13:42',
    kind: 'file',
    name: 'demo-video.mp4',
    size: '24.5 MB',
    sizeBytes: 25_690_112,
    ext: 'mp4',
    mime: 'video/mp4',
    status: 'done',
  },
]

export interface PendingPairing {
  id: string
  peer: string
  deviceName: string
  fingerprint: string
  receivedAt: string
}

export const MESHDROP_PENDING_PAIRING: PendingPairing = {
  id: 'pp-1',
  peer: '李莉',
  deviceName: "Lily's MacBook Air",
  fingerprint: 'A3F1 · 9C2D · 7B40 · E58A · 1D6C · F092 · 4AB3 · C7E5',
  receivedAt: '8s',
}

export interface PendingOffer {
  id: string
  peer: string
  peerId?: string
  deviceName: string
  fileName: string
  fileSize: string
  ext?: string
  mime?: string
  files?: Array<{ name: string; sizeBytes: number; mime?: string }>
  pages?: number
  note?: string
  receivedAt: string
}

export const MESHDROP_PENDING_OFFER: PendingOffer = {
  id: 'po-1',
  peer: '嘉伟',
  peerId: 'jiawei',
  deviceName: 'Jiawei · iPad Pro',
  fileName: '规划文档_v0.3.pdf',
  fileSize: '3.4 MB',
  ext: 'pdf',
  mime: 'application/pdf',
  pages: 12,
  note: '帮我看下第二章 §2.3 的交互时序',
  receivedAt: '刚刚',
}

export interface ClipboardItem {
  id: string
  who: string
  kind: 'link' | 'text' | 'code'
  body: string
  ago: string
  lang?: string
}

export const MESHDROP_CLIPBOARD: ClipboardItem[] = [
  { id: 'cb1', who: '嘉伟', kind: 'link', body: 'https://internal.acme.io/specs/auth-v3', ago: '8s' },
  { id: 'cb2', who: '孟茜', kind: 'text', body: '1. 支持视频/音频/PDF/Markdown 气泡内直接预览\n2. 拖入任意设备水滴直接发送\n3. 粘贴截图零确认即发', ago: '12m' },
  { id: 'cb3', who: '李莉', kind: 'code', lang: 'sh', body: 'docker run --rm -v $PWD:/app meshdrop/build:latest', ago: '34m' },
  { id: 'cb4', who: '坤',   kind: 'text', body: '会议室 B 已订到 16:00–17:30', ago: '1h' },
]

export type TransferState = 'sending' | 'receiving' | 'done' | 'failed' | 'queued'

export interface TransferRow {
  id: string
  name: string
  size: string
  ext: string
  from: string
  to: string
  peerId?: string
  progress: number
  state: TransferState
  eta?: string
  statusDetail?: string
  speed?: string
  speedBps?: number
  totalBytes?: number
}

export const MESHDROP_TRANSFERS: TransferRow[] = [
  { id: 't3', name: 'iOS-mocks-final.zip',   size: '48.6 MB', ext: 'zip',  from: '我',  to: '嘉伟',   peerId: 'jiawei', progress: 67,  state: 'sending',   speed: '18.4 MB/s', speedBps: 19_293_798, totalBytes: 50_960_793, eta: '00:02' },
  { id: 'h2', name: 'IMG_4821~38.heic',      size: '128 MB',  ext: 'heic', from: '坤',  to: '我',     peerId: 'kun',    progress: 24,  state: 'receiving', speed: '22.1 MB/s', speedBps: 23_173_529, totalBytes: 134_217_728, eta: '00:05' },
  { id: 'h7', name: 'spec_PRD_2026Q1.pdf',   size: '1.8 MB',  ext: 'pdf',  from: '我',  to: '嘉伟',   peerId: 'jiawei', progress: 100, state: 'done',      totalBytes: 1_887_436, eta: '00:01' },
  { id: 'h1', name: 'demo-video.mp4',        size: '24.5 MB', ext: 'mp4',  from: '我',  to: '李莉',   peerId: 'lily',   progress: 100, state: 'done',      totalBytes: 25_690_112, eta: '00:02' },
  { id: 'e2', name: 'firmware-image.bin',    size: '92 MB',   ext: 'bin',  from: '我',  to: '工位机', peerId: 'dev01',  progress: 41,  state: 'failed',    totalBytes: 96_468_992, statusDetail: 'Connection reset by peer' },
]

export const MESHDROP_UPLOAD_BARS = [4, 7, 11, 9, 14, 12, 18, 21, 19, 16, 18, 22, 19, 18]
export const MESHDROP_DOWNLOAD_BARS = [6, 9, 8, 12, 15, 14, 19, 23, 21, 22, 20, 24, 22, 23]
export const MESHDROP_SESSION_BARS = [3, 6, 9, 11, 13, 15, 18, 21, 20, 19, 22, 24, 21, 23, 25]

export interface MeIdentity {
  name: string
  fingerprint: string
  ip: string
  hostIp: string
  os: string
  visibility: string
  pairingCode: string
}

export const MESHDROP_ME: MeIdentity = {
  name: 'MacBook Pro · 网关',
  fingerprint: 'A3F1 · 9C2D · 7B40 · E58A · 1D6C · F092 · 4AB3 · C7E5',
  ip: '192.168.1.207',
  hostIp: '192.168.1.42',
  os: 'Safari · macOS',
  visibility: '已连接',
  pairingCode: 'XJ9-LM4',
}

export type HistoryDayKey = 'today' | 'yesterday' | 'earlier'

export interface HistoryDay {
  dayKey?: HistoryDayKey
  count?: number
  label?: string
  items: HistoryEntry[]
}

export const MESHDROP_HISTORY_BY_DAY: HistoryDay[] = [
  {
    dayKey: 'today',
    count: MESHDROP_HISTORY.length,
    items: MESHDROP_HISTORY,
  },
  {
    dayKey: 'yesterday',
    count: 3,
    items: [
      { id: 'y1', dir: 'outgoing', peer: '李莉', peerId: 'lily', time: '22:14', kind: 'text', content: '演示视频已经传好，可以直接点开播放确认帧率。', status: 'done' },
      { id: 'y2', dir: 'incoming', peer: '孟茜', peerId: 'mengxi', time: '19:31', kind: 'text', content: '收到，浅色和深色两套冰川水滴 token 我核对过了。', status: 'done' },
      { id: 'y3', dir: 'incoming', peer: '远程工作站', peerId: 'studio-vpn', time: '18:02', kind: 'text', content: 'Tailscale VPN 直连节点已就绪，跨网段构建包可直接拖过来。', status: 'done' },
    ],
  },
  {
    dayKey: 'earlier',
    count: 2,
    items: [
      { id: 'e2', dir: 'outgoing', peer: '工位机', peerId: 'dev01', time: '14:08', kind: 'file', name: 'firmware-image.bin', size: '92 MB', sizeBytes: 96_468_992, ext: 'bin', status: 'failed', error: 'Connection reset by peer' },
      { id: 'e3', dir: 'incoming', peer: '坤', peerId: 'kun', time: '11:30', kind: 'text', content: 'Android 端 Wi-Fi Direct 握手压测通过。', status: 'done' },
    ],
  },
]
