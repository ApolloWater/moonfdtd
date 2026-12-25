// The field texture and material overlay have different update rates.
const texture=document.createElement('canvas'), overlay=document.createElement('canvas')
texture.width=W
texture.height=H
const raster=texture.getContext('2d')
const image=raster.createImageData(W,H)
const pixels=new Uint32Array(image.data.buffer)
const lut=new Uint32Array(2049)
let cell=1,ox=0,oy=0,limit=1

function surface(canvas){
  const {width:w,height:h}=canvas.getBoundingClientRect()
  const dpr=window.devicePixelRatio||1
  const width=Math.max(1,Math.round(w*dpr)),height=Math.max(1,Math.round(h*dpr))
  if(canvas.width!==width || canvas.height!==height){
    canvas.width=width
    canvas.height=height
    if(canvas===screen)geometry=true
  }
  const c=canvas.getContext('2d')
  c.setTransform(dpr,0,0,dpr,0,0)
  c.clearRect(0,0,w,h)
  return {c,w,h}
}
function line(c,x,y,u,v,color,width=1){
  c.beginPath();c.strokeStyle=color;c.lineWidth=width
  c.moveTo(x,y);c.lineTo(u,v);c.stroke()
}
function text(c,s,x,y,color=dim,align='left',size=11){
  c.font=size+'px Consolas, monospace'
  c.textAlign=align;c.fillStyle=color;c.fillText(s,x,y)
}
function calibrate(){
  const bright=$('map').selectedIndex===1
  const field=[.132,.22,variant===0?.32:variant>=2?1.05:.15,variant%2?.2:.106][scene]
  limit=(view===0?field:field*field*(view===1?.62:.95))*10**(-num('gain')/20)
  const stops=view===0?(bright?
    ['9ff9ec','20c4c6','096279','102633','0b1017','3d251b','ab551c','ffb337','fff0ac']:
    ['c2edff','55b7ff','2868cd','193763','0b1017','612325','c33829','ff7444','ffdeb0']):
    (bright?['0a0b11','26124a','802563','d4463b','fa9c21','fff9ae']:
    ['090d15','201546','592270','ad345e','eb6242','fdac47','fcfcb4'])
  const rgb=stops.map(s=>s.match(/../g).map(t=>parseInt(t,16)))
  for(let i=0;i<=2048;i++){
    const p=(rgb.length-1)*i/2048,j=Math.min(rgb.length-2,Math.floor(p))
    const [r,g,b]=rgb[j].map((a,q)=>Math.round(a+(p-j)*(rgb[j+1][q]-a)))
    lut[i]=(255<<24)|(b<<16)|(g<<8)|r
  }
}
function materials(w,h,dpr){
  const mask=plane(3)
  overlay.width=screen.width
  overlay.height=screen.height
  const c=overlay.getContext('2d')
  c.setTransform(dpr,0,0,dpr,0,0)
  c.save()
  c.translate(ox,oy)
  c.scale(cell,cell)
  c.lineWidth=1/cell
  const pattern=document.createElement('canvas')
  pattern.width=pattern.height=8
  const ink=pattern.getContext('2d')
  ink.fillStyle='#343c47';ink.fillRect(0,0,8,8)
  line(ink,0,8,8,0,'#98a6b9',1.3)
  const hatch=c.createPattern(pattern,'repeat')
  hatch.setTransform(new DOMMatrix().scale(1/cell))
  const edges=new Path2D(), metal=new Path2D(), glass=new Path2D()
  for(let y=1;y<H-1;y++)for(let x=1;x<W-1;x++){
    const k=y*W+x, n=mask[k]
    if(n===1)continue
    ;(n===0?metal:glass).rect(x,y,1,1)
    if(mask[k-1]!==n){edges.moveTo(x,y);edges.lineTo(x,y+1)}
    if(mask[k+1]!==n){edges.moveTo(x+1,y);edges.lineTo(x+1,y+1)}
    if(mask[k-W]!==n){edges.moveTo(x,y);edges.lineTo(x+1,y)}
    if(mask[k+W]!==n){edges.moveTo(x,y+1);edges.lineTo(x+1,y+1)}
  }
  c.fillStyle=hatch;c.fill(metal)
  c.fillStyle='#5bf5dd23';c.fill(glass)
  c.strokeStyle='#caf7f0c9';c.stroke(edges)
  c.restore()
  for(let i=20;i<W-14;i+=20){
    const x=ox+i*cell
    line(c,x,oy+14*cell,x,oy+(H-14)*cell,'#c3dcff13')
    if(i%40===0 && w>600)text(c,i,x,oy+(H-14)*cell+15,dim,'center',10)
  }
  for(let i=20;i<H-14;i+=20){
    const y=oy+i*cell
    line(c,ox+14*cell,y,ox+(W-14)*cell,y,'#c3dcff13')
    if(i%40===0 && w>600)text(c,i,ox+14*cell-8,y+3,dim,'right',10)
  }
  c.setLineDash([5,5]);c.strokeStyle='#aabed06e'
  c.strokeRect(ox+14*cell,oy+14*cell,(W-28)*cell,(H-28)*cell)
  c.setLineDash([])
  geometry=false
}
function marker(c,x,y,name,color){
  const a=ox+(x+.5)*cell,b=oy+(y+.5)*cell
  c.fillStyle='#101319bf'
  c.fillRect(a+10,b-22,30,16)
  text(c,name,a+15,b-10,color)
  for(const width of [3,1]){
    const stroke=width===1?color:'#0b1019'
    line(c,a-14,b,a+14,b,stroke,width)
    line(c,a,b-14,a,b+14,stroke,width)
    c.strokeStyle=stroke;c.beginPath();c.arc(a,b,8,0,2*Math.PI);c.stroke()
  }
}
function key(c,w,h){
  const broad=w>600, len=broad?174:104
  const x=w-len-28,y=h-30
  c.fillStyle='#0a0e15e6';c.fillRect(x-22,y-19,len+44,48)
  for(let j=0;j<len;j++){
    const u=lut[Math.round(j*2048/(len-1))]
    c.fillStyle='rgb('+(u&255)+','+((u>>8)&255)+','+((u>>16)&255)+')'
    c.fillRect(x+j,y,1,7)
  }
  for(let i=0;i<3;i++){
    const v=(view===0?i-1:i/2)*limit
    text(c,v===0?'0':v.toPrecision(2),x+i*len/2,y+21,'#d7dfea','center',10)
  }
  text(c,[component(),'Mean |E|²','Energy density'][view]+' / a.u.',x,y-6,'#dce6f1')
  const a=20,b=h-16,d=cell*20
  line(c,a,b,a+d,b,'white',1.5)
  for(const i of [a,a+d])line(c,i,b-4,i,b+3,'white')
  text(c,'20 Δ',a,b-9,'#edf5ff')
}
function render(){
  const {c,w,h}=surface(screen)
  const top=w<660?$('viewer').querySelector('.tools').offsetHeight:0
  cell=Math.min(w/W,(h-top)/H)
  ox=(w-W*cell)/2
  oy=top+(h-top-H*cell)/2
  if(geometry)materials(w,h,devicePixelRatio||1)
  const data=plane(view)
  const offset=view===0?1024:0, scale=(2048-offset)/limit
  for(let i=0;i<data.length;i++)pixels[i]=lut[clamp(Math.round(offset+scale*data[i]),0,2048)]
  raster.putImageData(image,0,0)
  c.drawImage(texture,ox,oy,cell*W,cell*H)
  c.drawImage(overlay,0,0,w,h)
  if(scene===0){
    const st=engine.ntff_status()
    const cl=engine.ntff_info(12),cr=engine.ntff_info(13),cb=engine.ntff_info(14),ct=engine.ntff_info(15)
    const badRim=st===3,badTx=st===4
    c.save()
    c.setLineDash([5,4])
    c.lineWidth=badRim?1.6:1.1
    c.strokeStyle=badRim?'#ff6b6be6':badTx?'#ff6b6ba8':'#4fd8c499'
    c.strokeRect(ox+cl*cell,oy+cb*cell,(cr-cl+1)*cell,(ct-cb+1)*cell)
    c.restore()
    if(w>660){
      const label=badRim?'NTFF INVALID · rim crossed':badTx?'NTFF INVALID · TX occluded':'NTFF contour'
      text(c,label,ox+(cr-1)*cell,oy+(cb+2)*cell+8,badRim||badTx?warn:'#72e4c9','right')
    }
    const custom=engine.opt_info(1)===1
    const a=ox+64.5*cell
    for(let j=-6;j<=6;j++){
      const sy=120+j*num('pitch')
      const b=oy+(sy+.5)*cell
      const blocked=badTx && engine.field(64,sy,3)!==1
      c.fillStyle=blocked?'#ff6b6b':(custom?mint:'#ffdd91');c.strokeStyle='#100e09'
      c.beginPath();c.arc(a,b,Math.max(2,1.3*cell),0,2*Math.PI);c.fill();c.stroke()
    }
    if(w>600)text(c,custom?'TX ×13 · 13φ opt':'TX ×13',a-16,oy+(120-6*num('pitch'))*cell-14,badTx?warn:(custom?mint:gold))
  } else if(isScatter()){
    const st=engine.scat_status()
    const cl=engine.scat_info(12),cr=engine.scat_info(13),cb=engine.scat_info(14),ct=engine.scat_info(15)
    const tl=engine.scat_info(16),tr=engine.scat_info(17),tb=engine.scat_info(18),tt=engine.scat_info(19)
    const ang=engine.scat_info(10),badRim=st===3,badTf=st===4
    c.save()
    c.setLineDash([5,4])
    c.lineWidth=badRim?1.6:1.1
    c.strokeStyle=badRim?'#ff6b6be6':'#4fd8c499'
    c.strokeRect(ox+cl*cell,oy+cb*cell,(cr-cl+1)*cell,(ct-cb+1)*cell)
    c.lineWidth=badTf?1.6:1.2
    c.strokeStyle=badTf?'#ff6b6be6':'#ffb255b8'
    c.strokeRect(ox+tl*cell,oy+tb*cell,(tr-tl+1)*cell,(tt-tb+1)*cell)
    c.restore()
    const th=-(ang*rad),ax=ox+(tl-14)*cell,ay=oy+120*cell-Math.sin(th)*18*cell
    const bx=ax+Math.cos(th)*26*cell,by=ay+Math.sin(th)*26*cell
    line(c,ax,ay,bx,by,badTf?warn:gold,1.8)
    const hx=Math.cos(th),hy=Math.sin(th)
    line(c,bx,by,bx-5*hx-3*hy,by-5*hy+3*hx,badTf?warn:gold,1.8)
    line(c,bx,by,bx-5*hx+3*hy,by-5*hy-3*hx,badTf?warn:gold,1.8)
    if(w>660){
      text(c,badRim?'NTFF INVALID · rim crossed':'Scattered-field NTFF',ox+(cr-1)*cell,oy+(cb+2)*cell+8,badRim?warn:'#72e4c9','right')
      text(c,badTf?'TFSF INVALID · boundary crossed':'TFSF · θ = '+(ang>=0?'+':'')+ang.toFixed(0)+'°',ox+(tl+2)*cell,oy+(tb+2)*cell+8,badTf?warn:gold,'left')
    }
  } else if(scene===3 && variant%2===0)marker(c,86,120,'TX',gold)
  else {
    const lineX=ox+(scene===1?32.5:38.5)*cell
    const a=scene===1?161:22,b=scene===1?188:219
    line(c,lineX,oy+a*cell,lineX,oy+b*cell,gold,2)
    if(scene===1){
      const pCol=engine.guide_info(0)===3?warn:gold
      line(c,ox+76.5*cell,oy+161*cell,ox+76.5*cell,oy+188*cell,pCol,2.2)
      line(c,ox+274.5*cell,oy+53*cell,ox+274.5*cell,oy+80*cell,pCol,2.2)
      text(c,'IN',ox+79*cell,oy+158*cell,pCol,'left',10)
      text(c,'OUT',ox+277*cell,oy+50*cell,pCol,'left',10)
    }
  }
  if(scene>=2 && !isScatter()){
    c.setLineDash([4,4]);line(c,ox+266*cell,oy+14*cell,ox+266*cell,oy+226*cell,'#f8fafbc0')
    c.setLineDash([])
  }
  marker(c,...probe,'P1','#d3ff93')
  if(mouse && tool){
    const x=ox+(mouse[0]+.5)*cell,y=oy+(mouse[1]+.5)*cell,r=cell*clamp(num('radius'),1,24)
    c.strokeStyle='#fff';c.lineWidth=1
    c.beginPath()
    if($('shape').selectedIndex)c.rect(x-r,y-r,2*r,2*r)
    else c.arc(x,y,r,0,2*Math.PI)
    c.stroke()
  }
  if(w>660)text(c,'CPML 14 Δ',ox+(W-14)*cell-4,oy+14*cell-9,dim,'right')
  key(c,w,h)
  const [x,y]=mouse||probe
  const local=i=>engine.field(x,y,i)
  $('clock').textContent='Step '+ticks+'  /  t '+(ticks*.6).toFixed(1)
  $('coord').textContent='(i,j) '+x+', '+y
  $('medium').textContent=local(3)===0?'PEC':'n '+local(3).toFixed(2)
  $('instant').textContent=component()+' '+local(0).toExponential(3)
  $('density').textContent='u '+local(2).toExponential(2)
  $('flux').textContent='S ('+local(4).toExponential(1)+', '+local(5).toExponential(1)+')'
}
