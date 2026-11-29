import type { ReactNode } from 'react'
import { normalizeCopiedMath } from '../lib/mathNormalize'
import { CopyButton } from './CopyButton'
import { MathFormula } from './MathFormula'
import { MermaidDiagram } from './MermaidDiagram'

// ─── Inline Parser (Code + Math + Bold/Italic/Strike + Links) ─────────

const INLINE_PATTERN =
  /(`[^`\n]+`|\\\([\s\S]+?\\\)|\$[^\s$](?:[^$\n]*?[^\s$])?\$(?!\d)|\*\*[^*\n]+\*\*|~~[^~\n]+~~|\*[^\s*](?:[^*\n]*?[^\s*])?\*|\[[^\]]+\]\(https?:\/\/[^)\s]+\)|https?:\/\/[^\s<)]+)/g

export function renderRichInline(text: string): ReactNode[] {
  const parts = text.split(INLINE_PATTERN)
  return parts.map((tok, i) => {
    if (!tok) return null

    if (tok.startsWith('`') && tok.endsWith('`') && tok.length >= 2) {
      return (
        <code
          key={i}
          style={{
            padding: '1.5px 5.5px',
            borderRadius: 6,
            background: 'var(--ink-06)',
            border: '1px solid var(--border)',
            fontFamily: '"Geist Mono", ui-monospace, monospace',
            fontSize: '0.89em',
          }}
        >
          {tok.slice(1, -1)}
        </code>
      )
    }

    if (tok.startsWith('\\(') && tok.endsWith('\\)')) {
      return <MathFormula key={i} tex={tok.slice(2, -2)} />
    }

    if (tok.startsWith('$') && tok.endsWith('$') && tok.length >= 3) {
      const inner = tok.slice(1, -1)
      // Avoid treating plain currency ranges like "$100 - $200" as math
      if (!/^\d+(?:[.,]\d+)?\s/.test(inner)) {
        return <MathFormula key={i} tex={inner} />
      }
    }

    if (tok.startsWith('**') && tok.endsWith('**') && tok.length >= 4) {
      return <strong key={i}>{renderRichInline(tok.slice(2, -2))}</strong>
    }

    if (tok.startsWith('~~') && tok.endsWith('~~') && tok.length >= 4) {
      return <del key={i}>{renderRichInline(tok.slice(2, -2))}</del>
    }

    if (tok.startsWith('*') && tok.endsWith('*') && tok.length >= 3) {
      return <em key={i}>{renderRichInline(tok.slice(1, -1))}</em>
    }

    const mdLink = /^\[([^\]]+)\]\((https?:\/\/[^)\s]+)\)$/.exec(tok)
    if (mdLink) {
      return (
        <a
          key={i}
          href={mdLink[2]}
          target="_blank"
          rel="noopener noreferrer"
          style={{ color: 'var(--accent)', textDecoration: 'underline', textUnderlineOffset: 2 }}
        >
          {mdLink[1]}
        </a>
      )
    }

    if (/^https?:\/\/[^\s<)]+$/.test(tok)) {
      return (
        <a
          key={i}
          href={tok}
          target="_blank"
          rel="noopener noreferrer"
          style={{ color: 'var(--accent)', textDecoration: 'underline', textUnderlineOffset: 2 }}
        >
          {tok}
        </a>
      )
    }

    return tok
  })
}

// ─── GFM Table Helpers ────────────────────────────────────────────────

type ColAlign = 'left' | 'center' | 'right'

function splitTableRow(line: string): string[] {
  const trimmed = line.trim().replace(/^\|/, '').replace(/\|$/, '')
  const cells: string[] = []
  let cur = ''
  for (let i = 0; i < trimmed.length; i++) {
    if (trimmed[i] === '\\' && trimmed[i + 1] === '|') {
      cur += '|'
      i += 1
    } else if (trimmed[i] === '|') {
      cells.push(cur.trim())
      cur = ''
    } else {
      cur += trimmed[i]
    }
  }
  cells.push(cur.trim())
  return cells
}

function isTableSeparator(line: string): boolean {
  const t = line.trim()
  if (!t.includes('|')) return false
  const cells = splitTableRow(t)
  return cells.length >= 1 && cells.every((c) => /^:?-{2,}:?$/.test(c))
}

function parseAlignments(sepLine: string): ColAlign[] {
  return splitTableRow(sepLine).map((c) => {
    if (c.startsWith(':') && c.endsWith(':')) return 'center'
    if (c.endsWith(':')) return 'right'
    return 'left'
  })
}

// ─── GitHub Callout Metadata ──────────────────────────────────────────

const CALLOUT_STYLES: Record<string, { color: string; bg: string; icon: string; title: string }> = {
  NOTE: { color: 'var(--accent)', bg: 'var(--lime-fill)', icon: 'ℹ', title: 'Note' },
  TIP: { color: 'var(--online)', bg: 'var(--emerald-fill)', icon: '✦', title: 'Tip' },
  IMPORTANT: { color: 'var(--sky)', bg: 'var(--sky-fill)', icon: '◆', title: 'Important' },
  WARNING: { color: '#D97706', bg: 'rgba(245, 158, 11, 0.14)', icon: '▲', title: 'Warning' },
  CAUTION: { color: 'var(--error)', bg: 'rgba(220, 38, 38, 0.12)', icon: '!', title: 'Caution' },
}

// ─── Main Rich Markdown Block Renderer ────────────────────────────────

export function RichMarkdown({ source, skipMathNormalize = false }: { source: string; skipMathNormalize?: boolean }) {
  const text = skipMathNormalize ? source : normalizeCopiedMath(source)
  const lines = text.replace(/\r\n/g, '\n').split('\n')
  const blocks: ReactNode[] = []
  let i = 0

  while (i < lines.length) {
    const line = lines[i]
    const trimmed = line.trim()

    if (!trimmed) {
      i += 1
      continue
    }

    // 1) Fenced Code / Mermaid / Math Block
    if (trimmed.startsWith('```')) {
      const lang = trimmed.slice(3).trim().split(/\s+/)[0]?.toLowerCase() ?? ''
      const codeLines: string[] = []
      i += 1
      while (i < lines.length && !lines[i].trim().startsWith('```')) {
        codeLines.push(lines[i])
        i += 1
      }
      if (i < lines.length) i += 1
      const rawCode = codeLines.join('\n')

      if (lang === 'mermaid' || lang === 'flowchart') {
        blocks.push(<MermaidDiagram key={`mmd-${i}`} code={rawCode} />)
        continue
      }
      if (lang === 'math' || lang === 'latex' || lang === 'tex') {
        blocks.push(<MathFormula key={`fmath-${i}`} tex={rawCode} display />)
        continue
      }

      blocks.push(
        <div
          key={`code-${i}`}
          style={{
            margin: '8px 0',
            borderRadius: 14,
            background: 'var(--surface)',
            border: '1px solid var(--border)',
            overflow: 'hidden',
          }}
        >
          <div
            className="flex items-center justify-between gap-2"
            style={{
              padding: '5px 10px',
              background: 'var(--ink-06)',
              borderBottom: '1px solid var(--border)',
              fontSize: 10.5,
              color: 'var(--text-faint)',
            }}
          >
            <span style={{ fontFamily: '"Geist Mono", monospace', fontWeight: 600, textTransform: 'uppercase' }}>
              {lang || 'CODE'}
            </span>
            <CopyButton text={rawCode} compact />
          </div>
          <pre
            className="scroll-thin"
            style={{
              margin: 0,
              padding: '11px 13px',
              fontFamily: '"Geist Mono", ui-monospace, monospace',
              fontSize: 12,
              lineHeight: 1.58,
              overflowX: 'auto',
              color: 'var(--text)',
            }}
          >
            <code>{rawCode}</code>
          </pre>
        </div>,
      )
      continue
    }

    // 2) Display Math Block ($$ ... $$ or \[ ... \])
    if (trimmed.startsWith('$$') || trimmed.startsWith('\\[')) {
      const closeToken = trimmed.startsWith('$$') ? '$$' : '\\]'
      const openLen = 2
      if (trimmed.length > openLen * 2 && trimmed.endsWith(closeToken)) {
        const inlineBlockTex = trimmed.slice(openLen, -closeToken.length)
        blocks.push(<MathFormula key={`dmath-${i}`} tex={inlineBlockTex} display />)
        i += 1
        continue
      }
      const mathLines: string[] = []
      const firstRest = trimmed.slice(openLen).trim()
      if (firstRest) mathLines.push(firstRest)
      i += 1
      while (i < lines.length) {
        const cur = lines[i].trim()
        const endPos = cur.indexOf(closeToken)
        if (endPos >= 0) {
          const before = cur.slice(0, endPos).trim()
          if (before) mathLines.push(before)
          i += 1
          break
        }
        mathLines.push(lines[i])
        i += 1
      }
      blocks.push(<MathFormula key={`dmath-${i}`} tex={mathLines.join('\n')} display />)
      continue
    }

    // 3) Horizontal Rule
    if (/^(?:---|\*\*\*|___)\s*$/.test(trimmed)) {
      blocks.push(<hr key={`hr-${i}`} style={{ border: 0, height: 1, background: 'var(--border)', margin: '10px 0' }} />)
      i += 1
      continue
    }

    // 4) Headings (# .. ######)
    const heading = /^(#{1,6})\s+(.+)$/.exec(trimmed)
    if (heading) {
      const level = heading[1].length
      const sizes = [18, 16, 14.5, 13.5, 13, 12.5]
      blocks.push(
        <div
          key={`h-${i}`}
          className="font-display"
          style={{
            marginTop: blocks.length ? 12 : 0,
            marginBottom: 5,
            fontSize: sizes[level - 1] ?? 13.5,
            fontWeight: 700,
            letterSpacing: '-0.015em',
            lineHeight: 1.3,
          }}
        >
          {renderRichInline(heading[2])}
        </div>,
      )
      i += 1
      continue
    }

    // 5) GFM Table
    if (trimmed.includes('|') && i + 1 < lines.length && isTableSeparator(lines[i + 1])) {
      const headers = splitTableRow(line)
      const aligns = parseAlignments(lines[i + 1])
      i += 2
      const bodyRows: string[][] = []
      while (i < lines.length && lines[i].trim().includes('|') && lines[i].trim() !== '') {
        bodyRows.push(splitTableRow(lines[i]))
        i += 1
      }
      blocks.push(
        <div
          key={`tbl-${i}`}
          tabIndex={0}
          role="region"
          aria-label="Data table"
          className="md-table-wrap scroll-thin"
        >
          <table className="md-table">
            <thead>
              <tr>
                {headers.map((h, cIdx) => (
                  <th key={cIdx} style={{ textAlign: aligns[cIdx] ?? 'left' }}>
                    {renderRichInline(h)}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {bodyRows.map((row, rIdx) => (
                <tr key={rIdx}>
                  {headers.map((_, cIdx) => (
                    <td key={cIdx} style={{ textAlign: aligns[cIdx] ?? 'left' }}>
                      {renderRichInline(row[cIdx] ?? '')}
                    </td>
                  ))}
                </tr>
              ))}
            </tbody>
          </table>
        </div>,
      )
      continue
    }

    // 6) Callout (> [!NOTE|TIP|IMPORTANT|WARNING|CAUTION]) or Blockquote
    if (trimmed.startsWith('>')) {
      const quoteLines: string[] = []
      while (i < lines.length && lines[i].trim().startsWith('>')) {
        quoteLines.push(lines[i].trim().replace(/^>\s?/, ''))
        i += 1
      }
      const alertMatch = /^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*(.*)$/i.exec(quoteLines[0] ?? '')
      if (alertMatch) {
        const kind = alertMatch[1].toUpperCase()
        const meta = CALLOUT_STYLES[kind] ?? CALLOUT_STYLES.NOTE
        const titleOverride = alertMatch[2].trim()
        const bodySource = quoteLines.slice(1).join('\n')
        blocks.push(
          <div
            key={`alert-${i}`}
            style={{
              margin: '8px 0',
              padding: '10px 14px',
              borderLeft: `3px solid ${meta.color}`,
              background: meta.bg,
              borderRadius: '0 14px 14px 0',
              display: 'flex',
              flexDirection: 'column',
              gap: 4,
            }}
          >
            <div className="flex items-center gap-1.5" style={{ fontSize: 12, fontWeight: 700, color: meta.color }}>
              <span aria-hidden="true">{meta.icon}</span>
              <span>{titleOverride || meta.title}</span>
            </div>
            {bodySource && (
              <div style={{ fontSize: 13, color: 'var(--text)' }}>
                <RichMarkdown source={bodySource} skipMathNormalize />
              </div>
            )}
          </div>,
        )
        continue
      }

      blocks.push(
        <blockquote
          key={`q-${i}`}
          style={{
            margin: '7px 0',
            padding: '7px 13px',
            borderLeft: '3px solid var(--accent)',
            background: 'var(--ink-06)',
            borderRadius: '0 12px 12px 0',
            color: 'var(--text-mute)',
            fontSize: 13,
          }}
        >
          <RichMarkdown source={quoteLines.join('\n')} skipMathNormalize />
        </blockquote>,
      )
      continue
    }

    // 7) Unordered List & Task List (- [x] / - [ ] / - item)
    if (/^[-*+]\s+/.test(trimmed)) {
      const items: Array<{ checked?: boolean; text: string }> = []
      while (i < lines.length && /^[-*+]\s+/.test(lines[i].trim())) {
        const rawItem = lines[i].trim().replace(/^[-*+]\s+/, '')
        const taskMatch = /^\[([ xX])\]\s+(.*)$/.exec(rawItem)
        if (taskMatch) {
          items.push({ checked: taskMatch[1].toLowerCase() === 'x', text: taskMatch[2] })
        } else {
          items.push({ text: rawItem })
        }
        i += 1
      }
      const isTaskList = items.some((it) => it.checked !== undefined)
      blocks.push(
        <ul
          key={`ul-${i}`}
          style={{
            margin: '6px 0',
            paddingLeft: isTaskList ? 2 : 18,
            listStyle: isTaskList ? 'none' : 'disc',
            display: 'flex',
            flexDirection: 'column',
            gap: 4,
          }}
        >
          {items.map((it, idx) => (
            <li
              key={idx}
              style={{
                fontSize: 13.2,
                lineHeight: 1.55,
                display: it.checked !== undefined ? 'flex' : 'list-item',
                alignItems: 'flex-start',
                gap: 8,
              }}
            >
              {it.checked !== undefined && (
                <span
                  aria-hidden="true"
                  style={{
                    marginTop: 3,
                    width: 15,
                    height: 15,
                    borderRadius: 5,
                    background: it.checked ? 'var(--accent)' : 'var(--surface)',
                    border: `1.5px solid ${it.checked ? 'var(--accent)' : 'var(--border)'}`,
                    color: '#ffffff',
                    display: 'inline-flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    fontSize: 10,
                    fontWeight: 700,
                    flexShrink: 0,
                  }}
                >
                  {it.checked ? '✓' : ''}
                </span>
              )}
              <span style={{ opacity: it.checked ? 0.72 : 1, textDecoration: it.checked ? 'line-through' : 'none' }}>
                {renderRichInline(it.text)}
              </span>
            </li>
          ))}
        </ul>,
      )
      continue
    }

    // 8) Ordered List
    if (/^\d+\.\s+/.test(trimmed)) {
      const items: string[] = []
      while (i < lines.length && /^\d+\.\s+/.test(lines[i].trim())) {
        items.push(lines[i].trim().replace(/^\d+\.\s+/, ''))
        i += 1
      }
      blocks.push(
        <ol key={`ol-${i}`} style={{ margin: '6px 0', paddingLeft: 20, display: 'flex', flexDirection: 'column', gap: 4 }}>
          {items.map((it, idx) => (
            <li key={idx} style={{ fontSize: 13.2, lineHeight: 1.55 }}>
              {renderRichInline(it)}
            </li>
          ))}
        </ol>,
      )
      continue
    }

    // 9) Standard Paragraph
    blocks.push(
      <p key={`p-${i}`} style={{ margin: '4px 0', fontSize: 13.5, lineHeight: 1.6 }}>
        {renderRichInline(line)}
      </p>,
    )
    i += 1
  }

  return <div>{blocks}</div>
}
