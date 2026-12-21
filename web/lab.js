const $ = id => document.getElementById(id)
const ctx = $('screen').getContext('2d')
const plot = $('trace').getContext('2d')
const buffer = document.createElement('canvas')
buffer.width = 248
buffer.height = 152
const pixels = buffer.getContext('2d')
const image = pixels.createImageData(248, 152)
const mask = new Uint8Array(248*152)
const power = new Float64Array(152)
const rad = Math.PI/180
const cyan = '#67ede1', gold = '#ffc268'
let engine, scene = 0, paused = false, pending = true, ticks = 0
let count = 0, start = performance.now(), optimum = 0
const value = id => Number($(id).value)
const inline = null

async function load() {
  try {
    const bytes = inline ? Uint8Array.from(atob(inline.wasm), c=>c.charCodeAt(0))
      : await (await fetch('./engine.wasm')).arrayBuffer()
    const {instance} = await WebAssembly.instantiate(bytes,{})
    $('runtime').textContent = 'WASM-GC'
    return instance.exports
  } catch {
    $('runtime').textContent = 'JS'
    if (!inline) return import('./engine.js')
    const url = URL.createObjectURL(new Blob([inline.js],{type:'text/javascript'}))
    try { return await import(url) } finally { URL.revokeObjectURL(url) }
  }
}

function palette(z) {
  const a = Math.min(1, Math.abs(z))
  const stops = z < 0 ? [[6,15,26],[17,68,137],[33,185,229],[179,252,251]]
    : [[6,15,26],[145,50,48],[244,122,61],[255,231,151]]
  const i = Math.min(2, Math.floor(a*3))
  return stops[i].map((v,j)=>Math.round(v+(a*3-i)*(stops[i+1][j]-v)))
}
const lut = Array.from({length:513},(_,i)=>palette(i/256-1))
const key = $('scale').getContext('2d')
for(let j=0;j<118;j++){
  key.fillStyle='rgb('+palette(j/58.5-1)+')'
  key.fillRect(j,0,1,7)
}

function path(c,points,color,width=1) {
  c.strokeStyle=color
  c.lineWidth=width
  c.beginPath()
  for(const p of points) c.lineTo(...p)
  c.stroke()
}
function label(c,s,x,y,color='#96adbb',align='center'){
  c.fillStyle=color
  c.textAlign=align
  c.font='21px monospace'
  c.fillText(s,x,y)
}
function point(a,r) {return [340+r*Math.cos(a*rad),256-r*Math.sin(a*rad)]}
function polar() {
  plot.clearRect(0,0,680,512)
  const phase = value('phase'), target = value('target')
  optimum = engine.scan(target)
  for(let r=50;r<=200;r+=50){
    plot.strokeStyle='#32444f'
    plot.lineWidth=1.5
    plot.beginPath()
    plot.arc(340,256,r,0,Math.PI*2)
    plot.stroke()
  }
  for(let a=0;a<360;a+=30) {
    path(plot,[[340,256],point(a,205)],'#314451')
    label(plot,a+'°',...point(a,235).map((v,i)=>i?v+7:v))
  }
  plot.setLineDash([7,7])
  path(plot,[[340,256],point(target,216)],'#e1edf0',2)
  plot.setLineDash([])
  for(const [lag,color] of [[optimum,gold],[phase,cyan]]){
    const points=[]
    for(let a=0;a<=360;a++)points.push(point(a,200*engine.beam(a,lag)))
    path(plot,points,color,4)
  }
  const db = p => {
    const v=engine.beam(target,p)
    return v<1e-5?'≤−100 dB':Number((20*Math.log10(v)).toFixed(2)).toFixed(2)+' dB'
  }
  $('hand').textContent=phase+'°'
  $('auto').textContent=optimum+'°'
  $('score').textContent=db(phase)
  $('best').textContent=db(optimum)
}
function profile() {
  plot.clearRect(0,0,680,512)
  const peak = Math.sqrt(Math.max(...power)) || 1e-15
  for(let j=0;j<5;j++){
    const x=72+j*137
    path(plot,[[x,42],[x,439]],'#304553',2)
    label(plot,String(j*38),x,478)
    const y=438-j*98
    path(plot,[[72,y],[620,y]],'#304553')
    label(plot,(j/4).toFixed(2),62,y+6,cyan,'right')
  }
  path(plot,Array.from(power,(p,j)=>[72+j*548/151,438-392*Math.sqrt(p)/peak]),cyan,4)
  $('rms').textContent='Peak RMS · '+peak.toFixed(5)
}
function draw(){
  let peak=0
  for(let y=0,i=0;y<152;y++) {
    for(let x=0;x<248;x++,i++) {
      const f=engine.field(x,y)
      peak=Math.max(peak,Math.abs(f))
      if(x===196)power[y]=.94*power[y]+.06*f*f
      const z=Math.max(-1,Math.min(1,f*(scene===2?16:6)))
      const rgb=lut[Math.round(256+256*z)]
      for(let c=0;c<3;c++){
        image.data[4*i+c]=mask[i]===2?174:mask[i]===1?rgb[c]+(c===0?12:c===1?40:28):rgb[c]
      }
      image.data[4*i+3]=255
    }
  }
  pixels.putImageData(image,0,0)
  ctx.drawImage(buffer,0,0,992,608)
  for(let i=16;i<992;i+=80)path(ctx,[[i,0],[i,608]],'#e0f6ff15')
  for(let i=24;i<608;i+=80)path(ctx,[[0,i],[992,i]],'#e0f6ff15')
  ctx.fillStyle='#fff'
  if(scene===0){
    for(let i=-4;i<=4;i++){
      ctx.beginPath()
      ctx.arc(178,306+4*i*value('pitch'),5,0,2*Math.PI)
      ctx.fill()
    }
  }else{
    ctx.fillRect(97,56,3,500)
    ctx.setLineDash([6,6])
    path(ctx,[[786,0],[786,608]],'#e4f5f8bc',2)
    ctx.setLineDash([])
    profile()
  }
  $('peak').textContent='max |Ez| '+peak.toFixed(3)
  $('ticks').textContent=ticks+' steps'
}
function labels() {
  for(const [id,unit] of Object.entries({phase:'°',pitch:' Δ',wave:' Δ',index:'',target:'°'})){
    const out=$(id).parentNode.querySelector('output')
    out.value=(id==='pitch'&&scene===2?4*value(id):value(id))+unit
  }
}
function configure(){
  engine.setup(scene,value('phase'),value('pitch'),value('wave'),value('index'))
  power.fill(0)
  for(let i=0;i<mask.length;i++)mask[i]=engine.tag(i%248,Math.floor(i/248))
  if(!scene)polar()
  ticks=engine.advance(paused?320:24)
  pending=false
}
function select(id){
  scene=id
  document.querySelectorAll('nav button').forEach(b=>b.setAttribute('aria-pressed',Number(b.dataset.id)===scene))
  $('challenge').hidden=scene!==0
  $('profile').hidden=scene===0
  $('phaseRow').hidden=scene!==0
  $('pitchRow').hidden=scene===1
  $('indexRow').hidden=scene!==1
  $('pitchName').textContent=scene===2?'Slit separation':'Spacing'
  $('material').textContent=['9 line emitters','Lens · dielectric','Barrier · PEC'][scene]
  $('analysis').textContent=scene?'Screen profile':'Array factor'
  $('unit').textContent=scene?'RMS · TOP TO BOTTOM':'LINEAR · |AF|'
  $('caption').textContent=scene===1?'Dielectric focus':'Interference fringes'
  $('note').textContent=scene===1?'Change the index to move the focus of the elliptical lens.':'Change the distance between the two 11-cell apertures to shift the fringes.'
  labels()
  pending=true
}
function frame(now){
  if(pending||!paused){
    if(pending)configure()
    if(!paused){
      const steps=ticks<320?16:3
      ticks=engine.advance(steps)
      count+=steps
    }
    draw()
  }
  if(now-start>=800){
    $('rate').textContent=paused?'HOLD':Math.round(count*1000/(now-start))+' STEPS / S'
    count=0
    start=now
  }
  requestAnimationFrame(frame)
}
load().then(api=>{
  engine=api
  document.querySelectorAll('nav button').forEach(b=>b.onclick=()=>select(Number(b.dataset.id)))
  document.querySelectorAll('input').forEach(el=>el.oninput=()=>{
    labels()
    if(el.id==='target')polar()
    else pending=true
  })
  $('apply').onclick=()=>{ $('phase').value=optimum; labels(); pending=true }
  $('pause').onclick=()=>{
    paused=!paused
    $('pause').textContent=paused?'▶  Run':'Ⅱ  Pause'
  }
  $('restart').onclick=()=>{pending=true}
  select(0)
  requestAnimationFrame(frame)
}).catch(err=>{ $('error').textContent=String(err) })
