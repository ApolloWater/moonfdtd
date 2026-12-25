const $ = id => document.getElementById(id)
const num = id => Number($(id).value)
const clamp = (x, lo, hi) => Math.max(lo, Math.min(hi, x))
const W = 336, H = 240, rad = Math.PI/180
const blue = '#74dcfc', gold = '#ffb255', mint = '#5ef2a6', silver = '#cfd8e3', warn = '#ff7676', coral = '#ff8c69', dim = '#9caec3'
const screen = $('screen')
let engine, memory, scene=0, variant=0, tool=0, view=0, ticks=0, samples=0
let hold=false, repaint=true, geometry=true, chartDirty=true
let probe=[246,80], mouse=null, drag=null, curve=[], trace=[], optimum=0
let start=performance.now(), frames=0, steps=0, settling=0, ntffKey='', undoStack=[], strokeLog=[], preStroke=null, activeStroke=null
const isScatter = () => scene===2 && variant>=2
const magnetic = () => (scene===3 && variant>=2) || (scene===2 && variant===3)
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
function syncOpticsUI(){
  const sc=isScatter()
  $('target').parentNode.hidden=scene!==0 && !sc
  $('target').parentNode.firstChild.textContent=sc?'Angle':'Target'
  $('index').parentNode.hidden=scene!==2 || variant===1
  $('index').parentNode.firstChild.textContent=sc?'Cylinder n':'Lens index'
  if(scene===2){
    $('source').innerHTML='Wave optics<span>'+(sc?'Oblique TFSF':'Line source')+'</span>'
    $('chartTitle').innerHTML=sc?'Bistatic RCS<span>dB · σ/λ</span>':'Screen intensity<span>x = 266 Δ</span>'
  }
}
function reset(){
  engine.setup(scene,variant,isScatter()?num('target'):num('phase'),num('pitch'),num('wave'),num('index'))
  ticks=0
  settling=0
  moveProbe(...[[246,66],[224,66],[229,120],[234,120]][scene])
  document.querySelector('[data-view="0"]').textContent=component()
  chooseView(view)
  undoStack=[];strokeLog=[];preStroke=null;activeStroke=null
  $('undo').disabled=true
  $('error').textContent=''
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
  const choices=[[],[],['Lens','Double slit','Scatter TMz','Scatter TEz'],['Ez point','Ez line','Hz point','Hz line']][i]
  choices.forEach((title,j)=>{
    const b=document.createElement('button')
    b.dataset.variant=j
    b.textContent=title
    b.onclick=()=>{
      variant=j
      syncOpticsUI()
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
  syncOpticsUI()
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
      const gst=scene===1?engine.guide_info(0):2
      const sst=isScatter()?engine.scat_status():2
      const ntffBusy=scene===0 && (st===0 || st===1 || (st===2 && !engine.ntff_ref_ready()))
      const guideBusy=scene===1 && (gst===0 || gst===1 || settling>0)
      const scatBusy=isScatter() && (sst===0 || sst===1)
      const warm=guideBusy || ntffBusy || scatBusy || ticks<485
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
  }else if(scene===1){
    const key=[engine.guide_info(0),engine.guide_info(3),Math.floor(ticks/60)].join(':')
    if(key!==ntffKey){ntffKey=key;chartDirty=true}
  }else if(isScatter()){
    const sst=engine.scat_status()
    const key=[sst,engine.scat_info(4),engine.scat_info(7),engine.scat_info(9),engine.scat_info(10),Math.floor(engine.scat_info(6)/16)].join(':')
    if(key!==ntffKey){ntffKey=key;chartDirty=true}
  }
  if(repaint){
    render()
    if((scene!==0 && !isScatter()) || chartDirty)plotCurve()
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
  const sq=$('shape').selectedIndex
  for(let j=1;j<=n;j++){
    const px=Math.round(a+(x-a)*j/n), py=Math.round(b+(y-b)*j/n)
    engine.paint(px,py,radius,tool,index,sq)
    if(activeStroke && activeStroke.pts.length<500)activeStroke.pts.push([px,py])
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
    else if(input.id==='target'){if(isScatter())reset()}
    else if(input.id==='wave' && isScatter())reset()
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
    else if((event.ctrlKey || event.metaKey) && event.key.toLowerCase()==='z'){event.preventDefault();undo()}
  })
  $('undo').onclick=undo
  $('save').onclick=()=>download(new Blob([JSON.stringify(exportSnapshot(),null,2)+'\n'],{type:'application/json'}),'experiment.json')
  $('load').onclick=()=>$('file').click()
  $('file').onchange=async e=>{
    const f=e.target.files && e.target.files[0]
    e.target.value=''
    if(!f)return
    if(f.size>2*1024*1024){$('error').textContent='Snapshot file too large (max 2 MB)';return}
    try{importSnapshot(await f.text())}catch(err){$('error').textContent='Invalid snapshot: '+err.message}
  }
  screen.onpointerdown=e=>{
    if(!e.isPrimary)return
    screen.setPointerCapture(e.pointerId)
    if(tool!==0){
      preStroke=new Float32Array(plane(3))
      activeStroke={tool,r:clamp(Math.round(num('radius')),1,24),n:clamp(num('ink'),1,2.5),sq:$('shape').selectedIndex,pts:[]}
    }
    drag=null
    pointer(e)
    drag=mouse
    pointer(e)
  }
  screen.onpointermove=e=>{if(e.isPrimary)pointer(e)}
  const endStroke=()=>{
    drag=null
    if(!preStroke || !activeStroke){preStroke=activeStroke=null;return}
    const after=plane(3),diffs=[]
    for(let y=14;y<H-14;y++)for(let x=14;x<W-14;x++){
      const k=y*W+x
      if(preStroke[k]!==after[k])diffs.push([x,y,preStroke[k]])
    }
    if(diffs.length>0){
      undoStack.push(diffs)
      if(undoStack.length>20)undoStack.shift()
      strokeLog.push(activeStroke)
      $('undo').disabled=false
    }
    preStroke=activeStroke=null
  }
  screen.onpointerup=screen.onpointercancel=screen.onlostpointercapture=endStroke
  screen.onpointerleave=()=>{mouse=null;repaint=true}
  const observer=new ResizeObserver(()=>{geometry=chartDirty=repaint=true})
  for(const el of [screen,$('plot'),$('scope')])observer.observe(el)
  select(0)
  requestAnimationFrame(loop)
}


function undo(){
  if(!undoStack.length)return
  const diffs=undoStack.pop()
  strokeLog.pop()
  for(const [x,y,oldN] of diffs)engine.set_cell(x,y,oldN)
  engine.finish_edit()
  $('undo').disabled=undoStack.length===0
  geometry=chartDirty=repaint=true
  settling=1200
}
function exportSnapshot(){
  const snap={
    schema:'moonfdtd-exp-v1',
    grid:[W,H,0.6,14],
    scene,
    variant,
    polarization:magnetic()?'TEz':'TMz',
    params:{wave:num('wave'),pitch:num('pitch'),phase:num('phase'),target:num('target'),index:num('index')},
    view,
    map:$('map').selectedIndex,
    gain:num('gain'),
    probe:[...probe],
    strokes:strokeLog.map(s=>({tool:s.tool,r:s.r,n:s.n,sq:s.sq,pts:s.pts})),
  }
  if(scene===0 && engine.opt_info(1)===1){
    snap.custom_phases_deg=Array.from({length:13},(_,j)=>engine.elem_phase(j))
  }
  return snap
}
function importSnapshot(text){
  const s=JSON.parse(text)
  if(!s || typeof s!=='object' || s.schema!=='moonfdtd-exp-v1')throw Error('unsupported schema')
  if(!Array.isArray(s.grid) || s.grid.length!==4 || s.grid[0]!==W || s.grid[1]!==H || s.grid[2]!==0.6 || s.grid[3]!==14)throw Error('grid mismatch')
  const checkInt=(v,lo,hi)=>{if(!Number.isInteger(v)||v<lo||v>hi)throw Error('invalid integer');return v}
  const checkNum=(v,lo,hi)=>{if(typeof v!=='number'||!Number.isFinite(v)||v<lo||v>hi)throw Error('invalid number');return v}
  const sc=checkInt(s.scene,0,3)
  const vMax=[0,0,3,3][sc]
  const va=checkInt(s.variant,0,vMax)
  const p=s.params||{}
  const wave=checkNum(p.wave,14,38),pitch=checkInt(p.pitch,6,16),phase=checkNum(p.phase,-180,180)
  const target=checkNum(p.target,-70,70),index=checkNum(p.index,1,2.5)
  const vw=checkInt(s.view,0,2),mp=checkInt(s.map,0,1),gn=checkNum(s.gain,-16,24)
  if(!Array.isArray(s.probe)||s.probe.length!==2)throw Error('invalid probe')
  const prx=checkInt(s.probe[0],1,W-2),pry=checkInt(s.probe[1],1,H-2)
  if(!Array.isArray(s.strokes)||s.strokes.length>2000)throw Error('invalid strokes')
  const cleanStrokes=[]
  for(const st of s.strokes){
    if(!st||typeof st!=='object')throw Error('invalid stroke')
    const t=checkInt(st.tool,1,3),r=checkInt(st.r,1,24),n=checkNum(st.n,1,2.5),sq=checkInt(st.sq,0,1)
    if(!Array.isArray(st.pts)||st.pts.length>500)throw Error('invalid points')
    const pts=st.pts.map(pt=>{
      if(!Array.isArray(pt)||pt.length!==2)throw Error('invalid point')
      return [checkInt(pt[0],14,W-15),checkInt(pt[1],14,H-15)]
    })
    cleanStrokes.push({tool:t,r,n,sq,pts})
  }
  let cphi=null
  if(s.custom_phases_deg!==undefined){
    if(!Array.isArray(s.custom_phases_deg)||s.custom_phases_deg.length!==13)throw Error('invalid custom phases')
    cphi=s.custom_phases_deg.map(v=>checkNum(v,-180,180))
  }
  $('wave').value=wave;$('pitch').value=pitch;$('phase').value=phase;$('target').value=target;$('index').value=index
  $('map').selectedIndex=mp;$('gain').value=gn
  select(sc)
  if(va!==0){
    variant=va
    syncOpticsUI()
    pressed('variant',va)
    reset()
  }
  chooseView(vw)
  moveProbe(prx,pry)
  for(const st of cleanStrokes){
    for(const [px,py] of st.pts)engine.paint(px,py,st.r,st.tool,st.n,st.sq)
    strokeLog.push(st)
  }
  if(sc===0 && cphi){
    for(let j=0;j<13;j++)engine.set_phase(j,cphi[j])
    engine.finish_edit()
  }
  $('error').textContent=''
  geometry=chartDirty=repaint=true
  return true
}
window.moonfdtdSnapshot={export:exportSnapshot,import:importSnapshot}
