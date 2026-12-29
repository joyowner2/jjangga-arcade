// The hub owns account credentials. Each same-origin game gets a per-round callback.
window.arcadeRanks = (() => {
  const modes = {
    whale_infinite: {game:'omw', unit:'마리', label:'최다 동시 탑승'},
    whale_merge: {game:'omw', unit:'점', label:'최고 합성 점수'},
    toast: {game:'toast', unit:'층', label:'최고 도달 층수'}
  }
  const modal=$('#rankModal'), board=$('#rankList'), personal=$('#rankPersonal')
  const note=$('#rankNote'), action=$('#rankAction'), title=$('#playTitle')
  const fmt=(mode,score)=>score.toLocaleString('ko-KR')+modes[mode].unit
  let selected='whale_merge', round=null, player=getAcct()?.id, authFromGame=false, view=0
  // Keep unacknowledged scores separate even when two people share one device.
  const pending=new Map(), known=new Map(), requests=new Map()
  const key=(id,mode)=>id+'/'+mode

  function bar(){
    const ranked=current==='omw'||current==='toast'
    $('#playBar').classList.toggle('ranked',ranked)
    $('#gameRank').hidden=!ranked
    $('#gameLogin').hidden=!ranked||!!player
    if(!ranked)return
    title.textContent=GAMES[current].title
    if(!round?.ended||!round.score)return
    const k=key(player,round.mode)
    if(!round.owner)title.textContent=player?'랭킹에서 등록':'로그인 후 등록'
    else if(pending.has(k))title.textContent=requests.has(k)?'등록 중…':'등록 대기'
    else if(known.has(k))title.textContent='내 최고 '+fmt(round.mode,known.get(k))
  }

  function remember(k,score){
    known.set(k,Math.max(known.get(k)||0,score))
    if((pending.get(k)||0)<=known.get(k))pending.delete(k)
  }

  // Only the largest candidate is kept. The database also compares scores
  // atomically so a delayed result or another device cannot lower a best.
  async function flush(mode){
    const user=getAcct()
    if(!user||user.id!==player)return
    const k=key(user.id,mode), score=pending.get(k)
    if(requests.has(k))return requests.get(k)
    if(!score)return
    const req=arpc('arcade_submit_best',{p_token:user.token,p_game:mode,p_score:score},true)
      .then(d=>{if(Number.isInteger(d?.best))remember(k,d.best)})
      .catch(e=>{if(e.message==='no_session'&&getAcct()?.token===user.token){setAcct(null);acctPaint()}})
      .finally(()=>{
        requests.delete(k)
        if(user.id!==player)return
        if(pending.get(k)>score)flush(mode)
        bar()
      })
    requests.set(k,req)
    bar()
    return req
  }
  function flushAll(){for(const mode of Object.keys(modes))flush(mode)}
  function queue(r){
    const k=key(r.owner,r.mode)
    if(r.score>Math.max(known.get(k)||0,pending.get(k)||0))pending.set(k,r.score)
  }
  function closeRound(){
    if(round?.owner)flush(round.mode)
    round=null
  }
  function changeGame(game){
    closeRound()
    if(modal.open)modal.close()
    if(game==='toast')selected='toast'
    if(game==='omw'&&selected==='toast')selected='whale_merge'
    bar()
  }
  function start(doc,mode){
    if(doc!==frame.contentDocument||!Object.hasOwn(modes,mode)||modes[mode].game!==current)return
    closeRound()
    selected=mode
    const r=round={mode,owner:getAcct()?.id,score:0,ended:false}
    bar()
    return (score,ended=false)=>{
      if(r!==round||r.ended||doc!==frame.contentDocument||!Number.isSafeInteger(score)||score<0)return
      r.score=Math.max(r.score,score)
      r.ended=ended
      if(r.owner&&r.owner===getAcct()?.id){
        queue(r)
        if(ended)flush(mode)
      }
      if(ended)bar()
    }
  }

  function accountChanged(){
    const next=getAcct()?.id
    if(player===next)return
    // Signing into another account must never transfer a signed-in round.
    if(round?.owner)round=null
    if(!player&&next&&round&&round.score===0)round.owner=next
    player=next
    bar()
    if(player)flushAll()
    if(modal.open)showBoard(selected)
  }
  function askLogin(){
    authFromGame=true
    $('#acctErr').textContent=''
    acctView()
    amodal.showModal()
    $('#acctName').focus()
  }
  function loginDone(){
    if(!authFromGame)return false
    if(round?.score&&!round.owner&&!modal.open)openBoard()
    return true
  }
  amodal.addEventListener('close',()=>{
    if(authFromGame&&!modal.open&&current)frame.focus()
    authFromGame=false
  })

  function row(entry,mode){
    const line=document.createElement('div')
    line.className=entry.me?'rankLine mine':'rankLine'
    line.dataset.place=entry.place
    line.setAttribute('role','listitem')
    for(const [tag,text] of [['b',entry.place+'위'],['span',entry.name+(entry.me?' (나)':'')],['strong',fmt(mode,entry.score)]]){
      const el=document.createElement(tag);el.textContent=text;line.append(el)
    }
    return line
  }
  function message(text){
    const p=document.createElement('p');p.textContent=text;board.replaceChildren(p)
  }
  function footer(mode,me){
    const user=getAcct()
    const guest=round?.mode===mode&&!round.owner&&round.score>0
    action.hidden=true
    personal.textContent=''
    if(!user){
      note.textContent=guest?'이번 판 '+fmt(mode,round.score)+' · 로그인 후 직접 등록할 수 있어요.':'로그인하면 게임별 최고 기록이 자동으로 올라가요.'
      action.textContent='로그인하고 기록 남기기'
      action.onclick=askLogin
      action.hidden=false
      return
    }
    const k=key(user.id,mode)
    personal.textContent=me?'내 순위  '+me.place+'위  ·  '+fmt(mode,me.score):user.name+' 님의 기록이 아직 없어요'
    note.textContent='내 최고 기록 한 건만 남아요. 동점은 공동 순위예요.'
    if(guest){
      note.textContent=user.name+' 님의 기록으로 이번 판을 등록할 수 있어요.'
      action.textContent='이번 판 '+fmt(mode,round.score)+' 등록'
      action.hidden=false
      const candidate=round
      action.onclick=()=>{
        if(candidate!==round||candidate.owner||getAcct()?.id!==user.id)return
        candidate.owner=user.id
        queue(candidate)
        showBoard(mode)
      }
    }else if(pending.has(k)){
      note.textContent='아직 저장하지 못했어요. 연결을 확인하고 다시 시도해 주세요.'
      action.textContent='기록 다시 등록'
      action.hidden=false
      action.onclick=()=>showBoard(mode)
    }
  }
  async function showBoard(mode){
    const rev=++view
    selected=mode
    $('#rankUnit').textContent=modes[mode].label+' · TOP 10'
    for(const b of $('#rankTabs').children)b.setAttribute('aria-pressed',String(b.dataset.game===mode))
    personal.textContent=note.textContent=''
    action.hidden=true
    message('순위를 불러오는 중…')
    await flush(mode)
    if(rev!==view||!modal.open)return
    const user=getAcct()
    try{
      const data=await arpc('arcade_leaderboard',{p_game:mode,p_token:user?.token||null})
      if(rev!==view||!modal.open)return
      if(user&&data.me)remember(key(user.id,mode),data.me.score)
      if(data.top.length)board.replaceChildren(...data.top.map(entry=>row(entry,mode)))
      else message('아직 기록이 없어요. 첫 1위에 도전해 봐요!')
      board.scrollTop=0
      footer(mode,data.me)
    }catch(e){
      if(rev!==view||!modal.open)return
      if(e.message==='no_session'&&user&&getAcct()?.token===user.token){
        setAcct(null);acctPaint();return
      }
      message('순위를 불러오지 못했어요. 다시 시도해 주세요.')
      if(!user)footer(mode,null)
      else if(pending.has(key(user.id,mode)))note.textContent='내 기록이 등록 대기 중이에요. 새로고침하면 다시 시도해요.'
    }
  }
  function openBoard(){
    const mode=round?.mode||(current==='toast'?'toast':current==='omw'&&selected==='toast'?'whale_merge':selected)
    if(!modal.open)modal.showModal()
    showBoard(mode)
  }
  for(const b of $('#rankTabs').children)b.onclick=()=>showBoard(b.dataset.game)
  $('#rankOpen').onclick=$('#gameRank').onclick=openBoard
  $('#gameLogin').onclick=askLogin
  $('#rankClose').onclick=()=>modal.close()
  $('#rankRefresh').onclick=()=>showBoard(selected)
  modal.addEventListener('click',e=>{if(e.target===modal)modal.close()})
  modal.addEventListener('close',()=>{view++;if(current&&!amodal.open)frame.focus()})
  addEventListener('online',flushAll)
  addEventListener('pagehide',flushAll)
  document.addEventListener('visibilitychange',()=>{if(document.hidden)flushAll()})
  return {start,changeGame,accountChanged,loginDone}
})()
