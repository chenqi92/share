/**
 * Repairs broken plain-text fragments pasted from KaTeX / MathJax web pages,
 * and analyzes whether a text message is long or structurally rich.
 *
 * When copying from KaTeX-rendered pages, browsers serialize both the MathML/HTML
 * token tree (one short token per line, occasionally with blank lines) and the
 * adjacent inline text representation (e.g. `S\ndialog\n(\nt\n)\nS\ndialog\n\n(t)`
 * or `Q\n(\nt\n)\n>\n8\ns\nQ(t)>8s`).
 */

const UNIT_SET = new Set([
  'ms', 'ns', 'us', 's', 'min', 'hr', 'h',
  'px', 'pt', 'em', 'rem', 'vh', 'vw',
  'fps', 'hz', 'khz', 'mhz', 'ghz',
  'b', 'kb', 'mb', 'gb', 'tb', 'bps', 'kbps', 'mbps',
  'db', 'mm', 'cm', 'km', 'kg',
])

const FUNCTION_WORDS = new Set([
  'sin', 'cos', 'tan', 'cot', 'sec', 'csc',
  'asin', 'acos', 'atan', 'sinh', 'cosh', 'tanh',
  'log', 'ln', 'lg', 'exp', 'lim', 'sup', 'inf',
  'min', 'max', 'arg', 'det', 'dim', 'ker', 'deg', 'gcd', 'Pr',
])

const GREEK_UNICODE_TO_TEX: Record<string, string> = {
  'α': '\\alpha', 'β': '\\beta', 'γ': '\\gamma', 'δ': '\\delta',
  'ε': '\\varepsilon', 'ζ': '\\zeta', 'η': '\\eta', 'θ': '\\theta',
  'ι': '\\iota', 'κ': '\\kappa', 'λ': '\\lambda', 'μ': '\\mu',
  'ν': '\\nu', 'ξ': '\\xi', 'π': '\\pi', 'ρ': '\\rho',
  'σ': '\\sigma', 'τ': '\\tau', 'υ': '\\upsilon', 'φ': '\\varphi',
  'χ': '\\chi', 'ψ': '\\psi', 'ω': '\\omega',
  'Γ': '\\Gamma', 'Δ': '\\Delta', 'Θ': '\\Theta', 'Λ': '\\Lambda',
  'Ξ': '\\Xi', 'Π': '\\Pi', 'Sigma': '\\Sigma', 'Σ': '\\Sigma',
  'Φ': '\\Phi', 'Ψ': '\\Psi', 'Ω': '\\Omega',
}

const OP_UNICODE_TO_TEX: Record<string, string> = {
  '≤': '\\le',
  '≥': '\\ge',
  '≠': '\\ne',
  '≈': '\\approx',
  '≡': '\\equiv',
  '±': '\\pm',
  '×': '\\times',
  '·': '\\cdot',
  '÷': '\\div',
  '→': '\\to',
  '←': '\\leftarrow',
  '⇒': '\\Rightarrow',
  '∞': '\\infty',
  '∈': '\\in',
  '∉': '\\notin',
  '⊂': '\\subset',
  '⊆': '\\subseteq',
  '∑': '\\sum',
  '∏': '\\prod',
  '∫': '\\int',
  '√': '\\sqrt',
}

function compactChars(lines: string[]): string {
  return lines.join('').replace(/\s+/g, '')
}

function isShortMathFragment(raw: string): boolean {
  const s = raw.trim()
  if (!s) return true
  if (s.length > 36) return false
  // Disallow CJK prose, markdown headers/lists/quotes/fences
  if (/[\u4e00-\u9fff\u3000-\u303f\uff00-\uffef]/.test(s)) return false
  if (/^(#{1,6}\s|[-*+]\s|\d+\.\s|>\s|```|\|)/.test(s)) return false
  // Must consist of ASCII math/identifier characters or Greek/math symbols
  return /^[A-Za-z0-9_.,:;!?'"()[\]{}+\-*/=<>^~|\\/%&@#$\u0370-\u03ff\u2190-\u22ff·±×÷]+\s*$/.test(s)
}

function tokenizeGranular(tokens: string[]): string[] {
  const out: string[] = []
  for (const raw of tokens) {
    const t = raw.trim()
    if (!t) continue
    // Split compound pieces like "(t)" or ">8s" only if a single line held multiple symbols,
    // while keeping multi-letter words ("dialog", "ms") and multi-digit numbers ("12.5") intact.
    const parts = t.match(/[A-Za-z]+|\d+(?:\.\d+)?|[\u0370-\u03ff]|[^\sA-Za-z0-9\u0370-\u03ff]/g)
    if (parts) out.push(...parts)
  }
  return out
}

function reconstructLatexFromTokens(rawLines: string[]): string {
  const toks = tokenizeGranular(rawLines)
  if (!toks.length) return compactChars(rawLines)

  const parts: string[] = []
  let i = 0

  const isSingleVar = (s: string) =>
    /^[A-Za-z]$/.test(s) || /^[\u0370-\u03ff]$/.test(s)

  const mapAtom = (s: string): string => {
    if (GREEK_UNICODE_TO_TEX[s]) return GREEK_UNICODE_TO_TEX[s]
    if (OP_UNICODE_TO_TEX[s]) return OP_UNICODE_TO_TEX[s]
    if (FUNCTION_WORDS.has(s)) return `\\${s}`
    return s
  }

  while (i < toks.length) {
    const cur = toks[i]
    const next = toks[i + 1]
    const next2 = toks[i + 2]

    // Radical: √ + token -> \sqrt{token}
    if (cur === '√' && next) {
      if (next === '(') {
        let depth = 0
        const inner: string[] = []
        let k = i + 1
        while (k < toks.length) {
          if (toks[k] === '(') depth++
          else if (toks[k] === ')') {
            depth--
            if (depth === 0) { k++; break }
          }
          if (depth > 0 && !(depth === 1 && toks[k] === '(')) inner.push(toks[k])
          k++
        }
        parts.push(`\\sqrt{${reconstructLatexFromTokens(inner)}}`)
        i = k
        continue
      }
      parts.push(`\\sqrt{${mapAtom(next)}}`)
      i += 2
      continue
    }

    // Variable + multi-letter subscript word (e.g. S + dialog -> S_{\text{dialog}})
    if (
      isSingleVar(cur) &&
      next &&
      /^[A-Za-z]{2,}$/.test(next) &&
      !FUNCTION_WORDS.has(next)
    ) {
      parts.push(`${mapAtom(cur)}_{\\text{${next}}}`)
      i += 2
      continue
    }

    // Variable + single digit subscript when not preceded by a number (e.g. x + 0 -> x_{0})
    if (
      isSingleVar(cur) &&
      next &&
      /^\d+$/.test(next) &&
      next2 !== '.' &&
      (!parts.length || !/\d$/.test(parts[parts.length - 1]))
    ) {
      parts.push(`${mapAtom(cur)}_{${next}}`)
      i += 2
      continue
    }

    // Number + unit word (e.g. 8 + s -> 8\text{s}, 100 + ms -> 100\text{ms})
    if (
      /^\d+(?:\.\d+)?$/.test(cur) &&
      next &&
      UNIT_SET.has(next.toLowerCase()) &&
      next2 !== '(' // avoid treating f(x) in `2 s(t)` as unit if followed by `(`
    ) {
      parts.push(`${cur}\\text{${next}}`)
      i += 2
      continue
    }

    // Percent sign
    if (cur === '%') {
      parts.push('\\%')
      i += 1
      continue
    }

    // Relational & binary operators with tidy spacing
    if (['=', '<', '>', '+', '-'].includes(cur) || OP_UNICODE_TO_TEX[cur]) {
      const mapped = OP_UNICODE_TO_TEX[cur] ?? cur
      // Unary minus right after `(`, `=`, `<`, `>`, `,`, or start
      const prev = toks[i - 1]
      const isUnary = cur === '-' && (!prev || ['(', '[', '{', '=', '<', '>', ',', ':'].includes(prev))
      parts.push(isUnary ? '-' : ` ${mapped} `)
      i += 1
      continue
    }

    if (cur === ',') {
      parts.push(', ')
      i += 1
      continue
    }

    parts.push(mapAtom(cur))
    i += 1
  }

  return parts.join('').replace(/\s{2,}/g, ' ').trim()
}

interface DuplicateMatch {
  endIdx: number
  latex: string
  prefix: string
  suffix: string
}

/**
 * Attempts to match a KaTeX vertical+inline duplicate block starting at line `startIdx`.
 * Supports both standalone math lines and inline KaTeX fragments embedded inside prose!
 */
function matchDuplicateAt(lines: string[], startIdx: number): DuplicateMatch | null {
  const firstRaw = lines[startIdx]
  if (!firstRaw.trim()) return null

  // Determine candidate (prefix, firstMathToken) pairs for `lines[startIdx]`:
  // 1. Entire line is a short math token (prefix = '')
  // 2. Prose prefix followed by a trailing short math token (e.g. "当满足 Q" -> prefix="当满足 ", token="Q")
  const startCandidates: Array<{ prefix: string; token: string }> = []
  if (isShortMathFragment(firstRaw)) {
    startCandidates.push({ prefix: '', token: firstRaw.trim() })
  } else {
    const m = /^(.*?(?:[\u4e00-\u9fff，。；：！？、\s]|[:;,(]))([A-Za-z0-9\u0370-\u03ff(\\[√+-][A-Za-z0-9_().+-]*)$/.exec(firstRaw)
    if (m && isShortMathFragment(m[2])) {
      startCandidates.push({ prefix: m[1], token: m[2].trim() })
    }
  }
  if (!startCandidates.length) return null

  const maxWindow = Math.min(lines.length, startIdx + 34)

  for (const cand of startCandidates) {
    // Collect consecutive short math fragment lines starting from startIdx + 1
    // First half must have at least 2 non-empty tokens total
    for (let split = startIdx + 2; split < maxWindow; split++) {
      const half1 = [cand.token, ...lines.slice(startIdx + 1, split)]
      if (!half1.every(isShortMathFragment)) break
      const nonEmpty1 = half1.filter((x) => x.trim().length > 0)
      if (nonEmpty1.length < 2) continue

      const targetCompact = compactChars(half1)
      if (targetCompact.length < 2) continue

      // require at least one multi-token split (i.e. nonEmpty1.length >= 2 and avg len <= 8)
      const avgLen = targetCompact.length / nonEmpty1.length
      if (avgLen > 8) continue

      // Now scan `endIdx` from `split` upward to see if `compact(half2)` matches `targetCompact`!
      let acc = ''
      for (let endIdx = split; endIdx < maxWindow; endIdx++) {
        const line = lines[endIdx]
        if (isShortMathFragment(line)) {
          acc += line.replace(/\s+/g, '')
          if (acc === targetCompact) {
            const half2 = lines.slice(split, endIdx + 1)
            const nonEmpty2 = half2.filter((x) => x.trim().length > 0)
            const granular = nonEmpty1.length >= nonEmpty2.length ? nonEmpty1 : nonEmpty2
            const latex = reconstructLatexFromTokens(granular)
            return { endIdx, latex, prefix: cand.prefix, suffix: '' }
          }
          if (!targetCompact.startsWith(acc)) {
            // Check if `line` starts with the remaining portion of `targetCompact` followed by prose suffix!
            break
          }
        }

        // Check if `endIdx` has the remaining math characters at the start followed by CJK/prose suffix
        const prevAcc = compactChars(lines.slice(split, endIdx))
        if (targetCompact.startsWith(prevAcc)) {
          const needed = targetCompact.slice(prevAcc.length)
          if (needed.length > 0) {
            // Match `needed` ignoring internal whitespace at start of `line`
            let pos = 0
            let matched = 0
            while (pos < line.length && matched < needed.length) {
              if (/\s/.test(line[pos])) {
                pos++
                continue
              }
              if (line[pos] === needed[matched]) {
                pos++
                matched++
              } else {
                break
              }
            }
            if (matched === needed.length) {
              const suffix = line.slice(pos)
              // Ensure we didn't split mid-ASCII-word unless suffix starts with space/CJK/punctuation
              if (!suffix || /^[\s\u4e00-\u9fff，。；：！？、),.?!;:\]]/.test(suffix)) {
                const half2 = [...lines.slice(split, endIdx), line.slice(0, pos)]
                const nonEmpty2 = half2.filter((x) => x.trim().length > 0)
                const granular = nonEmpty1.length >= nonEmpty2.length ? nonEmpty1 : nonEmpty2
                const latex = reconstructLatexFromTokens(granular)
                return { endIdx, latex, prefix: cand.prefix, suffix }
              }
            }
          }
        }

        if (!isShortMathFragment(line)) break
      }
    }
  }

  return null
}

function repairSegment(segment: string): string {
  const lines = segment.split('\n')
  if (lines.length < 3) return segment

  const out: string[] = []
  let i = 0
  while (i < lines.length) {
    const m = matchDuplicateAt(lines, i)
    if (m) {
      const wrapped = `$${m.latex}$`
      const combined = `${m.prefix}${wrapped}${m.suffix}`
      // If the previous emitted line ended mid-sentence and m.prefix is empty while m.suffix exists, keep clean lines
      out.push(combined)
      i = m.endIdx + 1
      continue
    }
    out.push(lines[i])
    i += 1
  }
  return out.join('\n')
}

export function normalizeCopiedMath(text: string): string {
  if (!text || !text.includes('\n')) return text
  const normalized = text.replace(/\r\n/g, '\n')
  // Preserve fenced code blocks untouched (` ``` ... ``` `)
  const segments = normalized.split(/(```[\s\S]*?```)/g)
  return segments
    .map((seg) => (seg.startsWith('```') ? seg : repairSegment(seg)))
    .join('')
}

export interface MessageComplexity {
  normalizedText: string
  lineCount: number
  hasRichBlocks: boolean
  isStructuredCard: boolean
  shouldAutoCollapse: boolean
}

export function analyzeMessageComplexity(raw: string): MessageComplexity {
  const normalizedText = normalizeCopiedMath(raw)
  const lines = normalizedText.split('\n')
  const lineCount = lines.length
  const hasBlockMath = /\$\$[\s\S]+?\$\$|\\\[[\s\S]+?\\\]/.test(normalizedText)
  const hasInlineMath = /\$[^\n$]+\$|\\\([\s\S]+?\\\)/.test(normalizedText)
  const hasFence = /```[\s\S]*?```/.test(normalizedText)
  const hasTable = /\n\|.+\|\n\|[\s:|-]+\|/.test(`\n${normalizedText}`)
  const hasCallout = /^>\s*\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]/im.test(normalizedText)
  const hasHeadingOrTask = /^#{1,4}\s|^[-*+]\s+\[[ xX]\]\s/m.test(normalizedText)

  const hasRichBlocks = hasBlockMath || hasFence || hasTable || hasCallout || hasHeadingOrTask
  const isStructuredCard =
    hasRichBlocks ||
    hasInlineMath ||
    normalizedText.length > 180 ||
    lineCount > 5

  const shouldAutoCollapse =
    normalizedText.length > 360 ||
    lineCount > 8 ||
    (hasFence && lineCount > 6) ||
    hasTable

  return {
    normalizedText,
    lineCount,
    hasRichBlocks,
    isStructuredCard,
    shouldAutoCollapse,
  }
}
