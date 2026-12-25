const {GS_MAC_IP:host,GS_PC_IP:localAddress}=process.env
if(!host || !localAddress)throw Error('Set GS_MAC_IP and GS_PC_IP to your private network addresses')
const net=require('node:net')
const {createReceiver}=require('./receiver')
const Travel=require('./travel')
const controls=new Travel(process.argv.includes('--drive')?'Drive':'Walk')
const receive=createReceiver(controls)
process.title='GameSwitch Mac receiver'
function connect(){
  const socket=net.createConnection({host,localAddress,port:43766})
  socket.setTimeout(3000,()=>socket.destroy())
  socket.on('error',()=>socket.destroy())
  socket.once('connect',()=>{
    socket.setTimeout(0)
    console.log('Connected to Mac Studio')
    receive(socket)
  })
  socket.once('close',()=>setTimeout(connect,1500))
}
// Prevent duplicate instances on the PC.
const lock=net.createServer(s=>s.destroy())
lock.on('error',err=>{if(err.code!=='EADDRINUSE')throw err})
lock.listen(43767,'127.0.0.1',connect)
