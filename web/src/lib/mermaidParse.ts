// ─── Width Estimation (CJK-aware) ─────────────────────────────────────

export function measureTextPx(str: string, fontSize = 12.5): number {
  let units = 0
  for (const ch of str) {
    const code = ch.codePointAt(0) ?? 0
    const isWide =
      (code >= 0x4e00 && code <= 0x9fff) ||
      (code >= 0x3000 && code <= 0x303f) ||
      (code >= 0xff00 && code <= 0xffef)
    units += isWide ? 1.85 : 0.62
  }
  return Math.ceil(units * fontSize)
}

export function unquoteLabel(raw: string): string {
  const t = raw.trim()
  if (t.length >= 2 && ((t.startsWith('"') && t.endsWith('"')) || (t.startsWith("'") && t.endsWith("'")))) {
    return t.slice(1, -1)
  }
  return t
}

function isIdentChar(ch: string): boolean {
  const c = ch.charCodeAt(0)
  return (
    (c >= 48 && c <= 57) || // 0-9
    (c >= 65 && c <= 90) || // A-Z
    (c >= 97 && c <= 122) || // a-z
    c === 95 || // _
    c === 45 // -
  )
}

// ─── Flowchart Parser & Layered DAG Layout ────────────────────────────

export type NodeShape = 'rect' | 'round' | 'stadium' | 'diamond' | 'circle'

export interface FlowNode {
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

export interface FlowEdge {
  from: string
  to: string
  label?: string
  dashed: boolean
}

export interface ParsedFlowchart {
  dir: 'TD' | 'LR'
  nodes: FlowNode[]
  edges: FlowEdge[]
  width: number
  height: number
}

function parseNodeSpec(token: string, map: Map<string, { label: string; shape: NodeShape }>): string {
  const raw = token.trim()
  let idEnd = 0
  while (idEnd < raw.length && isIdentChar(raw[idEnd])) {
    idEnd++
  }

  if (idEnd > 0) {
    const id = raw.slice(0, idEnd)
    const rest = raw.slice(idEnd).trim()
    if (rest.length === 0) {
      if (!map.has(id)) map.set(id, { label: id, shape: 'rect' })
      return id
    }
    if (rest.length > 4 && rest.startsWith('((') && rest.endsWith('))')) {
      map.set(id, { label: unquoteLabel(rest.slice(2, -2)), shape: 'circle' })
      return id
    }
    if (rest.length > 4 && rest.startsWith('([') && rest.endsWith('])')) {
      map.set(id, { label: unquoteLabel(rest.slice(2, -2)), shape: 'stadium' })
      return id
    }
    if (rest.length > 2 && rest.startsWith('{') && rest.endsWith('}')) {
      map.set(id, { label: unquoteLabel(rest.slice(1, -1)), shape: 'diamond' })
      return id
    }
    if (rest.length > 2 && rest.startsWith('(') && rest.endsWith(')')) {
      map.set(id, { label: unquoteLabel(rest.slice(1, -1)), shape: 'round' })
      return id
    }
    if (rest.length > 2 && rest.startsWith('[') && rest.endsWith(']')) {
      map.set(id, { label: unquoteLabel(rest.slice(1, -1)), shape: 'rect' })
      return id
    }
  }

  let fallback = ''
  for (let i = 0; i < raw.length; i++) {
    if (isIdentChar(raw[i])) fallback += raw[i]
  }
  const safeId = fallback || 'node'
  if (!map.has(safeId)) map.set(safeId, { label: safeId, shape: 'rect' })
  return safeId
}

interface ScannedArrow {
  end: number
  dashed: boolean
  label?: string
}

/**
 * Deterministic O(n) Mermaid arrow scanner at `pos`.
 * Avoids complex regular expressions that resemble HTML comment filters (CodeQL js/bad-tag-filter)
 * and guarantees linear time with zero catastrophic backtracking.
 */
function tryScanArrowAt(line: string, pos: number): ScannedArrow | null {
  let end = -1
  let dashed = false
  let inlineLabel: string | undefined

  if (line.startsWith('-.->', pos)) {
    end = pos + 4
    dashed = true
  } else if (line.startsWith('-.', pos)) {
    const closeIdx = line.indexOf('.->', pos + 2)
    if (closeIdx > pos + 2) {
      const mid = line.slice(pos + 2, closeIdx)
      if (!mid.includes('.') && !mid.includes('>')) {
        const trimmed = mid.trim()
        if (trimmed.length > 0) {
          end = closeIdx + 3
          dashed = true
          inlineLabel = trimmed
        }
      }
    }
  } else if (line.startsWith('-->', pos)) {
    end = pos + 3
    dashed = false
  } else if (line.startsWith('---', pos)) {
    end = pos + 3
    dashed = false
  } else if (line.startsWith('==>', pos)) {
    end = pos + 3
    dashed = false
  } else if (line.startsWith('--', pos)) {
    const closeIdx = line.indexOf('-->', pos + 2)
    if (closeIdx > pos + 2) {
      const mid = line.slice(pos + 2, closeIdx)
      if (!mid.includes('-') && !mid.includes('>')) {
        const trimmed = mid.trim()
        if (trimmed.length > 0) {
          end = closeIdx + 3
          dashed = false
          inlineLabel = trimmed
        }
      }
    }
  }

  if (end < 0) return null

  let cur = end
  while (cur < line.length && (line[cur] === ' ' || line[cur] === '\t')) {
    cur++
  }

  let pipeLabel: string | undefined
  if (cur < line.length && line[cur] === '|') {
    const closePipe = line.indexOf('|', cur + 1)
    if (closePipe >= cur + 1) {
      pipeLabel = line.slice(cur + 1, closePipe)
      cur = closePipe + 1
    }
  }

  const rawLabel = unquoteLabel(pipeLabel ?? inlineLabel ?? '')
  return {
    end: cur,
    dashed,
    label: rawLabel || undefined,
  }
}

function tokenizeFlowLine(line: string): {
  segments: string[]
  arrows: Array<{ dashed: boolean; label?: string }>
} {
  const segments: string[] = []
  const arrows: Array<{ dashed: boolean; label?: string }> = []
  let segStart = 0
  let bracketDepth = 0
  let quoteChar: string | null = null
  let i = 0

  while (i < line.length) {
    const ch = line[i]
    if (quoteChar) {
      if (ch === quoteChar) quoteChar = null
      i++
      continue
    }
    if (ch === '"' || ch === "'") {
      quoteChar = ch
      i++
      continue
    }
    if (ch === '[' || ch === '(' || ch === '{') {
      bracketDepth++
      i++
      continue
    }
    if (ch === ']' || ch === ')' || ch === '}') {
      if (bracketDepth > 0) bracketDepth--
      i++
      continue
    }

    if (bracketDepth === 0 && (ch === '-' || ch === '=')) {
      const arrow = tryScanArrowAt(line, i)
      if (arrow) {
        segments.push(line.slice(segStart, i).trim())
        arrows.push({ dashed: arrow.dashed, label: arrow.label })
        segStart = arrow.end
        i = arrow.end
        continue
      }
    }
    i++
  }

  segments.push(line.slice(segStart).trim())
  return { segments, arrows }
}

const IGNORED_DIRECTIVES = ['subgraph', 'end', 'style', 'classdef', 'class', 'click', 'direction']

function isIgnoredFlowDirective(line: string): boolean {
  const lower = line.toLowerCase()
  for (const kw of IGNORED_DIRECTIVES) {
    if (lower === kw || lower.startsWith(kw + ' ') || lower.startsWith(kw + '\t')) {
      return true
    }
  }
  return false
}

export function parseFlowchart(code: string): ParsedFlowchart | null {
  const lines = code
    .replace(/\r\n/g, '\n')
    .split('\n')
    .map((l) => l.trim())
    .filter((l) => l.length > 0 && !l.startsWith('%%'))

  if (!lines.length) return null
  const head = /^(?:flowchart|graph)(?:\s+(TD|TB|LR|RL))?$/i.exec(lines[0].replace(/;$/, '').trim())
  if (!head) return null
  const rawDir = (head[1] ?? 'TD').toUpperCase()
  const dir: 'TD' | 'LR' = rawDir === 'LR' || rawDir === 'RL' ? 'LR' : 'TD'

  const specs = new Map<string, { label: string; shape: NodeShape }>()
  const edges: FlowEdge[] = []

  for (let li = 1; li < lines.length; li++) {
    const rawLine = lines[li].endsWith(';') ? lines[li].slice(0, -1).trim() : lines[li]
    if (!rawLine || isIgnoredFlowDirective(rawLine)) continue

    const { segments, arrows } = tokenizeFlowLine(rawLine)
    if (arrows.length === 0) {
      if (segments[0]) parseNodeSpec(segments[0], specs)
      continue
    }

    if (!segments[0]) continue
    let prevId = parseNodeSpec(segments[0], specs)
    for (let k = 0; k < arrows.length; k++) {
      const nextSeg = segments[k + 1]
      if (!nextSeg) break
      const nextId = parseNodeSpec(nextSeg, specs)
      const { dashed, label } = arrows[k]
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

export interface SeqActor {
  id: string
  label: string
  x: number
}

export interface SeqMsg {
  from: string
  to: string
  text: string
  dashed: boolean
}

export interface ParsedSequence {
  actors: SeqActor[]
  messages: SeqMsg[]
  width: number
  height: number
}

const SEQ_ARROWS = ['-->>', '->>', '-->', '->'] as const

function tryParseParticipantLine(line: string): { id: string; alias?: string } | null {
  const lower = line.toLowerCase()
  let rest = ''
  if (lower.startsWith('participant ')) rest = line.slice(12).trim()
  else if (lower.startsWith('actor ')) rest = line.slice(6).trim()
  else return null

  let idEnd = 0
  while (idEnd < rest.length && isIdentChar(rest[idEnd])) idEnd++
  if (idEnd === 0) return null

  const id = rest.slice(0, idEnd)
  const tail = rest.slice(idEnd).trim()
  if (!tail) return { id }
  if (tail.toLowerCase().startsWith('as ')) {
    const alias = tail.slice(3).trim()
    if (alias) return { id, alias }
  }
  return null
}

function startsWithSeqArrow(s: string, pos: number): boolean {
  for (const op of SEQ_ARROWS) {
    if (s.startsWith(op, pos)) return true
  }
  return false
}

function tryParseSeqMessageLine(line: string): SeqMsg | null {
  const colonIdx = line.indexOf(':')
  if (colonIdx <= 0) return null
  const left = line.slice(0, colonIdx).trim()
  const text = line.slice(colonIdx + 1).trim()

  let fromEnd = 0
  while (fromEnd < left.length && isIdentChar(left[fromEnd]) && !startsWithSeqArrow(left, fromEnd)) {
    fromEnd++
  }
  if (fromEnd === 0) return null
  const from = left.slice(0, fromEnd)
  const afterFrom = left.slice(fromEnd).trimStart()

  for (const op of SEQ_ARROWS) {
    if (afterFrom.startsWith(op)) {
      const to = afterFrom.slice(op.length).trim()
      if (!to) return null
      for (let i = 0; i < to.length; i++) {
        if (!isIdentChar(to[i])) return null
      }
      return { from, to, text, dashed: op.startsWith('--') }
    }
  }
  return null
}

export function parseSequence(code: string): ParsedSequence | null {
  const lines = code
    .replace(/\r\n/g, '\n')
    .split('\n')
    .map((l) => l.trim())
    .filter((l) => l.length > 0 && !l.startsWith('%%'))

  if (!lines.length || lines[0].toLowerCase() !== 'sequencediagram') return null

  const actorMap = new Map<string, string>()
  const messages: SeqMsg[] = []

  const ensureActor = (id: string, alias?: string) => {
    if (!actorMap.has(id)) actorMap.set(id, alias ? unquoteLabel(alias) : id)
    else if (alias) actorMap.set(id, unquoteLabel(alias))
  }

  for (let i = 1; i < lines.length; i++) {
    const line = lines[i]
    const pMatch = tryParseParticipantLine(line)
    if (pMatch) {
      ensureActor(pMatch.id, pMatch.alias)
      continue
    }
    const msgMatch = tryParseSeqMessageLine(line)
    if (msgMatch) {
      ensureActor(msgMatch.from)
      ensureActor(msgMatch.to)
      messages.push(msgMatch)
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
