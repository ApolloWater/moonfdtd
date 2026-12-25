///|
const RAD : Double = 0.017453292519943295

///|
const WIDTH : Int32 = 336

///|
const HEIGHT : Int32 = 240

///|
const SIZE : Int32 = 80640

///|
const DT : Double = 0.6

///|
priv struct Instrument {
  mut grid : @fd.Grid
  mut guide : Guide?
  mut array : ArrayMeas?
  mut scatter : ScatterMeas?
  mut ticks : Int32
  mut scene : Int32
  mut phase : Double
  mut phase_deg : Double
  mut pitch : Int32
  mut k : Double
  mut wavelength : Double
  mut variant : Int32
  mut px : Int32
  mut py : Int32
  mut samples : Int32
  elem_phase : FixedArray[Double]
  mut custom_phases : Bool
  scope : FixedArray[Double]
  power : FixedArray[Double]
}

///|
let lab : Instrument = {
  grid: try! @fd.Grid::new(WIDTH, HEIGHT, DT, 14),
  guide: None,
  array: None,
  scatter: None,
  ticks: 0,
  scene: 0,
  phase: 0.0,
  phase_deg: 0.0,
  pitch: 12,
  k: 0.3,
  wavelength: 24.0,
  variant: 0,
  px: 246,
  py: 92,
  samples: 0,
  elem_phase: FixedArray::make(13, 0.0),
  custom_phases: false,
  scope: FixedArray::make(384, 0.0),
  power: FixedArray::make(SIZE, 0.0),
}

///|
#export_name("probe")
pub fn probe(x : Int32, y : Int32) -> Unit {
  if x <= 0 || x >= WIDTH - 1 || y <= 0 || y >= HEIGHT - 1 {
    return
  }
  lab.px = x
  lab.py = y
  lab.samples = 0
  lab.scope.fill(0.0)
}

///|
#export_name("trace")
pub fn trace(age : Int32) -> Double {
  if age < 0 || age >= 384 || age >= lab.samples {
    return 0.0
  }
  lab.scope[(lab.samples - 1 - age) % 384]
}

///|
#export_name("tune")
pub fn tune(phase : Double, pitch : Int32, wavelength : Double) -> Unit {
  if !phase.is_finite() ||
    pitch < 6 ||
    pitch > 16 ||
    !(wavelength >= 12.0 && wavelength <= 48.0) {
    return
  }
  let changed = lab.custom_phases ||
    phase != lab.phase_deg ||
    pitch != lab.pitch ||
    wavelength != lab.wavelength
  lab.phase_deg = phase
  lab.phase = phase * RAD
  lab.pitch = pitch
  lab.wavelength = wavelength
  lab.k = 360.0 * RAD / wavelength
  lab.custom_phases = false
  for j in 0..<13 {
    lab.elem_phase[j] = (j - 6).to_double() * lab.phase
  }
  if changed && lab.scene == 0 {
    if lab.array is Some(am) {
      am.on_tune(lab.grid)
    }
  }
}

///|
#export_name("setup")
pub fn setup(
  scene : Int32,
  variant : Int32,
  phase : Double,
  pitch : Int32,
  wavelength : Double,
  index : Double,
) -> Unit {
  if scene < 0 || scene > 3 || !(index >= 1.0 && index <= 2.5) {
    return
  }
  let mode : @fd.Mode = if (scene == 3 && variant >= 2) ||
    (scene == 2 && variant == 3) {
    TEz
  } else {
    TMz
  }
  let g = try! @fd.Grid::new(WIDTH, HEIGHT, DT, 14, mode~)
  lab.grid = g
  lab.guide = None
  lab.array = None
  lab.scatter = None
  lab.ticks = 0
  lab.scene = scene
  lab.variant = variant
  lab.power.fill(0.0)
  tune(phase, pitch, wavelength)
  probe(246, 80)
  match scene {
    0 => lab.array = Some(array_new(g, lab.k, lab.wavelength))
    1 => {
      lab.guide = Some(try! guide_new(g))
      probe(268, 66)
    }
    2 => {
      if variant == 0 {
        try! g.paint(132, 120, Lens(78, 24, false), index * index)
      } else if variant == 1 {
        try! g.paint(121, 120, Slits(119, 5, 27, 6), 1.0, pec=true)
      } else {
        let ang = if phase < -70.0 {
          -70.0
        } else if phase > 70.0 {
          70.0
        } else {
          phase
        }
        if index > 1.0 {
          try! g.paint(SCAT_CX, SCAT_CY, Disk(SCAT_R), index * index)
        }
        lab.scatter = Some(scatter_new(g, ang, lab.wavelength, index))
      }
      probe(248, 120)
    }
    _ => ()
  }
}

///|
/// PEC strokes can cover a source without injecting into a conductor.
fn drive(g : @fd.Grid, x : Int32, y : Int32, v : Double) -> Unit {
  g.add(x, y, v) catch {
    Signal => ()
    _ => abort("source outside grid")
  }
}

///|
fn inject_array_uniform(
  g : @fd.Grid,
  t : Double,
  ramp : Double,
  k : Double,
  phase : Double,
  pitch : Int32,
) -> Unit {
  for j in 0..<13 {
    let a = k * t - (j - 6).to_double() * phase
    drive(g, 64, 120 - (j - 6) * pitch, ramp * @math.sin(a))
  }
}

///|
fn inject_array(
  g : @fd.Grid,
  t : Double,
  ramp : Double,
  k : Double,
  phases : FixedArray[Double],
  pitch : Int32,
) -> Unit {
  for j in 0..<13 {
    let a = k * t - phases[j]
    drive(g, 64, 120 - (j - 6) * pitch, ramp * @math.sin(a))
  }
}

///|
#export_name("paint")
pub fn paint(
  x : Int32,
  y : Int32,
  r : Int32,
  kind : Int32,
  index : Double,
  square : Int32,
) -> Int32 {
  if x < 14 ||
    x >= WIDTH - 14 ||
    y < 14 ||
    y >= HEIGHT - 14 ||
    r < 1 ||
    r > 24 ||
    !(index >= 1.0 && index <= 2.5) {
    return 0
  }
  let eps = if kind == 1 { index * index } else { 1.0 }
  try! lab.grid.brush(
    x,
    y,
    r,
    eps,
    pec=kind == 2,
    square=square == 1,
    interior=true,
  )
  if lab.guide is Some(g) {
    g.on_edit(lab.grid, lab.ticks)
  }
  if lab.scene == 0 {
    if lab.array is Some(am) {
      am.on_paint(lab.grid)
    }
  }
  if lab.scatter is Some(sc) {
    sc.on_paint(lab.grid)
  }
  1
}

///|
#export_name("set_cell")
pub fn set_cell(x : Int32, y : Int32, index : Double) -> Int32 {
  if x < 14 || x >= WIDTH - 14 || y < 14 || y >= HEIGHT - 14 {
    return 0
  }
  if index == 0.0 {
    try! lab.grid.medium(x, y, 1.0, pec=true)
    return 1
  }
  if index >= 1.0 && index <= 2.5 {
    try! lab.grid.medium(x, y, index * index)
    return 1
  }
  0
}

///|
#export_name("finish_edit")
pub fn finish_edit() -> Unit {
  if lab.guide is Some(g) {
    g.on_edit(lab.grid, lab.ticks)
  }
  if lab.scene == 0 {
    if lab.array is Some(am) {
      am.on_paint(lab.grid)
    }
  }
  if lab.scatter is Some(sc) {
    sc.on_paint(lab.grid)
  }
}

///|
#export_name("set_phase")
pub fn set_phase(j : Int32, deg : Double) -> Unit {
  if j < 0 || j >= 13 || !deg.is_finite() {
    return
  }
  lab.elem_phase[j] = wrap_pi(deg * RAD)
  lab.custom_phases = true
}

///|
#export_name("field")
pub fn field(x : Int32, y : Int32, mode : Int32) -> Double {
  if x <= 0 || x >= WIDTH - 1 || y <= 0 || y >= HEIGHT - 1 {
    return 0.0
  }
  match mode {
    0 => try! lab.grid.sample(x, y)
    1 => lab.power[y * WIDTH + x]
    2 => (try! lab.grid.probe(x, y)).energy
    3 => try! lab.grid.index_at(x, y)
    4 => (try! lab.grid.probe(x, y)).sx
    _ => (try! lab.grid.probe(x, y)).sy
  }
}

///|
#export_name("advance")
pub fn advance(steps : Int32) -> Int32 {
  let g = lab.grid
  for _ in 0..<steps {
    let n = lab.ticks
    let t = n.to_double() * DT
    let ramp = if t < 30.0 {
      0.5 - 0.5 * @math.cos(t * 180.0 * RAD / 30.0)
    } else {
      1.0
    }
    match lab.scatter {
      Some(sc) => sc.step(g, n, ramp)
      None => {
        match lab.guide {
          Some(line) => line.inject(g, n, ramp)
          None =>
            if lab.scene == 0 {
              inject_array(g, t, ramp, lab.k, lab.elem_phase, lab.pitch)
            } else if lab.scene == 3 && lab.variant % 2 == 0 {
              drive(g, 86, 120, 2.0 * ramp * @math.sin(lab.k * t))
            } else {
              let v = 0.16 * ramp * @math.sin(lab.k * t)
              for y in 22..<=218 {
                drive(g, 38, y, v)
              }
            }
        }
        g.step()
      }
    }
    if lab.guide is Some(line) {
      line.record(g, n)
    }
    if lab.scene == 0 {
      if lab.array is Some(am) {
        am.step(g, n + 1)
      }
    }
    g.average(lab.power, 0.025) catch {
      _ => abort("invalid intensity buffer")
    }
    lab.scope[lab.samples % 384] = try! g.sample(lab.px, lab.py)
    lab.samples += 1
    lab.ticks += 1
  }
  lab.ticks
}

///|
test "phase search and live edits preserve clock and skip masked sources" {
  setup(0, 0, -15.0, 10, 20.0, 1.5)
  assert_true(scan(30.0) == 90 && beam(30.0, 90.0) > beam(30.0, -15.0))
  assert_true(advance(60) == 60)
  assert_true(paint(64, 120, 3, 2, 1.6, 0) == 1)
  assert_true(paint(0, 12, 3, 2, 1.6, 0) == 0)
  assert_true(advance(20) == 80 && field(64, 120, 0) == 0.0)
  assert_true(paint(64, 120, 4, 1, 1.7, 1) == 1 && field(64, 120, 3) == 1.7)
  assert_true(paint(64, 120, 4, 0, 1.7, 1) == 1 && field(64, 120, 3) == 1.0)
  probe(74, 120)
  assert_true(advance(2) == 82 && trace(0) == field(74, 120, 0))
}
