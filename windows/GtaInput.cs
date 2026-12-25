using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

// Runs without elevation. Only the foreground GTA V Enhanced window is eligible.
class GtaInput {
 class Indicator : Form {
   public Label info=new Label();
   public Indicator(){
     FormBorderStyle=FormBorderStyle.None;ShowInTaskbar=false;TopMost=true;
     StartPosition=FormStartPosition.Manual;Width=370;Height=52;Opacity=.90;
     BackColor=System.Drawing.Color.FromArgb(16,23,30);
     info.ForeColor=System.Drawing.Color.FromArgb(125,242,206);
     info.Font=new System.Drawing.Font("Segoe UI",13,System.Drawing.FontStyle.Bold);
     info.Dock=DockStyle.Fill;info.TextAlign=System.Drawing.ContentAlignment.MiddleCenter;
     Controls.Add(info);
   }
   protected override bool ShowWithoutActivation {get{return true;}}
   protected override CreateParams CreateParams {
     get{var p=base.CreateParams;p.ExStyle|=0x08000000|0x80|0x20;return p;}
   }
 }
 static Indicator hud;
 [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr w,out int pid);
 [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
 [DllImport("user32.dll")] static extern uint SendInput(uint count,Input[] inputs,int size);
 [DllImport("user32.dll")] static extern IntPtr SetWindowsHookEx(int type,Callback cb,IntPtr module,int thread);
 [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr h,int code,IntPtr msg,IntPtr data);
 [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(IntPtr handle);
 [DllImport("kernel32.dll")] static extern IntPtr GetModuleHandle(string name);
 delegate IntPtr Callback(int code,IntPtr msg,IntPtr data);
 [StructLayout(LayoutKind.Sequential)] struct Input {public uint type;public Union u;}
 [StructLayout(LayoutKind.Explicit)] struct Union {
   [FieldOffset(0)]public Mouse m;[FieldOffset(0)]public Keyboard k;
 }
 [StructLayout(LayoutKind.Sequential)] struct Mouse {public int x,y;public uint data,flags,time;public UIntPtr extra;}
 [StructLayout(LayoutKind.Sequential)] struct Keyboard {public ushort vk,scan;public uint flags,time;public UIntPtr extra;}
 static readonly Callback callback=Switch;
 static readonly Stopwatch clock=Stopwatch.StartNew();
 static long Now {get{return clock.ElapsedMilliseconds;}}
 static IntPtr target,hook;
 static bool pressed,failed,dry,quit,phone;
 static int epoch,mask,pan,pulse;
 static long heartbeat,until,lastPan;
 static readonly int[] keys={17,31,30,32,42,57,256}; // W S A D Shift Space RMB
 static readonly int[] taps={0,33,57,16,19,15,28,1,328,336,331,333,257,18,46,16,47,0,14,16};
 static bool InGame(){
   IntPtr w=GetForegroundWindow();int pid;
   if(w==IntPtr.Zero)return false;
   GetWindowThreadProcessId(w,out pid);
   try{using(var p=Process.GetProcessById(pid))return p.ProcessName=="GTA5_Enhanced";}
   catch{return false;}
 }
 static bool Active(){return dry||(target!=IntPtr.Zero&&GetForegroundWindow()==target);}
 static void Emit(int key,bool down,int dx){
   if(dry){Console.WriteLine("test {0} {1}",key,down);return;}
   if(down&&!Active())return;
   Input i=new Input();
   if(key==256||key==257||key==0){
     i.u.m.x=dx;i.u.m.flags=(uint)(key==0?1:key==256?(down?8:16):(down?2:4));
   }else{
     i.type=1;i.u.k.scan=(ushort)(key&255);i.u.k.flags=(uint)(8|(down?0:2)|(key>255?1:0));
   }
   if(SendInput(1,new[]{i},Marshal.SizeOf(typeof(Input)))!=1)failed=true;
 }
 static void Apply(int next){
   for(int n=0;n<keys.Length;n++)if(((mask^next)&(1<<n))!=0)Emit(keys[n],(next&(1<<n))!=0,0);
   mask=next;
 }
 static void EndPulse(){if(pulse!=0){Emit(pulse,false,0);pulse=0;}}
 static void Reset(){
   Apply(0);EndPulse();pan=0;pressed=false;target=IntPtr.Zero;
   if(hud!=null)hud.Hide();
   if(hook!=IntPtr.Zero){UnhookWindowsHookEx(hook);hook=IntPtr.Zero;}
 }
 static IntPtr Switch(int code,IntPtr msg,IntPtr data){
   if(code>=0&&Active()&&Marshal.ReadInt32(data)==32&&(Marshal.ReadInt32(data,8)&16)==0){
     bool next=(Marshal.ReadInt32(data,8)&128)==0;
     if(pressed!=next){pressed=next;Console.WriteLine(next?"down":"up");}
     return (IntPtr)1;
   }
   return CallNextHookEx(IntPtr.Zero,code,msg,data);
 }
 static void Command(string line){
   if(line==null||line=="off"){quit=true;return;}
   heartbeat=Now;
   if(!Active())return;
   var a=line.Split(' ');int id,next,dx,tap;
   if((a.Length!=4&&a.Length!=5)||!int.TryParse(a[0],out id)||id!=epoch||!int.TryParse(a[1],out next)||next<0||next>127||
    !int.TryParse(a[2],out dx)||Math.Abs((long)dx)>1||!int.TryParse(a[3],out tap)||tap<0||tap>=taps.Length)return;
   Apply(next);pan=dx;
   if(a.Length==5&&hud!=null&&Active()){
     hud.info.Text=a[4].Replace('_',' ');
     if(!hud.Visible){
       var bounds=Screen.FromHandle(target).Bounds;
       hud.Left=bounds.Left+(bounds.Width-hud.Width)/2;hud.Top=bounds.Top+15;hud.Show();
     }
   }
   if(tap!=0){EndPulse();pulse=taps[tap];Emit(pulse,true,0);until=Now+85;}
 }
 static void Pump(){
   if(quit||failed||Now-heartbeat>450||(GetAsyncKeyState(27)&0x8000)!=0){
     Reset();Console.WriteLine(failed?"error":"off");Application.ExitThread();return;
   }
   if(target!=IntPtr.Zero&&!Active()){Reset();Console.WriteLine("waiting");}
   if(target==IntPtr.Zero&&InGame()&&(phone||(GetAsyncKeyState(32)&0x8000)==0)){
     target=GetForegroundWindow();
     if(!InGame()||!Active()){target=IntPtr.Zero;return;}
     if(!phone){
       hook=SetWindowsHookEx(13,callback,GetModuleHandle(null),0);
       if(hook==IntPtr.Zero){failed=true;return;}
     }
     Console.WriteLine("active "+(++epoch));
   }
   if(pulse!=0&&Now>=until)EndPulse();
   if(pan!=0&&Now-lastPan>=16){Emit(0,true,pan*11);lastPan=Now;}
 }
 static void Main(string[] args){
   phone=args.Length==1&&args[0]=="--phone";
   if(args.Length==1&&args[0]=="--test"){
     dry=true;Command("0 1 0 0");Command("0 5 0 0");Command("0 0 0 1");Reset();
     if(mask!=0||pulse!=0||Marshal.SizeOf(typeof(Input))!=40)Environment.Exit(1);
     return;
   }
   hud=new Indicator();
   var ui=new Control();var handle=ui.Handle;
   var thread=new Thread(delegate(){
     try{while(true){var line=Console.ReadLine();ui.BeginInvoke(new Action<string>(Command),line);if(line==null||line=="off")break;}}
     catch{quit=true;}
   });thread.IsBackground=true;thread.Start();
   var timer=new System.Windows.Forms.Timer();timer.Interval=15;timer.Tick+=(s,e)=>Pump();
   heartbeat=Now;timer.Start();Console.WriteLine("waiting");
   try{Application.Run();}finally{Reset();}
 }
}
