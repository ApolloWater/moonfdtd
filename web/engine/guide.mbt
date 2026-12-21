// Six coherent frequencies. A 600-step rectangular window contains
// an integer number of cycles for every tone.

///|
priv struct Guide {
  straight : @fd.Grid
  traces : FixedArray[Double]
  s : FixedArray[Double]
  mut edited : Int32
}

///|
fn guide_new(g : @fd.Grid) -> Guide raise @fd.Invalid {
  // Two right-angle bends with a 28-cell wall separation.
  g.paint(1, 158, Box(184, 33), 1.0, pec=true)
  g.paint(152, 50, Box(33, 141), 1.0, pec=true)
  g.paint(152, 50, Box(183, 33), 1.0, pec=true)
  g.paint(1, 161, Box(181, 27), 1.0)
  g.paint(155, 53, Box(27, 135), 1.0)
  g.paint(155, 53, Box(180, 27), 1.0)
  let straight = @fd.Grid::new(444, 29, DT, 14, periodic_y=true)
  straight.paint(1, 0, Rails(442, 27, 1, false), 1.0, pec=true)
  {
    straight,
    traces: FixedArray::make(2400, 0.0),
    s: FixedArray::make(12, 0.0),
    edited: 0,
  }
}

///|
fn Guide::inject(self : Guide, g : @fd.Grid, n : Int32, ramp : Double) -> Unit {
  let mut v = 0.0
  for i in 8..<=13 {
    v += @math.sin(360.0 * RAD * i.to_double() * (n % 600).to_double() / 600.0)
  }
  for j in 1..<28 {
    let a = v * ramp * 0.043 * @math.sin(180.0 * RAD * j.to_double() / 28.0)
    drive(g, 32, 160 + j, a)
    drive(self.straight, 32, j, a)
  }
  self.straight.step()
}

///|
fn Guide::record(self : Guide, g : @fd.Grid, n : Int32) -> Unit {
  let i = n % 600
  self.traces[i] = try! g.sample(76, 174)
  self.traces[i + 600] = try! g.sample(274, 66)
  self.traces[i + 1200] = try! self.straight.sample(76, 14)
  self.traces[i + 1800] = try! self.straight.sample(382, 14)
  if i % 60 != 59 || n < 599 {
    return
  }
  for j in 0..<6 {
    let mut ar = 0.0
    let mut aq = 0.0
    let mut br = 0.0
    let mut bi = 0.0
    let mut cr = 0.0
    let mut ci = 0.0
    let mut dr = 0.0
    let mut di = 0.0
    for k in 0..<600 {
      let angle = 360.0 * RAD * (8 + j).to_double() * k.to_double() / 600.0
      let c = @math.cos(angle)
      let s = @math.sin(angle)
      let a = self.traces[k] - self.traces[k + 1200]
      let b = self.traces[k + 600]
      let ref1 = self.traces[k + 1200]
      let ref2 = self.traces[k + 1800]
      ar += a * c
      aq += a * s
      br += b * c
      bi += b * s
      cr += ref1 * c
      ci += ref1 * s
      dr += ref2 * c
      di += ref2 * s
    }
    self.s[j] = ((ar * ar + aq * aq) / (cr * cr + ci * ci + 1.0e-20)).sqrt()
    self.s[j + 6] = ((br * br + bi * bi) / (dr * dr + di * di + 1.0e-20)).sqrt()
  }
}

///|
#export_name("port")
pub fn port(i : Int32) -> Double {
  guard lab.guide is Some(line) else { return 0.0 }
  if i < 0 || i >= 12 {
    return (lab.ticks - line.edited).to_double()
  }
  line.s[i]
}
