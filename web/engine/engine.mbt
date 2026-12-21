///|
const RAD : Double = 0.017453292519943295

///|
priv struct Instrument {
  mut grid : @fd.Grid
  mut ticks : Int32
  mut scene : Int32
  mut phase : Double
  mut pitch : Int32
  mut k : Double
  mut index : Double
}

///|
let lab : Instrument = {
  grid: try! @fd.Grid::new(272, 176, 0.64, 12),
  ticks: 0,
  scene: 0,
  phase: 0.0,
  pitch: 10,
  k: 0.3,
  index: 1.6,
}

// Material and source overlay, in visible cell coordinates.

///|
#export_name("tag")
pub fn tag(x : Int32, y : Int32) -> Int32 {
  let dy = y - 76
  if lab.scene == 0 {
    if x == 44 && dy % lab.pitch == 0 && dy.abs() <= 4 * lab.pitch {
      return 3
    }
  } else {
    if x == 24 && dy.abs() <= 62 {
      return 3
    }
    if lab.scene == 1 {
      let dx = x - 92
      if dx * dx * 9 + dy * dy <= 54 * 54 {
        return 1
      }
    } else if x >= 83 && x <= 86 && (dy.abs() - lab.pitch * 2).abs() > 5 {
      return 2
    }
  }
  0
}

///|
#export_name("setup")
pub fn setup(
  scene : Int32,
  phase : Double,
  pitch : Int32,
  wavelength : Double,
  index : Double,
) -> Unit {
  if scene < 0 ||
    scene > 2 ||
    !phase.is_finite() ||
    pitch < 6 ||
    pitch > 15 ||
    !(wavelength >= 14.0 && wavelength <= 32.0 && index >= 1.0 && index <= 2.5) {
    return
  }
  lab.grid = try! @fd.Grid::new(272, 176, 0.64, 12)
  lab.ticks = 0
  lab.scene = scene
  lab.phase = phase * RAD
  lab.pitch = pitch
  lab.k = 360.0 * RAD / wavelength
  lab.index = index
  if scene != 0 {
    for y in 0..<152 {
      for x in 0..<248 {
        let kind = tag(x, y)
        if kind == 1 || kind == 2 {
          try! lab.grid.medium(
            x + 12,
            y + 12,
            lab.index * lab.index,
            pec=kind == 2,
          )
        }
      }
    }
  }
}

///|
#export_name("advance")
pub fn advance(steps : Int32) -> Int32 {
  for _ in 0..<steps {
    let t = lab.ticks.to_double() * 0.64
    let ramp = if t < 24.0 {
      0.5 - 0.5 * @math.cos(t * 180.0 * RAD / 24.0)
    } else {
      1.0
    }
    if lab.scene == 0 {
      for j in 0..<9 {
        let a = lab.k * t - (j - 4).to_double() * lab.phase
        try! lab.grid.add(56, 88 - (j - 4) * lab.pitch, ramp * @math.sin(a))
      }
    } else {
      let v = 0.18 * ramp * @math.sin(lab.k * t)
      for y in 26..<=150 {
        try! lab.grid.add(36, y, v)
      }
    }
    lab.grid.step()
    lab.ticks += 1
  }
  lab.ticks
}

///|
#export_name("field")
pub fn field(x : Int32, y : Int32) -> Double {
  if x < 0 || x >= 248 || y < 0 || y >= 152 {
    return 0.0
  }
  try! lab.grid.sample(x + 12, y + 12)
}

///|
/// Normalized array amplitude, angle in degrees above broadside.
#export_name("beam")
pub fn beam(angle : Double, phase : Double) -> Double {
  let delta = lab.k * lab.pitch.to_double() * @math.sin(angle * RAD) -
    phase * RAD
  let mut s = 1.0
  for j in 1..<=4 {
    s += 2.0 * @math.cos(delta * j.to_double())
  }
  s.abs() / 9.0
}

///|
#export_name("scan")
pub fn scan(target : Double) -> Int32 {
  let mut best = 0.0
  let mut phase = 0
  for i in 0..<=360 {
    let v = beam(target, (i - 180).to_double())
    if v > best {
      best = v
      phase = i - 180
    }
  }
  phase
}

///|
test "integer scan improves the target response" {
  setup(0, -15.0, 10, 20.0, 1.5)
  let phase = scan(30.0)
  assert_true(phase == 90 && beam(30.0, 90.0) > beam(30.0, -15.0))
  for scene in 0..<3 {
    setup(scene, 0.0, 10, 20.0, 1.5)
    assert_true(advance(64) == 64)
    assert_true(field(48, 76).is_finite() && field(48, 76).abs() > 1.0e-8)
  }
}
