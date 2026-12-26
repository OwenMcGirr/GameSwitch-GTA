"""Run an isolated switch and fake PC against the Mac model, without a camera."""
from pathlib import Path
import os, socket, subprocess, threading, time
d=Path("build/usb-test")
d.mkdir(parents=True,exist_ok=True)
for name in ["USB","Server"]:
    src=Path("Sources/"+name+".swift").read_text()
    for a,b in [("43768","53768"),("43766","53766")]:
        src=src.replace(a,b)
    (d/(name+".swift")).write_text(src)
model=Path("Sources/main.swift").read_text().split("struct Preview")[0].replace("usb.start()","usb.start(setup: false)")
(d/"main.swift").write_text(model+"""
assert(USB.galaxy("serial device usb:1 model:Example transport_id:3", model:"Example") == "3")
assert(USB.galaxy("serial device usb:1 model:Other transport_id:1", model:"Example") == nil)
let m = Model()
m.start()
m.focus(true)
let originalCamera = Camera()
m.camera = originalCamera
m.running = true
m.controls.press()
for i in 0..<45 { _ = m.controls.feed(Sample(yaw:0),Double(i)/30) }
m.controls.press()
for i in 0..<90 { _ = m.controls.feed(Sample(yaw:0.1),1.5+Double(i)/30) }
_ = m.controls.feed(Sample(yaw:0),5)
_ = m.controls.feed(Sample(yaw:0),5.3)
assert(m.controls.phase == .ready)
extension Model {
    func simulate() {
        assert(camera === originalCamera && running)
        if suspended { assert(cameraStatus.contains("USB lost")) }
        if suspended || FileManager.default.fileExists(atPath: "build/usb-test/no-frames") { return }
        if FileManager.default.fileExists(atPath: "build/usb-test/no-yaw") {
            receive(nil, at: now(), facePresent: true)
            return
        }
        if FileManager.default.fileExists(atPath: "build/usb-test/no-face") {
            receive(nil, at: now())
            return
        }
        let turning = FileManager.default.fileExists(atPath: "build/usb-test/turn")
        receive(Sample(yaw:turning ? 0.1 * 1.10 : 0), at: now())
    }
}
Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { _ in m.simulate() }
RunLoop.main.run()
""")
subprocess.run(["swiftc","Sources/Config.swift","Sources/Controls.swift","Sources/Camera.swift","Sources/Scan.swift",*d.glob("*.swift"),"-o",d/"test"],check=True)
turn=d/"turn"
turn.unlink(missing_ok=True)
partial=d/"no-yaw"
partial.unlink(missing_ok=True)
silent=d/"no-frames"
silent.unlink(missing_ok=True)
marker=d/"no-face"
marker.unlink(missing_ok=True)
p=subprocess.Popen([d/"test"], env=dict(os.environ, GS_MAC_IP="127.0.0.1", GS_PC_IP="127.0.0.1"))
def connect(port):
    for _ in range(100):
        try:return socket.create_connection(("127.0.0.1",port),1)
        except ConnectionRefusedError:time.sleep(.02)
    raise RuntimeError("no listener")
try:
    pc=connect(53766)
    reply=b"Walk\n"
    edges=[]
    frames=[]
    def receiver(pc):
        for line in pc.makefile("rb"):
            frames.append((line,time.monotonic()))
            if not edges or edges[-1][0]!=line:edges.append((line,time.monotonic()))
            try:
                pc.sendall(reply)
            except (BrokenPipeError, ConnectionResetError):
                return
    reader=threading.Thread(target=receiver,args=(pc,),daemon=True)
    reader.start()
    phone=connect(53768)
    def pulse(state,n):
        for _ in range(n):
            phone.sendall(state)
            assert phone.recv(1)==b"+"
            time.sleep(.045)
    pulse(b"0",4)
    pulse(b"1",2);pulse(b"0",2)
    pulse(b"1",42);pulse(b"0",3)
    pulse(b"1",2);phone.close()
    time.sleep(.15)
    phone=connect(53768)
    phone.sendall(b"1")
    assert phone.recv(1)==b""
    phone.close()
    phone=connect(53768)
    pulse(b"0",6);pulse(b"1",2)
    time.sleep(.35)
    states=[int(line.split()[1]) for line,t in edges]
    print(states)
    assert states==[4,0,1,0,1,0,1,4,0,1,4]
    hold=edges[5][1]-edges[4][1]
    assert hold>=2
    phone.close()
    phone=connect(53768)
    pulse(b"0",7)
    reply=b"Reverse\n"
    pulse(b"1",3)
    turn.touch()
    pulse(b"1",5)
    assert edges[-2][0]==b"GS1 0 C\n" and edges[-1][0]==b"GS1 0 -\n",edges
    reply=b"Scan Drive\n"
    pulse(b"1",3)
    turn.unlink()
    pulse(b"0",2)
    assert edges[-1][0]==b"GS1 0 -\n"
    assert sum(line.endswith(b"C\n") for line,t in edges)==1
    assert not any(line.endswith(b"R\n") for line,t in edges)
    start=len(edges)
    pulse(b"1",4)
    reply=b"Scan Drive\n"
    pulse(b"1",17)
    reply=b"Reverse\n"
    pulse(b"1",8)
    pulse(b"0",6)
    assert [line for line,t in edges[start:]]==[b"GS1 0 R\n",b"GS1 0 -\n"],edges
    # Normal PC status transitions must not send idle or reset the camera.
    start=len(frames)
    for reply in [b"Mac connected\n",b"GTA waiting\n",b"Drive\n",b"Walk\n"]:
        pulse(b"0",4)
    assert all(line==b"GS1 0 -\n" for line,t in frames[start:])
    # Select Run in the second slot and hold past the Walk acknowledgment.
    start=len(edges)
    reply=b"Scan Walk\n"
    pulse(b"0",12)
    pulse(b"1",3)
    reply=b"Walk\n"
    pulse(b"1",6)
    pulse(b"0",4)
    assert [line for line,t in edges[start:]]==[b"GS1 0 S\n",b"GS1 0 -\n"],edges
    print("Run sent once, Walk acknowledgment and release stayed neutral")
    # Select Fight with a held F1. No attack until a fresh press.
    start=len(edges)
    reply=b"Scan Walk\n"
    ack=time.monotonic()
    while time.monotonic()-ack < 1.0: pulse(b"0",1)
    pulse(b"1",3)
    reply=b"Fight\n"
    pulse(b"1",7)
    pulse(b"0",4)
    assert [line for line,t in edges[start:]]==[b"GS1 0 B\n",b"GS1 0 -\n"],edges
    pulse(b"1",2);pulse(b"0",3)
    assert [line for line,t in edges[-2:]]==[b"GS1 1 -\n",b"GS1 0 -\n"]
    turn.touch()
    pulse(b"0",5)
    assert edges[-2][0]==b"GS1 0 C\n"
    turn.unlink()
    print("Fight sent once, selection consumed, fresh attack and stop passed")
    # W waits for the PC, ignores stale parent replies and consumes F1.
    def open_weapons():
        global reply
        start=len(edges)
        reply=b"Scan Walk\n"
        ack=time.monotonic()
        while time.monotonic()-ack < 1.4: pulse(b"0",1)
        pulse(b"1",6)
        assert [line for line,t in edges[start:]]==[b"GS1 0 W\n",b"GS1 0 -\n"]
        reply=b"Scan Weapons\n"
        ack=time.monotonic()
        pulse(b"1",4)
        pulse(b"0",2)
        assert len(edges)==start+2
        return ack
    ack=open_weapons()
    start=len(edges)
    while time.monotonic()-ack < 0.6: pulse(b"0",1)
    pulse(b"1",3)
    reply=b"Walk\n"
    pulse(b"1",5)
    pulse(b"0",5)
    assert [line for line,t in edges[start:]]==[b"GS1 0 8\n",b"GS1 0 -\n"]
    ack=open_weapons()
    marker.touch()
    start=len(edges)
    pulse(b"0",6)
    pulse(b"1",2)
    while time.monotonic()-ack < 12.25: pulse(b"0",1)
    assert [line for line,t in edges[start:]]==[b"GS1 0 X\n",b"GS1 0 -\n"]
    assert 11.99 <= edges[start][1]-ack < 12.2
    reply=b"Walk\n"
    pulse(b"0",3)
    marker.unlink()
    pulse(b"0",8)
    print("Weapons handshake, release, digit, tracking lock and 12s timeout passed")
    # Simulate one missing landmark at the transition out of a healthy cancel.
    reply=b"Scan Walk\n"
    ack=time.monotonic()
    while time.monotonic()-ack < 2.6: pulse(b"0",1)
    pulse(b"1",1)
    assert edges[-1][0]==b"GS1 0 X\n" or edges[-2][0]==b"GS1 0 X\n"
    start=len(frames)
    partial.touch()
    pulse(b"0",1)
    reply=b"Walk\n"
    pulse(b"0",2)
    partial.unlink()
    pulse(b"0",6)
    assert all(line==b"GS1 0 -\n" for line,t in frames[start:]),frames[start:]
    print("Healthy cancel, brief miss and PC status transitions kept neutral")
    turn.touch()
    pulse(b"0",5)
    assert edges[-2][0]==b"GS1 0 C\n"
    trigger=edges[-2][1]
    ack=time.monotonic()
    reply=b"Scan Walk\n"
    turn.unlink()
    start=len(edges)
    pulse(b"0",5)
    marker.touch()
    pulse(b"0",2)
    marker.unlink()
    partial.touch()
    pulse(b"0",26)
    partial.unlink()
    while time.monotonic()-ack < 8.65: pulse(b"0",1)
    assert 8.39<=edges[start][1]-ack<8.6 and edges[start][1]-trigger<9.4
    assert [line for line,t in edges[start:]]==[b"GS1 0 X\n",b"GS1 0 -\n"],edges
    # Retry immediately after three passes, with neutral observed during the panel.
    reply=b"Walk\n"
    pulse(b"0",2)
    turn.touch()
    pulse(b"0",6)
    assert edges[-2][0]==b"GS1 0 C\n",edges
    # No Scan acknowledgment. Never resend C for the same held turn.
    start=len(edges)
    pulse(b"0",18)
    assert not edges[start:]
    turn.unlink()
    pulse(b"0",5)
    turn.touch()
    pulse(b"0",5)
    assert edges[-2][0]==b"GS1 0 C\n" and len(edges)>start
    turn.unlink()
    print("Stopped C, brief loss, timeout retry and missing acknowledgment passed")
    reply=b"Scan Drive\n"
    pulse(b"0",4)
    phone.close()
    time.sleep(.15)
    assert edges[-1][0]==b"GS1 4 -\n"
    print("Scan selection, held release, stale replies, Reverse, timeout and USB loss passed")
    reply=b"Drive\n"
    phone=connect(53768)
    pulse(b"0",8)
    # No callbacks at all before acknowledgment and through three Drive passes.
    turn.touch()
    pulse(b"0",5)
    assert edges[-2][0]==b"GS1 0 C\n"
    trigger=edges[-2][1]
    silent.touch()
    turn.unlink()
    start=len(frames)
    pulse(b"0",6)
    ack=time.monotonic()
    reply=b"Scan Drive\n"
    pulse(b"0",3)
    pulse(b"1",2);pulse(b"0",2)
    while time.monotonic()-ack < 0.9: pulse(b"0",1)
    pulse(b"1",2);pulse(b"0",2)
    while time.monotonic()-ack < 6.25: pulse(b"0",1)
    during=frames[start:]
    assert all(line in (b"GS1 0 -\n",b"GS1 0 X\n") for line,_ in during),during
    x,=[t for line,t in during if line==b"GS1 0 X\n"]
    assert 5.99<=x-ack<6.2 and x-trigger<7
    assert max(b[1]-a[1] for a,b in zip(during,during[1:]))<.18
    reply=b"Drive\n"
    pulse(b"0",4)
    assert edges[-1][0]==b"GS1 4 -\n"
    silent.unlink()
    pulse(b"0",8)
    # Loss mid-scan blocks Run and Fight. Recovery cannot replay a held press.
    ack=time.monotonic()
    reply=b"Scan Walk\n"
    pulse(b"0",4)
    marker.touch()
    pulse(b"0",6)
    start=len(edges)
    pulse(b"1",2)
    pulse(b"0",2)
    while time.monotonic()-ack < 1.0: pulse(b"0",1)
    pulse(b"1",2)
    marker.unlink()
    while time.monotonic()-ack < 2.1: pulse(b"1",1)
    pulse(b"0",2)
    assert len(edges)==start,edges
    pulse(b"1",1);pulse(b"0",2)
    assert edges[-2][0]==b"GS1 0 M\n",edges
    reply=b"Walk\n"
    pulse(b"0",6)
    # Cancel stays live during full loss.
    ack=time.monotonic()
    reply=b"Scan Walk\n"
    pulse(b"0",4)
    silent.touch()
    while time.monotonic()-ack < 2.6: pulse(b"0",1)
    pulse(b"1",2);pulse(b"0",2)
    assert edges[-2][0]==b"GS1 0 X\n",edges
    reply=b"Walk\n"
    pulse(b"0",5)
    assert edges[-1][0]==b"GS1 4 -\n"
    silent.unlink()
    pulse(b"0",8)
    # Ordinary gameplay still expires to idle while held.
    pulse(b"1",3)
    silent.touch()
    pulse(b"1",7)
    assert [l for l,t in edges[-2:]]==[b"GS1 1 -\n",b"GS1 4 -\n"]
    pulse(b"0",2)
    silent.unlink()
    pulse(b"0",8)
    print("Pre-ack and sustained loss, heartbeat, timeout, cancel, recovery and movement safety passed")
    reply=b"Scan Drive\n"
    pulse(b"0",4)
    pc.shutdown(socket.SHUT_RDWR)
    reader.join(1)
    pc.close()
    pulse(b"0",4)
    pc=connect(53766)
    reply=b"Walk\n"
    edges=[]
    reader=threading.Thread(target=receiver,args=(pc,),daemon=True)
    reader.start()
    pulse(b"0",8)
    assert [line for line,t in edges]==[b"GS1 4 -\n",b"GS1 0 -\n"],edges
    print("Tracking loss, stale scan suppression and PC reconnection passed")
finally:
    silent.unlink(missing_ok=True)
    partial.unlink(missing_ok=True)
    turn.unlink(missing_ok=True)
    marker.unlink(missing_ok=True)
    if "reader" in globals() and reader.is_alive():
        pc.shutdown(socket.SHUT_RDWR)
        reader.join(1)
    p.terminate();p.wait()
