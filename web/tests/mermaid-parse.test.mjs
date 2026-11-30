import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import vm from 'node:vm'
import ts from 'typescript'

const source = ts.transpileModule(
  readFileSync(new URL('../src/lib/mermaidParse.ts', import.meta.url), 'utf8'),
  { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 } },
).outputText

const exportsObj = {}
vm.runInNewContext(source, { exports: exportsObj })
const { parseFlowchart, parseSequence } = exportsObj

const plain = (v) => JSON.parse(JSON.stringify(v))

test('parses flowchart chained arrows, pipe labels, inline labels, and node shapes', () => {
  const diagram = [
    'flowchart LR',
    '  A[浏览器端] -->|WSS 控制流| B(本地网关) -. 加密块 .-> C{目标设备}',
    '  C -- TLS 1.3 --> D((完成))',
    '  D ==> E([归档])',
  ].join('\n')

  const parsed = parseFlowchart(diagram)
  assert.ok(parsed)
  assert.equal(parsed.dir, 'LR')
  assert.equal(parsed.nodes.length, 5)
  assert.equal(parsed.edges.length, 4)

  assert.deepEqual(
    plain(parsed.edges.map((e) => ({ from: e.from, to: e.to, label: e.label ?? null, dashed: e.dashed }))),
    [
      { from: 'A', to: 'B', label: 'WSS 控制流', dashed: false },
      { from: 'B', to: 'C', label: '加密块', dashed: true },
      { from: 'C', to: 'D', label: 'TLS 1.3', dashed: false },
      { from: 'D', to: 'E', label: null, dashed: false },
    ],
  )
})

test('preserves arrows inside quoted node labels and stays linear-time on malformed inputs', () => {
  const start = performance.now()
  const adversarial = 'flowchart TD\n  A["a --> b"] --> B[OK]\n  B -- ' + 'x '.repeat(5000)
  const parsed = parseFlowchart(adversarial)
  const elapsed = performance.now() - start

  assert.ok(parsed)
  assert.ok(elapsed < 200, `Expected linear scan under 200ms, got ${elapsed}ms`)
  const nodeA = parsed.nodes.find((n) => n.id === 'A')
  assert.equal(nodeA?.label, 'a --> b')
  assert.equal(parsed.edges.length, 1)
  assert.equal(parsed.edges[0].from, 'A')
  assert.equal(parsed.edges[0].to, 'B')
})

test('parses sequenceDiagram participants and solid/dashed messages cleanly', () => {
  const seq = [
    'sequenceDiagram',
    '  participant Web as 网页端',
    '  actor Peer as iPhone',
    '  Web->>Peer: FILE_OFFER',
    '  Peer-->>Web: ACCEPT',
  ].join('\n')

  const parsed = parseSequence(seq)
  assert.ok(parsed)
  assert.equal(parsed.actors.length, 2)
  assert.equal(parsed.actors[0].label, '网页端')
  assert.equal(parsed.actors[1].label, 'iPhone')
  assert.deepEqual(plain(parsed.messages), [
    { from: 'Web', to: 'Peer', text: 'FILE_OFFER', dashed: false },
    { from: 'Peer', to: 'Web', text: 'ACCEPT', dashed: true },
  ])
})
