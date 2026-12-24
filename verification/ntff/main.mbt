///|
const PI : Double = 3.141592653589793

///|
const RAD : Double = 0.017453292519943295

///|
const DT : Double = 0.6

///|
fn inject(
  g : @fd.Grid,
  n : Int32,
  phase_deg : Double,
) -> Unit raise @fd.Invalid {
  let t = n.to_double() * DT
  let ramp = if t < 30.0 { 0.5 - 0.5 * @math.cos(t * PI / 30.0) } else { 1.0 }
  let k = 2.0 * PI / 24.0
  let p = phase_deg * RAD
  for j in 0..<13 {
    let a = k * t - (j - 6).to_double() * p
    let y = 120 - (j - 6) * 12
    g.add(64, y, ramp * @math.sin(a)) catch {
      Signal => ()
      err => raise err
    }
  }
}

///|
fn dump(
  tag : String,
  c : @fd.Contour,
  win_len : Int32,
) -> Unit raise @fd.Invalid {
  let inv = 1.0 / win_len.to_double()
  for i in 0..<72 {
    let deg = -180 + i * 5
    let v = c.far(-(deg.to_double() * RAD)).magnitude() * inv
    println("\{tag} \{deg} \{v}")
  }
}

///|
fn run_empty(phase_deg : Double, prefix : String) -> Unit raise @fd.Invalid {
  let g = @fd.Grid::new(336, 240, DT, 14)
  let omega = 2.0 * PI / 24.0
  let outer = @fd.Contour::new(g, 24, 311, 19, 221, omega)
  let inner = @fd.Contour::new(g, 36, 260, 26, 214, omega)
  for n in 0..<640 {
    inject(g, n, phase_deg)
    g.step()
    if n >= 560 {
      outer.record()
      inner.record()
    }
  }
  dump(prefix + "_out", outer, 80)
  dump(prefix + "_in", inner, 80)
}

///|
fn paint_baffle(g : @fd.Grid, pec : Bool) -> Unit raise @fd.Invalid {
  for y in 56..<=116 {
    for x in 126..<=134 {
      g.medium(x, y, 1.0, pec~)
    }
  }
}

///|
fn run_baffle() -> Unit raise @fd.Invalid {
  let g = @fd.Grid::new(336, 240, DT, 14)
  paint_baffle(g, true)
  let omega = 2.0 * PI / 24.0
  let early = @fd.Contour::new(g, 24, 311, 19, 221, omega)
  let out80 = @fd.Contour::new(g, 24, 311, 19, 221, omega)
  let out160 = @fd.Contour::new(g, 24, 311, 19, 221, omega)
  let in80 = @fd.Contour::new(g, 36, 260, 26, 214, omega)
  let erased = @fd.Contour::new(g, 24, 311, 19, 221, omega)
  for n in 0..<1440 {
    if n == 880 {
      paint_baffle(g, false)
    }
    inject(g, n, 90.0)
    g.step()
    if n >= 120 && n < 200 {
      early.record()
    }
    if n >= 720 && n < 800 {
      out80.record()
      in80.record()
    }
    if n >= 720 && n < 880 {
      out160.record()
    }
    if n >= 1360 && n < 1440 {
      erased.record()
    }
  }
  dump("baffle_early", early, 80)
  dump("baffle_out80", out80, 80)
  dump("baffle_out160", out160, 160)
  dump("baffle_in80", in80, 80)
  dump("erased_out", erased, 80)
}

///|
fn run_crossing() -> Unit raise @fd.Invalid {
  let g = @fd.Grid::new(336, 240, DT, 14)
  for y in 92..<=148 {
    for x in 256..<=264 {
      g.medium(x, y, 1.0, pec=true)
    }
  }
  let omega = 2.0 * PI / 24.0
  let outer = @fd.Contour::new(g, 24, 311, 19, 221, omega)
  let inner = @fd.Contour::new(g, 36, 260, 26, 214, omega)
  for n in 0..<800 {
    inject(g, n, 0.0)
    g.step()
    if n >= 720 {
      outer.record()
      inner.record()
    }
  }
  dump("cross_out", outer, 80)
  dump("cross_in", inner, 80)
}

///|
fn main {
  try! run_empty(0.0, "empty0")
  try! run_empty(90.0, "empty90")
  try! run_empty(-90.0, "emptyn90")
  try! run_baffle()
  try! run_crossing()
}
