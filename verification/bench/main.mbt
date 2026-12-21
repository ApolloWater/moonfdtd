///|
const PI : Double = 3.141592653589793

///|
fn slab(index : Double) -> Array[@fd.Ports] raise @fd.Invalid {
  let g = @fd.Grid::new(204, 5, 0.6, 24, periodic_y=true)
  for x in 90..<110 {
    for y in 0..<5 {
      g.medium(x, y, index * index)
    }
  }
  let probes = []
  for w in [0.075, 0.09, 0.105, 0.12, 0.135] {
    probes.push(@fd.Ports::new(g, [(63, 2), (145, 2)], w))
  }
  for n in 0..<1300 {
    let t = (n.to_double() - 70.0) * 0.6
    let pulse = @math.exp(-t * t / 144.0) * @math.sin(0.105 * t)
    for y in 0..<5 {
      g.add(38, y, pulse)
    }
    g.step()
    for p in probes {
      p.record()
    }
  }
  probes
}

///|
fn guide(w : Double) -> Double raise @fd.Invalid {
  let g = @fd.Grid::new(210, 33, 0.6, 32, periodic_y=true)
  let profile = []
  for y in 0..<33 {
    profile.push(@math.sin(PI * y.to_double() / 32.0))
  }
  for x in 1..<209 {
    g.medium(x, 0, 1.0, pec=true)
    g.medium(x, 32, 1.0, pec=true)
  }
  let p = @fd.Ports::new(g, [(95, 16), (109, 16)], w)
  for n in 0..<2300 {
    let t = 0.6 * n.to_double()
    let ramp = if t < 400.0 {
      0.5 - 0.5 * @math.cos(PI * t / 400.0)
    } else {
      1.0
    }
    let value = ramp * @math.sin(w * t)
    for y in 1..<32 {
      g.add(50, y, value * profile[y])
    }
    g.step()
    if n >= 1300 {
      p.record()
    }
  }
  -p.read(1).ratio(p.read(0)).phase() / 14.0
}

///|
fn radiation() -> Unit raise @fd.Invalid {
  let g = @fd.Grid::new(125, 145, 0.6, 20)
  let box = @fd.Contour::new(g, 39, 85, 30, 114, 0.18)
  for n in 0..<510 {
    for j in 0..<5 {
      let t = (n - 60 - j * 10).to_double() * 0.6
      g.add(62, 48 + j * 12, t * @math.exp(-t * t / 64.0) / 8.0)
    }
    g.step()
    box.record()
  }
  for i in 0..<72 {
    let angle = i.to_double() * PI / 36.0
    let value = box.far(angle).magnitude()
    println("array \{angle} \{value}")
  }
}

///|
fn echo_peak(pml : Int32) -> Double raise @fd.Invalid {
  let g = @fd.Grid::new(161, 5, 0.6, pml, periodic_y=true)
  let mut peak = 0.0
  let mut late = 0.0
  for n in 0..<420 {
    let t = (n.to_double() - 55.0) / 14.0
    for y in 0..<5 {
      g.add(80, y, t * @math.exp(-t * t))
    }
    g.step()
    let a = g.sample(88, 2).abs()
    if n < 140 && a > peak {
      peak = a
    }
    if n > 205 && a > late {
      late = a
    }
  }
  late / peak
}

///|
fn measure() -> Unit raise @fd.Invalid {
  for mode in [@fd.TMz, @fd.TEz] {
    for m in [14, 20, 24] {
      dielectric(mode, m.to_double() * 2.0 * PI / 800.0, 0.105)
    }
    dielectric(mode, 20.0 * 2.0 * PI / 800.0, 0.14)
  }
  let empty = slab(1.0)
  for index in [1.5, 1.7] {
    for i, p in slab(index) {
      let s = p.scatter(empty[i])
      let r = s.s11.magnitude()
      let t = s.s21.magnitude()
      println("slab \{index} \{p.omega} \{r} \{t}")
    }
  }
  for m in [13, 14, 15] {
    let w = m.to_double() * 2.0 * PI / 600.0
    let beta = guide(w)
    println("guide \{w} \{beta}")
  }
  radiation()
  for d in [24, 0] {
    let v = echo_peak(d)
    println("echo \{d} \{v}")
  }
  let rejected = try {
    ignore(@fd.Grid::new(30, 30, 0.72, 6))
    0
  } catch {
    Courant => 1
    _ => 0
  }
  println("cfl \{rejected}")
}

///|
fn main {
  try! measure()
}

// Recover local complex permittivity from three adjacent field phasors.

///|
fn dielectric(
  mode : @fd.Mode,
  w : Double,
  plasma : Double,
) -> Unit raise @fd.Invalid {
  let g = @fd.Grid::new(140, 5, 0.4, 20, periodic_y=true, mode~)
  for x in 54..<98 {
    for y in 0..<5 {
      g.medium(x, y, 1.4)
    }
  }
  for x in 54..<98 {
    for y in 0..<5 {
      g.disperse(x, y, 0.055, 0.0, 0.04)
      g.disperse(x, y, plasma, 0.24, 0.048)
    }
  }
  let p = @fd.Ports::new(g, [(60, 2), (61, 2), (62, 2)], w)
  for n in 0..<5400 {
    let t = n.to_double() * g.dt
    let ramp = if t < 400.0 {
      0.5 - 0.5 * @math.cos(PI * t / 400.0)
    } else {
      1.0
    }
    let v = ramp * @math.sin(t * w)
    for y in 0..<5 {
      g.add(32, y, v)
    }
    g.step()
    if n >= 3400 {
      p.record()
    }
  }
  let a = p.read(0).ratio(p.read(1))
  let b = p.read(2).ratio(p.read(1))
  let re = (2.0 - a.re - b.re) / (w * w)
  let im = -(a.im + b.im) / (w * w)
  let key = if mode == TMz { "tm" } else { "te" }
  println("\{key} \{w} \{re} \{im}")
}
