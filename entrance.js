// The existing arcade owns authentication. No credentials are passed to the village.
window.entryUI=(()=>{
 const gate=$('#gate'),town=$('#villagePanel'),village=$('#homestead'),status=$('#gateStatus');
 const login=$('#acctLogin'),join=$('#acctSignup'),pw=$('#acctPw'),intro=$('#acctForm .am-desc'),original=intro.textContent;
 let verified=null,owner=null,signup=false,fromGate=false,seq=0,opening='',loadTimer;
 const message=t=>{status.textContent=t||'';status.hidden=!t};
 let shortcut=null;
 function checkShortcut(){
  if(shortcut&&shortcut.id!==String(getAcct()?.id||''))shortcut=null;
  $('#backGate').hidden=!shortcut;
  $('#backGate').textContent=shortcut?(shortcut.source==='tv'?'‹ 집으로':shortcut.source==='hall'?'‹ 광장으로':'‹ 내 마을로'):'‹ 첫 화면';
  return shortcut
 }
 function paint(){
  checkShortcut();
  const a=getAcct();
  $('#visitLabel').textContent=a?'마을 시작':'로그인';
  $('#enrollLabel').textContent=a?'내 계정':'회원가입';
  $('#dayVisit').hidden=!!a;
  $('#gateGreeting').hidden=!a;
  $('#gateGreeting').textContent=a?(a.name+' 님, 어서 와요!'):'';
  if(owner&&owner.id&&(!a||String(a.id)!==owner.id||a.token!==verified)){
   go('title',true);message('로그인 정보가 바뀌었어요. 계정을 확인해 주세요.')
  }
 }
 function form(register){
  signup=!!register;
  $('#acctTitle').textContent=signup?'회원가입':'로그인';
  login.textContent=signup?'가입하고 농부 꾸미기':'로그인';
  join.textContent=signup?'이미 계정이 있어요 · 로그인':'처음이에요 · 회원가입';
  intro.textContent=signup?'짱가오락실과 짱가마을에서 쓸 아이디를 정해 주세요.':fromGate?'기존 짱가오락실 아이디로 마을에 들어가요.':original;
  pw.autocomplete=signup?'new-password':'current-password';
  $('#acctErr').textContent='';
 }
 function showAuth(register){
  fromGate=true;acctView();form(register);pw.value='';amodal.showModal();$('#acctName').focus();ding(520)
 }
 amodal.addEventListener('close',()=>{fromGate=false;pw.value='';signup=false;join.textContent=defaultJoin;login.textContent='로그인';intro.textContent=original;pw.autocomplete='current-password'});
 const arcadeSignup=join.onclick,arcadeSubmit=$('#acctForm').onsubmit,defaultJoin=join.textContent;
 $('#acctForm').onsubmit=e=>{if(!fromGate)return arcadeSubmit(e);e.preventDefault();if(!login.disabled)acctAuth(signup?'yut_signup':'yut_login')};
 join.onclick=()=>{if(!fromGate)return arcadeSignup();pw.value='';form(!signup);$('#acctName').focus()};
 function signed(){
  verified=getAcct()?.token;
  if(!fromGate||!amodal.open)return false;
  amodal.close();go('village',true);return true
 }
 function hideTown(){
  if(town.hidden)return;
  try{village.contentWindow.saveBeforeExit?.()}catch{}
  clearTimeout(loadTimer);town.hidden=true;owner=null;opening='';
  village.removeAttribute('srcdoc');village.src='about:blank'
 }
 function go(key,replace=false){
  const url='#'+key;
  if(location.hash!==url){try{history[replace?'replaceState':'pushState'](null,'',url)}catch{location.hash=key;return}}
  route()
 }
 function launch(a){
  if(!town.hidden&&owner?.id===(a?String(a.id):''))return;
  if(amodal.open)amodal.close();
  if($('#rankModal').open)$('#rankModal').close();
  hideTown();message('');gate.hidden=true;town.hidden=false;$('#townLoading').hidden=false;
  owner={id:a?String(a.id):'',name:a?.name||'',resume:!!checkShortcut()&&shortcut.id===String(a?.id||'')};shortcut=null;
  $('#townAccount').textContent=a?a.name+' · 짱가마을':'짱가마을 · 이 기기에서 체험';
  opening=String(++seq);
  village.onerror=()=>{if(!town.hidden){go('title',true);message('마을을 열지 못했어요. 다시 시도해 주세요.')}};
  const run=opening;
  loadTimer=setTimeout(()=>{if(run===opening&&!$('#townLoading').hidden)village.onerror()},60000);
  try{
   if(window.packedTown){
    const background='url('+JSON.stringify($('#villageView').src)+')';
    village.srcdoc=dec(window.packedTown).replace('url("meadow.png")',()=>background);
   }else village.src='village.html?v=24';
  }catch{village.onerror()}
 }
 window.openVillageArcade=(sender,source)=>{
  if(sender!==village.contentWindow||town.hidden||!owner)return;
  shortcut=['tv','cabinet','hall'].includes(source)?{id:owner.id,source}:null;
  checkShortcut();go('games')
 };
 window.arcadeVisitor=sender=>{
  if(sender!==village.contentWindow||town.hidden||!owner)return null;
  return {id:owner.id,name:owner.name,run:opening,resume:owner.resume}
 };
 // Only expose the verified account's display balance. Local saves cannot credit arcade money.
 window.arcadeWallet=sender=>{
  if(sender!==village.contentWindow||town.hidden||!owner?.id)return null;
  const a=getAcct();
  if(!a||String(a.id)!==owner.id||a.token!==verified||!Number.isSafeInteger(a.coins)||a.coins<0)return null;
  return {id:owner.id,won:a.coins}
 };
 window.villagePost=async(sender,action,data={})=>{
  if(sender!==village.contentWindow||town.hidden||!owner?.id)throw Error('no_session');
  const a=getAcct();if(!a||String(a.id)!==owner.id||a.token!==verified)throw Error('no_session');
  if(!['list','send','claim'].includes(action))throw Error('invalid_action');
  return arpc('arcade_village_post',{p_token:a.token,p_action:action,p_data:data})
 };
 window.plazaConnection=sender=>{
  if(sender!==village.contentWindow||town.hidden||!owner?.id)return null;
  const a=getAcct();if(!a||String(a.id)!==owner.id||a.token!==verified)return null;
  return 'wss://'+new URL(SB_RPC).host+'/realtime/v1/websocket?apikey='+encodeURIComponent(SB_KEY)+'&vsn=1.0.0'
 };
 window.villageLoaded=(sender,run,error)=>{
  if(town.hidden||sender!==village.contentWindow||opening!==run)return;
  if(error){go('title',true);message('마을을 준비하지 못했어요. 새로고침해 주세요.');return}
  clearTimeout(loadTimer);$('#townLoading').hidden=true;try{village.focus()}catch{}
 };
 async function route(){
  const step=++seq,key=location.hash.slice(1);
  if(['raid','never','chess'].includes(key)){routeOf();return}
  const game=routeOf(),isArcade=!['title','guest','village'].includes(key);
  document.body.classList.toggle('landing',!isArcade);
  if(isArcade){
   const leavingGame=current&&!game;
   hideTown();gate.hidden=true;sync(game);
   if(!game&&checkShortcut())$('#backGate').focus({preventScroll:true});
   if(!leavingGame)acctRefresh()
   return
  }
  sync('');message('');
  if(!['guest','village'].includes(key))hideTown();
  if(!town.hidden&&((owner?.id&&key==='village')||(!owner?.id&&key==='guest')))return;
  hideTown();gate.hidden=false;paint();
  if(key==='guest'){launch(null);return}
  if(key==='title'){verified=null;shortcut=null}
  const a=getAcct();
  if(a&&key==='village'){
   if(a.token!==verified){
    message('로그인 정보를 확인하고 있어요…');
    const user=await acctRefresh();
    if(step!==seq)return;
    if(!user||getAcct()?.token!==a.token||user.id!==a.id){
     if(getAcct())$('#dayVisit').hidden=false;
     message(getAcct()?'계정에 연결하지 못했어요. 마을 시작을 눌러 다시 시도해 주세요.':'로그인이 만료됐어요. 다시 로그인해 주세요.');return
    }
    verified=user.token
   }
   launch(getAcct())
  }else if(key==='village'&&!a){showAuth(false)}
 }
 $('#farmTile').onclick=()=>{const last=checkShortcut();go(last?last.id?'village':'guest':getAcct()?'village':'title')};
 $('#visitTown').onclick=()=>getAcct()?go('village'):showAuth(false);
 $('#enroll').onclick=()=>getAcct()?$('#acct').click():showAuth(true);
 $('#dayVisit').onclick=()=>go('guest');
 $('#gamesGate').onclick=$('#toGames').onclick=()=>go('games');
 $('#backGate').onclick=()=>{const last=checkShortcut();if(last)go(last.id?'village':'guest',true);else go('title')};
 $('#toTitle').onclick=()=>go('title');
 $('#gateRank').onclick=()=>$('#rankOpen').click();
 $('#gateSound').onclick=()=>{ $('#sound').click();updateAudio() };
 function updateAudio(){
  const b=$('#gateSound');b.title=on?'효과음 끄기':'효과음 켜기';b.setAttribute('aria-label',b.title);
  $('#gateWave').setAttribute('d',$('#wave').getAttribute('d'))
 }
 $('#sound').addEventListener('click',updateAudio);
 addEventListener('hashchange',route);
 addEventListener('pageshow',e=>{if(e.persisted){paint();acctRefresh()}});
 addEventListener('storage',e=>{if(e.key==='yut.acct'||e.key===null){paint();if(!getAcct())verified=null}});
 return {route,paint,signed,form}
})();
entryUI.route();
