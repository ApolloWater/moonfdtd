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
for (let scene = 0; scene < 3; scene++) {
  for (const api of [core, fallback]) {
    api.setup(scene, 42, 10, 21, 1.65)
    assert.equal(api.scan(26), 75)
    assert.ok(api.beam(26, 75) > api.beam(26, 42))
    assert.equal(api.advance(400), 400)
  }
  let peak = 0
  for (let y = 0; y < 152; y++) {
    for (let x = 0; x < 248; x++) {
      const value = core.field(x, y)
      assert.ok(Math.abs(value - fallback.field(x, y)) < 1e-10)
      if (x > 140) peak = Math.max(peak, Math.abs(value))
    }
  }
  assert.ok(peak > 0.001)
  console.log('scene', scene, 'downstream peak', peak)
}
