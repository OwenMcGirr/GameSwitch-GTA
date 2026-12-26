const {test} = require('node:test')
const assert = require('node:assert/strict')
const {EventEmitter} = require('node:events')
const {PassThrough} = require('node:stream')
const {spawnSync} = require('node:child_process')
const path = require('node:path')
const {createReceiver} = require('./receiver')
const Travel = require('./travel')

function setup(t) {
  const children = [], errors = [], recovered = []
  const receive = createReceiver(new Travel(), {
    launch() {
      const child = new EventEmitter()
      child.stdout = new PassThrough()
      child.stdin = new PassThrough()
      child.lines = []
      child.stdin.on('data', data => child.lines.push(data.toString().trim()))
      child.say = line => child.stdout.write(line+'\n')
      children.push(child)
      return child
    },
    log: error => errors.push(error),
    recover: keys => recovered.push(keys)
  })
  function connect() {
    const socket = new EventEmitter()
    socket.setNoDelay = () => {}
    socket.write = data => { socket.reply = data.trim() }
    socket.destroy = () => {
      if (!socket.closed) { socket.closed = true; socket.emit('close') }
    }
    socket.send = (bits=0,event='-') => {
      socket.emit('data','GS1 '+bits+' '+event+'\n')
      return socket.reply
    }
    receive(socket)
    t.after(socket.destroy)
    return socket
  }
  const socket = connect()
  assert.equal(socket.send(),'GTA waiting')
  const child = children[0]
  child.say('active 1')
  assert.equal(socket.send(),'Walk')
  return {socket,child,children,errors,recovered,connect}
}

for (const reason of ['escape','off','error','timeout']) {
  test(reason+' blocks idle, new input and reconnection until restart', t => {
    const {socket,child,children,errors,connect} = setup(t)
    child.say(reason)
    child.emit('close',0)
    assert.equal(socket.send(4),'Disconnected')
    assert.equal(socket.send(1),'Disconnected')
    socket.destroy()
    assert.equal(connect().send(),'Disconnected')
    assert.equal(children.length,1)
    assert.equal(errors.length,1)
  })
}

test('unexpected helper exit releases only outstanding keys and mouse buttons once', t => {
  const {socket,child,recovered} = setup(t)
  for (const edge of ['17 1','42 1','17 0','257 1','256 1']) child.say('key '+edge)
  child.emit('close',null,'SIGKILL')
  assert.deepEqual(recovered,[['42','257','256']])
  assert.equal(socket.send(),'Disconnected')
})

test('normal idle drains key releases before allowing another helper', t => {
  const {socket,child,children,recovered} = setup(t)
  child.say('key 17 1')
  assert.equal(socket.send(4),'Mac connected')
  assert.equal(child.lines.at(-1),'off')
  assert.equal(socket.send(),'GTA waiting')
  assert.equal(children.length,1)
  child.say('key 17 0')
  child.say('off')
  child.emit('close',0)
  socket.send()
  assert.equal(children.length,2)
  assert.deepEqual(recovered,[])
})

test('focus loss and a new epoch discard movement', t => {
  const {socket,child} = setup(t)
  socket.send(1)
  socket.send()
  assert.match(child.lines.at(-1),/^1 1 /)
  child.say('waiting')
  assert.equal(socket.send(),'GTA waiting')
  assert.match(child.lines.at(-1),/^0 0 /)
  child.say('active 2')
  socket.send(1)
  socket.send()
  assert.match(child.lines.at(-1),/^2 0 /)
})

test('missing helper reports the build command once', t => {
  const {socket,child,errors} = setup(t)
  child.emit('error',{code:'ENOENT'})
  child.emit('close',-2)
  assert.match(errors[0],/windows\/build.js/)
  assert.equal(errors.length,1)
  assert.equal(socket.send(),'Disconnected')
})

test('invalid legacy events stop the helper', t => {
  const {socket,child} = setup(t)
  socket.send(0,'E')
  assert.equal(socket.closed,true)
  assert.equal(child.lines.at(-1),'off')
})

test('native dry run checks invalid heartbeats, tap releases and recovery', {skip:process.platform!=='win32'}, () => {
  function run(...args) {
    const result = spawnSync(path.join(__dirname,'GtaInput.exe'),args,{encoding:'utf8',timeout:3000})
    assert.equal(result.status,0,String(result.error || result.stderr))
    return result.stdout.trim().split(/\r?\n/)
  }
  const lines = run('--test')
  for (const key of [17,30,33,256,257,2,3,4,5,6,7,8,9,10]) {
    assert.deepEqual(lines.filter(line => line.startsWith('test '+key+' ')),
      ['test '+key+' True','test '+key+' False'])
  }
  assert.deepEqual(run('--test-release','42','257'),['test 42 False','test 257 False'])
})

test('weapon submenu accepts a digit and releases its number key on a crash', t => {
  const {socket,child,recovered} = setup(t)
  assert.equal(socket.send(2,'C'),'Scan Walk')
  assert.equal(socket.send(0,'W'),'Scan Weapons')
  assert.equal(socket.send(0,'6'),'Walk')
  assert.match(child.lines.at(-1),/^1 0 0 26 /)
  child.say('key 7 1')
  child.emit('close',1)
  assert.deepEqual(recovered,[['7']])
})
