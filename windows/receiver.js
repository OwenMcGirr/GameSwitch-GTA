const path=require('node:path')
const {spawn}=require('node:child_process')
const {createInterface}=require('node:readline')
const {performance}=require('node:perf_hooks')

function createReceiver(wire){
  let active
  function receive(socket){
    if(active){socket.destroy();return}
    socket.setNoDelay(true)
    let helper,epoch=0,disabled=false,last=performance.now(),buf=''
    const timer=setInterval(()=>{
      if(performance.now()-last>350)socket.destroy()
    },50)
    function halt(){
      epoch=0;wire.reset()
      const current=helper;helper=null
      if(current?.stdin.writable)current.stdin.end('off\n')
    }
    function start(){
      const child=helper=spawn(path.join(__dirname,'GtaInput.exe'),['--phone'],{windowsHide:true})
      function ended(){
        if(helper===child){disabled=true;halt()}
      }
      child.stdin.on('error',ended);child.on('error',ended);child.on('exit',ended)
      createInterface({input:child.stdout}).on('line',line=>{
        if(child!==helper)return
        if(line.startsWith('active ')){wire.reset();epoch=Number(line.split(' ')[1])}
        if(line==='waiting'&&epoch){epoch=0;wire.reset()}
        if(line==='off'||line==='error')ended()
      })
    }
    socket.on('error',()=>socket.destroy())
    socket.on('close',()=>{clearInterval(timer);halt();if(active===socket)active=null})
    socket.on('data',data=>{
      buf+=data.toString()
      if(buf.length>512)return socket.destroy()
      while(buf.includes('\n')){
        const pos=buf.indexOf('\n'),line=buf.slice(0,pos);buf=buf.slice(pos+1)
        if(!/^GS1 [0-4] [-CE]$/.test(line) &&
           !(/^GS1 0 [BRSFVMX]$/.test(line)))return socket.destroy()
        if(active&&active!==socket)return socket.destroy()
        active=socket
        last=performance.now()
        const bits=Number(line[4]),event=line[6]
        if(bits===4){
          halt();disabled=false;socket.write('Mac connected'+'\n');continue
        }
        if(disabled){socket.write('Disconnected\n');continue}
        if(!helper)start()
        const output=epoch?wire.update(bits,event,last):[0,0,0]
        const c=wire
        const action=c.moving?(c.turn()<0?'Left':c.turn()>0?'Right':c.reverse?'Reverse':'Forward'):c.event||'Stopped'
        const label= (c.fighting || c.running || (c.reverse && c.turn()))
          ? (c.running?'Run':c.status) : c.mode
        const hud=(label+' - '+action).replace(/[^a-zA-Z0-9-]/g,'_').slice(0,42)
        if(helper.stdin.writable)helper.stdin.write([epoch,...output,hud].join(' ')+'\n')
        socket.write((epoch?(c.status||c.mode):'GTA waiting')+'\n')
      }
    })
  }
  receive.active=()=>!!active
  return receive
}
module.exports={createReceiver}
