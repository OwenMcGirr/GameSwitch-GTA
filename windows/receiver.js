const path = require('node:path')
const {spawn, spawnSync} = require('node:child_process')
const {createInterface} = require('node:readline')
const binary = path.join(__dirname, 'GtaInput.exe')

function release(keys) {
  const result = spawnSync(binary, ['--release', ...keys], {windowsHide:true, timeout:2000})
  if (result.status !== 0) console.error('Recovery failed. Manually release these inputs:', ...keys)
}

function createReceiver(wire, {launch=spawn, recover=release, log=console.error}={}) {
  // A new TCP connection or an idle camera must never undo an emergency stop.
  let disabled = false, active, helper, epoch = 0, stopping = false
  function halt() {
    epoch = 0
    wire.reset()
    if (!helper || stopping) return
    stopping = true
    if (helper.stdin.writable) helper.stdin.end('off\n')
  }
  function disable(reason) {
    if (!disabled) log('GameSwitch stopped. ' + reason + ' Restart the Windows receiver to resume.')
    disabled = true
    halt()
  }
  function start() {
    const child = helper = launch(binary, ['--phone'], {windowsHide:true})
    const held = new Set()
    child.on('error', err => disable('Cannot launch GtaInput.exe (' + err.code + '). Run node windows/build.js.'))
    child.stdin.on('error', err => { if (!stopping) disable('Helper input failed (' + err.code + ').') })
    createInterface({input:child.stdout}).on('line', line => {
      const key = /^key (17|31|30|32|42|57|256|33|257|[2-9]|10) ([01])$/.exec(line)
      if (key) {
        if (key[2] === '1') held.add(key[1])
        else held.delete(key[1])
        return
      }
      if (line === 'escape') return disable('Escape pressed.')
      if (line === 'error') return disable('Input failed. Run GTA and GameSwitch without elevation.')
      if (line === 'timeout') return disable('Helper heartbeat timed out.')
      if (stopping) return
      if (line === 'off') return disable('Helper stopped.')
      if (/^active [1-9]\d*$/.test(line)) {
        wire.reset()
        epoch = Number(line.split(' ')[1])
      }
      if (line === 'waiting') { epoch = 0; wire.reset() }
    })
    // close follows stdout drain. Do not start a replacement until recovery finishes.
    child.once('close', (code, signal) => {
      const expected = stopping && code === 0 && !held.size
      helper = null
      stopping = false
      if (!expected) disable('Helper exited unexpectedly (' + (signal || code) + ').')
      if (held.size) recover([...held])
    })
  }
  function frame(bits, event, time) {
    if (disabled) return 'Disconnected'
    if (bits === 4) { halt(); return 'Mac connected' }
    if (stopping) return 'GTA waiting'
    if (!helper) start()
    const output = epoch ? wire.update(bits,event,time) : [0,0,0]
    const turn = wire.turn()
    const action = !wire.moving ? wire.event :
      turn < 0 ? 'Left' : turn > 0 ? 'Right' : wire.reverse ? 'Reverse' : 'Forward'
    const label = wire.running ? 'Run' : wire.fighting || (wire.reverse && turn) ? wire.status : wire.mode
    const hud = (label+' - '+action).replace(/[^a-zA-Z0-9-]/g,'_').slice(0,42)
    if (helper.stdin.writable) helper.stdin.write([epoch,...output,hud].join(' ')+'\n')
    return epoch ? wire.status : 'GTA waiting'
  }
  return function receive(socket) {
    if (active) return socket.destroy()
    active = socket
    socket.setNoDelay(true)
    let last = performance.now(), buf = ''
    const timer = setInterval(() => {
      if (performance.now()-last > 350) socket.destroy(new Error('Mac heartbeat timed out'))
    },50)
    socket.on('error', () => socket.destroy())
    socket.on('close', () => { clearInterval(timer); halt(); active = null })
    socket.on('data', data => {
      buf += data.toString()
      if (buf.length > 512) return socket.destroy(new Error('Oversized Mac message'))
      let pos
      while ((pos = buf.indexOf('\n')) >= 0) {
        const line = buf.slice(0,pos)
        buf = buf.slice(pos+1)
        if (!/^GS1 (?:[0-3] [-C]|4 -|0 [BRSFVMXW1-9])$/.test(line))
          return socket.destroy(new Error('Invalid Mac message'))
        last = performance.now()
        socket.write(frame(Number(line[4]),line[6],last)+'\n')
      }
    })
  }
}
module.exports = {createReceiver}
