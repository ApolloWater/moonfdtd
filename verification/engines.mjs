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
function waitReady(api, limit = 2400) {
  let used = 0
  while (used < limit && api.ntff_status() < 2) {
    const chunk = Math.min(40, limit - used)
    api.advance(chunk)
    used += chunk
  }
  assert.equal(api.ntff_status(), 2)
  assert.equal(api.ntff_ref_ready(), 1)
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

// Dual-engine parity and physics checks for live closed-contour NTFF.
const snapshot = { core: {}, fallback: {} }
for (const [label, api] of [['core', core], ['fallback', fallback]]) {
  api.setup(0, 0, 90, 12, 24, 1.5)
  waitReady(api)
  const refPeak = api.ntff_info(1)
  assert.ok(refPeak > 0)
  let peakDeg = -90, peakVal = -1
  for (let d = -90; d <= 90; d++) {
    const v = api.ntff_live(d)
    if (v > peakVal) { peakVal = v; peakDeg = d }
  }
  assert.equal(peakDeg, 30)
  const emptyRef = Array.from({length: 361}, (_, i) => api.ntff_ref(i - 180))
  for (let y = 58; y <= 112; y += 4) api.paint(130, y, 4, 2, 1.5, 1)
  assert.equal(api.ntff_status(), 0)
  assert.equal(api.ntff_live(30), 0)
  assert.equal(api.ntff_ref_ready(), 1)
  waitReady(api)
  assert.ok(Math.abs(api.beam(30, 90) - 1) < 1e-3)
  const dropDb = 20 * Math.log10(api.ntff_live(30) / refPeak)
  assert.ok(dropDb < -3.0, label + ' dropDb=' + dropDb)
  const baffleLive = Array.from({length: 361}, (_, i) => api.ntff_live(i - 180))
  for (let y = 54; y <= 118; y += 4) api.paint(130, y, 6, 0, 1.5, 1)
  waitReady(api)
  const recDb = 20 * Math.log10(api.ntff_live(30) / api.ntff_ref(30))
  assert.ok(Math.abs(recDb) < 0.15, label + ' recDb=' + recDb)
  api.paint(24, 120, 2, 2, 1.5, 1)
  assert.equal(api.ntff_status(), 3)
  assert.equal(api.ntff_live(30), 0)
  api.paint(24, 120, 4, 0, 1.5, 1)
  assert.equal(api.ntff_status(), 0)
  snapshot[label] = { refPeak, emptyRef, baffleLive, dropDb, recDb }
}
let maxDiff = 0
for (let i = 0; i < 361; i++) {
  maxDiff = Math.max(
    maxDiff,
    Math.abs(snapshot.core.emptyRef[i] - snapshot.fallback.emptyRef[i]),
    Math.abs(snapshot.core.baffleLive[i] - snapshot.fallback.baffleLive[i]),
  )
}
assert.ok(maxDiff < 1e-12, 'NTFF parity drift ' + maxDiff)
console.log('verified NTFF parity maxDiff', maxDiff.toExponential(3), 'drop_dB', snapshot.core.dropDb.toFixed(2), 'rec_dB', snapshot.core.recDb.toFixed(4))

// Dual-engine parity for full-wave adjoint phase optimization (PEC baffle + dielectric block).
function runOpt(api, target, limit = 2400) {
  assert.equal(api.opt_start(target), 1)
  let used = 0
  while (used < limit && api.opt_info(0) === 1) {
    const chunk = Math.min(40, limit - used)
    api.opt_step(chunk)
    used += chunk
  }
  assert.equal(api.opt_info(0), 2)
  assert.equal(api.opt_info(1), 1)
  assert.equal(api.opt_info(2), 1)
}
const optSnap = { core: {}, fallback: {} }
for (const [label, api] of [['core', core], ['fallback', fallback]]) {
  api.setup(0, 0, 90, 12, 24, 1.5)
  waitReady(api)
  for (let y = 58; y <= 112; y += 4) api.paint(130, y, 4, 2, 1.5, 1)
  for (let y = 100; y <= 140; y += 8) api.paint(172, y, 10, 1, 1.65, 1)
  waitReady(api)
  const before30 = api.ntff_live(30)
  runOpt(api, 30)
  const predGain = api.opt_info(5)
  waitReady(api)
  const actualGain = 20 * Math.log10(api.ntff_live(30) / api.ntff_before(30))
  assert.ok(actualGain > 2.0, label + ' actualGain=' + actualGain)
  assert.ok(Math.abs(actualGain - predGain) < 0.25, label + ' pred=' + predGain + ' actual=' + actualGain)
  assert.ok(Math.abs(api.ntff_before(30) - before30) === 0)
  const phases = Array.from({length: 13}, (_, j) => api.elem_phase(j))
  const optLive = Array.from({length: 361}, (_, i) => api.ntff_live(i - 180))
  api.paint(24, 120, 2, 2, 1.5, 1)
  assert.equal(api.opt_start(30), 0)
  optSnap[label] = { phases, optLive, predGain, actualGain }
}
let maxOptDiff = 0
for (let i = 0; i < 361; i++) {
  maxOptDiff = Math.max(maxOptDiff, Math.abs(optSnap.core.optLive[i] - optSnap.fallback.optLive[i]))
}
for (let j = 0; j < 13; j++) {
  maxOptDiff = Math.max(maxOptDiff, Math.abs(optSnap.core.phases[j] - optSnap.fallback.phases[j]))
}
assert.ok(maxOptDiff < 1e-12, 'Adjoint parity drift ' + maxOptDiff)
console.log('verified adjoint parity maxDiff', maxOptDiff.toExponential(3), 'pred_dB', optSnap.core.predGain.toFixed(2), 'actual_dB', optSnap.core.actualGain.toFixed(2))

// Dual-engine parity for modal waveguide S-parameters, port invalidation, and set_cell/finish_edit undo.
const wgSnap = { core: {}, fallback: {} }
for (const [label, api] of [['core', core], ['fallback', fallback]]) {
  api.setup(1, 0, 0, 12, 24, 1.5)
  let used = 0
  while (used < 9800 && api.guide_info(0) < 2) {
    api.advance(100)
    used += 100
  }
  assert.equal(api.guide_info(0), 2, label + ' guide status=' + api.guide_info(0))
  assert.ok(api.guide_info(2) < 0.03, label + ' powerErr=' + api.guide_info(2))
  assert.ok(api.guide_info(25) > 0.01, label + ' m13 m2=' + api.guide_info(25))
  const s = Array.from({length: 12}, (_, i) => api.port(i))
  const m2 = Array.from({length: 6}, (_, i) => api.guide_info(20 + i))
  assert.equal(api.paint(76, 174, 2, 2, 1.5, 1), 1)
  assert.equal(api.guide_info(0), 3)
  assert.equal(api.port(0), 0)
  for (let y = 172; y <= 176; y++) for (let x = 74; x <= 78; x++) assert.equal(api.set_cell(x, y, 1.0), 1)
  api.finish_edit()
  assert.equal(api.guide_info(0), 0)
  wgSnap[label] = { s, m2, perr: api.guide_info(2) }
}
let maxWgDiff = 0
for (let i = 0; i < 12; i++) maxWgDiff = Math.max(maxWgDiff, Math.abs(wgSnap.core.s[i] - wgSnap.fallback.s[i]))
for (let i = 0; i < 6; i++) maxWgDiff = Math.max(maxWgDiff, Math.abs(wgSnap.core.m2[i] - wgSnap.fallback.m2[i]))
assert.ok(maxWgDiff < 1e-12, 'Waveguide modal parity drift ' + maxWgDiff)
console.log('verified modal waveguide parity maxDiff', maxWgDiff.toExponential(3), 'm13_m2', wgSnap.core.m2[5].toFixed(3))

// Dual-engine parity and Mie scattering checks for oblique TFSF Scatter TMz / TEz modes.
const scatSnap = { core: {}, fallback: {} }
for (const [label, api] of [['core', core], ['fallback', fallback]]) {
  const out = {}
  for (const variant of [2, 3]) {
    api.setup(2, variant, 28, 12, 24, 1.6)
    let used = 0
    while (used < 2000 && api.scat_status() < 2) {
      api.advance(60)
      used += 60
    }
    assert.equal(api.scat_status(), 2, label + ' scat variant=' + variant + ' status=' + api.scat_status())
    assert.ok(api.scat_info(2) > 0.5, label + ' fwd too low')
    out[variant] = Array.from({length: 361}, (_, i) => api.scat_rcs(i - 180))
  }
  assert.equal(api.paint(56, 120, 3, 2, 1.6, 0), 1)
  assert.equal(api.scat_status(), 4)
  assert.equal(api.scat_rcs(28), 0)
  api.setup(2, 2, 28, 12, 24, 1.6)
  assert.equal(api.paint(28, 120, 3, 2, 1.6, 0), 1)
  assert.equal(api.scat_status(), 3)
  scatSnap[label] = out
}
let maxScatDiff = 0
for (const v of [2, 3]) {
  for (let i = 0; i < 361; i++) {
    maxScatDiff = Math.max(maxScatDiff, Math.abs(scatSnap.core[v][i] - scatSnap.fallback[v][i]))
  }
}
assert.ok(maxScatDiff < 1e-12, 'Scatter parity drift ' + maxScatDiff)
console.log('verified oblique scatter parity maxDiff', maxScatDiff.toExponential(3))
