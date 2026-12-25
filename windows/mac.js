const net = require('node:net')
const {existsSync} = require('node:fs')
const path = require('node:path')
const {createReceiver} = require('./receiver')
const Travel = require('./travel')
const {GS_MAC_IP:host, GS_PC_IP:localAddress} = process.env
if (!net.isIPv4(host) || !net.isIPv4(localAddress))
  throw Error('Set GS_MAC_IP and GS_PC_IP to your private IPv4 addresses.')
if (!existsSync(path.join(__dirname,'GtaInput.exe')))
  throw Error('GtaInput.exe missing. Run node windows/build.js from the repository root.')

const controls = new Travel(process.argv.includes('--drive') ? 'Drive' : 'Walk')
const receive = createReceiver(controls)
process.title = 'GameSwitch Mac receiver'
let lastError
function connect() {
  const socket = net.createConnection({host,localAddress,port:43766})
  socket.setTimeout(3000, () => socket.destroy(new Error('Connection timed out')))
  let reason = 'Link closed'
  socket.on('error', err => { reason = err.code || err.message })
  socket.once('connect', () => {
    lastError = null
    socket.setTimeout(0)
    console.log('Connected to Mac Studio')
    receive(socket)
  })
  socket.once('close', () => {
    if (lastError !== reason) console.error('Mac connection failed. Check both IPs and port 43766. Retrying.', reason)
    lastError = reason
    setTimeout(connect,1500)
  })
}
const lock = net.createServer(s => s.destroy())
lock.on('error', err => {
  console.error('Cannot reserve port 43767. Check for another GameSwitch receiver.', err.code)
  process.exitCode = 1
})
lock.listen(43767,'127.0.0.1',connect)
