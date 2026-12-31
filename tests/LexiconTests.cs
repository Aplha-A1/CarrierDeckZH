using System;
using System.IO;
using System.Text.RegularExpressions;
using System.Linq;
using CarrierDeckZH;
class Checks {
 static int n;
 static void Eq(string a,string b){if(a!=b)throw new Exception("expected "+b+" / got "+a);n++;}
 static string[] full={"SUBMARINE","SURFACE","SPEC OPS","ELECTRONIC WARFARE","AMPHIBIOUS","CLOSE AIR SUPPORT","FLEET LOGISTICS","SEA RESCUE"};
 static string[] codes={"SUB","SUR","SPE","EWA","AMP","CAS","FLG","RES"};
 static void Main(){
  var lex=new Lexicon("translations");
  Console.WriteLine("Unique: "+lex.Count+"; patterns: "+lex.Templates);
  int rich=0;
  foreach(string file in Directory.GetFiles("translations","*.tsv")){
    if(file.EndsWith("patterns.tsv"))continue;
    foreach(string line in File.ReadAllLines(file)){
     if(line.StartsWith("#")||line.Length==0)continue;
     var a=line.Replace("\\r\\n","\n").Replace("\\n","\n").Split('\t');
     string path=a.Length==3?"Canvas/"+a[2]:null;
     string en=a[0].Trim(),zh=a[1].Trim();
     Eq(lex.Render(en,path)??en,zh);
     Eq(lex.Render(en.ToUpperInvariant(),path)??en,zh);
     Eq(en.Split('\n').Length.ToString(),zh.Split('\n').Length.ToString());
     Eq(string.Join("",Regex.Matches(en,@"<[^>]+>|\{\d[^}]*\}").Cast<Match>().Select(m=>m.Value).ToArray()),
        string.Join("",Regex.Matches(zh,@"<[^>]+>|\{\d[^}]*\}").Cast<Match>().Select(m=>m.Value).ToArray()));
     if(en.Contains("<color=")){
       rich++;
       en=Regex.Replace(en,@"<color=#?\{[^}]+\}>","<color=#ff2a4bff>");
       for(int i=0;i<codes.Length;i++)en=en.Replace("["+codes[i]+"]","["+full[i]+"]");
       zh=Regex.Replace(zh,@"<color=#?\{[^}]+\}>","<color=#ff2a4bff>");
       Eq(lex.Render(en,path),zh);
     }
    }
  }
  Eq(lex.Render("QUICK GAME\nCAPTAIN",null),"快速游戏\n海军上校");
  Eq(lex.Render("DEFEAT 23 ENEMIES",null),"消灭 23 个目标");
  Eq(lex.Render("BEST: 15:06.31",null),"最佳：15:06.31");
  Eq(lex.Render("AIR mission queued. New aircraft on the way.",null),"AIR 任务已加入队列。新机正在飞来。");
  Eq(lex.Render("LAUNCH\nRequires fuel",null),"放飞\n需要加油");
  Eq(lex.Render("Seahawk (Damaged)",null),"“海鹰”（受损）");
  Eq(lex.Render("  SURVIVAL\r\nLIEUTENANT ",null),"  生存模式\r\n海军上尉 ");
  Eq(lex.Render("AIR\nAlready loaded","Canvas/RadialMenu/InfoText"),"AIR 对空\n已挂载");
  Eq(lex.Render("LAUNCH","Canvas/Menu/Label"),"起飞");
  Eq(lex.Render("LAUNCH","Canvas/RadialMenu/InfoText"),"放飞");
  Eq(lex.Render("<size=20>BEST</size>\n<color=#FFC300FF>00:00.00</color>",null),"<size=20>最佳</size>\n<color=#FFC300FF>00:00.00</color>");
  foreach(string v in new[]{"usa_air20","totalEnemies","00:01.72","92.12%","AIR","F18","random user text",null,""})Eq(lex.Render(v,null),null);
  Console.WriteLine("PASS "+n+" checks, rich text cases "+rich);
 }
}

