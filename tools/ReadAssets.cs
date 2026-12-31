using System;
using System.Collections.Generic;
using System.Text;
using System.IO;
using System.Text.RegularExpressions;
class ReadAssets {
 static byte[] data;
 static int I(int p){return BitConverter.ToInt32(data,p);}
 static string S(int p){return Encoding.UTF8.GetString(data,p+4,I(p));}
 static string Clean(string s){return s.Replace("\n","\\n").Replace("\r","\\r").Replace("\t","\\t");}
 static void Main(string[] args){
 using(var w=new StreamWriter("extracted/assets.tsv",false,Encoding.UTF8))
 using(var names=new StreamWriter("extracted/names.tsv",false,Encoding.UTF8)){
 w.WriteLine("file\tid\tclass\tscript\tobject\toffset\ttext");
 foreach(string path in Directory.GetFiles(args[0])){
 string file=Path.GetFileName(path);
 if(!Regex.IsMatch(file,@"^(level\d+|(?:resources|sharedassets\d+|globalgamemanagers)\.assets|globalgamemanagers)$")) continue;
 data=File.ReadAllBytes(path);
 if(data[11]!=17 || data[36]!=0) throw new Exception(file);
 int d=data[12]*16777216+data[13]*65536+data[14]*256+data[15];
 int n=I(37),pos=41;int[] types=new int[n];
 for(int a=0;a<n;a++){types[a]=I(pos);pos+=types[a]==114?39:23;}
 int count=I(pos);pos=(pos+7)&~3;
 var go=new Dictionary<int,string>();
 Console.WriteLine(file+" "+count);
 for(int pass=0;pass<2;pass++)
 for(int a=0;a<count;a++){
 int p=pos+20*a,id=I(p),start=d+I(p+8),size=I(p+12),cl=types[I(p+16)];
 if(pass==0){
 if(cl==1)go[id]=S(start+8+12*I(start));
 if(cl==128||cl==115||cl==49||cl==28||cl==213) names.WriteLine(file+"\t"+id+"\t"+cl+"\t"+Clean(S(start)));
 continue;
 }
 if(cl!=114&&cl!=49&&cl!=102)continue;
 string name="";int script=0;
 if(cl==114){script=I(start+20);go.TryGetValue(I(start+4),out name);}
 for(int x=cl==114?28:0;x<=size-4;x+=4){
 int len=I(start+x);
 if(len<1||len>50000||len>size-x-4)continue;
 string val=S(start+x);
 if(Regex.IsMatch(val,@"[\x00-\x08\x0b\x0c\x0e-\x1f\ufffd]")||val.Trim().Length==0)continue;
 w.WriteLine(file+"\t"+id+"\t"+cl+"\t"+script+"\t"+Clean(name??"")+"\t"+x+"\t"+Clean(val));
 x+=(len+3)&~3;
 }
 }
 }
 }}
}
