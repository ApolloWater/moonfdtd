import fs from "node:fs"
import os from "node:os"
import path from "node:path"
import http from "node:http"
import { spawn } from "node:child_process"
import { once } from "node:events"
import { setTimeout as delay } from "node:timers/promises"
import assert from "node:assert/strict"

const distDir = path.resolve(process.cwd(), "dist")
const chromeBin = process.env.CHROMIUM_BIN || "chromium"
const outRoot = process.env.BROWSER_OUT_DIR || os.tmpdir()
fs.mkdirSync(outRoot, { recursive: true })
const profileDir = fs.mkdtempSync(path.join(outRoot, "moonfdtd-profile-"))
const downloads = fs.mkdtempSync(path.join(outRoot, "moonfdtd-exports-"))
const shotDir = process.env.BROWSER_SHOT_DIR || ""
if (shotDir) fs.mkdirSync(shotDir, { recursive: true })

const srv = http.createServer((req, res) => {
  const name = req.url === "/" ? "index.html" : req.url.slice(1)
  if (!/^[a-z]+\.(js|html|wasm|css)$/.test(name)) {
    res.writeHead(404)
    res.end()
    return
  }
  const mime = {
    js: "text/javascript",
    css: "text/css",
    wasm: "application/wasm",
    html: "text/html",
  }
  res.setHeader("Content-Type", mime[name.split(".")[1]])
  res.end(fs.readFileSync(path.join(distDir, "site", name)))
})
srv.listen(0, "127.0.0.1")
await once(srv, "listening")
const host = "http://127.0.0.1:" + srv.address().port

const args = [
  "--headless",
  "--disable-gpu",
  "--disable-dev-shm-usage",
  "--disable-background-networking",
  "--no-sandbox",
  "--user-data-dir=" + profileDir,
  "--remote-debugging-port=0",
  "about:blank",
]
const proc = spawn(chromeBin, args)
let debugUrl = ""
proc.stderr.on("data", chunk => {
  const m = String(chunk).match(/ws:\/\/127\.0\.0\.1:(\d+)/)
  if (m) debugUrl = "http://127.0.0.1:" + m[1]
})

const parseDb = txt => {
  const m = String(txt).match(/(-?\d+(?:\.\d+)?)\s*dB/)
  return m ? Number(m[1]) : NaN
}

try {
  for (let j = 0; j < 80 && !debugUrl; j++) await delay(100)
  assert(debugUrl, "chromium devtools endpoint did not start")
  const pages = await (await fetch(debugUrl + "/json")).json()
  const conn = new WebSocket(pages[0].webSocketDebuggerUrl)
  await once(conn, "open")
  let id = 0
  const callbacks = new Map()
  const errors = []
  conn.onmessage = ({ data }) => {
    const r = JSON.parse(data)
    if (r.id) callbacks.get(r.id)(r)
    if (
      r.method === "Runtime.exceptionThrown" ||
      (r.method === "Log.entryAdded" && r.params.entry.level === "error")
    ) {
      errors.push(r.params)
    }
  }
  const send = (method, params = {}) =>
    new Promise(resolve => {
      callbacks.set(++id, resolve)
      conn.send(JSON.stringify({ id, method, params }))
    })
  const js = async expression => {
    const r = await send("Runtime.evaluate", { expression, returnByValue: true })
    if (r.result.exceptionDetails) {
      throw Error(JSON.stringify(r.result.exceptionDetails))
    }
    return r.result.result.value
  }
  const wait = async (expr, tries = 240) => {
    for (let j = 0; j < tries; j++) {
      if (await js(expr)) return
      await delay(80)
    }
    console.log(errors.slice(0, 2))
    throw Error("timeout " + expr)
  }
  const screenshot = async name => {
    if (!shotDir) return
    const capture = await send("Page.captureScreenshot", {
      format: "jpeg",
      quality: 85,
    })
    fs.writeFileSync(
      path.join(shotDir, name + ".jpg"),
      Buffer.from(capture.result.data, "base64"),
    )
  }
  const click = selector =>
    js("document.querySelector(" + JSON.stringify(selector) + ").click()")
  const read = idName => js("document.getElementById(" + JSON.stringify(idName) + ").textContent")
  const stepCount = async () => Number((await read("clock")).split(" ")[1])
  const timeAtLeast = n =>
    wait("Number(document.querySelector('#clock').textContent.split(' ')[1])>=" + n)
  const setSlider = (idName, val) =>
    js(
      "(() => { const el = document.getElementById(" +
        JSON.stringify(idName) +
        "); el.value = " +
        JSON.stringify(String(val)) +
        "; el.oninput(); })()",
    )
  const open = async (page, width, height, dpr = 1) => {
    await send("Emulation.setDeviceMetricsOverride", {
      width,
      height,
      deviceScaleFactor: dpr,
      mobile: width < 500,
    })
    await send("Page.navigate", { url: page })
    await delay(200)
    await wait(
      "document.querySelector('#clock')?.textContent.includes('Step') && parseInt(document.querySelector('#clock').textContent.split(' ')[1])>=490",
    )
  }
  const mouse = (type, x, y) =>
    send("Input.dispatchMouseEvent", {
      type,
      x,
      y,
      button: "left",
      buttons: type === "mouseReleased" ? 0 : 1,
      clickCount: 1,
    })

  await send("Runtime.enable")
  await send("Page.enable")
  await send("Log.enable")
  await send("Browser.setDownloadBehavior", {
    behavior: "allow",
    downloadPath: downloads,
  })

  for (const fallback of [false, true]) {
    if (fallback) {
      await send("Page.addScriptToEvaluateOnNewDocument", {
        source: "window.WebAssembly=undefined",
      })
    }
    for (const [width, height] of [
      [1440, 900],
      [1280, 720],
    ]) {
      for (const page of [host + "/", "file://" + path.join(distDir, "moonfdtd.html")]) {
        const source = page.startsWith("file:") ? "offline" : "site"
        const key = source + "-" + width + "-" + (fallback ? "js" : "gc")
        console.log("Checking", key)
        await open(page, width, height)
        assert.equal(await read("runtime"), fallback ? "JS" : "Wasm-GC")
        const layout = () =>
          js(`(() => {
            const canvas = document.querySelector('#screen')
            const d = document.documentElement
            const b = document.querySelector('aside')
            const { x, y, width: w, height: h } = canvas.getBoundingClientRect()
            return [w, h, x, y, d.scrollWidth, d.scrollHeight, b.scrollHeight - b.clientHeight]
          })()`)
        const [w, h, left, top, docW, docH, overflow] = await layout()
        assert.equal(docW, width)
        assert.equal(docH, height)
        assert(
          w >= width * 0.7 && w * h / (width * height) > 0.63 && overflow <= 1,
          key + " layout=" + JSON.stringify([w, h, docW, docH, overflow]),
        )
        const s = Math.min(w / 336, h / 240)
        const xy = (x, y) => [left + w / 2 + (x - 167.5) * s, top + h / 2 + (y - 119.5) * s]
        const stroke = async (tool, x, y0, y1, radius = 5) => {
          await js("document.getElementById('radius').value=" + JSON.stringify(String(radius)))
          await click('[data-tool="' + tool + '"]')
          await mouse("mousePressed", ...xy(x, y0))
          const n = Math.max(1, Math.ceil(Math.abs(y1 - y0) / 5))
          for (let i = 1; i <= n; i++) {
            await mouse("mouseMoved", ...xy(x, y0 + ((y1 - y0) * i) / n))
          }
          await mouse("mouseReleased", ...xy(x, y1))
          await delay(65)
        }
        await delay(900)
        console.log(
          "layout",
          w.toFixed(1),
          h.toFixed(1),
          "area",
          ((100 * w * h) / width / height).toFixed(2) + "%",
          await read("fps"),
          await read("rate"),
        )

        // Interactive judge workflow: target 30 deg -> ideal scan -> full-wave NTFF A/B/A + rim invalidation.
        await setSlider("target", 30)
        await setSlider("pitch", 12)
        await setSlider("wave", 24)
        await click("#apply")
        await delay(80)
        assert.equal(await read("score"), await read("best"))
        await wait("document.getElementById('ntffState').textContent.startsWith('@')", 300)
        const idealBefore = parseDb(await read("score"))
        const refEmpty = parseDb(await read("refScore"))
        const liveEmpty = parseDb(await read("liveScore"))
        assert.ok(Math.abs(liveEmpty - refEmpty) < 0.15, key + " empty mismatch " + liveEmpty + " vs " + refEmpty)
        if (key === "site-1440-gc" || key === "site-1280-gc") {
          await screenshot(key + "-empty")
        }

        // Paint PEC baffle + dielectric block -> invalidates live, keeps Ideal AF & ref intact.
        await stroke(2, 130, 56, 114, 5)
        await stroke(1, 172, 102, 138, 12)
        const immediateState = await read("ntffState")
        assert.ok(!immediateState.startsWith("@"), key + " expected immediate invalidation, got " + immediateState)
        assert.equal(await read("liveScore"), "—")
        await wait("document.getElementById('ntffState').textContent.startsWith('@')", 340)
        const idealAfter = parseDb(await read("score"))
        const liveBaffle = parseDb(await read("liveScore"))
        const dropDb = liveBaffle - refEmpty
        assert.equal(idealAfter, idealBefore, key + " ideal AF must not change")
        assert.ok(dropDb < -3.0, key + " expected >3 dB drop, got " + dropDb.toFixed(2))
        if (key === "site-1440-gc" || key === "site-1280-gc") {
          await screenshot(key + "-baffle")
        }

        // Run full-wave adjoint phase optimization and verify before/after recovery.
        await click("#optimize")
        await wait("document.getElementById('hand').textContent === '13φ opt'", 360)
        await wait("document.getElementById('ntffState').textContent.startsWith('@')", 360)
        const liveOpt = parseDb(await read("liveScore"))
        const optGainDb = liveOpt - liveBaffle
        assert.ok(optGainDb > 2.0, key + " expected >2 dB adjoint gain, got " + optGainDb.toFixed(2))
        if (key === "site-1440-gc" || key === "site-1280-gc") {
          await screenshot(key + "-optimized")
        }

        // Export curve CSV in optimized valid state and independently recompute both target dB and gain.
        const curveFile = path.join(downloads, "moonfdtd-curve.csv")
        if (fs.existsSync(curveFile)) fs.unlinkSync(curveFile)
        await click("#csv")
        for (let i = 0; i < 80 && !fs.existsSync(curveFile); i++) await delay(50)
        const curveRows = fs.readFileSync(curveFile, "utf8").trim().split("\n")
        assert.equal(curveRows.length, 362)
        const headers = curveRows[0].split(",")
        const idxAngle = headers.indexOf("angle_deg")
        const idxLiveDb = headers.indexOf("live_ntff_dB")
        const idxLiveRaw = headers.indexOf("live_ntff_raw")
        const idxRefPeak = headers.indexOf("ref_peak_raw")
        const idxValid = headers.indexOf("ntff_valid")
        const idxBefDb = headers.indexOf("before_opt_dB")
        const idxBefRaw = headers.indexOf("before_opt_raw")
        const idxOptActive = headers.indexOf("opt_active")
        const idxBefReady = headers.indexOf("before_ready")
        for (const r of curveRows.slice(1)) {
          const cols = r.split(",")
          assert.equal(cols[idxValid], "1")
          assert.equal(cols[idxOptActive], "1")
          assert.equal(cols[idxBefReady], "1")
          assert.ok(cols.every(v => v !== "" && Number.isFinite(Number(v))))
        }
        const row30 = curveRows.slice(1).map(r => r.split(",")).find(c => Number(c[idxAngle]) === 30)
        assert.ok(row30)
        const recomputed = 20 * Math.log10(Number(row30[idxLiveRaw]) / Number(row30[idxRefPeak]))
        const recomputedGain = 20 * Math.log10(Number(row30[idxLiveRaw]) / Number(row30[idxBefRaw]))
        assert.ok(Math.abs(recomputed - Number(row30[idxLiveDb])) < 1e-6)
        assert.ok(Math.abs(recomputedGain - (Number(row30[idxLiveDb]) - Number(row30[idxBefDb]))) < 1e-6)
        assert.ok(Math.abs(recomputed - liveOpt) < 0.02)
        fs.renameSync(curveFile, path.join(downloads, "moonfdtd-curve-" + key + ".csv"))

        // Verify JSON snapshot export/import restores obstacle + 13-element custom phases, rejects malformed input.
        const savedJson = await js("JSON.stringify(window.moonfdtdSnapshot.export())")
        const savedObj = JSON.parse(savedJson)
        assert.equal(savedObj.schema, "moonfdtd-exp-v1")
        assert.equal(savedObj.custom_phases_deg.length, 13)
        await click("#reset")
        assert.equal(await js("window.moonfdtdSnapshot.import(" + JSON.stringify(savedJson) + ")"), true)
        await wait("document.getElementById('hand').textContent === '13φ opt'", 50)
        await mouse("mouseMoved", ...xy(130, 80))
        await delay(50)
        assert.equal(await read("medium"), "PEC")
        const badRejected = await js(`(() => {
          try { window.moonfdtdSnapshot.import('{"schema":"bad"}'); return false }
          catch { return true }
        })()`)
        assert.equal(badRejected, true)

        // Restore ideal uniform scan, erase obstacles, verify recovery to empty reference.
        await click("#apply")
        await wait("document.getElementById('hand').textContent === '90°'", 50)
        await stroke(3, 130, 50, 120, 8)
        await stroke(3, 172, 90, 150, 14)
        await wait("document.getElementById('ntffState').textContent.startsWith('@')", 340)
        const liveErased = parseDb(await read("liveScore"))
        assert.ok(Math.abs(liveErased - refEmpty) < 0.2, key + " erase recovery " + liveErased + " vs " + refEmpty)

        // Crossing contour rim must explicitly invalidate comparison and disable optimize.
        await stroke(2, 24, 118, 122, 3)
        assert.equal(await read("ntffState"), "Rim invalid")
        assert.equal(await read("liveScore"), "—")
        assert.equal(await js("document.getElementById('optimize').disabled"), true)
        if (key === "site-1440-gc") await screenshot(key + "-rim-invalid")
        await stroke(3, 24, 114, 126, 6)
        assert.ok((await read("ntffState")).startsWith("Settling"))

        console.log(
          "NTFF A/B/Opt/A",
          "empty=" + liveEmpty.toFixed(2),
          "baffle=" + liveBaffle.toFixed(2),
          "opt=" + liveOpt.toFixed(2),
          "gain=+" + optGainDb.toFixed(2) + "dB",
          "erased=" + liveErased.toFixed(2),
        )

        // Standard material brush, probe, pause/step, and 245-step Ez checks.
        await stroke(2, 130, 98, 142, 5)
        assert.equal(await read("medium"), "PEC")
        await stroke(1, 160, 98, 142, 5)
        assert.equal(await read("medium"), "n 1.70")
        await stroke(3, 160, 98, 142, 5)
        assert.equal(await read("medium"), "n 1.00")
        await stroke(0, 196, 98, 142, 5)
        assert.match(await read("point"), /196, 142/)
        await click("#pause")
        await delay(50)
        const was = await stepCount()
        await click("#step")
        await timeAtLeast(was + 1)
        assert.equal(await stepCount(), was + 1)

        const experiment = async tool => {
          await click("#reset")
          await js("for(let i=0;i<125;i++)document.querySelector('#step').click()")
          if (tool) await stroke(tool, 130, 98, 142, 5)
          await js("for(let i=0;i<120;i++)document.querySelector('#step').click()")
          await mouse("mouseMoved", ...xy(150, 120))
          await delay(70)
          assert.equal(await stepCount(), 245)
          return Number((await read("instant")).split(" ")[1])
        }
        const a = await experiment(0)
        const b = await experiment(1)
        const c = await experiment(2)
        console.log("same step Ez", a, b, c)
        assert(Math.abs(a - b) > 0.001 && Math.abs(a - c) > 0.001)

        await click('[data-view="1"]')
        await delay(60)
        for (const [idName, name] of [
          ["png", "field.png"],
          ["samples", "probe.csv"],
        ]) {
          const file = path.join(downloads, "moonfdtd-" + name)
          if (fs.existsSync(file)) fs.unlinkSync(file)
          await click("#" + idName)
          for (let i = 0; i < 80 && !fs.existsSync(file); i++) await delay(50)
          const buf = fs.readFileSync(file)
          if (idName === "png") {
            assert.equal(buf.toString("hex", 0, 8), "89504e470d0a1a0a")
            assert.equal(buf.readUInt32BE(16), Math.round(w))
            assert(buf.length > 50000)
          } else {
            const rows = buf.toString().trim().split("\n")
            assert.equal(rows.length, 246)
            assert(
              rows.slice(1).every(row => row.split(",").every(val => Number.isFinite(+val))),
            )
          }
          fs.renameSync(file, path.join(downloads, "moonfdtd-" + key + "-" + name))
        }

        for (const i of [1, 2, 3]) {
          await click('[data-scene="' + i + '"]')
          await timeAtLeast(i === 1 ? 2250 : 500)
          assert((await layout())[6] <= 1)
          if (i === 1) {
            await wait("document.getElementById('window').textContent === 'Converged'", 450)
            assert.match(await read("guideNote"), /Σ\|S\|²|f_c2/)
            if (key === "site-1440-gc" || key === "site-1280-gc") await screenshot(key + "-guide")
            const wgFile = path.join(downloads, "moonfdtd-curve.csv")
            if (fs.existsSync(wgFile)) fs.unlinkSync(wgFile)
            await click("#csv")
            for (let k = 0; k < 80 && !fs.existsSync(wgFile); k++) await delay(50)
            const wgRows = fs.readFileSync(wgFile, "utf8").trim().split("\n")
            assert.equal(wgRows.length, 7)
            const wHead = wgRows[0].split(",")
            const pIdx = wHead.indexOf("power_sum"), mIdx = wHead.indexOf("propagating_modes")
            assert.equal(wgRows[6].split(",")[mIdx], "2")
            assert.ok(Number(wgRows[1].split(",")[pIdx]) > 0.9 && Number(wgRows[1].split(",")[pIdx]) < 1.1)
            fs.renameSync(wgFile, path.join(downloads, "moonfdtd-guide-" + key + ".csv"))
            // Paint PEC on IN port -> Port invalid -> Undo restores Settling.
            await stroke(2, 76, 172, 176, 2)
            assert.equal(await read("window"), "Port invalid")
            await click("#undo")
            await wait("document.getElementById('window').textContent === 'Settling'", 60)
            await stroke(1, 168, 98, 142, 5)
            assert.equal(await read("window"), "Settling")
          }
          if (i === 2) {
            await click('[data-variant="2"]')
            await wait("/Mie L2/.test(document.getElementById('maximum').textContent)", 120)
            const scatText = await read("maximum")
            const mMatch = scatText.match(/Mie L2 ([0-9.]+)%/)
            assert.ok(mMatch && Number(mMatch[1]) < 8.0, key + " scatter Mie L2: " + scatText)
            if (key === "site-1440-gc") {
              console.log("Scatter TMz:", scatText)
              const scFile = path.join(downloads, "moonfdtd-curve.csv")
              if (fs.existsSync(scFile)) fs.unlinkSync(scFile)
              await click("#csv")
              for (let k = 0; k < 50 && !fs.existsSync(scFile); k++) await delay(100)
              assert.ok(fs.existsSync(scFile), "scatter curve csv missing")
              const scRows = fs.readFileSync(scFile, "utf8").trim().split("\n")
              assert.equal(scRows.length, 362)
              fs.renameSync(scFile, path.join(downloads, "moonfdtd-scatter-" + key + ".csv"))
              await screenshot("scatter-tmz-1440")
            }
            // Crossing TFSF box blocks scattering validity, Undo restores Settling.
            await stroke(2, 56, 116, 124, 3)
            await wait("/TFSF invalid/.test(document.getElementById('maximum').textContent)", 40)
            await click("#undo")
            await wait("/Settling|Sampling/.test(document.getElementById('maximum').textContent)", 40)
            await click('[data-variant="3"]')
            await delay(120)
            await click('[data-variant="1"]')
          }
          if (i === 3) await click('[data-variant="3"]')
          await timeAtLeast(420)
          await click('[data-view="2"]')
          await delay(50)
          await click('[data-view="0"]')
          await delay(50)
          await click('[data-view="1"]')
          await delay(80)
          assert(!/NaN|Infinity/.test(await read("density")))
          assert.equal(await read("error"), "")
        }

        await click("#fold")
        await delay(50)
        assert.equal((await layout())[0], width)
        await click("#fold")
        await delay(60)
        assert.deepEqual(errors, [])
      }
    }
  }

  await open("file://" + path.join(distDir, "moonfdtd.html"), 390, 844, 2)
  assert.equal(await js("document.documentElement.scrollWidth"), 390)
  assert.equal(await js("document.querySelector('#screen').width"), 780)
  await send("Emulation.setTouchEmulationEnabled", { enabled: true, maxTouchPoints: 1 })
  await click('[data-tool="2"]')
  await send("Input.dispatchTouchEvent", {
    type: "touchStart",
    touchPoints: [{ x: 148, y: 224 }],
  })
  await send("Input.dispatchTouchEvent", {
    type: "touchMove",
    touchPoints: [{ x: 154, y: 263 }],
  })
  await delay(100)
  console.log("mobile DPR 2 touch", await read("medium"))
  assert.equal(await read("medium"), "PEC")
  await send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] })
  await screenshot("mobile-390")
  assert.deepEqual(errors, [])
  console.log("Browser checks passed")
  conn.close()
} finally {
  proc.kill()
  srv.close()
  fs.rmSync(profileDir, { recursive: true, force: true })
  fs.rmSync(downloads, { recursive: true, force: true })
}
