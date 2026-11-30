import { useId, useMemo, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { CopyButton } from './CopyButton'
import { Modal } from './Modal'
import {
  measureTextPx,
  parseFlowchart,
  parseSequence,
  type ParsedFlowchart,
  type ParsedSequence,
} from '../lib/mermaidParse'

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
