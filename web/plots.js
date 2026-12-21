const db = v=>20*Math.log10(Math.max(1e-6,v))
function path(c,points,color,width=1.5){
  c.strokeStyle=color
  c.lineWidth=width
  c.beginPath()
  for(const p of points)c.lineTo(...p)
  c.stroke()
}
function polar(c,w,h){
  const phase=num('phase'),target=num('target')
  optimum=engine.scan(target)
  const radius=Math.min(w/2-22,h/2-16)
  const pt=(angle,r)=>[w/2+r*Math.cos(angle*rad),h/2-r*Math.sin(angle*rad)]
  for(let j=1;j<=4;j++){
    c.beginPath()
    c.arc(w/2,h/2,radius*j/4,0,Math.PI*2)
    c.lineWidth=1
    c.strokeStyle='#354151'
    c.stroke()
  }
  for(let a=0;a<360;a+=30){
    line(c,w/2,h/2,...pt(a,radius),'#2a3441')
    if(a%90===0 || radius>85){
      const [x,y]=pt(a,radius+11)
      text(c,(a>180?a-360:a)+'°',x,y+3,dim,'center',10)
    }
  }
  for(const j of [1,2,3])text(c,-40+10*j,w/2+2,h/2+radius*j/4,'#bbcadb','left',9)
  c.setLineDash([3,3])
  line(c,w/2,h/2,...pt(target,radius+6),'#f0f3ef')
  c.setLineDash([])
  curve=[['angle_deg','manual_dB','scan_dB']]
  for(let i=-360;i<=360;i++){
    curve.push([i/2,db(engine.beam(i/2,phase)),db(engine.beam(i/2,optimum))])
  }
  for(const i of [2,1]){
    const coords=curve.slice(1).map(row=>pt(row[0],radius*clamp(1+row[i]/40,0,1)))
    path(c,coords,i===1?blue:gold,1.45)
  }
  text(c,'0 dB',6,14)
  text(c,target+'°',w-8,14,'#eaeff4','right')
  const score=p=>Number(db(engine.beam(target,p)).toFixed(2)).toFixed(2)+' dB'
  $('score').textContent=score(phase)
  $('best').textContent=score(optimum)
  $('hand').textContent=phase+'°'
  $('auto').textContent=optimum+'°'
}
function axis(c,w,h,low,high,n,label){
  const x=i=>37+i*(w-57)/n
  const y=v=>h-23-clamp((v-low)/(high-low),0,1)*(h-38)
  for(let j=0;j<=n;j++){
    line(c,x(j),15,x(j),h-23,'#283343')
    text(c,label(j),x(j),h-6,dim,'center',10)
  }
  for(let j=0;j<=4;j++){
    const v=low+(high-low)*j/4
    line(c,37,y(v),w-20,y(v),'#283343')
    text(c,high>2?v.toFixed(0):v.toFixed(2),31,y(v)+3,dim,'right',10)
  }
  return {x,y}
}
function spectrum(c,w,h){
  const {x,y}=axis(c,w,h,-42,6,5,i=>((i+8)/360).toFixed(3))
  const age=engine.port(-1)
  $('window').textContent=age<2200?'Settling':'Rolling DFT'
  curve=[['f','S21_dB','S11_dB','steps_since_edit']]
  if(ticks<600)return
  for(let i=0;i<6;i++)curve.push([(8+i)/360,db(engine.port(i+6)),db(engine.port(i)),age])
  for(const k of [1,2]){
    const coords=curve.slice(1).map((r,i)=>[x(i),y(r[k])])
    const color=k===1?blue:gold
    path(c,coords,color)
    c.fillStyle=color
    for(const [a,b] of coords)c.fillRect(a-2,b-2,4,4)
  }
}
function profile(c,w,h){
  const values=Array.from({length:213},(_,i)=>engine.field(266,i+14,1))
  const peak=Math.max(1e-12,...values)
  const {x,y}=axis(c,w,h,0,1,4,j=>14+53*j)
  path(c,values.map((v,i)=>[x(i/53),y(v/peak)]),gold,1.6)
  curve=[['j','mean_E2','relative'],...values.map((v,i)=>[i+14,v,v/peak])]
  $('maximum').textContent='Peak '+peak.toExponential(3)+'  /  j '+(14+values.indexOf(peak))
}
function plotCurve(){
  const {c,w,h}=surface($('plot'))
  if(w<1)return
  if(scene===0)polar(c,w,h)
  else if(scene===1)spectrum(c,w,h)
  else profile(c,w,h)
}
function scope(){
  const {c,w,h}=surface($('scope'))
  const v=Array.from({length:samples},(_,i)=>engine.trace(samples-1-i))
  trace=[['step','time','i','j',component()],...v.map((a,i)=>{
    const k=ticks-samples+1+i
    return [k,k*.6,...probe,a]
  })]
  const peak=Math.max(1e-7,Math.max(...v),-Math.min(...v))
  for(let i=1;i<8;i++)line(c,i*w/8,0,i*w/8,h,'#26313f')
  for(let j=1;j<4;j++)line(c,0,j*h/4,w,j*h/4,j===2?'#475562':'#26313f')
  path(c,v.map((a,i)=>[(i+384-samples)*w/383,h*(.5-.36*a/peak)]),'#b2e38f',1.35)
  text(c,'±'+peak.toPrecision(2),5,12,'#c9dcbe','left',10)
  text(c,'384 Δt',w-6,h-5,dim,'right',10)
}
load().then(init).catch(e=>{$('error').textContent=String(e)})
