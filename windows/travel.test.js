const {test}=require('node:test')
const assert=require('node:assert/strict')
const Travel=require('./travel')

function scan(mode='Walk'){
  const c=new Travel(mode)
  c.update(0,'-',0)
  c.update(2,'C',100)
  assert.equal(c.status,'Scan '+mode)
  return c
}

test('Run holds W and Shift through steering, then stops and returns to plain walking',()=>{
  const c=scan()
  assert.deepEqual(c.update(0,'S',5800),[17,0,0])
  assert.equal(c.status,'Walk')
  assert.deepEqual(c.update(1,'-',6000),[17,-1,0])
  assert.deepEqual(c.update(2,'-',6100),[17,1,0])
  assert.deepEqual(c.update(2,'C',6300),[0,0,0])
  assert.equal(c.status,'Scan Walk')
  assert.deepEqual(c.update(0,'F',6800),[1,0,0])
})

test('tracking loss releases Run and a fresh tap walks',()=>{
  const c=scan()
  c.update(0,'S',500)
  assert.deepEqual(c.update(4,'-',550),[0,0,0])
  c.update(0,'-',600)
  c.update(1,'-',700)
  assert.deepEqual(c.update(0,'-',800),[1,0,0])
})

test('Run requires a current Walk scan and neutral input',()=>{
  const c=scan()
  assert.deepEqual(c.update(1,'S',500),[0,0,0])
  assert.deepEqual(c.update(0,'S',9500),[0,0,0])
  assert.deepEqual(c.update(0,'S',9600),[0,0,0])
  const d=scan('Drive')
  assert.deepEqual(d.update(0,'S',500),[32,0,0])
  assert.deepEqual(d.update(0,'R',600),[2,0,0])
  assert.deepEqual(d.update(2,'-',700),[10,0,0])
})

test('Fight aims on selection, then attacks once per short press',()=>{
  const c=scan()
  assert.deepEqual(c.update(0,'B',5900),[64,0,0])
  assert.equal(c.status,'Fight')
  assert.deepEqual(c.update(0,'-',6000),[64,0,0])
  assert.deepEqual(c.update(1,'-',6100),[64,0,0])
  assert.deepEqual(c.update(0,'-',6200),[64,0,12])
  assert.deepEqual(c.update(0,'-',6250),[64,0,0])
  assert.deepEqual(c.update(2,'-',6300),[64,1,0])
  c.update(1,'-',6500)
  assert.deepEqual(c.update(1,'-',6950),[64,-1,0])
  assert.deepEqual(c.update(1,'-',9000),[64,-1,0])
  assert.deepEqual(c.update(0,'-',9100),[64,0,0])
  assert.equal(c.mode,'Walk')
})

test('stop and tracking loss clear aim and pending attacks',()=>{
  for(const [bits,event,status] of [[2,'C','Scan Walk'],[4,'-','Walk']]){
    const c=scan()
    c.update(0,'B',500)
    c.update(1,'-',600)
    assert.deepEqual(c.update(bits,event,650),[0,0,0])
    assert.equal(c.status,status)
    assert.deepEqual(c.update(0,'-',700),[0,0,0])
  }
})

test('Fight only starts from a neutral Walk scan, remaining rows still work on pass three',()=>{
  const c=scan()
  assert.deepEqual(c.update(1,'B',400),[0,0,0])
  assert.deepEqual(c.update(0,'M',7800),[0,0,0])
  assert.equal(c.status,'Drive')
  const d=scan('Drive')
  assert.deepEqual(d.update(0,'B',600),[32,0,0])
  assert.deepEqual(d.update(0,'-',7100),[32,0,0])
  assert.equal(d.status,'Drive')
})

test('weapon slots tap once and do not enter Fight or move',()=>{
  for(let n=1;n<=9;n++){
    const c=scan()
    assert.deepEqual(c.update(0,'W',6900),[0,0,0])
    assert.equal(c.status,'Scan Weapons')
    assert.deepEqual(c.update(0,String(n),18800),[0,0,20+n])
    assert.equal(c.status,'Walk')
    assert.deepEqual(c.update(0,String(n),18900),[0,0,0])
    assert.deepEqual(c.update(2,'-',19000),[0,0,0])
    assert.equal(c.fighting,false)
  }
})

test('weapon selection requires its own Walk submenu and neutral switch',()=>{
  const d=scan('Drive')
  assert.deepEqual(d.update(0,'W',500),[32,0,0])
  assert.equal(d.status,'Scan Drive')
  for(const [bits,event,time] of [[4,'-',950],[0,'X',950],[0,'6',13900]]){
    const c=scan()
    assert.deepEqual(c.update(0,'6',500),[0,0,0])
    c.update(0,'W',900)
    assert.deepEqual(c.update(1,'6',920),[0,0,0])
    assert.deepEqual(c.update(0,'B',930),[0,0,0])
    assert.deepEqual(c.update(bits,event,time),[0,0,0])
    assert.equal(c.status,'Walk')
    assert.deepEqual(c.update(0,'6',time+1),[0,0,0])
  }
})
