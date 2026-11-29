import { useId, useMemo, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { CopyButton } from './CopyButton'
import { Modal } from './Modal'

// ─── Width Estimation (CJK-aware) ─────────────────────────────────────

function measureTextPx(str: string, fontSize = 12.5): number {
  let units = 0
  for (const ch of str) {
    units += /[\u4e00-\u9fff\u3000-\u303f\uff00-\uffef]/.test(ch) ? 1.85 : 0.62
  }
  return Math.ceil(units * fontSize)
}

function unquoteLabel(raw: string): string {
  const t = raw.trim()
  if ((t.startsWith('"') && t.endsWith('"')) || (t.startsWith("'") && t.endsWith("'"))) {
    return t.slice(1, -1)
  }
  return t
}

// ─── Flowchart Parser & Layered DAG Layout ────────────────────────────

type NodeShape = 'rect' | 'round' | 'stadium' | 'diamond' | 'circle'

interface FlowNode {
  id: string
  label: string
  shape: NodeShape
  width: number
  height: number
  rank: number
  order: number
  x: number
  y: number
}

interface FlowEdge {
  from: string
  to: string
  label?: string
  dashed: boolean
}

function parseNodeSpec(token: string, map: Map<string, { label: string; shape: NodeShape }>): string {
  const raw = token.trim()
  // Circle: ID((Label))
  let m = /^([A-Za-z0-9_-]+)\(\((.+)\)\)$/.exec(raw)
  if (m) {
    map.set(m[1], { label: unquoteLabel(m[2]), shape: 'circle' })
    return m[1]
  }
  // Stadium: ID([Label])
  m = /^([A-Za-z0-9_-]+)\(\[(.+)\]\)$/.exec(raw)
  if (m) {
    map.set(m[1], { label: unquoteLabel(m[2]), shape: 'stadium' })
    return m[1]
  }
  // Diamond: ID{Label}
  m = /^([A-Za-z0-9_-]+)\{(.+)\}$/.exec(raw)
  if (m) {
    map.set(m[1], { label: unquoteLabel(m[2]), shape: 'diamond' })
    return m[1]
  }
  // Round: ID(Label)
  m = /^([A-Za-z0-9_-]+)\((.+)\)$/.exec(raw)
  if (m) {
    map.set(m[1], { label: unquoteLabel(m[2]), shape: 'round' })
    return m[1]
  }
  // Rect: ID[Label]
  m = /^([A-Za-z0-9_-]+)\[(.+)\]$/.exec(raw)
  if (m) {
    map.set(m[1], { label: unquoteLabel(m[2]), shape: 'rect' })
    return m[1]
  }
  const bare = /^([A-Za-z0-9_-]+)$/.exec(raw)
  const id = bare ? bare[1] : raw.replace(/[^A-Za-z0-9_-]/g, '') || 'node'
  if (!map.has(id)) map.set(id, { label: id, shape: 'rect' })
  return id
}

interface ParsedFlowchart {
  dir: 'TD' | 'LR'
  nodes: FlowNode[]
  edges: FlowEdge[]
  width: number
  height: number
}

function parseFlowchart(code: string): ParsedFlowchart | null {
  const lines = code
    .replace(/\r\n/g, '\n')
    .split('\n')
    .map((l) => l.trim())
    .filter((l) => l && !l.startsWith('%%'))

  if (!lines.length) return null
  const head = /^(?:flowchart|graph)\s+(TD|TB|LR|RL)?/i.exec(lines[0])
  if (!head) return null
  const rawDir = (head[1] ?? 'TD').toUpperCase()
  const dir: 'TD' | 'LR' = rawDir === 'LR' || rawDir === 'RL' ? 'LR' : 'TD'

  const specs = new Map<string, { label: string; shape: NodeShape }>()
  const edges: FlowEdge[] = []

  const arrowRegex = /\s*(-->|---|-\.->|==>|--\s*[^->]+\s*-->|-\.\s*[^.>]+\s*\.->)\s*(?:\|([^|]*)\|\s*)?/g

  for (let li = 1; li < lines.length; li++) {
    const line = lines[li].replace(/;$/, '').trim()
    if (!line || /^(subgraph\b|end\b|style\b|classDef\b|class\b|click\b|direction\b)/i.test(line)) continue

    // Tokenize chained arrows on a single line
    const segments: string[] = []
    const arrows: Array<{ rawOp: string; pipeLabel?: string }> = []
    let lastIdx = 0
    arrowRegex.lastIndex = 0
    let m: RegExpExecArray | null
    while ((m = arrowRegex.exec(line)) !== null) {
      segments.push(line.slice(lastIdx, m.index).trim())
      arrows.push({ rawOp: m[1], pipeLabel: m[2] })
      lastIdx = m.index + m[0].length
    }
    segments.push(line.slice(lastIdx).trim())

    if (arrows.length === 0) {
      if (segments[0]) parseNodeSpec(segments[0], specs)
      continue
    }

    let prevId = parseNodeSpec(segments[0], specs)
    for (let k = 0; k < arrows.length; k++) {
      const nextSeg = segments[k + 1]
      if (!nextSeg) break
      const nextId = parseNodeSpec(nextSeg, specs)
      const { rawOp, pipeLabel } = arrows[k]
      const inlineTextMatch = /^--\s*(.+?)\s*-->$|^-\.\s*(.+?)\s*\.->$/.exec(rawOp.trim())
      const label = unquoteLabel(pipeLabel ?? inlineTextMatch?.[1] ?? inlineTextMatch?.[2] ?? '') || undefined
      const dashed = rawOp.includes('.')
      edges.push({ from: prevId, to: nextId, label, dashed })
      prevId = nextId
    }
  }

  if (!specs.size) return null

  // Compute DAG ranks cleanly (cycle-safe)
  const ids = Array.from(specs.keys())
  const adj = new Map<string, string[]>()
  const indeg = new Map<string, number>()
  for (const id of ids) {
    adj.set(id, [])
    indeg.set(id, 0)
  }
  for (const e of edges) {
    if (e.from !== e.to) {
      adj.get(e.from)?.push(e.to)
      indeg.set(e.to, (indeg.get(e.to) ?? 0) + 1)
    }
  }

  const rankMap = new Map<string, number>()
  const visited = new Set<string>()
  const queue = ids.filter((id) => (indeg.get(id) ?? 0) === 0)
  if (!queue.length && ids.length) queue.push(ids[0])

  while (visited.size < ids.length) {
    if (!queue.length) {
      const remaining = ids.find((id) => !visited.has(id))
      if (!remaining) break
      queue.push(remaining)
    }
    const u = queue.shift()!
    if (visited.has(u)) continue
    visited.add(u)
    const r = rankMap.get(u) ?? 0
    rankMap.set(u, r)
    for (const v of adj.get(u) ?? []) {
      if (!visited.has(v)) {
        rankMap.set(v, Math.max(rankMap.get(v) ?? 0, r + 1))
        const nextIn = (indeg.get(v) ?? 1) - 1
        indeg.set(v, nextIn)
        if (nextIn <= 0) queue.push(v)
      }
    }
  }

  // Group by rank & size nodes
  const ranks = new Map<number, FlowNode[]>()
  for (const id of ids) {
    const spec = specs.get(id)!
    const textW = measureTextPx(spec.label, 12.5)
    const width =
      spec.shape === 'diamond' ? Math.max(108, textW + 52) :
      spec.shape === 'circle' ? Math.max(56, textW + 28) :
      Math.max(88, textW + 34)
    const height =
      spec.shape === 'diamond' ? 56 :
      spec.shape === 'circle' ? Math.max(56, Math.min(82, width)) :
      40
    const r = rankMap.get(id) ?? 0
    const node: FlowNode = { id, label: spec.label, shape: spec.shape, width, height, rank: r, order: 0, x: 0, y: 0 }
    const bucket = ranks.get(r) ?? []
    node.order = bucket.length
    bucket.push(node)
    ranks.set(r, bucket)
  }

  const sortedRankKeys = Array.from(ranks.keys()).sort((a, b) => a - b)
  const padX = 28
  const padY = 26

  if (dir === 'TD') {
    const rankGapY = 64
    const siblingGapX = 32
    let maxRowWidth = 0
    const rowWidths = sortedRankKeys.map((rk) => {
      const row = ranks.get(rk)!
      const w = row.reduce((acc, n) => acc + n.width, 0) + Math.max(0, row.length - 1) * siblingGapX
      maxRowWidth = Math.max(maxRowWidth, w)
      return w
    })
    const totalW = Math.max(260, maxRowWidth + padX * 2)
    let curY = padY
    sortedRankKeys.forEach((rk, idx) => {
      const row = ranks.get(rk)!
      const rowH = Math.max(...row.map((n) => n.height))
      let curX = (totalW - rowWidths[idx]) / 2
      for (const n of row) {
        n.x = curX + n.width / 2
        n.y = curY + rowH / 2
        curX += n.width + siblingGapX
      }
      curY += rowH + (idx < sortedRankKeys.length - 1 ? rankGapY : 0)
    })
    const totalH = curY + padY
    return { dir, nodes: sortedRankKeys.flatMap((rk) => ranks.get(rk)!), edges, width: totalW, height: totalH }
  }

  // LR layout
  const rankGapX = 76
  const siblingGapY = 28
  let maxColHeight = 0
  const colHeights = sortedRankKeys.map((rk) => {
    const col = ranks.get(rk)!
    const h = col.reduce((acc, n) => acc + n.height, 0) + Math.max(0, col.length - 1) * siblingGapY
    maxColHeight = Math.max(maxColHeight, h)
    return h
  })
  const totalH = Math.max(140, maxColHeight + padY * 2)
  let curX = padX
  sortedRankKeys.forEach((rk, idx) => {
    const col = ranks.get(rk)!
    const colW = Math.max(...col.map((n) => n.width))
    let curY = (totalH - colHeights[idx]) / 2
    for (const n of col) {
      n.x = curX + colW / 2
      n.y = curY + n.height / 2
      curY += n.height + siblingGapY
    }
    curX += colW + (idx < sortedRankKeys.length - 1 ? rankGapX : 0)
  })
  const totalW = curX + padX
  return { dir, nodes: sortedRankKeys.flatMap((rk) => ranks.get(rk)!), edges, width: totalW, height: totalH }
}

// ─── Sequence Diagram Parser & Layout ─────────────────────────────────

interface SeqActor {
  id: string
  label: string
  x: number
}

interface SeqMsg {
  from: string
  to: string
  text: string
  dashed: boolean
}

interface ParsedSequence {
  actors: SeqActor[]
  messages: SeqMsg[]
  width: number
  height: number
}

function parseSequence(code: string): ParsedSequence | null {
  const lines = code
    .replace(/\r\n/g, '\n')
    .split('\n')
    .map((l) => l.trim())
    .filter((l) => l && !l.startsWith('%%'))

  if (!lines.length || !/^sequenceDiagram\b/i.test(lines[0])) return null

  const actorMap = new Map<string, string>()
  const messages: SeqMsg[] = []

  const ensureActor = (id: string, alias?: string) => {
    if (!actorMap.has(id)) actorMap.set(id, alias ? unquoteLabel(alias) : id)
    else if (alias) actorMap.set(id, unquoteLabel(alias))
  }

  for (let i = 1; i < lines.length; i++) {
    const line = lines[i]
    const pMatch = /^(?:participant|actor)\s+([A-Za-z0-9_-]+)(?:\s+as\s+(.+))?$/i.exec(line)
    if (pMatch) {
      ensureActor(pMatch[1], pMatch[2])
      continue
    }
    const msgMatch = /^([A-Za-z0-9_-]+)\s*(-->>|->>|-->|->)\s*([A-Za-z0-9_-]+)\s*:\s*(.*)$/.exec(line)
    if (msgMatch) {
      const [, from, arrow, to, text] = msgMatch
      ensureActor(from)
      ensureActor(to)
      messages.push({ from, to, text: text.trim(), dashed: arrow.startsWith('--') })
    }
  }

  if (!actorMap.size) return null

  const entries = Array.from(actorMap.entries())
  const spacing = 168
  const padX = 76
  const actors: SeqActor[] = entries.map(([id, label], idx) => ({
    id,
    label,
    x: padX + idx * spacing,
  }))
  const width = Math.max(280, padX * 2 + Math.max(0, actors.length - 1) * spacing)
  const height = 104 + messages.length * 52
  return { actors, messages, width, height }
}

// ─── Diagram SVG Renderer ─────────────────────────────────────────────

function FlowchartSvg({ data, markerId }: { data: ParsedFlowchart; markerId: string }) {
  const nodeById = new Map(data.nodes.map((n) => [n.id, n]))

  return (
    <svg
      viewBox={`0 0 ${data.width} ${data.height}`}
      width={data.width}
      height={data.height}
      style={{ maxWidth: '100%', height: 'auto', display: 'block', margin: '0 auto' }}
    >
      <defs>
        <marker
          id={markerId}
          viewBox="0 0 10 10"
          refX="8.5"
          refY="5"
          markerWidth="6.5"
          markerHeight="6.5"
          orient="auto-start-reverse"
        >
          <path d="M 0 1.5 L 9 5 L 0 8.5 z" fill="var(--accent)" />
        </marker>
      </defs>

      {/* Edges */}
      {data.edges.map((e, idx) => {
        const u = nodeById.get(e.from)
        const v = nodeById.get(e.to)
        if (!u || !v) return null

        let x1 = u.x
        let y1 = u.y
        let x2 = v.x
        let y2 = v.y
        let dPath = ''

        if (data.dir === 'TD') {
          const downward = v.y >= u.y
          y1 = downward ? u.y + u.height / 2 : u.y - u.height / 2
          y2 = downward ? v.y - v.height / 2 - 2 : v.y + v.height / 2 + 2
          const midY = (y1 + y2) / 2
          dPath = `M ${x1} ${y1} C ${x1} ${midY}, ${x2} ${midY}, ${x2} ${y2}`
        } else {
          const rightward = v.x >= u.x
          x1 = rightward ? u.x + u.width / 2 : u.x - u.width / 2
          x2 = rightward ? v.x - v.width / 2 - 2 : v.x + v.width / 2 + 2
          const midX = (x1 + x2) / 2
          dPath = `M ${x1} ${y1} C ${midX} ${y1}, ${midX} ${y2}, ${x2} ${y2}`
        }

        const lx = (x1 + x2) / 2
        const ly = (y1 + y2) / 2
        const lw = e.label ? measureTextPx(e.label, 10.5) + 14 : 0

        return (
          <g key={idx}>
            <path
              d={dPath}
              fill="none"
              stroke="var(--accent)"
              strokeWidth="1.6"
              strokeDasharray={e.dashed ? '4 4' : undefined}
              markerEnd={`url(#${markerId})`}
              opacity="0.82"
            />
            {e.label && (
              <g transform={`translate(${lx}, ${ly})`}>
                <rect
                  x={-lw / 2}
                  y={-10}
                  width={lw}
                  height={20}
                  rx={10}
                  fill="var(--surface-strong)"
                  stroke="var(--border)"
                />
                <text
                  x={0}
                  y={3.5}
                  textAnchor="middle"
                  fill="var(--text-mute)"
                  fontSize="10.5"
                  fontWeight="600"
                >
                  {e.label}
                </text>
              </g>
            )}
          </g>
        )
      })}

      {/* Nodes */}
      {data.nodes.map((n) => {
        const left = n.x - n.width / 2
        const top = n.y - n.height / 2
        return (
          <g key={n.id}>
            {n.shape === 'diamond' ? (
              <polygon
                points={`${n.x},${top} ${left + n.width},${n.y} ${n.x},${top + n.height} ${left},${n.y}`}
                fill="var(--surface-strong)"
                stroke="var(--accent)"
                strokeOpacity="0.55"
                strokeWidth="1.4"
              />
            ) : n.shape === 'circle' ? (
              <ellipse
                cx={n.x}
                cy={n.y}
                rx={n.width / 2}
                ry={n.height / 2}
                fill="var(--surface-strong)"
                stroke="var(--accent)"
                strokeOpacity="0.55"
                strokeWidth="1.4"
              />
            ) : (
              <rect
                x={left}
                y={top}
                width={n.width}
                height={n.height}
                rx={n.shape === 'stadium' ? n.height / 2 : n.shape === 'round' ? 14 : 10}
                fill="var(--surface-strong)"
                stroke="var(--accent)"
                strokeOpacity="0.5"
                strokeWidth="1.4"
              />
            )}
            <text
              x={n.x}
              y={n.y + 4.5}
              textAnchor="middle"
              fill="var(--text)"
              fontSize="12.5"
              fontWeight="600"
            >
              {n.label}
            </text>
          </g>
        )
      })}
    </svg>
  )
}

function SequenceSvg({ data, markerId }: { data: ParsedSequence; markerId: string }) {
  const actorX = new Map(data.actors.map((a) => [a.id, a.x]))
  const topY = 28
  const botY = data.height - 28

  return (
    <svg
      viewBox={`0 0 ${data.width} ${data.height}`}
      width={data.width}
      height={data.height}
      style={{ maxWidth: '100%', height: 'auto', display: 'block', margin: '0 auto' }}
    >
      <defs>
        <marker
          id={markerId}
          viewBox="0 0 10 10"
          refX="8.5"
          refY="5"
          markerWidth="6.5"
          markerHeight="6.5"
          orient="auto-start-reverse"
        >
          <path d="M 0 1.5 L 9 5 L 0 8.5 z" fill="var(--accent)" />
        </marker>
      </defs>

      {/* Lifelines */}
      {data.actors.map((a) => (
        <line
          key={`line-${a.id}`}
          x1={a.x}
          y1={topY + 18}
          x2={a.x}
          y2={botY - 18}
          stroke="var(--border)"
          strokeWidth="1.4"
          strokeDasharray="4 4"
        />
      ))}

      {/* Messages */}
      {data.messages.map((m, idx) => {
        const x1 = actorX.get(m.from) ?? 60
        const x2 = actorX.get(m.to) ?? 180
        const y = 74 + idx * 52

        if (m.from === m.to) {
          return (
            <g key={idx}>
              <path
                d={`M ${x1} ${y - 6} H ${x1 + 36} V ${y + 14} H ${x1 + 4}`}
                fill="none"
                stroke="var(--accent)"
                strokeWidth="1.5"
                strokeDasharray={m.dashed ? '4 4' : undefined}
                markerEnd={`url(#${markerId})`}
              />
              <text x={x1 + 42} y={y + 7} fill="var(--text)" fontSize="11.5" fontWeight="500">
                {m.text}
              </text>
            </g>
          )
        }

        const midX = (x1 + x2) / 2
        return (
          <g key={idx}>
            <text
              x={midX}
              y={y - 7}
              textAnchor="middle"
              fill="var(--text)"
              fontSize="11.5"
              fontWeight="500"
            >
              {m.text}
            </text>
            <line
              x1={x1}
              y1={y}
              x2={x2 > x1 ? x2 - 4 : x2 + 4}
              y2={y}
              stroke="var(--accent)"
              strokeWidth="1.6"
              strokeDasharray={m.dashed ? '4 4' : undefined}
              markerEnd={`url(#${markerId})`}
            />
          </g>
        )
      })}

      {/* Top & bottom actor pills */}
      {data.actors.map((a) => {
        const w = Math.max(82, measureTextPx(a.label, 12) + 28)
        return [topY, botY].map((cy, bi) => (
          <g key={`${a.id}-${bi}`}>
            <rect
              x={a.x - w / 2}
              y={cy - 17}
              width={w}
              height={34}
              rx={17}
              fill="var(--surface-strong)"
              stroke="var(--accent)"
              strokeOpacity="0.55"
              strokeWidth="1.4"
            />
            <text
              x={a.x}
              y={cy + 4}
              textAnchor="middle"
              fill="var(--text)"
              fontSize="12"
              fontWeight="600"
            >
              {a.label}
            </text>
          </g>
        ))
      })}
    </svg>
  )
}

export function MermaidDiagram({ code }: { code: string }) {
  const { t } = useTranslation()
  const baseId = useId().replace(/:/g, '')
  const [zoom, setZoom] = useState(1)
  const [expanded, setExpanded] = useState(false)

  const parsed = useMemo(() => {
    const trimmed = code.trim()
    const flow = parseFlowchart(trimmed)
    if (flow) return { kind: 'flow' as const, data: flow }
    const seq = parseSequence(trimmed)
    if (seq) return { kind: 'seq' as const, data: seq }
    return null
  }, [code])

  if (!parsed) {
    return (
      <pre
        className="scroll-thin"
        style={{
          margin: '8px 0',
          padding: '10px 12px',
          borderRadius: 14,
          background: 'var(--ink-06)',
          border: '1px solid var(--border)',
          fontFamily: '"Geist Mono", ui-monospace, monospace',
          fontSize: 12,
          overflowX: 'auto',
        }}
      >
        <code>{code}</code>
      </pre>
    )
  }

  return (
    <div
      style={{
        margin: '10px 0',
        borderRadius: 16,
        background: 'var(--surface)',
        border: '1px solid var(--border)',
        overflow: 'hidden',
      }}
    >
      <div
        className="flex items-center justify-between gap-2"
        style={{
          padding: '6px 10px',
          borderBottom: '1px solid var(--border)',
          background: 'var(--ink-06)',
          fontSize: 11,
          color: 'var(--text-faint)',
        }}
      >
        <span style={{ fontFamily: '"Geist Mono", monospace', fontWeight: 600 }}>MERMAID</span>
        <div className="flex items-center gap-1.5">
          <button
            type="button"
            onClick={() => setZoom((z) => Math.max(0.6, +(z - 0.2).toFixed(2)))}
            className="droplet-pill"
            aria-label="Zoom out"
            style={{ minWidth: 24, minHeight: 24, padding: '0 7px', fontSize: 12, fontWeight: 700 }}
          >
            −
          </button>
          <button
            type="button"
            onClick={() => setZoom(1)}
            className="droplet-pill"
            style={{ minHeight: 24, padding: '0 7px', fontSize: 10.5, fontFamily: '"Geist Mono", monospace' }}
          >
            {Math.round(zoom * 100)}%
          </button>
          <button
            type="button"
            onClick={() => setZoom((z) => Math.min(2, +(z + 0.2).toFixed(2)))}
            className="droplet-pill"
            aria-label="Zoom in"
            style={{ minWidth: 24, minHeight: 24, padding: '0 7px', fontSize: 12, fontWeight: 700 }}
          >
            +
          </button>
          <CopyButton text={code} compact />
          <button
            type="button"
            onClick={() => setExpanded(true)}
            className="droplet-pill"
            style={{ minHeight: 24, padding: '0 9px', fontSize: 11, fontWeight: 600, color: 'var(--accent)' }}
          >
            {t('common.expand')}
          </button>
        </div>
      </div>

      <div className="scroll-thin" style={{ padding: 14, overflowX: 'auto' }}>
        <div style={{ transform: `scale(${zoom})`, transformOrigin: 'top center', transition: 'transform 140ms ease-out' }}>
          {parsed.kind === 'flow' ? (
            <FlowchartSvg data={parsed.data} markerId={`m-inline-${baseId}`} />
          ) : (
            <SequenceSvg data={parsed.data} markerId={`m-inline-${baseId}`} />
          )}
        </div>
      </div>

      <Modal
        open={expanded}
        title="Diagram"
        onClose={() => setExpanded(false)}
        maxWidth={960}
        headerActions={<CopyButton text={code} compact label={t('common.copy')} />}
      >
        <div className="scroll-thin" style={{ padding: 16, overflow: 'auto' }}>
          {parsed.kind === 'flow' ? (
            <FlowchartSvg data={parsed.data} markerId={`m-modal-${baseId}`} />
          ) : (
            <SequenceSvg data={parsed.data} markerId={`m-modal-${baseId}`} />
          )}
        </div>
      </Modal>
    </div>
  )
}
