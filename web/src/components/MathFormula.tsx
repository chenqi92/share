import type { ReactNode } from 'react'

// ─── LaTeX Symbol & Function Maps ─────────────────────────────────────

const SYMBOLS: Record<string, string> = {
  alpha: 'α', beta: 'β', gamma: 'γ', delta: 'δ', epsilon: 'ϵ', varepsilon: 'ε',
  zeta: 'ζ', eta: 'η', theta: 'θ', vartheta: 'ϑ', iota: 'ι', kappa: 'κ',
  lambda: 'λ', mu: 'μ', nu: 'ν', xi: 'ξ', pi: 'π', varpi: 'ϖ',
  rho: 'ρ', varrho: 'ϱ', sigma: 'σ', varsigma: 'ς', tau: 'τ', upsilon: 'υ',
  phi: 'ϕ', varphi: 'φ', chi: 'χ', psi: 'ψ', omega: 'ω',
  Gamma: 'Γ', Delta: 'Δ', Theta: 'Θ', Lambda: 'Λ', Xi: 'Ξ', Pi: 'Π',
  Sigma: 'Σ', Upsilon: 'Υ', Phi: 'Φ', Psi: 'Ψ', Omega: 'Ω',

  le: '≤', leq: '≤', ge: '≥', geq: '≥', ne: '≠', neq: '≠',
  approx: '≈', equiv: '≡', sim: '∼', simeq: '≃', cong: '≅', propto: '∝',
  ll: '≪', gg: '≫', prec: '≺', succ: '≻',
  in: '∈', notin: '∉', ni: '∋', subset: '⊂', supset: '⊃',
  subseteq: '⊆', supseteq: '⊇', cup: '∪', cap: '∩', setminus: '∖', empty: '∅', emptyset: '∅',
  forall: '∀', exists: '∃', nexists: '∄', neg: '¬', lnot: '¬', land: '∧', lor: '∨',
  nabla: '∇', partial: '∂', infty: '∞', aleph: 'ℵ', hbar: 'ℏ', ell: 'ℓ',
  Re: 'ℜ', Im: 'ℑ', wp: '℘', degree: '°', prime: '′',

  to: '→', rightarrow: '→', leftarrow: '←', gets: '←', leftrightarrow: '↔',
  Rightarrow: '⇒', Leftarrow: '⇐', Leftrightarrow: '⇔', iff: '⟺', implies: '⟹',
  mapsto: '↦', uparrow: '↑', downarrow: '↓', nearrow: '↗', searrow: '↘',

  times: '×', cdot: '·', cdots: '⋯', ldots: '…', dots: '…', vdots: '⋮', ddots: '⋱',
  div: '÷', pm: '±', mp: '∓', ast: '∗', star: '⋆', circ: '∘', bullet: '•',
  oplus: '⊕', otimes: '⊗', odot: '⊙', perp: '⊥', parallel: '∥', mid: '∣',
  angle: '∠', triangle: '△', square: '□',
  langle: '⟨', rangle: '⟩', lceil: '⌈', rceil: '⌉', lfloor: '⌊', rfloor: '⌋',
}

const BIG_OPS: Record<string, string> = {
  sum: '∑',
  prod: '∏',
  coprod: '∐',
  int: '∫',
  iint: '∬',
  iiint: '∭',
  oint: '∮',
  bigcup: '⋃',
  bigcap: '⋂',
  bigoplus: '⨁',
  bigotimes: '⨂',
}

const UPRIGHT_FUNCS = new Set([
  'lim', 'limsup', 'liminf', 'sup', 'inf', 'min', 'max', 'argmin', 'argmax',
  'sin', 'cos', 'tan', 'cot', 'sec', 'csc', 'arcsin', 'arccos', 'arctan',
  'sinh', 'cosh', 'tanh', 'log', 'ln', 'lg', 'exp', 'det', 'dim', 'ker',
  'deg', 'gcd', 'lcm', 'Pr', 'hom', 'tr', 'rank', 'diag', 'mod',
])

const LIMIT_FUNCS = new Set(['lim', 'limsup', 'liminf', 'sup', 'inf', 'min', 'max', 'argmin', 'argmax'])

const BLACKBOARD: Record<string, string> = {
  R: 'ℝ', N: 'ℕ', Z: 'ℤ', Q: 'ℚ', C: 'ℂ', P: 'ℙ', E: '𝔼', F: '𝔽', H: 'ℍ',
}

const BINARY_RELATIONS = new Set([
  '=', '<', '>', '≤', '≥', '≠', '≈', '≡', '∼', '≃', '≅', '∝',
  '∈', '∉', '⊂', '⊃', '⊆', '⊇', '→', '←', '↔', '⇒', '⇐', '⇔', '↦', '⟹', '⟺',
])

const BINARY_OPS = new Set(['+', '-', '−', '×', '·', '÷', '±', '∓', '∪', '∩', '⊕', '⊗'])

// ─── AST Nodes ────────────────────────────────────────────────────────

type MathNode =
  | { kind: 'row'; items: MathNode[] }
  | { kind: 'var'; ch: string }
  | { kind: 'num'; val: string }
  | { kind: 'op'; sym: string; spacing: 'rel' | 'bin' | 'punct' | 'none' }
  | { kind: 'func'; name: string; movableLimits: boolean }
  | { kind: 'bigop'; sym: string }
  | { kind: 'text'; val: string; bold?: boolean; mono?: boolean; italic?: boolean }
  | { kind: 'space'; em: number }
  | { kind: 'frac'; num: MathNode; den: MathNode }
  | { kind: 'sqrt'; index?: MathNode; body: MathNode }
  | { kind: 'accent'; kindName: 'hat' | 'bar' | 'vec' | 'tilde' | 'dot' | 'overline'; body: MathNode }
  | { kind: 'delim'; left: string; right: string; body: MathNode }
  | { kind: 'scripts'; base: MathNode; sub?: MathNode; sup?: MathNode }
  | { kind: 'matrix'; env: string; rows: MathNode[][] }

// ─── Recursive Descent Parser ─────────────────────────────────────────

class LatexParser {
  private pos = 0
  constructor(private readonly src: string) {}

  parseExpression(stopAt?: (s: string, pos: number) => boolean): MathNode {
    const items: MathNode[] = []
    while (this.pos < this.src.length) {
      this.skipSpaces()
      if (this.pos >= this.src.length) break
      if (stopAt?.(this.src, this.pos)) break
      const ch = this.src[this.pos]
      if (ch === '}') break

      const base = this.parsePrimary()
      if (!base) break
      const withScripts = this.parseScripts(base)
      items.push(withScripts)
    }
    if (items.length === 1) return items[0]
    return { kind: 'row', items }
  }

  private skipSpaces() {
    while (this.pos < this.src.length && /\s/.test(this.src[this.pos])) {
      this.pos++
    }
  }

  private parseGroup(): MathNode {
    this.skipSpaces()
    if (this.src[this.pos] === '{') {
      this.pos++ // '{'
      const inner = this.parseExpression()
      if (this.src[this.pos] === '}') this.pos++
      return inner
    }
    const single = this.parsePrimary()
    return single ?? { kind: 'row', items: [] }
  }

  private parseRawBraceText(): string {
    this.skipSpaces()
    if (this.src[this.pos] !== '{') {
      return this.pos < this.src.length ? this.src[this.pos++] : ''
    }
    this.pos++
    let depth = 1
    let out = ''
    while (this.pos < this.src.length && depth > 0) {
      const c = this.src[this.pos++]
      if (c === '{') { depth++; out += c }
      else if (c === '}') {
        depth--
        if (depth > 0) out += c
      } else {
        out += c
      }
    }
    return out
  }

  private parseScripts(base: MathNode): MathNode {
    let sub: MathNode | undefined
    let sup: MathNode | undefined

    for (let k = 0; k < 2; k++) {
      this.skipSpaces()
      const c = this.src[this.pos]
      if (c === '_' && !sub) {
        this.pos++
        sub = this.parseGroup()
      } else if (c === '^' && !sup) {
        this.pos++
        sup = this.parseGroup()
      } else if (c === "'" && !sup) {
        let primes = ''
        while (this.src[this.pos] === "'") {
          primes += '′'
          this.pos++
        }
        sup = { kind: 'op', sym: primes, spacing: 'none' }
      } else {
        break
      }
    }

    if (!sub && !sup) return base
    return { kind: 'scripts', base, sub, sup }
  }

  private parsePrimary(): MathNode | null {
    this.skipSpaces()
    if (this.pos >= this.src.length) return null
    const ch = this.src[this.pos]

    if (ch === '{') {
      return this.parseGroup()
    }

    if (ch === '\\') {
      return this.parseCommand()
    }

    if (/\d/.test(ch)) {
      let num = ''
      while (this.pos < this.src.length && /[\d.]/.test(this.src[this.pos])) {
        num += this.src[this.pos++]
      }
      return { kind: 'num', val: num }
    }

    if (/[A-Za-z]/.test(ch)) {
      this.pos++
      return { kind: 'var', ch }
    }

    // Direct Unicode Greek / math symbols
    this.pos++
    if (ch === '-') return { kind: 'op', sym: '−', spacing: 'bin' }
    if (BINARY_RELATIONS.has(ch)) return { kind: 'op', sym: ch, spacing: 'rel' }
    if (BINARY_OPS.has(ch)) return { kind: 'op', sym: ch, spacing: 'bin' }
    if (ch === ',' || ch === ';' || ch === ':') return { kind: 'op', sym: ch, spacing: 'punct' }
    return { kind: 'op', sym: ch, spacing: 'none' }
  }

  private parseCommand(): MathNode {
    this.pos++ // skip '\'
    if (this.pos >= this.src.length) return { kind: 'op', sym: '', spacing: 'none' }

    const first = this.src[this.pos]
    if (!/[A-Za-z]/.test(first)) {
      this.pos++
      if (first === ',') return { kind: 'space', em: 0.18 }
      if (first === ';' || first === ':') return { kind: 'space', em: 0.28 }
      if (first === ' ') return { kind: 'space', em: 0.33 }
      if (first === '!') return { kind: 'space', em: -0.1 }
      if (first === '{' || first === '}' || first === '%' || first === '_' || first === '$' || first === '&' || first === '#') {
        return { kind: 'op', sym: first, spacing: 'none' }
      }
      if (first === '|') return { kind: 'op', sym: '‖', spacing: 'none' }
      return { kind: 'op', sym: first, spacing: 'none' }
    }

    let cmd = ''
    while (this.pos < this.src.length && /[A-Za-z]/.test(this.src[this.pos])) {
      cmd += this.src[this.pos++]
    }

    if (cmd === 'quad') return { kind: 'space', em: 1 }
    if (cmd === 'qquad') return { kind: 'space', em: 2 }

    if (cmd === 'frac' || cmd === 'dfrac' || cmd === 'tfrac' || cmd === 'cfrac') {
      const num = this.parseGroup()
      const den = this.parseGroup()
      return { kind: 'frac', num, den }
    }

    if (cmd === 'binom') {
      const num = this.parseGroup()
      const den = this.parseGroup()
      return {
        kind: 'delim',
        left: '(',
        right: ')',
        body: { kind: 'matrix', env: 'matrix', rows: [[num], [den]] },
      }
    }

    if (cmd === 'sqrt') {
      this.skipSpaces()
      let index: MathNode | undefined
      if (this.src[this.pos] === '[') {
        this.pos++
        index = this.parseExpression((s, p) => s[p] === ']')
        if (this.src[this.pos] === ']') this.pos++
      }
      const body = this.parseGroup()
      return { kind: 'sqrt', index, body }
    }

    if (cmd === 'text' || cmd === 'textrm' || cmd === 'mathrm' || cmd === 'operatorname') {
      return { kind: 'text', val: this.parseRawBraceText() }
    }
    if (cmd === 'textbf' || cmd === 'mathbf' || cmd === 'bm' || cmd === 'boldsymbol') {
      return { kind: 'text', val: this.parseRawBraceText(), bold: true }
    }
    if (cmd === 'mathtt' || cmd === 'texttt') {
      return { kind: 'text', val: this.parseRawBraceText(), mono: true }
    }
    if (cmd === 'mathit' || cmd === 'textit') {
      return { kind: 'text', val: this.parseRawBraceText(), italic: true }
    }
    if (cmd === 'mathbb') {
      const raw = this.parseRawBraceText().trim()
      const mapped = raw.split('').map((c) => BLACKBOARD[c] ?? c).join('')
      return { kind: 'text', val: mapped, bold: true }
    }
    if (cmd === 'mathcal') {
      return { kind: 'text', val: this.parseRawBraceText(), italic: true }
    }

    if (cmd === 'hat' || cmd === 'bar' || cmd === 'vec' || cmd === 'tilde' || cmd === 'dot' || cmd === 'overline') {
      return { kind: 'accent', kindName: cmd, body: this.parseGroup() }
    }

    if (cmd === 'left') {
      const left = this.readDelimiter()
      const body = this.parseExpression((s, p) => s.startsWith('\\right', p))
      let right = ''
      if (this.src.startsWith('\\right', this.pos)) {
        this.pos += 6
        right = this.readDelimiter()
      }
      return { kind: 'delim', left: left === '.' ? '' : left, right: right === '.' ? '' : right, body }
    }

    if (cmd === 'begin') {
      const env = this.parseRawBraceText().trim()
      return this.parseEnvironment(env)
    }

    if (BIG_OPS[cmd]) {
      return { kind: 'bigop', sym: BIG_OPS[cmd] }
    }

    if (UPRIGHT_FUNCS.has(cmd)) {
      return { kind: 'func', name: cmd, movableLimits: LIMIT_FUNCS.has(cmd) }
    }

    if (SYMBOLS[cmd]) {
      const sym = SYMBOLS[cmd]
      const spacing = BINARY_RELATIONS.has(sym)
        ? 'rel'
        : BINARY_OPS.has(sym)
          ? 'bin'
          : 'none'
      return { kind: 'op', sym, spacing }
    }

    return { kind: 'text', val: cmd }
  }

  private readDelimiter(): string {
    this.skipSpaces()
    if (this.pos >= this.src.length) return ''
    if (this.src[this.pos] === '\\') {
      this.pos++
      if (this.src[this.pos] === '{' || this.src[this.pos] === '}' || this.src[this.pos] === '|') {
        const c = this.src[this.pos++]
        return c === '|' ? '‖' : c
      }
      let name = ''
      while (this.pos < this.src.length && /[A-Za-z]/.test(this.src[this.pos])) {
        name += this.src[this.pos++]
      }
      return SYMBOLS[name] ?? ''
    }
    return this.src[this.pos++]
  }

  private parseEnvironment(env: string): MathNode {
    const endTag = `\\end{${env}}`
    const endIdx = this.src.indexOf(endTag, this.pos)
    const rawBody = endIdx >= 0 ? this.src.slice(this.pos, endIdx) : this.src.slice(this.pos)
    this.pos = endIdx >= 0 ? endIdx + endTag.length : this.src.length

    const rowStrings = rawBody.split(/\\\\/).map((r) => r.trim()).filter((r) => r.length > 0)
    const rows: MathNode[][] = rowStrings.map((rowStr) =>
      rowStr.split('&').map((cellStr) => new LatexParser(cellStr.trim()).parseExpression()),
    )
    return { kind: 'matrix', env, rows }
  }
}

// ─── React Renderer ───────────────────────────────────────────────────

function renderNode(node: MathNode, display: boolean, key?: string | number): ReactNode {
  switch (node.kind) {
    case 'row':
      return <span key={key} className="math-row">{node.items.map((it, idx) => renderNode(it, display, idx))}</span>

    case 'var':
      return <var key={key} className="math-var">{node.ch}</var>

    case 'num':
      return <span key={key} className="math-num">{node.val}</span>

    case 'op': {
      const pad =
        node.spacing === 'rel' ? '0 0.26em' :
        node.spacing === 'bin' ? '0 0.2em' :
        node.spacing === 'punct' ? '0 0.16em 0 0' : '0'
      return (
        <span key={key} className="math-op" style={{ padding: pad }}>
          {node.sym}
        </span>
      )
    }

    case 'func':
      return <span key={key} className="math-func">{node.name}</span>

    case 'bigop':
      return (
        <span key={key} className="math-bigop" style={{ fontSize: display ? '1.38em' : '1.12em' }}>
          {node.sym}
        </span>
      )

    case 'text':
      return (
        <span
          key={key}
          className="math-text"
          style={{
            fontWeight: node.bold ? 700 : 400,
            fontStyle: node.italic ? 'italic' : 'normal',
            fontFamily: node.mono
              ? '"Geist Mono", ui-monospace, monospace'
              : 'Geist, "PingFang SC", system-ui, sans-serif',
          }}
        >
          {node.val}
        </span>
      )

    case 'space':
      return <span key={key} style={{ display: 'inline-block', width: `${Math.max(0, node.em)}em` }} />

    case 'frac':
      return (
        <span key={key} className="math-frac" style={{ fontSize: display ? '0.94em' : '0.84em' }}>
          <span className="math-frac-num">{renderNode(node.num, false)}</span>
          <span className="math-frac-den">{renderNode(node.den, false)}</span>
        </span>
      )

    case 'sqrt':
      return (
        <span key={key} className="math-sqrt">
          {node.index && <sup className="math-sqrt-idx">{renderNode(node.index, false)}</sup>}
          <span className="math-sqrt-sign" aria-hidden="true">√</span>
          <span className="math-sqrt-body">{renderNode(node.body, display)}</span>
        </span>
      )

    case 'accent': {
      if (node.kindName === 'overline' || node.kindName === 'bar') {
        return (
          <span key={key} style={{ borderTop: '1.2px solid currentColor', paddingTop: 1, display: 'inline-block', lineHeight: 1.05 }}>
            {renderNode(node.body, display)}
          </span>
        )
      }
      const mark =
        node.kindName === 'hat' ? 'ˆ' :
        node.kindName === 'vec' ? '→' :
        node.kindName === 'tilde' ? '˜' : '˙'
      return (
        <span key={key} style={{ display: 'inline-flex', flexDirection: 'column', alignItems: 'center', verticalAlign: 'baseline', lineHeight: 1 }}>
          <span style={{ fontSize: '0.72em', lineHeight: 0.65, marginBottom: -1 }} aria-hidden="true">{mark}</span>
          <span>{renderNode(node.body, display)}</span>
        </span>
      )
    }

    case 'delim':
      return (
        <span key={key} className="math-delim">
          {node.left && <span className="math-delim-char">{node.left}</span>}
          <span className="math-delim-body">{renderNode(node.body, display)}</span>
          {node.right && <span className="math-delim-char">{node.right}</span>}
        </span>
      )

    case 'scripts': {
      const underOver =
        display &&
        (node.base.kind === 'bigop' || (node.base.kind === 'func' && node.base.movableLimits))

      if (underOver) {
        return (
          <span key={key} className="math-underover">
            {node.sup && <span className="math-over">{renderNode(node.sup, false)}</span>}
            <span>{renderNode(node.base, display)}</span>
            {node.sub && <span className="math-under">{renderNode(node.sub, false)}</span>}
          </span>
        )
      }

      if (node.sub && node.sup) {
        return (
          <span key={key} className="math-scripts-both">
            {renderNode(node.base, display)}
            <span className="math-scripts-col">
              <span className="math-sup-cell">{renderNode(node.sup, false)}</span>
              <span className="math-sub-cell">{renderNode(node.sub, false)}</span>
            </span>
          </span>
        )
      }

      return (
        <span key={key} style={{ display: 'inline-flex', alignItems: 'baseline' }}>
          {renderNode(node.base, display)}
          {node.sup && <sup className="math-sup">{renderNode(node.sup, false)}</sup>}
          {node.sub && <sub className="math-sub">{renderNode(node.sub, false)}</sub>}
        </span>
      )
    }

    case 'matrix': {
      const env = node.env
      const leftBracket =
        env === 'bmatrix' ? '[' :
        env === 'pmatrix' ? '(' :
        env === 'vmatrix' ? '|' :
        env === 'Vmatrix' ? '‖' :
        env === 'Bmatrix' || env === 'cases' ? '{' : ''
      const rightBracket =
        env === 'bmatrix' ? ']' :
        env === 'pmatrix' ? ')' :
        env === 'vmatrix' ? '|' :
        env === 'Vmatrix' ? '‖' :
        env === 'Bmatrix' ? '}' : ''

      return (
        <span key={key} className="math-matrix-wrap">
          {leftBracket && <span className="math-matrix-delim">{leftBracket}</span>}
          <span className="math-matrix-grid">
            {node.rows.map((row, rIdx) => (
              <span key={rIdx} className="math-matrix-row">
                {row.map((cell, cIdx) => (
                  <span
                    key={cIdx}
                    className="math-matrix-cell"
                    style={{ textAlign: env === 'cases' || env === 'aligned' ? 'left' : 'center' }}
                  >
                    {renderNode(cell, false)}
                  </span>
                ))}
              </span>
            ))}
          </span>
          {rightBracket && <span className="math-matrix-delim">{rightBracket}</span>}
        </span>
      )
    }
  }
}

export interface MathFormulaProps {
  tex: string
  display?: boolean
}

export function MathFormula({ tex, display = false }: MathFormulaProps) {
  const cleaned = tex.trim()
  if (!cleaned) return null
  const ast = new LatexParser(cleaned).parseExpression()

  if (display) {
    return (
      <div className="math-display scroll-thin" role="math" aria-label={cleaned}>
        {renderNode(ast, true)}
      </div>
    )
  }

  return (
    <span className="math-inline" role="math" aria-label={cleaned}>
      {renderNode(ast, false)}
    </span>
  )
}
