import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import vm from 'node:vm'
import ts from 'typescript'

const source = ts.transpileModule(
  readFileSync(new URL('../src/lib/peerNormalize.ts', import.meta.url), 'utf8'),
  { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 } },
).outputText

const exportsObj = {}
vm.runInNewContext(source, { exports: exportsObj })
const { normalizePeerInput } = exportsObj

test('normalizes single peer hosts, ports, and cross-subnet CIDR / range inputs', () => {
  assert.equal(normalizePeerInput('192.168.50.20'), '192.168.50.20')
  assert.equal(normalizePeerInput('192.168.50.20:9581'), '192.168.50.20')
  assert.equal(normalizePeerInput('192.168.50.20:9580'), '192.168.50.20:9580')
  assert.equal(normalizePeerInput('http://mac.tail.ts.net:9581/path'), 'mac.tail.ts.net')
  assert.equal(normalizePeerInput('192.168.50.0/24'), '192.168.50.0/24')
  assert.equal(normalizePeerInput('192.168.50.20/24'), '192.168.50.0/24')
  assert.equal(normalizePeerInput('192.168.50.20/32'), '192.168.50.20')
  assert.equal(normalizePeerInput('192.168.50.0'), '192.168.50.0/24')
  assert.equal(normalizePeerInput('192.168.50.*'), '192.168.50.0/24')
  assert.equal(normalizePeerInput('192.168.50.1-254'), '192.168.50.0/24')
  assert.equal(normalizePeerInput('192.168.100.10-20'), '192.168.100.10-20')

  assert.throws(() => normalizePeerInput('8.8.8.0/24'))
  assert.throws(() => normalizePeerInput('10.0.0.0/16'))
})
