/**
 * Media & document Blob cache + MIME classification + mock preview synthesizer.
 *
 * - Caches locally sent File objects by signature (name::size) and history id so
 *   files dropped/pasted in this browser preview instantaneously without a round-trip.
 * - Fetches completed Gateway files via getClient().downloadFile(id) and normalizes
 *   MIME types so <iframe> PDF, <video>, <audio>, and <img> always render inline.
 * - Synthesizes lightweight in-memory Blobs in ?mock=1 mode so demos & screenshots
 *   render real interactive media players and readers.
 */

import { getClient, getGatewayEndpoint } from './engine'
import type { HistoryEntry } from './mockData'

export type MediaCategory =
  | 'video'
  | 'audio'
  | 'image'
  | 'pdf'
  | 'markdown'
  | 'csv'
  | 'code'
  | 'binary'

export interface ResolvedMedia {
  url?: string
  blob?: Blob
  mime: string
  category: MediaCategory
  text?: string
  truncated?: boolean
}

const MAX_TEXT_PREVIEW_BYTES = 256 * 1024
const AUTO_FETCH_MAX_BYTES = 96 * 1024 * 1024

const EXT_TO_MIME: Record<string, string> = {
  mp4: 'video/mp4',
  m4v: 'video/mp4',
  webm: 'video/webm',
  mov: 'video/quicktime',
  mp3: 'audio/mpeg',
  m4a: 'audio/mp4',
  aac: 'audio/aac',
  wav: 'audio/wav',
  ogg: 'audio/ogg',
  flac: 'audio/flac',
  png: 'image/png',
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  webp: 'image/webp',
  gif: 'image/gif',
  svg: 'image/svg+xml',
  avif: 'image/avif',
  heic: 'image/heic',
  pdf: 'application/pdf',
  md: 'text/markdown',
  markdown: 'text/markdown',
  txt: 'text/plain',
  log: 'text/plain',
  csv: 'text/csv',
  json: 'application/json',
  js: 'text/javascript',
  jsx: 'text/javascript',
  ts: 'text/plain',
  tsx: 'text/plain',
  py: 'text/plain',
  swift: 'text/plain',
  rs: 'text/plain',
  kt: 'text/plain',
  go: 'text/plain',
  html: 'text/plain',
  css: 'text/css',
  yml: 'text/plain',
  yaml: 'text/plain',
  toml: 'text/plain',
  xml: 'text/plain',
  sh: 'text/plain',
  sql: 'text/plain',
}

const VIDEO_EXTS = new Set(['mp4', 'webm', 'mov', 'm4v'])
const AUDIO_EXTS = new Set(['mp3', 'm4a', 'wav', 'ogg', 'flac', 'aac'])
const IMAGE_EXTS = new Set(['png', 'jpg', 'jpeg', 'webp', 'gif', 'svg', 'heic', 'avif'])
const MARKDOWN_EXTS = new Set(['md', 'markdown'])
const CODE_EXTS = new Set([
  'txt', 'json', 'log', 'js', 'jsx', 'ts', 'tsx', 'py', 'swift', 'rs', 'kt',
  'go', 'java', 'c', 'cpp', 'h', 'sh', 'zsh', 'html', 'css', 'yml', 'yaml', 'toml', 'xml', 'sql',
])

export function extractExt(name?: string, fallbackExt?: string): string {
  if (fallbackExt) return fallbackExt.toLowerCase()
  if (!name) return ''
  const dot = name.lastIndexOf('.')
  return dot > 0 ? name.slice(dot + 1).toLowerCase() : ''
}

export function inferMime(name?: string, ext?: string, rawMime?: string): string {
  const e = extractExt(name, ext)
  if (rawMime && rawMime !== 'application/octet-stream') return rawMime
  return EXT_TO_MIME[e] ?? rawMime ?? 'application/octet-stream'
}

export function classifyMedia(entry: Pick<HistoryEntry, 'kind' | 'name' | 'ext' | 'mime'>): MediaCategory {
  if (entry.kind === 'image') return 'image'
  const e = extractExt(entry.name, entry.ext)
  const m = (entry.mime ?? '').toLowerCase()
  if (VIDEO_EXTS.has(e) || m.startsWith('video/')) return 'video'
  if (AUDIO_EXTS.has(e) || m.startsWith('audio/')) return 'audio'
  if (IMAGE_EXTS.has(e) || m.startsWith('image/')) return 'image'
  if (e === 'pdf' || m === 'application/pdf') return 'pdf'
  if (MARKDOWN_EXTS.has(e) || m === 'text/markdown') return 'markdown'
  if (e === 'csv' || m === 'text/csv') return 'csv'
  if (CODE_EXTS.has(e) || m.startsWith('text/') || m === 'application/json') return 'code'
  return 'binary'
}

export function shouldAutoResolve(entry: HistoryEntry, category: MediaCategory): boolean {
  if (category === 'binary') return false
  if (byIdCache.has(entry.id)) return true
  if (entry.name && entry.sizeBytes != null && bySigCache.has(sigKey(entry.name, entry.sizeBytes))) return true
  if (entry.status !== 'done') return false
  if (entry.sizeBytes != null && entry.sizeBytes > AUTO_FETCH_MAX_BYTES) {
    // Same-origin video/audio can stream directly via URL without buffering into Blob
    if ((category === 'video' || category === 'audio') && isSameOriginGateway()) return true
    return false
  }
  return true
}

function isSameOriginGateway(): boolean {
  if (typeof window === 'undefined') return false
  try {
    return getGatewayEndpoint() === window.location.origin
  } catch {
    return false
  }
}

interface CachedBlobEntry {
  blob: Blob
  url: string
  mime: string
}

const byIdCache = new Map<string, CachedBlobEntry>()
const bySigCache = new Map<string, CachedBlobEntry>()
const inflight = new Map<string, Promise<ResolvedMedia>>()

function sigKey(name: string, size: number): string {
  return `${name}::${size}`
}

function ensureTypedBlob(blob: Blob, expectedMime: string): Blob {
  if (expectedMime && expectedMime !== 'application/octet-stream' && blob.type !== expectedMime) {
    return new Blob([blob], { type: expectedMime })
  }
  return blob
}

export function registerSentFile(file: File, tempOrHistoryId?: string): string {
  const mime = inferMime(file.name, undefined, file.type)
  const typed = ensureTypedBlob(file, mime)
  const key = sigKey(file.name, file.size)
  const existing = bySigCache.get(key)
  const entry: CachedBlobEntry = existing ?? {
    blob: typed,
    url: typeof URL !== 'undefined' && URL.createObjectURL ? URL.createObjectURL(typed) : '',
    mime,
  }
  bySigCache.set(key, entry)
  if (tempOrHistoryId) byIdCache.set(tempOrHistoryId, entry)
  return entry.url
}

export function linkHistoryToCachedFile(id: string, name?: string, sizeBytes?: number): void {
  if (byIdCache.has(id) || !name || sizeBytes == null) return
  const hit = bySigCache.get(sigKey(name, sizeBytes))
  if (hit) byIdCache.set(id, hit)
}

export function hasCachedMedia(entry: Pick<HistoryEntry, 'id' | 'name' | 'sizeBytes'>): boolean {
  if (byIdCache.has(entry.id)) return true
  if (entry.name && entry.sizeBytes != null && bySigCache.has(sigKey(entry.name, entry.sizeBytes))) return true
  return false
}

async function decodeTextSlice(blob: Blob, ext: string): Promise<{ text: string; truncated: boolean }> {
  const truncated = blob.size > MAX_TEXT_PREVIEW_BYTES
  const slice = truncated ? blob.slice(0, MAX_TEXT_PREVIEW_BYTES) : blob
  let text = await slice.text()
  if (ext === 'json' && !truncated) {
    try {
      text = JSON.stringify(JSON.parse(text), null, 2)
    } catch {
      /* keep raw */
    }
  }
  return { text, truncated }
}

// ─── Lightweight Mock Synthesizers (for ?mock=1) ──────────────────────

function buildMockSvgBlob(title: string): Blob {
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 800 480" width="800" height="480">
    <defs>
      <linearGradient id="sky" x1="0" y1="0" x2="1" y2="1">
        <stop offset="0%" stop-color="#0B1D36"/>
        <stop offset="52%" stop-color="#0E4A7B"/>
        <stop offset="100%" stop-color="#38BDF8"/>
      </linearGradient>
      <linearGradient id="aurora" x1="0" y1="0" x2="1" y2="0">
        <stop offset="0%" stop-color="#34D399" stop-opacity="0.45"/>
        <stop offset="50%" stop-color="#7DD3FC" stop-opacity="0.65"/>
        <stop offset="100%" stop-color="#818CF8" stop-opacity="0.4"/>
      </linearGradient>
      <linearGradient id="ice" x1="0" y1="0" x2="0" y2="1">
        <stop offset="0%" stop-color="#E0F2FE"/>
        <stop offset="100%" stop-color="#7DD3FC"/>
      </linearGradient>
    </defs>
    <rect width="800" height="480" fill="url(#sky)"/>
    <ellipse cx="420" cy="140" rx="340" ry="72" fill="url(#aurora)"/>
    <circle cx="620" cy="112" r="42" fill="#F0F9FF" fill-opacity="0.88"/>
    <path d="M0 370 L150 220 L270 305 L420 168 L585 292 L710 210 L800 280 L800 480 L0 480 Z" fill="url(#ice)" fill-opacity="0.9"/>
    <path d="M0 410 L210 290 L380 375 L550 265 L800 390 L800 480 L0 480 Z" fill="#082F49" fill-opacity="0.58"/>
    <text x="36" y="444" fill="#F0F9FF" font-family="system-ui, sans-serif" font-size="18" font-weight="600" opacity="0.85">${title.replace(/[<>&"]/g, '')}</text>
  </svg>`
  return new Blob([svg], { type: 'image/svg+xml' })
}

function buildMockWavBlob(): Blob {
  const sampleRate = 22050
  const seconds = 2.4
  const numSamples = Math.floor(sampleRate * seconds)
  const buffer = new ArrayBuffer(44 + numSamples * 2)
  const view = new DataView(buffer)
  const writeStr = (off: number, s: string) => {
    for (let i = 0; i < s.length; i++) view.setUint8(off + i, s.charCodeAt(i))
  }
  writeStr(0, 'RIFF')
  view.setUint32(4, 36 + numSamples * 2, true)
  writeStr(8, 'WAVE')
  writeStr(12, 'fmt ')
  view.setUint32(16, 16, true)
  view.setUint16(20, 1, true)
  view.setUint16(22, 1, true)
  view.setUint32(24, sampleRate, true)
  view.setUint32(28, sampleRate * 2, true)
  view.setUint16(32, 2, true)
  view.setUint16(34, 16, true)
  writeStr(36, 'data')
  view.setUint32(40, numSamples * 2, true)
  // Soft two-note glacier chime (C5 -> G5)
  for (let i = 0; i < numSamples; i++) {
    const t = i / sampleRate
    const freq = t < 1.0 ? 523.25 : 783.99
    const localT = t < 1.0 ? t : t - 1.0
    const env = Math.exp(-localT * 3.2) * Math.min(1, localT * 40)
    const sample = Math.sin(2 * Math.PI * freq * t) * 0.32 * env
    view.setInt16(44 + i * 2, Math.max(-32767, Math.min(32767, sample * 32767)), true)
  }
  return new Blob([buffer], { type: 'audio/wav' })
}

function buildMockPdfBlob(title: string): Blob {
  const safe = title.replace(/[()\\]/g, '')
  const stream = `BT /F1 18 Tf 48 730 Td (MeshDrop Glacier Preview) Tj 0 -30 Td /F1 12 Tf (${safe}) Tj 0 -24 Td (Zero-cloud LAN encrypted document stream.) Tj ET`
  const objs = [
    '1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n',
    '2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj\n',
    '3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >> endobj\n',
    `4 0 obj << /Length ${stream.length} >> stream\n${stream}\nendstream endobj\n`,
    '5 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj\n',
  ]
  let body = '%PDF-1.4\n'
  const offsets: number[] = []
  for (const o of objs) {
    offsets.push(body.length)
    body += o
  }
  const xrefPos = body.length
  body += `xref\n0 ${objs.length + 1}\n0000000000 65535 f \n`
  for (const off of offsets) {
    body += `${String(off).padStart(10, '0')} 00000 n \n`
  }
  body += `trailer << /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n${xrefPos}\n%%EOF`
  return new Blob([body], { type: 'application/pdf' })
}

function buildMockTextBlob(entry: HistoryEntry): Blob {
  const e = extractExt(entry.name, entry.ext)
  if (e === 'md' || e === 'markdown') {
    const md = `# Glacier Liquid Glass 设计纪要

> [!IMPORTANT] 核心指标
> 端到端控制流延迟满足 $S_{\\text{dialog}}(t) \\le 12\\text{ms}$，文件块校验采用 SHA-256。

## 传输流程

\`\`\`mermaid
sequenceDiagram
  participant Web as 浏览器
  participant GW as 本地网关
  participant Peer as 目标设备
  Web->>GW: POST /api/v1/upload
  GW->>Peer: 加密分块流
  Peer-->>Web: 100% 直出预览
\`\`\`

## 体验清单

- [x] **设备与对话合一**：左侧切换设备或冰川雷达，右侧收发多媒体流
- [x] **公式与图表直出**：支持 $\\frac{W}{\\text{RTT}}$ 公式、流程图与表格
- [x] **语音与表情**：内置麦克风语音消息录制与分类表情面板

\`\`\`ts
await gateway.sendFile(peerId, file)
\`\`\`
`
    return new Blob([md], { type: 'text/markdown' })
  }
  if (e === 'json') {
    const json = JSON.stringify({
      designSystem: 'Glacier Liquid Glass',
      surfaceBlurPx: 28,
      accentLight: '#0284C7',
      accentDark: '#38BDF8',
      inlinePreview: ['video', 'audio', 'image', 'pdf', 'markdown', 'code'],
    }, null, 2)
    return new Blob([json], { type: 'application/json' })
  }
  return new Blob([`MeshDrop sample file: ${entry.name ?? entry.id}\nSize: ${entry.size ?? '—'}\n`], { type: 'text/plain' })
}

function synthesizeMockBlob(entry: HistoryEntry, category: MediaCategory): Blob | undefined {
  switch (category) {
    case 'image':
      if (extractExt(entry.name, entry.ext) === 'heic') return undefined
      return buildMockSvgBlob(entry.name ?? 'MeshDrop Photo')
    case 'audio':
      return buildMockWavBlob()
    case 'pdf':
      return buildMockPdfBlob(entry.name ?? 'Document.pdf')
    case 'markdown':
    case 'csv':
    case 'code':
      return buildMockTextBlob(entry)
    default:
      return undefined
  }
}

// ─── Public Resolver & Save Helper ────────────────────────────────────

export async function resolveMedia(entry: HistoryEntry, mode: 'live' | 'mock'): Promise<ResolvedMedia> {
  const category = classifyMedia(entry)
  const expectedMime = inferMime(entry.name, entry.ext, entry.mime)
  const ext = extractExt(entry.name, entry.ext)

  // 1) Check in-memory sent/downloaded Blob cache first
  const cached =
    byIdCache.get(entry.id) ??
    (entry.name && entry.sizeBytes != null ? bySigCache.get(sigKey(entry.name, entry.sizeBytes)) : undefined)

  if (cached) {
    byIdCache.set(entry.id, cached)
    if (category === 'markdown' || category === 'code' || category === 'csv') {
      const { text, truncated } = await decodeTextSlice(cached.blob, ext)
      return { url: cached.url, blob: cached.blob, mime: cached.mime, category, text, truncated }
    }
    return { url: cached.url, blob: cached.blob, mime: cached.mime, category }
  }

  // 2) Mock mode synthetic fallback
  if (mode === 'mock') {
    const mockBlob = synthesizeMockBlob(entry, category)
    if (!mockBlob) return { mime: expectedMime, category }
    const url = URL.createObjectURL(mockBlob)
    const item: CachedBlobEntry = { blob: mockBlob, url, mime: mockBlob.type || expectedMime }
    byIdCache.set(entry.id, item)
    if (category === 'markdown' || category === 'code' || category === 'csv') {
      const { text, truncated } = await decodeTextSlice(mockBlob, ext)
      return { url, blob: mockBlob, mime: item.mime, category, text, truncated }
    }
    return { url, blob: mockBlob, mime: item.mime, category }
  }

  // 3) Live mode: large same-origin video/audio can stream directly from downloadURL
  if (
    (category === 'video' || category === 'audio') &&
    entry.sizeBytes != null &&
    entry.sizeBytes > AUTO_FETCH_MAX_BYTES &&
    isSameOriginGateway()
  ) {
    return { url: getClient().downloadURL(entry.id), mime: expectedMime, category }
  }

  // 4) Deduplicate concurrent fetches for the same entry.id
  const pending = inflight.get(entry.id)
  if (pending) return pending

  const task = (async (): Promise<ResolvedMedia> => {
    try {
      const raw = await getClient().downloadFile(entry.id)
      const mime = inferMime(entry.name, entry.ext, raw.type || entry.mime)
      const typed = ensureTypedBlob(raw, mime)
      const url = URL.createObjectURL(typed)
      const item: CachedBlobEntry = { blob: typed, url, mime }
      byIdCache.set(entry.id, item)
      if (category === 'markdown' || category === 'code' || category === 'csv') {
        const { text, truncated } = await decodeTextSlice(typed, ext)
        return { url, blob: typed, mime, category, text, truncated }
      }
      return { url, blob: typed, mime, category }
    } finally {
      inflight.delete(entry.id)
    }
  })()

  inflight.set(entry.id, task)
  return task
}

export async function saveMediaToDisk(entry: HistoryEntry, mode: 'live' | 'mock'): Promise<void> {
  const fileName = entry.name || `meshdrop-${entry.id}`
  const resolved = await resolveMedia(entry, mode).catch(() => undefined)
  if (resolved?.url) {
    const a = document.createElement('a')
    a.href = resolved.url
    a.download = fileName
    a.rel = 'noopener'
    document.body.appendChild(a)
    a.click()
    a.remove()
    return
  }
  if (mode === 'live') {
    if (isSameOriginGateway()) {
      const a = document.createElement('a')
      a.href = getClient().downloadURL(entry.id)
      a.download = fileName
      document.body.appendChild(a)
      a.click()
      a.remove()
      return
    }
    const blob = await getClient().downloadFile(entry.id)
    const href = URL.createObjectURL(blob)
    const a = document.createElement('a')
    a.href = href
    a.download = fileName
    document.body.appendChild(a)
    a.click()
    a.remove()
    window.setTimeout(() => URL.revokeObjectURL(href), 60_000)
  }
}
