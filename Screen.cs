using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Collections.Generic;
public static class ZzzScreen {
 [StructLayout(LayoutKind.Sequential)] public struct Rect {public int Left,Top,Right,Bottom;}
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h,out Rect r);
 [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
 [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr value);
 [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr h,uint flags);
 [StructLayout(LayoutKind.Sequential)] struct MonitorInfo {public int size;public Rect monitor,work;public uint flags;}
 [DllImport("user32.dll",CharSet=CharSet.Auto)] static extern bool GetMonitorInfo(IntPtr monitor,ref MonitorInfo info);
 public static void EnableDpiAwareness(){
  try{if(SetProcessDpiAwarenessContext(new IntPtr(-4)))return;}catch(EntryPointNotFoundException){}
  SetProcessDPIAware();
 }
 static bool SameRect(Rect a,Rect b){return a.Left==b.Left&&a.Top==b.Top&&a.Right==b.Right&&a.Bottom==b.Bottom;}
 static Rect lastBounds;
 static IntPtr lastWindow=IntPtr.Zero;
 static Rect FullScreenBounds(IntPtr h){
  Rect r=Bounds(h);int w=r.Right-r.Left,hh=r.Bottom-r.Top;
  if(!((w==1920&&hh==1080)||(w==2560&&hh==1440)||(w==3840&&hh==2160)))throw new Exception("Unsupported resolution: use 1920x1080, 2560x1440 or 3840x2160 full screen");
  MonitorInfo info=new MonitorInfo();info.size=Marshal.SizeOf(typeof(MonitorInfo));
  if(!GetMonitorInfo(MonitorFromWindow(h,2),ref info)||!SameRect(r,info.monitor))throw new Exception("Game window must cover one monitor completely");
  return r;
 }
 static Rect VerifyInputBounds(IntPtr h,int pid){
  CheckFocus(h,pid);
  Rect r=FullScreenBounds(h);
  if(lastWindow!=h||!SameRect(r,lastBounds))throw new Exception("Window changed since recognition");
  return r;
 }
 [DllImport("user32.dll")] static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] static extern void mouse_event(uint f,uint x,uint y,int data,UIntPtr info);
 [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int key);
 [DllImport("user32.dll")] static extern void keybd_event(byte key,byte scan,uint flags,UIntPtr info);
 [StructLayout(LayoutKind.Sequential)] struct KeyboardInput {public ushort vk,scan;public uint flags,time;public UIntPtr extra;}
 [StructLayout(LayoutKind.Sequential)] struct MouseInput {public int dx,dy;public uint data,flags,time;public UIntPtr extra;}
 [StructLayout(LayoutKind.Explicit)] struct InputUnion {[FieldOffset(0)] public KeyboardInput keyboard;[FieldOffset(0)] public MouseInput mouse;}
 [StructLayout(LayoutKind.Sequential)] struct Input {public uint type;public InputUnion u;}
 [DllImport("user32.dll",SetLastError=true)] static extern uint SendInput(uint n,Input[] data,int size);
 static void CheckFocus(IntPtr h,int pid){
  if((GetAsyncKeyState(0x7B)&0x8000)!=0)throw new Exception("F12 cancelled");
  if(GetForegroundWindow()!=h||ForegroundPid()!=pid)throw new Exception("Focus lost");
 }
 static void SendEscape(uint flags){
  Input a=new Input();a.type=1;a.u.keyboard.scan=1;a.u.keyboard.flags=flags;
  if(SendInput(1,new Input[]{a},Marshal.SizeOf(typeof(Input)))!=1)throw new Exception("Windows did not accept keyboard input");
 }
 public static void Escape(IntPtr h,int pid){
  VerifyInputBounds(h,pid);
  SendEscape(8);
  try{System.Threading.Thread.Sleep(140);}finally{SendEscape(10);}
 }
 public static void EscapeLegacy(IntPtr h,int pid){
  VerifyInputBounds(h,pid);
  keybd_event(0x1B,1,0,UIntPtr.Zero);
  try{System.Threading.Thread.Sleep(140);}finally{keybd_event(0x1B,1,2,UIntPtr.Zero);}
 }
 public static Rect Bounds(IntPtr h){Rect r;if(!GetWindowRect(h,out r))throw new Exception("Window bounds unavailable");return r;}
 public static int ForegroundPid(){uint pid;GetWindowThreadProcessId(GetForegroundWindow(),out pid);return (int)pid;}
 public static Bitmap Capture(IntPtr h,int pid){
  CheckFocus(h,pid);
  Rect r=FullScreenBounds(h);int w=r.Right-r.Left,hh=r.Bottom-r.Top;
  using(Bitmap b=new Bitmap(w,hh,PixelFormat.Format24bppRgb)){
   using(Graphics g=Graphics.FromImage(b)){g.CopyFromScreen(r.Left,r.Top,0,0,new Size(w,hh));}
   CheckFocus(h,pid);
   if(!SameRect(r,FullScreenBounds(h)))throw new Exception("Window changed during capture");
   Bitmap scaled=new Bitmap(2048,1152,PixelFormat.Format24bppRgb);
   try{
    using(Graphics g=Graphics.FromImage(scaled)){g.InterpolationMode=System.Drawing.Drawing2D.InterpolationMode.HighQualityBilinear;g.DrawImage(b,0,0,2048,1152);}
    lastBounds=r;lastWindow=h;
    return scaled;
   }catch{scaled.Dispose();throw;}
  }
 }
 public static void Click(IntPtr h,int pid,int x,int y){
  Rect r=VerifyInputBounds(h,pid);
  if(x<0||x>=2048||y<0||y>=1152)throw new Exception("Click outside normalized game area");
  int w=r.Right-r.Left,hh=r.Bottom-r.Top;
  int sx=r.Left+Math.Min(w-1,(int)Math.Round(x*w/2048.0));
  int sy=r.Top+Math.Min(hh-1,(int)Math.Round(y*hh/1152.0));
  if(!SetCursorPos(sx,sy))throw new Exception("Cursor positioning failed");
  VerifyInputBounds(h,pid);
  mouse_event(2,0,0,0,UIntPtr.Zero);
  try{System.Threading.Thread.Sleep(55);}finally{mouse_event(4,0,0,0,UIntPtr.Zero);}
 }
 static byte[] Mask(Bitmap src,bool red){
  using(Bitmap b=new Bitmap(src.Width,src.Height,PixelFormat.Format24bppRgb)){
   using(Graphics g=Graphics.FromImage(b)){g.DrawImageUnscaled(src,0,0);}
   BitmapData d=b.LockBits(new Rectangle(0,0,b.Width,b.Height),ImageLockMode.ReadOnly,PixelFormat.Format24bppRgb);
   try{
    byte[] raw=new byte[d.Stride*b.Height];Marshal.Copy(d.Scan0,raw,0,raw.Length);
    byte[] m=new byte[b.Width*b.Height];
    for(int y=0;y<b.Height;y++)for(int x=0;x<b.Width;x++){
     int i=y*d.Stride+x*3,B=raw[i],G=raw[i+1],R=raw[i+2];
     m[y*b.Width+x]=(byte)((red?(R>110&&R>G*1.6&&R>B*1.6):(R>155&&G>155&&B>155&&(R+G+B)>555))?1:0);
    }return m;
   }finally{b.UnlockBits(d);}
  }
 }
 // Cache the two screenshot masks only for this frame (all calls are serial).
 static Bitmap maskFrame;
 static byte[] whiteMask,redMask;
 static byte[] ScreenMask(Bitmap frame,bool red){
  if(!Object.ReferenceEquals(maskFrame,frame)){maskFrame=frame;whiteMask=null;redMask=null;}
  if(red){if(redMask==null)redMask=Mask(frame,true);return redMask;}
  if(whiteMask==null)whiteMask=Mask(frame,false);
  return whiteMask;
 }
 public static int[] Find(Bitmap screen,string path,int x0,int y0,int x1,int y1,bool red=false){
  byte[] a=ScreenMask(screen,red);int W=screen.Width,H=screen.Height;
  using(Bitmap t=new Bitmap(path)){
   byte[] b=Mask(t,false);int w=t.Width,h=t.Height;
   List<int> white=new List<int>(),black=new List<int>(); 
   for(int i=0;i<b.Length;i++)(b[i]!=0?white:black).Add(i/w*W+i%w);
   if(white.Count<10)return null;
   int bestX=-1,bestY=-1;double best=.0,second=.0;
   for(int y=Math.Max(0,y0);y<=Math.Min(H-h,y1);y++)for(int x=Math.Max(0,x0);x<=Math.Min(W-w,x1);x++){
    int start=y*W+x, hits=0, samples=16;
    for(int k=0;k<samples;k++)hits+=a[start+white[k*(white.Count-1)/(samples-1)]];
    if(hits<10)continue;
    int tp=0,fp=0;foreach(int o in white)tp+=a[start+o];
    if(tp<white.Count*.65)continue;
    foreach(int o in black)fp+=a[start+o];
    double score=2.0*tp/(white.Count+tp+fp);
    if(score>best){if(bestX>=0&&(Math.Abs(bestX-x)>w/2||Math.Abs(bestY-y)>h/2))second=Math.Max(second,best);best=score;bestX=x;bestY=y;}
    else if(bestX>=0&&(Math.Abs(bestX-x)>w/2||Math.Abs(bestY-y)>h/2))second=Math.Max(second,score);
   }
   if(best<.78 || (second>.78&&best-second<.035))return null;
   return new int[]{bestX+w/2,bestY+h/2,(int)(best*100)};
  }
 }
}
