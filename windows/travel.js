// The Mac sends raw switch edges, right steering and a single C at 110%.
const HOLD_MS=450, MODE_MS=2000
class Travel {
  constructor(mode='Walk'){
    this.mode=mode
    this.reset()
  }
  reset(){
    this.ready=this.moving=this.brake=this.right=false
    this.fighting=this.running=this.reverse=false
    this.scanUntil=null
    this.weapons=false
    this.down=null
    this.changed=false
    this.event='Stopped'
  }
  turn(){return !this.moving?0:this.down!==null?-1:this.right?1:0}
  get status(){
    if(this.scanUntil!==null)return this.weapons?'Scan Weapons':'Scan '+this.mode
    if(this.fighting)return 'Fight'
    return this.reverse?'Reverse':this.mode
  }
  // The Mac times the highlight and sends the selected action, never a row index.
  scan(bits,event,t){
    const idle=[this.brake?32:0,0,0]
    if(t>=this.scanUntil || event==='X'){
      this.scanUntil=null
      this.weapons=false
      this.event=this.brake?'Brake':'Stopped'
      this.ready=bits===0
      return idle
    }
    if(bits!==0)return idle
    if(this.weapons){
      if(!/^[1-9]$/.test(event))return idle
      this.reset()
      this.ready=true
      this.event='Weapon slot '+event
      // Only a number-row tap. Fight still requires its own selection.
      return [0,0,20+Number(event)]
    }
    if(event==='W' && this.mode==='Walk'){
      this.weapons=true
      this.event='Choose weapon'
      this.scanUntil=t+10*400*3+1000
      return idle
    }
    if(!['F','S','B','R','V','M'].includes(event))return idle
    if(event==='R' && this.mode!=='Drive')return idle
    if((event==='S'||event==='B') && this.mode!=='Walk')return idle
    this.reset()
    this.ready=true
    if(event==='B'){
      this.fighting=true
      this.event='Aim'
      return [64,0,0]
    }
    if(event==='M'){
      this.mode=this.mode==='Drive'?'Walk':'Drive'
      return [0,0,0]
    }
    if(event==='V'){
      this.event='Vehicle'
      return [0,0,1]
    }
    this.moving=true
    this.reverse=event==='R'
    this.running=event==='S'
    return this.motion()
  }
  fight(pressed,t){
    // Keep aim held. Only a fresh short press and release triggers attack.
    let attack=false
    if(pressed && this.down===null)this.down=t
    if(!pressed && this.down!==null){
      attack=t-this.down<HOLD_MS
      this.down=null
    }
    const pan=pressed?(t-this.down>=HOLD_MS?-1:0):this.right?1:0
    this.event=attack?'Attack':pan<0?'Left':pan>0?'Right':'Aim'
    return [64,pan,attack?12:0]
  }
  motion(){
    const turn=this.turn()
    // Native key mask: W = 1, Left Shift = 16.
    if(this.mode==='Walk')return [this.running?17:1,turn,0]
    return [(this.reverse?2:1)|(turn<0?4:turn>0?8:0),0,0]
  }
  update(bits,event,t){
    if(bits===4){this.reset();return [0,0,0]}
    if(this.scanUntil!==null)return this.scan(bits,event,t)
    if(!this.ready){
      this.ready=bits===0 && event==='-'
      return [this.brake?32:0,0,0]
    }
    if(event==='C'){
      // One gesture cancels steering, holds the car and starts the scanner.
      this.reset()
      this.brake=this.mode==='Drive'
      this.event='Choose action'
      // Three passes at 400 ms per row plus one second for transport.
      const rows=this.mode==='Walk'?7:5
      this.scanUntil=t+rows*400*3+1000
      return [this.brake?32:0,0,0]
    }
    const pressed=Boolean(bits&1)
    this.right=Boolean(bits&2)
    if(this.fighting)return this.fight(pressed,t)
    if(pressed && this.down===null){
      this.down=t
      this.changed=false
    }
    if(this.down!==null){
      const duration=t-this.down
      if(!this.moving && !this.changed && duration>=MODE_MS){
        this.mode=this.mode==='Walk'?'Drive':'Walk'
        this.changed=true
        this.brake=false
      }
      if(!pressed){
        this.down=null
        if(!this.moving && duration<HOLD_MS){
          this.moving=true
          this.brake=false
        }
      }
    }
    this.event=this.down!==null&&!this.changed?'Hold to switch':this.brake?'Brake':'Stopped'
    if(!this.moving)return [this.brake?32:0,0,0]
    return this.motion()
  }
}
module.exports=Travel
