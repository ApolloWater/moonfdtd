const db = v=>20*Math.log10(Math.max(1e-6,v))
function path(c,points,color,width=1.5){
  c.strokeStyle=color
  c.lineWidth=width
  c.beginPath()
  for(const p of points)c.lineTo(...p)
  c.stroke()
}
function findPeaks(angles,values){
  const idx=[]
  let maxV=-1e9
  for(let i=0;i<angles.length;i++){
    if(angles[i]>=-90 && angles[i]<=90 && values[i]!==null && values[i]>maxV)maxV=values[i]
  }
  if(maxV<-15)return []
  const cands=[]
  for(let i=1;i<angles.length-1;i++){
    const a=angles[i],v=values[i]
    if(a<-90 || a>90 || v===null || v<maxV-3 || v<-15)continue
    if(v>=values[i-1] && v>=values[i+1])cands.push([a,v])
  }
  cands.sort((p,q)=>q[1]-p[1])
  for(const [a] of cands){
    if(idx.every(p=>Math.abs(p-a)>=8))idx.push(a)
  }
  idx.sort((a,b)=>a-b)
  return idx.slice(0,3)
}
function polar(c,w,h){
  const phase=num('phase'),pitch=num('pitch'),wave=num('wave'),target=num('target')
  optimum=engine.scan(target)
  const st=engine.ntff_status()
  const refReady=engine.ntff_ref_ready()===1
  const liveReady=st===2
  const refPeak=engine.ntff_info(1)
  const valid=liveReady && refReady && refPeak>0
  const optState=engine.opt_info(0)
  const custom=engine.opt_info(1)===1
  const beforeReady=engine.opt_info(2)===1 && refPeak>0
  const optTarget=engine.opt_info(4)
  const predGain=engine.opt_info(5)
  const optProg=engine.opt_info(6)
  const drift=engine.ntff_info(2),fluxDrift=engine.ntff_info(3)
  const winCount=engine.ntff_info(5),winLen=engine.ntff_info(6),waitLeft=engine.ntff_info(7)
  const readyTick=engine.ntff_info(8),refTick=engine.ntff_info(9),hasObs=engine.ntff_info(10)===1
  const winStep=engine.ntff_info(16),waitTotal=Math.max(1,engine.ntff_info(17))
  const optBtn=$('optimize')
  if(optState===1){
    optBtn.textContent='Optimizing '+Math.round(optProg*100)+'%'
    optBtn.disabled=true
  }else if(st===3 || st===4){
    optBtn.textContent='Optimize full-wave'
    optBtn.disabled=true
  }else{
    optBtn.textContent='Optimize full-wave'
    optBtn.disabled=false
  }
  const radius=Math.min(w/2-26,h/2-19)
  const pt=(angle,r)=>[w/2+r*Math.cos(angle*rad),h/2-r*Math.sin(angle*rad)]
  const toR=d=>radius*clamp((d+40)/50,0,1)
  for(const lv of [-30,-20,-10,0,10]){
    c.beginPath()
    c.arc(w/2,h/2,toR(lv),0,Math.PI*2)
    c.lineWidth=lv===0?1.2:1
    c.strokeStyle=lv===0?'#55687d':'#2f3a48'
    c.stroke()
  }
  for(let a=0;a<360;a+=30){
    line(c,w/2,h/2,...pt(a,radius),'#27313d')
    if(a%90===0 || radius>80){
      const [x,y]=pt(a,radius+11)
      text(c,(a>180?a-360:a)+'°',x,y+3,dim,'center',10)
    }
  }
  for(const lv of [-20,0,10])text(c,(lv>0?'+':'')+lv,w/2+2,h/2+toR(lv)-2,'#bbcadb','left',8)
  c.setLineDash([3,3])
  line(c,w/2,h/2,...pt(target,radius+5),'#f0f3ef')
  c.setLineDash([])
  const phiDeg=Array.from({length:13},(_,j)=>engine.elem_phase(j))
  const header=['angle_deg','ideal_manual_dB','ideal_scan_dB','ref_ntff_dB','live_ntff_dB',
    'ref_ntff_raw','live_ntff_raw','ref_peak_raw','ntff_status','ntff_valid','ref_ready',
    'has_obstacle','phase_deg','scan_phase_deg','pitch_cells','wavelength_cells',
    'target_deg','live_step','ref_step','window_steps','phasor_drift','flux_drift',
    'before_opt_dB','before_opt_raw','opt_active','before_ready','opt_pred_gain_dB',
    'opt_target_deg',...phiDeg.map((_,j)=>'phi'+j+'_deg')]
  curve=[header]
  const angles=[],idealM=[],idealS=[],refDbs=[],liveDbs=[],beforeDbs=[]
  for(let deg=-180;deg<=180;deg++){
    const mDb=db(custom?engine.beam_custom(deg):engine.beam(deg,phase))
    const sDb=db(engine.beam(deg,optimum))
    const refRaw=refReady?engine.ntff_ref(deg):0
    const liveRaw=liveReady?engine.ntff_live(deg):0
    const befRaw=beforeReady?engine.ntff_before(deg):0
    const rDb=(refReady && refPeak>0)?db(refRaw/refPeak):null
    const lDb=(valid && refPeak>0)?db(liveRaw/refPeak):null
    const bDb=beforeReady?db(befRaw/refPeak):null
    angles.push(deg);idealM.push(mDb);idealS.push(sDb);refDbs.push(rDb);liveDbs.push(lDb);beforeDbs.push(bDb)
    curve.push([deg,mDb,sDb,rDb===null?'':rDb,lDb===null?'':lDb,
      refReady?refRaw:'',liveReady?liveRaw:'',refPeak>0?refPeak:'',
      st,valid?1:0,refReady?1:0,hasObs?1:0,phase,optimum,pitch,wave,target,
      readyTick,refTick,winLen,drift,fluxDrift,
      bDb===null?'':bDb,beforeReady?befRaw:'',custom?1:0,beforeReady?1:0,predGain,optTarget,
      ...phiDeg])
  }
  c.save()
  c.setLineDash([4,3])
  path(c,angles.map((a,i)=>pt(a,toR(idealS[i]))),'#ffb25599',1.15)
  path(c,angles.map((a,i)=>pt(a,toR(idealM[i]))),'#74dcfcb8',1.3)
  c.restore()
  if(refReady)path(c,angles.map((a,i)=>pt(a,toR(refDbs[i]))),'#cfd8e3cc',1.35)
  const ti=Math.round(clamp(target,-180,180))+180
  if(beforeReady){
    c.save()
    c.setLineDash([2,2])
    path(c,angles.map((a,i)=>pt(a,toR(beforeDbs[i]))),'#ff8c69d9',1.45)
    c.restore()
    const [bx,by]=pt(target,toR(beforeDbs[ti]))
    c.strokeStyle=coral;c.lineWidth=1.4
    c.beginPath();c.arc(bx,by,3.2,0,Math.PI*2);c.stroke()
    if(valid){
      const [tx,ty]=pt(target,toR(liveDbs[ti]))
      line(c,bx,by,tx,ty,mint,2.2)
    }
  }
  if(valid){
    path(c,angles.map((a,i)=>pt(a,toR(liveDbs[i]))),mint,1.95)
    const [tx,ty]=pt(target,toR(liveDbs[ti]))
    c.fillStyle=mint;c.strokeStyle='#0c0e12';c.lineWidth=1.2
    c.beginPath();c.arc(tx,ty,3.5,0,Math.PI*2);c.fill();c.stroke()
  }
  const fmt=v=>v.toFixed(2)+' dB'
  const fmtDelta=v=>(v>=0?'+':'')+v.toFixed(2)+' dB'
  text(c,target+'°',w-6,13,'#eaeff4','right',10)
  let badge='Valid',badgeColor=mint
  if(optState===1){
    badge='Adjoint '+Math.round(optProg*100)+'%'
    badgeColor=mint
  }else if(st===0){
    badge='Settling '+Math.round(100*(waitTotal-waitLeft)/waitTotal)+'%'
    badgeColor=gold
  }else if(st===1){
    badge='Sampling W'+(winCount+1)
    badgeColor=gold
  }else if(st===3){badge='Rim invalid';badgeColor=warn}
  else if(st===4){badge='TX occluded';badgeColor=warn}
  else if(st===5){badge='Low signal';badgeColor=warn}
  else if(st===6){badge='Unconverged';badgeColor=warn}
  else if(!refReady){badge='Ref pending';badgeColor=gold}
  if(!valid || optState===1)text(c,badge,6,13,badgeColor,'left',10)
  else text(c,'+10 dB',6,13,dim,'left',10)
  $('score').textContent=fmt(db(custom?engine.beam_custom(target):engine.beam(target,phase)))
  $('best').textContent=fmt(db(engine.beam(target,optimum)))
  $('hand').textContent=custom?'13φ opt':phase+'°'
  $('auto').textContent=optimum+'°'
  $('refState').textContent=refReady?'@'+refTick:'wait'
  $('refScore').textContent=refReady?fmt(refDbs[ti]):'—'
  $('ntffState').textContent=valid?'@'+readyTick:badge
  $('ntffState').className=valid?'mint':(st>=3? 'warn' : (optState===1?'mint':'amber'))
  $('liveScore').textContent=valid?fmt(liveDbs[ti]):'—'
  if(optState===1){
    $('ntffNote').textContent='Adjoint reciprocity solve '+Math.round(optProg*100)+'% for '+optTarget+'°…'
    $('ntffNote').className='mint'
  }else if(optState===3){
    $('ntffNote').textContent='Optimize failed: no physical coupling to '+optTarget+'°'
    $('ntffNote').className='warn'
  }else if(valid && beforeReady){
    const peaks=findPeaks(angles,liveDbs)
    const pkTxt=peaks.length?peaks.map(a=>a+'°').join(','):'none'
    $('ntffNote').textContent='Opt '+fmtDelta(liveDbs[ti]-beforeDbs[ti])+' (was '+beforeDbs[ti].toFixed(2)+') · peak '+pkTxt
    $('ntffNote').className='mint'
  }else if(!valid && custom){
    $('ntffNote').textContent='13φ opt applied (pred '+fmtDelta(predGain)+') · verifying NTFF…'
    $('ntffNote').className='mint'
  }else if(valid){
    const peaks=findPeaks(angles,liveDbs)
    const pkTxt=peaks.length?peaks.map(a=>a+'°').join(','):'none'
    const dT=liveDbs[ti]-refDbs[ti]
    $('ntffNote').textContent='Peak '+pkTxt+' · Δ '+fmtDelta(dT)+' · drift '+(drift*100).toFixed(2)+'%'
    $('ntffNote').className=''
  }else if(st===3){
    $('ntffNote').textContent='Blocked: clear material outside inner contour rim'
    $('ntffNote').className='warn'
  }else if(st===4){
    $('ntffNote').textContent='Blocked: clear material covering TX source cells'
    $('ntffNote').className='warn'
  }else if(st===5){
    $('ntffNote').textContent='Blocked: weak far-field or non-positive outward flux'
    $('ntffNote').className='warn'
  }else if(st===6){
    $('ntffNote').textContent='Blocked: unconverged (drift '+(drift*100).toFixed(1)+'%)'
    $('ntffNote').className='warn'
  }else if(st===1){
    const pct=winLen>0?Math.round(100*winStep/winLen):0
    $('ntffNote').textContent='Contour '+winLen+'Δt win · W'+(winCount+1)+' '+pct+'%'+(refReady?'':' · ref pending')
    $('ntffNote').className=''
  }else{
    $('ntffNote').textContent=(hasObs?'Obstacle detected · ':'Empty path · ')+'clearing transient '+waitLeft+'Δt'
    $('ntffNote').className=''
  }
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
  const st=engine.guide_info(0)
  const age=engine.port(-1)
  const fc2=engine.guide_info(6)
  const fc2Pos=(fc2*360)-8
  if(fc2Pos>0 && fc2Pos<5){
    c.save()
    c.setLineDash([3,3])
    line(c,x(fc2Pos),15,x(fc2Pos),h-23,'#7890a8aa',1)
    c.restore()
    text(c,'2-mode',x(fc2Pos)-3,24,'#9eb4cb','right',9)
  }
  let label='Settling',cls='amber'
  if(st===1){label='Sampling';cls='amber'}
  else if(st===2){label='Converged';cls='mint'}
  else if(st===3){label='Port invalid';cls='warn'}
  else if(st===4){label='Low signal';cls='warn'}
  else if(st===5){label='Unconverged';cls='warn'}
  $('window').textContent=label
  $('window').className=cls
  const valid=st!==3 && st!==4 && ticks>=600
  curve=[['f','S21_dB','S11_dB','S21_mag','S11_mag','S21_m2_mag','S11_m2_mag','power_sum','propagating_modes','guide_status','guide_valid','drift','steps_since_edit']]
  const drift=engine.guide_info(1)
  if(st===3){
    $('guideNote').textContent='Blocked: keep IN/OUT port planes & walls clear'
    $('guideNote').className='warn'
    return
  }
  if(!valid){
    $('guideNote').textContent='Modal DFT · 2-plane wave splitting · '+Math.min(100,Math.round(age/6))+'% win'
    $('guideNote').className=''
    return
  }
  let pMin=99,pMax=0
  for(let i=0;i<6;i++){
    const f=(8+i)/360
    const s11=engine.port(i),s21=engine.port(i+6)
    const r2=engine.guide_info(40+i),t2=engine.guide_info(30+i)
    const ps=engine.guide_info(10+i)
    if(ps>0){pMin=Math.min(pMin,ps);pMax=Math.max(pMax,ps)}
    const modes=f>fc2?2:1
    curve.push([f,db(s21),db(s11),s21,s11,t2,r2,ps,modes,st,st===2?1:0,drift,age])
  }
  for(const k of [1,2]){
    const coords=curve.slice(1).map((r,i)=>[x(i),y(r[k])])
    const color=k===1?blue:gold
    path(c,coords,color)
    c.fillStyle=color
    for(const [a,b] of coords)c.fillRect(a-2,b-2,4,4)
  }
  for(let i=0;i<6;i++){
    const m2=engine.guide_info(20+i)
    if(m2>1e-4){
      const px=x(i),py=y(db(m2))
      line(c,px,y(-42),px,py,'#5ef2a677',1.4)
      c.fillStyle=mint
      c.beginPath();c.arc(px,py,3,0,Math.PI*2);c.fill()
    }
  }
  const pTxt=pMax>0?'Σ|S|² '+pMin.toFixed(3)+'–'+pMax.toFixed(3):'Modal DFT'
  $('guideNote').textContent=pTxt+' · f_c2 '+fc2.toFixed(4)
  $('guideNote').className=st===2?'':'dim'
}
function profile(c,w,h){
  const values=Array.from({length:213},(_,i)=>engine.field(266,i+14,1))
  const peak=Math.max(1e-12,...values)
  const {x,y}=axis(c,w,h,0,1,4,j=>14+53*j)
  path(c,values.map((v,i)=>[x(i/53),y(v/peak)]),gold,1.6)
  curve=[['j','mean_E2','relative'],...values.map((v,i)=>[i+14,v,v/peak])]
  $('maximum').textContent='Peak '+peak.toExponential(3)+'  /  j '+(14+values.indexOf(peak))
}
function besselJY(maxM,x){
  const M=maxM+Math.max(40,Math.floor(2*x)+30)
  const j=new Float64Array(M+2)
  j[M]=1
  for(let m=M;m>0;m--)j[m-1]=(2*m/x)*j[m]-j[m+1]
  let norm=j[0]
  for(let k=1;k<=Math.floor(M/2);k++)norm+=2*j[2*k]
  const J=new Float64Array(maxM+1)
  for(let m=0;m<=maxM;m++)J[m]=j[m]/norm
  const gamma=0.577215664901532860606512090082402431
  const c=Math.log(0.5*x)+gamma
  let sy0=0,sy1=0
  for(let k=1;k<=Math.floor(M/2);k++)sy0+=((k%2?-1:1)*j[2*k]/norm)/k
  for(let k=1;k<=Math.floor((M-1)/2);k++)sy1+=((k%2?-1:1)*(2*k+1)/(k*(k+1)))*j[2*k+1]/norm
  const Y=new Float64Array(maxM+1)
  Y[0]=(2/Math.PI)*(c*J[0]-2*sy0)
  if(maxM>=1)Y[1]=(2/Math.PI)*((c-1)*J[1]-J[0]/x-sy1)
  for(let m=1;m<maxM;m++)Y[m+1]=(2*m/x)*Y[m]-Y[m-1]
  return {J,Y}
}
function mieSqrtRcs(wave,radius,nIndex,incDeg,isTE){
  const k0=2*Math.PI/wave,x=k0*radius,M=Math.floor(x)+18
  const {J:J0,Y:Y0}=besselJY(M+1,x)
  const {J:J1}=besselJY(M+1,k0*nIndex*radius)
  const dZ=(Z,m)=>m===0?-Z[1]:0.5*(Z[m-1]-Z[m+1])
  const eta=isTE?1/nIndex:nIndex
  const ar=new Float64Array(M+1),ai=new Float64Array(M+1)
  for(let m=0;m<=M;m++){
    const j0=J0[m],y0=Y0[m],dj0=dZ(J0,m),dy0=dZ(Y0,m),j1=J1[m],dj1=dZ(J1,m)
    const nr=-(eta*j0*dj1-dj0*j1)
    const dr=eta*j0*dj1-dj0*j1
    const di=eta*y0*dj1-dy0*j1
    const den=dr*dr+di*di
    ar[m]=nr*dr/den
    ai[m]=-nr*di/den
  }
  const scale=Math.sqrt(2/Math.PI),out=new Float64Array(361)
  for(let i=0;i<361;i++){
    const dphi=(i-180-incDeg)*rad
    let sr=ar[0],si=ai[0]
    for(let m=1;m<=M;m++){
      const cm=2*Math.cos(m*dphi)
      sr+=ar[m]*cm;si+=ai[m]*cm
    }
    out[i]=scale*Math.hypot(sr,si)
  }
  return out
}
function scatterPolar(c,w,h){
  const st=engine.scat_status()
  const ready=st===2
  const incDeg=engine.scat_info(10),nIdx=engine.scat_info(11)
  const custom=engine.scat_info(9)===1
  const wave=num('wave'),isTE=variant===3
  const cx=w/2,cy=h/2,R=Math.min(w,h)/2-24
  const lo=-40,hi=10
  const toR=v=>clamp((v-lo)/(hi-lo),0,1)*R
  const pt=(deg,r)=>{const a=deg*rad;return [cx+r*Math.cos(a),cy-r*Math.sin(a)]}
  for(const g of [-30,-20,-10,0,10]){
    const r=toR(g)
    c.strokeStyle='#2a3545';c.lineWidth=1
    c.beginPath();c.arc(cx,cy,r,0,2*Math.PI);c.stroke()
    if(g===0||g===-20||g===10)text(c,(g>0?'+':'')+g,cx+4,cy-r+10,dim,'left',9)
  }
  for(let d=0;d<360;d+=30){
    const [x,y]=pt(d,R)
    line(c,cx,cy,x,y,'#283343',1)
  }
  for(const d of [0,90,-90,180]){
    const [x,y]=pt(d,R+11)
    text(c,d+'°',x,y+3,dim,'center',9)
  }
  // Incident wave direction ray
  c.save();c.setLineDash([4,3])
  line(c,cx,cy,...pt(incDeg,R),'#ffb255aa',1.2)
  c.restore()
  const showMie=!custom && nIdx>1
  const mie=showMie?mieSqrtRcs(wave,16,nIdx,incDeg,isTE):null
  const live=ready?Array.from({length:361},(_,i)=>engine.scat_rcs(i-180)):null
  curve=[['angle_deg','mie_sqrt_rcs','mie_dB','live_sqrt_rcs','live_dB','scat_status','custom_geom','inc_deg','wavelength','cyl_index','drift','ready_step']]
  const drift=engine.scat_info(8),readyStep=engine.scat_info(4)
  let errNum=0,errDen=0
  for(let i=0;i<361;i++){
    const a=i-180,mv=mie?mie[i]:null,lv=live?live[i]:null
    if(mv!==null && lv!==null){errNum+=(lv-mv)*(lv-mv);errDen+=mv*mv}
    curve.push([a,mv===null?'':mv,mv===null?'':db(mv),lv===null?'':lv,lv===null?'':db(lv),st,custom?1:0,incDeg,wave,nIdx,drift,readyStep])
  }
  if(mie){
    c.save();c.setLineDash([4,3])
    path(c,Array.from({length:361},(_,i)=>pt(i-180,toR(db(mie[i])))),'#74dcfccc',1.35)
    c.restore()
  }
  if(live){
    path(c,Array.from({length:361},(_,i)=>pt(i-180,toR(db(live[i])))),mint,1.65)
  }
  const peak=engine.scat_info(1),fwd=engine.scat_info(2),back=engine.scat_info(3)
  if(st===3){$('maximum').textContent='Rim invalid · clear NTFF contour';$('maximum').className='warn'}
  else if(st===4){$('maximum').textContent='TFSF invalid · clear box boundary';$('maximum').className='warn'}
  else if(st===5){$('maximum').textContent='Unconverged · drift '+(drift*100).toFixed(1)+'%';$('maximum').className='warn'}
  else if(ready){
    $('maximum').className=''
    if(nIdx<=1 && !custom)$('maximum').textContent='Vacuum silent · peak '+db(peak).toFixed(1)+' dB'
    else{
      const mTxt=mie && errDen>0?' · Mie L2 '+(100*Math.sqrt(errNum/errDen)).toFixed(1)+'%':''
      $('maximum').textContent='Fwd '+db(fwd).toFixed(1)+' / Back '+db(back).toFixed(1)+' dB'+mTxt
    }
  }else{
    $('maximum').className=''
    const lbl=st===1?'Sampling ':'Settling '
    $('maximum').textContent=lbl+'· TFSF θ='+(incDeg>=0?'+':'')+incDeg.toFixed(0)+'° · Mie dashed'
  }
}
function plotCurve(){
  const {c,w,h}=surface($('plot'))
  if(w<1)return
  if(scene===0)polar(c,w,h)
  else if(scene===1)spectrum(c,w,h)
  else if(isScatter())scatterPolar(c,w,h)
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
