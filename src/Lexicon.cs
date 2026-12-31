using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;

namespace CarrierDeckZH {
 public sealed class Lexicon {
    readonly Dictionary<string,string> table = new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
    readonly Dictionary<string,string> runtime = new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
    readonly List<KeyValuePair<Regex,string>> patterns = new List<KeyValuePair<Regex,string>>();
    readonly HashSet<string> contextual = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    static readonly Regex Color = new Regex(@"<color=(?:#?\{[A-Z0-9_ ]+\}|#[a-f0-9]{6,8})>", RegexOptions.IgnoreCase);
    static readonly string[] Short = {"SUB","SUR","SPE","EWA","AMP","CAS","FLG","RES"};
    static readonly string[] Full = {"SUBMARINE","SURFACE","SPEC OPS","ELECTRONIC WARFARE","AMPHIBIOUS","CLOSE AIR SUPPORT","FLEET LOGISTICS","SEA RESCUE"};
    public int Count { get { return table.Count; } }
    public int Templates { get { return patterns.Count; } }
    static string Unescape(string s) {return s.Replace("\\r\\n","\n").Replace("\\n","\n").Replace("\\r","\n").Replace("\\t","\t");}
    static string Norm(string s){return s.Replace("\r\n","\n").Replace('\r','\n').Trim();}
    public Lexicon(string dir) {
      foreach(string file in Directory.GetFiles(dir,"*.tsv")){
        int lineNumber=0;
        foreach(string line in File.ReadAllLines(file, new UTF8Encoding(false,true))){
          lineNumber++;
          if(line.Length==0 || line[0]=='#') continue;
          string[] a=line.Split('\t');
          if(a.Length<2 || a.Length>3 || a[0].Length==0 || a[1].Length==0)throw new FormatException(Path.GetFileName(file)+" #"+lineNumber);
          string zh=Norm(Unescape(a[1]));
          if(Path.GetFileName(file)=="patterns.tsv"){
            if(!a[0].StartsWith("^") || !a[0].EndsWith("$")) throw new FormatException("Unanchored pattern");
            patterns.Add(new KeyValuePair<Regex,string>(new Regex(a[0],RegexOptions.IgnoreCase|RegexOptions.CultureInvariant),zh));
            continue;
          }
          string en=Norm(Unescape(a[0]));
          if(a.Length==3){contextual.Add(en);en=a[2]+"\t"+en;}
          if(table.ContainsKey(en)) throw new FormatException("Duplicate: "+en);
          table.Add(en,zh);
          if(Color.IsMatch(en)){
            string key=Color.Replace(en,"<color=?>");
            for(int i=0;i<Short.Length;i++)key=key.Replace("["+Short[i]+"]","["+Full[i]+"]");
            runtime.Add(key,zh);
          }
        }
      }
    }
    public static bool HasWords(string s){
      if(string.IsNullOrEmpty(s))return false;
      foreach(char c in s)if((c>='A'&&c<='Z')||(c>='a'&&c<='z'))return true;
      return false;
    }
    public bool NeedsPath(string en){return en.IndexOf('\n')>=0 || contextual.Contains(en.Trim());}
    string Exact(string en, string path){
      string result;
      if(path!=null && contextual.Contains(en)){
        while(path.Length!=0){
          if(table.TryGetValue(path+"\t"+en,out result))return result;
          int slash=path.IndexOf('/');
          if(slash<0)break;
          path=path.Substring(slash+1);
        }
      }
      if(table.TryGetValue(en,out result)) return result;
      if(en.IndexOf("<color=",StringComparison.OrdinalIgnoreCase)>=0){
        MatchCollection colors=Color.Matches(en);
        if(colors.Count>0 && runtime.TryGetValue(Color.Replace(en,"<color=?>"),out result)){
          int i=0;
          return Color.Replace(result,delegate(Match m){return colors[i++].Value;});
        }
      }
      return null;
    }
    string Part(string en,string path){
      string found=Exact(en,path);
      if(found!=null)return found;
      if(en.Length>512)return null;
      foreach(KeyValuePair<Regex,string> p in patterns){
        Match m=p.Key.Match(en);
        if(!m.Success)continue;
        string[] parts=new string[m.Groups.Count-1];
        for(int i=0;i<parts.Length;i++){
          string v=m.Groups[i+1].Value;
          parts[i]=Exact(v,path)??v;
        }
        return String.Format(p.Value,parts);
      }
      return null;
    }
    public string Render(string original,string path){
      if(!HasWords(original)||original.Length>8192)return null;
      string en=Norm(original);
      string zh=Part(en,path);
      if(zh==null){
        if(en.IndexOf('\n')<0)return null;
        string[] lines=en.Split('\n');
        bool changed=false;
        for(int i=0;i<lines.Length;i++){
          string v=Part(lines[i].Trim(),path);
          if(v!=null && v!=lines[i]){lines[i]=v;changed=true;}
        }
        if(!changed)return null;
        zh=string.Join("\n",lines);
      }
      if(zh==en)return null;
      int start=0,end=original.Length;
      while(start<end&&char.IsWhiteSpace(original[start]))start++;
      while(end>start&&char.IsWhiteSpace(original[end-1]))end--;
      if(original.IndexOf("\r\n",StringComparison.Ordinal)>=0)zh=zh.Replace("\n","\r\n");
      return original.Substring(0,start)+zh+original.Substring(end);
    }
 }
}



