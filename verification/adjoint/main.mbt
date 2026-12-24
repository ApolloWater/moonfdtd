///|
const PI : Double = 3.141592653589793

///|
const RAD : Double = 0.017453292519943295

///|
const DT : Double = 0.6

///|
const L : Int32 = 24

///|
const R : Int32 = 311

///|
const B : Int32 = 19

///|
const T : Int32 = 221

///|
fn scene_media(g : @fd.Grid) -> Unit raise @fd.Invalid {
  // PEC baffle + dielectric block inside contour.
  for y in 56..<=116 {
    for x in 126..<=134 {
      g.medium(x, y, 1.0, pec=true)
    }
  }
  for y in 95..<=145 {
    for x in 160..<=185 {
      g.medium(x, y, 1.65 * 1.65)
    }
  }
}

///|
fn ramp_at(t : Double) -> Double {
  if t < 30.0 {
    0.5 - 0.5 * @math.cos(t * PI / 30.0)
  } else {
    1.0
  }
}

///|
fn forward_single(elem : Int32, omega : Double) -> @fd.Phasor raise @fd.Invalid {
  let g = @fd.Grid::new(336, 240, DT, 14)
  scene_media(g)
  let c = @fd.Contour::new(g, L, R, B, T, omega)
  let sy = 120 - (elem - 6) * 12
  for n in 0..<800 {
    let t = n.to_double() * DT
    g.add(64, sy, ramp_at(t) * @math.sin(omega * t))
    g.step()
    if n >= 720 {
      c.record()
    }
  }
  let p = c.far(-(30.0 * RAD))
  { re: p.re / 80.0, im: p.im / 80.0, }
}

///|
fn adjoint_solve(omega : Double) -> Array[@fd.Phasor] raise @fd.Invalid {
  let g = @fd.Grid::new(336, 240, DT, 14)
  scene_media(g)
  let theta = -(30.0 * RAD)
  let kx = omega * @math.cos(theta)
  let ky = omega * @math.sin(theta)
  let cx : Array[Int32] = []
  let cy : Array[Int32] = []
  let wc : Array[Double] = []
  let ws : Array[Double] = []
  let push_pair = fn(ix : Int32, iy : Int32, ox : Int32, oy : Int32) {
    let ai = kx * ix.to_double() + ky * iy.to_double()
    let ao = kx * ox.to_double() + ky * oy.to_double()
    cx.push(ox)
    cy.push(oy)
    wc.push(0.01 * @math.cos(ai))
    ws.push(0.01 * @math.sin(ai))
    cx.push(ix)
    cy.push(iy)
    wc.push(-0.01 * @math.cos(ao))
    ws.push(-0.01 * @math.sin(ao))
  }
  for y in B..<=T {
    push_pair(L, y, L - 1, y)
    push_pair(R, y, R + 1, y)
  }
  for x in L..<=R {
    push_pair(x, B, x, B - 1)
    push_pair(x, T, x, T + 1)
  }
  let tx : Array[(Int32, Int32)] = []
  for j in 0..<13 {
    tx.push((64, 120 - (j - 6) * 12))
  }
  let ports = @fd.Ports::new(g, tx, omega)
  for n in 0..<800 {
    let t = n.to_double() * DT
    let r = ramp_at(t)
    let st = r * @math.sin(omega * t)
    let ct = r * @math.cos(omega * t)
    for q in 0..<cx.length() {
      g.add(cx[q], cy[q], st * wc[q] + ct * ws[q])
    }
    g.step()
    if n >= 720 {
      ports.record()
    }
  }
  let out : Array[@fd.Phasor] = []
  for j in 0..<13 {
    let p = ports.read(j)
    out.push({ re: p.re / 80.0, im: p.im / 80.0, })
  }
  out
}

///|
fn forward_array(
  phases : Array[Double],
  omega : Double,
  with_media : Bool,
) -> Double raise @fd.Invalid {
  let g = @fd.Grid::new(336, 240, DT, 14)
  if with_media {
    scene_media(g)
  }
  let c = @fd.Contour::new(g, L, R, B, T, omega)
  for n in 0..<800 {
    let t = n.to_double() * DT
    let r = ramp_at(t)
    for j in 0..<13 {
      g.add(64, 120 - (j - 6) * 12, r * @math.sin(omega * t - phases[j]))
    }
    g.step()
    if n >= 720 {
      c.record()
    }
  }
  c.far(-(30.0 * RAD)).magnitude() / 80.0
}

///|
fn main {
  try! ({
    let omega = 2.0 * PI / 24.0
    for j in 0..<13 {
      let p = forward_single(j, omega)
      println("fwd_elem \{j} \{p.re} \{p.im}")
    }
    let adj = adjoint_solve(omega)
    for j in 0..<13 {
      println("adj_elem \{j} \{adj[j].re} \{adj[j].im}")
    }
    let base = @math.atan2(adj[6].im, adj[6].re)
    let uni : Array[Double] = []
    let opt : Array[Double] = []
    let bad : Array[Double] = []
    for j in 0..<13 {
      let phi = @math.atan2(adj[j].im, adj[j].re) - base
      uni.push((j - 6).to_double() * 90.0 * RAD)
      opt.push(phi)
      bad.push(-phi)
    }
    println("empty_ref \{forward_array(uni, omega, false)}")
    println("uni_30 \{forward_array(uni, omega, true)}")
    println("opt_30 \{forward_array(opt, omega, true)}")
    println("bad_30 \{forward_array(bad, omega, true)}")
  })
}
