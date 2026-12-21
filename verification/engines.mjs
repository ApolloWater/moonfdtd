import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

const read = file => readFileSync(new URL('../dist/' + file, import.meta.url))
const wasm = read('site/engine.wasm')
const js = read('site/engine.js').toString()
const offline = read('moonfdtd.html').toString()
assert.ok(offline.includes(wasm.toString('base64')))
assert.ok(offline.includes(JSON.stringify(js)))
assert.doesNotMatch(offline, /<script[^>]+src=|<link rel="stylesheet"/)
const { instance } = await WebAssembly.instantiate(wasm, {})
const core = instance.exports
const fallback = await import('data:text/javascript;base64,'+Buffer.from(js).toString('base64'))
function readPlane(api, mode) {
  const p = api.frame(mode)
  return api.memory ? new Float32Array(api.memory.buffer, p, 336*240) : p
}

for (const [scene, variant] of [[0,0],[1,0],[2,0],[2,1],[3,0],[3,3]]) {
  for (const api of [core, fallback]) {
    api.setup(scene, variant, 42, 10, 21, 1.65)
    assert.equal(api.scan(26), 75)
    assert.ok(api.beam(26, 75) > api.beam(26, 42))
    const n = scene === 1 ? 2400 : 520
    assert.equal(api.advance(n), n)
    if (scene === 1) {
      for (let i = 0; i < 12; i++) {
        assert.ok(api.port(i) > 0.001 && api.port(i) < 1.2)
      }
      assert.ok(api.port(6) > api.port(10))
    }
    api.probe(180,120)
    api.paint(124,120,8,1,1.5,0)
    api.paint(186,135,6,2,1.5,1)
    assert.equal(api.advance(64), n+64)
    assert.equal(api.trace(0), api.field(180,120,0))
    assert.equal(api.field(186,135,3), 0)
    assert.equal(api.field(124,120,3), 1.5)
  }
  for (const mode of [0,1,2,3]) {
    const a = readPlane(core, mode), b = readPlane(fallback, mode)
    assert.equal(a.length, 80640)
    assert.equal(b.length, 80640)
    let peak = 0
    for (let i = 0; i < a.length; i++) {
      assert.ok(Math.abs(a[i] - b[i]) < 1e-6)
      if (i % 336 > 210) peak = Math.max(peak, Math.abs(a[i]))
    }
    assert.ok(peak > 1e-6)
  }
  console.log('verified scene', scene, 'variant', variant)
}
