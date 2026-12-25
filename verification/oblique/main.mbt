///|
const PI : Double = 3.141592653589793

///|
const RAD : Double = 0.017453292519943295

///|
fn run_iso(mode : @fd.Mode, label : String, deg : Double, touch : Bool) -> Unit {
  let dt = 0.6
  let f0 = 0.05
  let omega = 2.0 * PI * f0
  let g = try! @fd.Grid::new(120, 120, dt, 16, mode~)
  let p = try! @fd.Plane::oblique(g, 32, 87, 32, 87, deg * RAD, freq=f0)
  if touch {
    try! g.paint(30, 56, Box(8, 8), 1.0, pec=true)
  }
  let mut tf = 0.0
  let mut sf = 0.0
  for n in 0..<220 {
    let ramp = if n < 60 {
      0.5 - 0.5 * @math.cos(n.to_double() * PI / 60.0)
    } else {
      1.0
    }
    try! p.step(ramp * @math.sin(omega * n.to_double() * dt))
    let a = (try! g.sample(60, 60)).abs()
    if a > tf {
      tf = a
    }
    for k in 28..<=91 {
      for
        v in [
          (try! g.sample(k, 28)).abs(),
          (try! g.sample(k, 91)).abs(),
          (try! g.sample(28, k)).abs(),
          (try! g.sample(91, k)).abs(),
        ] {
        if v > sf {
          sf = v
        }
      }
    }
  }
  let ratio = sf / tf
  let tag = if touch { "bad_iso" } else { "iso" }
  println("\{tag} \{label} \{deg} \{tf} \{sf} \{ratio}")
}

///|
fn run_mie(
  name : String,
  mode : @fd.Mode,
  radius : Int32,
  eps : Double,
  pec : Bool,
  deg : Double,
) -> Unit {
  let dt = 0.6
  let lam = 24.0
  let f0 = 1.0 / lam
  let omega = 2.0 * PI * f0
  let g = try! @fd.Grid::new(180, 180, dt, 18, mode~)
  let p = try! @fd.Plane::oblique(g, 44, 135, 44, 135, deg * RAD, freq=f0)
  try! g.paint(90, 90, Disk(radius), eps, pec~)
  let c = try! @fd.Contour::new(g, 28, 151, 28, 151, omega)
  let ramp_steps = 80
  let settle = 600
  let win = 240
  for n in 0..<(settle + win) {
    let ramp = if n < ramp_steps {
      0.5 - 0.5 * @math.cos(n.to_double() * PI / ramp_steps.to_double())
    } else {
      1.0
    }
    try! p.step(ramp * @math.sin(omega * n.to_double() * dt))
    if n + 1 >= settle && n + 1 < settle + win {
      c.record()
    }
  }
  let scale = (2.0 * PI).sqrt() * win.to_double()
  let mut out = "mie \{name}"
  for i in 0..<72 {
    let phi = (i * 5).to_double() * RAD
    let v = (try! c.far(phi)).magnitude() / scale
    out = out + " \{v}"
  }
  println(out)
}

///|
fn main {
  for deg in [20.0, 35.0, 45.0, 127.0, -53.0] {
    run_iso(TMz, "tmz", deg, false)
    run_iso(TEz, "tez", deg, false)
  }
  run_iso(TMz, "tmz", 35.0, true)
  run_mie("diel_tmz", TMz, 14, 2.56, false, 30.0)
  run_mie("diel_tez", TEz, 14, 2.56, false, 30.0)
  run_mie("pec_tmz", TMz, 12, 1.0, true, -37.0)
  run_mie("pec_tez", TEz, 12, 1.0, true, -37.0)
}
