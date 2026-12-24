const $ = id => document.getElementById(id)
const num = id => Number($(id).value)
const clamp = (x, lo, hi) => Math.max(lo, Math.min(hi, x))
const W = 336, H = 240, rad = Math.PI/180
const blue = '#74dcfc', gold = '#ffb255', mint = '#5ef2a6', silver = '#cfd8e3', warn = '#ff7676', coral = '#ff8c69', dim = '#9caec3'
const screen = $('screen')
let engine, memory, scene=0, variant=0, tool=0, view=0, ticks=0, samples=0
let hold=false, repaint=true, geometry=true, chartDirty=true
let probe=[246,80], mouse=null, drag=null, curve=[], trace=[], optimum=0
let start=performance.now(), frames=0, steps=0, settling=0, ntffKey=''
const magnetic = () => scene===3 && variant>=2
const component = () => magnetic() ? 'Hz' : 'Ez'
const inline = null

async function load() {
  try {
    const bytes = inline ? Uint8Array.from(atob(inline.wasm), c=>c.charCodeAt(0))
      : await (await fetch('./engine.wasm')).arrayBuffer()
    const {instance} = await WebAssembly.instantiate(bytes,{})
    $('runtime').textContent = 'Wasm-GC'
    const offset=instance.exports.frame(0)
    if(offset<0)throw Error("frame allocation")
    memory=new Float32Array(instance.exports.memory.buffer,offset,W*H)
    return instance.exports
  } catch {
    $('runtime').textContent = 'JS'
    if (!inline) return import('./engine.js')
    const url = URL.createObjectURL(new Blob([inline.js],{type:'text/javascript'}))
    try { return await import(url) } finally { URL.revokeObjectURL(url) }
  }
}

function plane(mode) {
  const result=engine.frame(mode)
  return memory || result
}
function pressed(attr, selected){
  document.querySelectorAll('[data-'+attr+']').forEach(b=>{
    b.setAttribute('aria-pressed',Number(b.dataset[attr])===selected)
  })
}
function labels(){
  for(const [id,unit] of Object.entries({phase:'°',pitch:' Δ',wave:' Δ',index:'',target:'°',gain:' dB'})){
    $(id).parentNode.querySelector('output').value=num(id)+unit
  }
}
function chooseView(i){
  view=i
  pressed('view',i)
  calibrate()
  repaint=true
}
function moveProbe(x,y){
  probe=[clamp(x,1,W-2),clamp(y,1,H-2)]
  engine.probe(...probe)
  samples=0
  $('point').textContent=component()+'  ('+probe.join(', ')+')'
  repaint=true
}
function reset(){
  engine.setup(scene,variant,num('phase'),num('pitch'),num('wave'),num('index'))
  ticks=0
  settling=0
  moveProbe(...[[246,66],[224,66],[229,120],[234,120]][scene])
  document.querySelector('[data-view="0"]').textContent=component()
  chooseView(view)
  geometry=chartDirty=true
}
function select(i){
  scene=i
  variant=0
  hold=false
  $('gain').value=0
  pressed('scene',i)
  const names=['Phased array','PEC bend','Wave optics','Free space']
  const tags=['13 elements','28 Δ width','Line source','Polarization']
  $('source').innerHTML=names[i]+'<span>'+tags[i]+'</span>'
  for(const id of ['phase','pitch','target'])$(id).parentNode.hidden=i!==0
  $('index').parentNode.hidden=i!==2
  $('wave').parentNode.hidden=i===1
  $('variant').replaceChildren()
  const choices=[[],[],['Lens','Double slit'],['Ez point','Ez line','Hz point','Hz line']][i]
  choices.forEach((title,j)=>{
    const b=document.createElement('button')
    b.dataset.variant=j
    b.textContent=title
    b.onclick=()=>{
      variant=j
      $('index').parentNode.hidden=i!==2 || variant!==0
      pressed('variant',j)
      reset()
    }
    $('variant').append(b)
  })
  pressed('variant',0)
  $('compare').hidden=i!==0
  $('spectra').hidden=i!==1
  $('profile').hidden=i<2
  $('chartTitle').innerHTML=['Far-field pattern<span>dB · rel. empty ref</span>','Port response<span>dB / f</span>',
    'Screen intensity<span>x = 266 Δ</span>','Screen intensity<span>x = 266 Δ</span>'][i]
  labels()
  reset()
  pause(false)
}
function pause(on){
  hold=on
  $('pause').textContent=on?'Run':'Pause'
  $('state').textContent=on?'HOLD':'RUN'
}
function advance(n){
  ticks=engine.advance(n)
  steps+=n
  samples=Math.min(384,samples+n)
  repaint=true
}
function loop(now){
  if(!hold){
    const optRun=scene===0 && engine.opt_info(0)===1
    if(optRun){
      engine.opt_step(memory?24:12)
      repaint=true
    }else{
      const st=scene===0?engine.ntff_status():2
      const ntffBusy=scene===0 && (st===0 || st===1 || (st===2 && !engine.ntff_ref_ready()))
      const warm=scene===1?(ticks<2200 || settling>0):(ntffBusy || ticks<485)
      const amount=warm ? (memory?14:7) : (scene===1?5:2)
      advance(amount)
      settling=Math.max(0,settling-amount)
    }
  }
  if(scene===0){
    const st=engine.ntff_status()
    const ost=engine.opt_info(0)
    const key=[st,engine.ntff_ref_ready(),engine.ntff_info(5),engine.ntff_info(8),
      ost,engine.opt_info(1),engine.opt_info(2),
      ost===1?Math.floor(engine.opt_info(6)*25):0,
      st===0?Math.floor(engine.ntff_info(7)/24):st===1?Math.floor(engine.ntff_info(16)/12):0].join(':')
    if(key!==ntffKey){ntffKey=key;chartDirty=true}
  }
  if(repaint){
    render()
    if(scene!==0 || chartDirty)plotCurve()
    scope()
    chartDirty=false
    repaint=false
    frames++
  }
  if(now-start>=700){
    const dt=(now-start)/1000
    $('fps').textContent=Math.round(frames/dt)+' FPS'
    $('rate').textContent=(steps*W*H/1e6/dt).toFixed(1)+' Mcells/s'
    start=now
    frames=steps=0
  }
  requestAnimationFrame(loop)
}

function toolSelect(id){
  tool=id
  pressed('tool',id)
  repaint=true
}
function pointer(e){
  const rect=screen.getBoundingClientRect()
  const x=Math.floor((e.clientX-rect.left-ox)/cell)
  const y=Math.floor((e.clientY-rect.top-oy)/cell)
  mouse=[clamp(x,1,W-2),clamp(y,1,H-2)]
  repaint=true
  if(!drag)return
  if(tool===0){moveProbe(...mouse);return}
  const radius=clamp(Math.round(num('radius')),1,24)
  const index=clamp(num('ink'),1,2.5)
  const [a,b]=drag
  const n=Math.max(1,Math.ceil(Math.hypot(x-a,y-b)/Math.max(1,radius*.55)))
  for(let j=1;j<=n;j++){
    const px=Math.round(a+(x-a)*j/n), py=Math.round(b+(y-b)*j/n)
    engine.paint(px,py,radius,tool,index,$('shape').selectedIndex)
  }
  drag=mouse
  geometry=true
  chartDirty=true
  settling=1200
}
function download(blob,name){
  const a=document.createElement('a')
  a.href=URL.createObjectURL(blob)
  a.download='moonfdtd-'+name
  a.click()
  setTimeout(()=>URL.revokeObjectURL(a.href),2000)
}
function csv(rows,name){
  download(new Blob([rows.map(row=>row.join(',')).join('\n')+'\n'],{type:'text/csv'}),name+'.csv')
}
function init(api){
  engine=api
  document.querySelectorAll('[data-scene]').forEach(b=>b.onclick=()=>select(+b.dataset.scene))
  document.querySelectorAll('[data-view]').forEach(b=>b.onclick=()=>chooseView(+b.dataset.view))
  document.querySelectorAll('[data-tool]').forEach(b=>b.onclick=()=>toolSelect(+b.dataset.tool))
  document.querySelectorAll('input[type=range]').forEach(input=>input.oninput=()=>{
    labels()
    chartDirty=repaint=true
    if(input.id==='gain')calibrate()
    else if(input.id==='index')reset()
    else if(input.id==='target'){}
    else engine.tune(num('phase'),num('pitch'),num('wave'))
  })
  $('map').onchange=()=>chooseView(view)
  $('apply').onclick=()=>{
    optimum=engine.scan(num('target'))
    $('phase').value=optimum
    $('phase').oninput()
  }
  $('optimize').onclick=()=>{
    if(engine.opt_start(num('target'))===1){
      pause(false)
      chartDirty=repaint=true
    }
  }
  $('pause').onclick=()=>pause(!hold)
  $('step').onclick=()=>{pause(true);advance(1)}
  $('reset').onclick=reset
  $('fold').onclick=()=>document.querySelector('main').classList.toggle('wide')
  $('about').onclick=()=>document.querySelector('dialog').showModal()
  $('png').onclick=()=>{render();screen.toBlob(blob=>download(blob,'field.png'))}
  $('csv').onclick=()=>{plotCurve();csv(curve,'curve')}
  $('samples').onclick=()=>{scope();csv(trace,'probe')}
  document.addEventListener('keydown',event=>{
    if(event.code==='Space' && event.target===document.body){event.preventDefault();pause(!hold)}
  })
  screen.onpointerdown=e=>{
    if(!e.isPrimary)return
    screen.setPointerCapture(e.pointerId)
    drag=null
    pointer(e)
    drag=mouse
    pointer(e)
  }
  screen.onpointermove=e=>{if(e.isPrimary)pointer(e)}
  screen.onpointerup=screen.onpointercancel=screen.onlostpointercapture=()=>{drag=null}
  screen.onpointerleave=()=>{mouse=null;repaint=true}
  const observer=new ResizeObserver(()=>{geometry=chartDirty=repaint=true})
  for(const el of [screen,$('plot'),$('scope')])observer.observe(el)
  select(0)
  requestAnimationFrame(loop)
}
