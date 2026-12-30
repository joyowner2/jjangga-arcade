// Shared yut.acct credentials. Codes and passwords only live in this dialog.
(() => {
  const modal = $('#recovery'), reset = $('#rcForm'), backup = $('#rcBackup')
  const result = $('#rcResult'), key = $('#rcKey'), copy = $('#rcCopy'), back = $('#rcBack')
  const invalid = '아이디와 코드를 확인해 주세요. 만료됐거나 이미 사용한 코드는 쓸 수 없어요.'
  const lengthHint = '새 비밀번호는 4~64자, 최대 72바이트까지 쓸 수 있어요.'
  let busy = false, generation = 0, owner = null

  function clear() {
    generation++
    owner = null
    reset.reset()
    backup.reset()
    key.textContent = $('#rcMessage').textContent = ''
    $('#rcBackupError').textContent = $('#rcError').textContent = ''
    key.hidden = copy.hidden = result.hidden = true
    copy.textContent = '예비 코드 복사'
    setBusy(false)
  }
  function setBusy(value) {
    busy = value
    for (const el of modal.querySelectorAll('button,input')) el.disabled = value
    modal.setAttribute('aria-busy', String(value))
  }
  function open(makeBackup = false) {
    if (modal.open) return
    clear()
    owner = getAcct()
    if (makeBackup && !owner) return
    if (amodal.open) amodal.close()
    $('#acctPw').value = $('#acctErr').textContent = ''
    $('#rcTitle').textContent = makeBackup ? '예비 코드 발급' : owner ? '비밀번호 재설정' : '비밀번호 찾기'
    back.textContent = owner ? '내 정보로 돌아가기' : '로그인으로 돌아가기'
    reset.hidden = makeBackup
    backup.hidden = !makeBackup
    $('#rcOwner').value = owner?.name || ''
    $('#rcName').value = owner?.name || $('#acctName').value.trim()
    $('#rcName').readOnly = !!owner
    modal.showModal()
    $(makeBackup ? '#rcCurrent' : $('#rcName').value ? '#rcCode' : '#rcName').focus({preventScroll:true})
    modal.scrollTop = 0
  }
  function done(title, message, code) {
    reset.reset()
    backup.reset()
    reset.hidden = backup.hidden = true
    $('#rcTitle').textContent = title
    $('#rcMessage').textContent = message
    if (code) {
      key.textContent = code
      copy.hidden = key.hidden = false
    }
    result.hidden = false
    back.textContent = getAcct() ? '내 정보로 돌아가기' : '새 비밀번호로 로그인하기'
    setBusy(false)
    const target = code ? copy : back
    target.focus()
  }
  async function send(form, fn, args, success) {
    if (busy) return
    const version = generation, error = form.querySelector('.am-err')
    error.textContent = ''
    const controller = new AbortController()
    const timer = setTimeout(() => controller.abort(), 20000)
    setBusy(true)
    try {
      const data = await arpc(fn, args, false, controller.signal)
      if (generation === version && modal.open) success(data)
    } catch (e) {
      if (generation !== version || !modal.open) return
      const errors = {invalid_code:invalid, new_pw:lengthHint, bad_login:'현재 비밀번호를 확인해 주세요.',
        too_many:'여러 번 틀렸어요. 1분 뒤 다시 시도해 주세요.', no_session:'다시 로그인한 뒤 발급해 주세요.'}
      error.textContent = errors[e.message] || (form === reset
        ? '결과를 확인하지 못했어요. 새 비밀번호로 로그인해 본 뒤 필요하면 다시 시도해 주세요.'
        : '코드를 받지 못했어요. 연결 상태를 확인하고 다시 발급해 주세요.')
      if (e.message === 'no_session') acctRefresh()
    } finally {
      clearTimeout(timer)
      if (generation === version) setBusy(false)
    }
  }
  reset.onsubmit = e => {
    e.preventDefault()
    const name = $('#rcName').value.trim(), code = $('#rcCode').value.replace(/[-\s]/g,'')
    const pw = $('#rcNew').value, error = $('#rcError')
    if (!/^[A-Za-z0-9가-힣_]{2,12}$/.test(name)) return error.textContent = '가입할 때 사용한 아이디를 확인해 주세요.'
    if (!/^[0-9a-f]{32}$/i.test(code)) return error.textContent = '코드의 영문과 숫자 32자리를 모두 입력해 주세요.'
    if (!pw.trim() || [...pw].length < 4) return error.textContent = '새 비밀번호는 4자 이상 입력해 주세요.'
    if (pw.length > 64 || new TextEncoder().encode(pw).length > 72)
      return error.textContent = lengthHint
    if (pw !== $('#rcConfirm').value) return error.textContent = '두 비밀번호가 달라요. 다시 확인해 주세요.'
    send(reset, 'arcade_reset_password', {p_name:name, p_code:code, p_new_pw:pw}, data => {
      if (!data?.ok) throw Error('invalid_code')
      const active = getAcct()
      if (active?.name.toLowerCase() === name.toLowerCase()) setAcct(null)
      $('#acctName').value = name
      acctPaint()
      done('변경 완료', '모든 기기에서 로그아웃했어요. 새 비밀번호로 로그인해 주세요. 사용하던 복구 코드와 예비 코드는 모두 만료됐어요.')
    })
  }
  backup.onsubmit = e => {
    e.preventDefault()
    if (!owner || owner.token !== getAcct()?.token) {
      $('#rcBackupError').textContent = '로그인 정보가 바뀌었어요. 내 정보에서 다시 열어 주세요.'
      return
    }
    send(backup, 'arcade_backup_code', {p_token:owner.token, p_pw:$('#rcCurrent').value}, data => {
      if (!data?.code || getAcct()?.token !== owner.token) throw Error('no_session')
      done('내 예비 코드', '1년 안에 한 번 쓸 수 있어요. 이 창을 닫으면 다시 볼 수 없으니 안전한 곳에 저장하고 누구에게도 알려주지 마세요.', data.code)
    })
  }
  copy.onclick = async () => {
    const version = generation
    try {
      await navigator.clipboard.writeText(key.textContent)
      if (generation === version) copy.textContent = '복사했어요'
    } catch {
      if (generation === version) copy.textContent = '위 코드를 직접 선택해 복사해 주세요'
    }
  }
  $('#acctForgot').onclick = $('#acctReset').onclick = () => open()
  $('#acctBackup').onclick = () => open(true)
  back.onclick = () => {
    if (busy) return
    modal.close()
    $('#acct').click()
    if (!getAcct() && $('#acctName').value) $('#acctPw').focus()
  }
  $('#rcClose').onclick = () => { if (!busy) modal.close() }
  modal.addEventListener('cancel', e => { if (busy) e.preventDefault() })
  modal.addEventListener('close', () => { if (!modal.open) clear() })
  addEventListener('pagehide', () => { if (modal.open) { modal.close(); clear() } })
  addEventListener('storage', e => {
    if (modal.open && owner && (e.key === null || e.key === 'yut.acct') && owner.token !== getAcct()?.token) {
      modal.close()
      clear()
    }
  })
  if (new URLSearchParams(location.search).get('recover') === '1' && !location.hash) open()
})()
