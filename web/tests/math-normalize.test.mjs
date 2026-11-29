import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import vm from 'node:vm'
import ts from 'typescript'

const source = ts.transpileModule(
  readFileSync(new URL('../src/lib/mathNormalize.ts', import.meta.url), 'utf8'),
  { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 } },
).outputText

const exportsObj = {}
vm.runInNewContext(source, { exports: exportsObj })
const { normalizeCopiedMath, analyzeMessageComplexity } = exportsObj

test('repairs vertical + inline duplicated KaTeX subscript function fragments', () => {
  const broken = 'S\ndialog\n(\nt\n)\nS\ndialog\n\n(t)'
  const fixed = normalizeCopiedMath(broken)
  assert.equal(fixed, '$S_{\\text{dialog}}(t)$')
})

test('repairs vertical + inline duplicated KaTeX inequality with units', () => {
  const broken = 'Q\n(\nt\n)\n>\n8\ns\nQ(t)>8s'
  const fixed = normalizeCopiedMath(broken)
  assert.equal(fixed, '$Q(t) > 8\\text{s}$')
})

test('repairs inline KaTeX fragments embedded inside Chinese prose without corrupting code fences', () => {
  const input = [
    '当队列满足 Q',
    '(',
    't',
    ')',
    '>',
    '8',
    's',
    'Q(t)>8s 时触发告警。',
    '```ts',
    'const x = 1',
    '```',
  ].join('\n')
  const fixed = normalizeCopiedMath(input)
  assert.ok(fixed.includes('当队列满足 $Q(t) > 8\\text{s}$ 时触发告警。'))
  assert.ok(fixed.includes('```ts\nconst x = 1\n```'))
})

test('classifies long or structured messages for frosted card & auto-collapse', () => {
  const shortPlain = analyzeMessageComplexity('下午三点对齐一下接口')
  assert.equal(shortPlain.isStructuredCard, false)
  assert.equal(shortPlain.shouldAutoCollapse, false)

  const longRich = analyzeMessageComplexity(
    Array.from({ length: 12 }, (_, i) => `- 第 ${i + 1} 项指标 $x_${i} \\le 10$`).join('\n'),
  )
  assert.equal(longRich.isStructuredCard, true)
  assert.equal(longRich.shouldAutoCollapse, true)
  assert.equal(longRich.lineCount, 12)
})
