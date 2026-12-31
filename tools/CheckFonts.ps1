param([Parameter(Mandatory=$true)][string]$Root)
$ErrorActionPreference='Stop'
$project=Split-Path -Parent $PSScriptRoot
# Read Unity 2017 serialized files (v17, little-endian, no type tree). Never export font bytes.
if (-not ('DeckFontAudit' -as [type])) {
Add-Type -Language CSharp -TypeDefinition @'
using System;
using System.IO;
using System.Collections.Generic;
using System.Text;
using System.Text.RegularExpressions;
using System.Linq;

public sealed class DeckFontAudit {
    readonly SortedSet<int> literal = new SortedSet<int>();
    readonly SortedSet<int> all = new SortedSet<int>();
    readonly List<string> rows = new List<string>();
    readonly List<string> systemGaps = new List<string>();
    int entries,han;
    static int U16(byte[] b,int p){return (b[p]<<8)+b[p+1];}
    static int U32(byte[] b,int p){return (U16(b,p)<<16)+U16(b,p+2);}
    static int LE(byte[] b,int p){return BitConverter.ToInt32(b,p);}
    static string Tag(byte[] b,int p){return Encoding.ASCII.GetString(b,p,4);}
    static bool IsHan(int c){
        return (c>=0x3400&&c<=0x4DBF)||(c>=0x4E00&&c<=0x9FFF)||(c>=0xF900&&c<=0xFAFF)
           || (c>=0x20000&&c<=0x2FA1F)||(c>=0x30000&&c<=0x3347F);
    }
    void Record(string text,bool isTranslation) {
        text=Regex.Replace(text,@"</?(?:color|size|b|i|material|quad)(?:=[^>]*)?>|\{\d+(?:[^}]*)?\}|\\[rnt]","",RegexOptions.IgnoreCase);
        for(int i=0;i<text.Length;i++){
            int k=Char.ConvertToUtf32(text,i);
            if(k>0xFFFF)++i;
            if(k<32||k==127) continue;
            all.Add(k);
            if(isTranslation)literal.Add(k);
        }
    }
    public DeckFontAudit(string dir){
        foreach(string file in Directory.GetFiles(dir,"*.tsv")){
            bool template=Path.GetFileName(file).Equals("patterns.tsv",StringComparison.OrdinalIgnoreCase);
            foreach(string line in File.ReadAllLines(file,new UTF8Encoding(false,true))){
                if(line==""||line.StartsWith("#"))continue;
                string[] fields=line.Split('\t');
                if(fields.Length<2||fields.Length>3)throw new InvalidDataException(file);
                entries++;
                Record(fields[1],true);
                if(!template) Record(fields[0],false);
            }
        }
        han=literal.Count(IsHan);
        if(han==0)throw new InvalidDataException("No Han characters in translations");
    }
    public void Unity(string path) {
        byte[] b=File.ReadAllBytes(path);
        int data=U32(b,12),p=Array.IndexOf(b,(byte)0,20)+5;
        if(U32(b,8)!=17||b[16]!=0||b[p]!=0)throw new InvalidDataException(path);
        int[] types=new int[LE(b,p+1)]; p+=5;
        for(int i=0;i<types.Length;i++){
            types[i]=LE(b,p);
            p+=types[i]==114?39:23;
        }
        int count=LE(b,p);
        p=(p+7)&~3;
        for(int i=0;i<count;i++,p+=20){
            if(types[LE(b,p+16)]!=128)continue;
            int first=data+LE(b,p+8),limit=first+LE(b,p+12);
            string name=Encoding.UTF8.GetString(b,first+4,LE(b,first));
            string source=Path.GetFileName(path)+" · "+BitConverter.ToInt64(b,p);
            int body=first+((LE(b,first)+7)&~3);
            // This build stores dynamic Font objects with an empty character-rect array.
            if(LE(b,body+32)!=0)throw new InvalidDataException("Unexpected font layout: "+name);
            int font=body+68+8*LE(b,body+56);
            int length=LE(b,font-4);
            if(font+length>limit||length<0)throw new InvalidDataException(name);
            if(length==0) {
                rows.Add("| "+source+" | "+name+" | 未内嵌字库 | — | — | — |");
                continue;
            }
            ReadFace(b,font,font,font+length,source,name);
        }
    }
    public void Collection(string path){
        byte[] b=File.ReadAllBytes(path);
        if(Tag(b,0)!="ttcf")throw new InvalidDataException(path);
        for(int i=0;i<U32(b,8);i++){
            // TTC table offsets are relative to the entire collection.
            ReadFace(b,0,U32(b,12+i*4),b.Length,Path.GetFileName(path)+" · "+i,null);
        }
    }
    static string Family(byte[] b,int p) {
        int s=p+U16(b,p+4),best=-1;
        string result="(unknown)";
        for(int i=0;i<U16(b,p+2);i++){
            int q=p+6+12*i;
            if(U16(b,q)!=3||U16(b,q+6)!=1)continue;
            int rank=U16(b,q+4)==0x0409?1:0;
            if(rank>best){
                best=rank;
                result=Encoding.BigEndianUnicode.GetString(b,s+U16(b,q+10),U16(b,q+8));
            }
        }
        return result;
    }
    static int Glyph(byte[] b,int offset,int cp) {
        int fmt=U16(b,offset);
        if(fmt==12 || fmt==13){
            int lo=0,hi=U32(b,offset+12);
            while(lo<hi){
                int mid=(lo+hi)/2,q=offset+16+mid*12;
                if(cp<U32(b,q))hi=mid;
                else if(cp>U32(b,q+4))lo=mid+1;
                else return U32(b,q+8)+(fmt==12?cp-U32(b,q):0);
            }
        }
        if(fmt!=4||cp>0xffff)return 0;
        int n=U16(b,offset+6)/2,lower=0,upper=n;
        while(lower<upper){
            int mid=(lower+upper)/2;
            if(cp>U16(b,offset+14+mid*2))lower=mid+1;
            else upper=mid;
        }
        if(lower>=n)return 0;
        int start=offset+16+2*n+lower*2,first=U16(b,start);
        if(cp<first)return 0;
        int delta=U16(b,start+2*n),range=start+4*n;
        int rel=U16(b,range);
        if(rel==0)return (cp+delta)&0xffff;
        int idx=range+rel+2*(cp-first);
        if(idx+2>offset+U16(b,offset+2))throw new InvalidDataException("Invalid cmap offset");
        int id=U16(b,idx);
        return id==0?0:(id+delta)&0xffff;
    }
    void ReadFace(byte[] b,int origin,int face,int limit,string source,string label) {
        if(U32(b,face)!=0x10000&&Tag(b,face)!="OTTO")throw new InvalidDataException(source);
        bool system=label==null;
        int cmap=0,nGlyphs=0;
        for(int i=0;i<U16(b,face+4);i++){
            int p=face+12+16*i,q=origin+U32(b,p+8);
            if(q<origin||q+U32(b,p+12)>limit)throw new InvalidDataException(source);
            switch(Tag(b,p)){
                case "cmap": cmap=q;break;
                case "maxp": nGlyphs=U16(b,q+4);break;
                case "name": if(system)label=Family(b,q);break;
            }
        }
        if(cmap==0||nGlyphs==0)throw new InvalidDataException(source);
        int chosen=0,best=0;
        string selector="";
        for(int i=0;i<U16(b,cmap+2);i++){
            int p=cmap+4+i*8,platform=U16(b,p),enc=U16(b,p+2),table=cmap+U32(b,p+4),fmt=U16(b,table);
            if(platform!=0&&!(platform==3&&(enc==10||enc==1)))continue;
            if(fmt!=4&&fmt!=12&&fmt!=13)continue;
            int score=(fmt==12?6:fmt==4?4:2)+(platform==3?1:0);
            if(score>best){
                chosen=table; best=score;
                selector=platform+"/"+enc+" · "+fmt;
            }
        }
        if(chosen==0)throw new InvalidDataException("Unsupported cmap: "+source);
        int h=0,l=0,a=0;
        var missing=new List<string>();
        foreach(int cp in all){
            int g=Glyph(b,chosen,cp);
            if(g<=0 || g>=nGlyphs){
                if(system)missing.Add("U+"+cp.ToString("X4"));
                continue;
            }
            ++a;
            if(!literal.Contains(cp))continue;
            ++l;
            if(IsHan(cp))++h;
        }
        rows.Add("| "+source+" | "+label+" | "+selector+" | "+h+"/"+han+" | "+l+"/"+literal.Count+" | "+a+"/"+all.Count+" |");
        if(missing.Count>0)systemGaps.Add(source+" "+label+" 缺少 "+String.Join("、",missing));
    }
    public string Report(){
        var sb=new StringBuilder();
        sb.AppendLine("# 字体覆盖核对").AppendLine();
        sb.AppendLine("本次使用本机 CD_Data 和 Windows Fonts 目录中的字体。程序直接在内存中读取字体的 Unicode cmap 和 maxp 表，未安装、提取或分发字体。").AppendLine();
        sb.AppendLine("词典共 "+entries+" 条，含动态模板。译文共 "+literal.Count+" 个不同的可显示字符，其中汉字 "+han+" 个。合并英文原文后共 "+all.Count+" 个字符。").AppendLine();
        sb.AppendLine("| 文件及对象编号或字面索引 | 字体 | 平台/编码 · 格式 | 汉字 | 译文全部字符 | 中英文合并 |");
        sb.AppendLine("| --- | --- | --- | ---: | ---: | ---: |");
        foreach(string row in rows)sb.AppendLine(row);
        sb.AppendLine().AppendLine("## 统计范围").AppendLine();
        sb.AppendLine("- 对 translations 目录全部 TSV 的译文去重计数，包含标点、数字、拉丁字母、半角和全角空格。剔除换行、制表符、标签与格式参数。合并列另含普通词条的英文原文，不把匹配表达式、注释和控件路径算作画面文字。");
        sb.AppendLine("- 表中数值为有字形的码位数与所需码位数。优先使用格式 12 的 Unicode 映射，再选格式 4、13。同一格式优先 Windows Unicode 子表。字形索引须大于 0 且小于 maxp.numGlyphs。");
        sb.AppendLine("- 游戏按 Unity 2017 序列化格式读取 Font 对象，集合字体按 TTC 中从 0 起算的索引分别读取。没有内嵌数据的对象无法据此判定字形覆盖。");
        sb.AppendLine("- 此项检查不涵盖未知动态值、贴图、实际字形栅格化、字号、布局、遮挡、换行及不同机器的系统字体版本。").AppendLine();
        if(systemGaps.Count==0)sb.AppendLine("表中列出的本机微软雅黑各字面均未检出词典所需字符缺失。");
        else foreach(string gap in systemGaps)sb.AppendLine("- "+gap);
        return sb.ToString();
    }
}
'@
}
$audit=[DeckFontAudit]::new((Join-Path $project 'translations'))
$dataPath=Join-Path $Root 'CD_Data'
$assetFiles=Get-ChildItem -LiteralPath $dataPath -File | Where-Object {$_.Name -match '^(level\d+|(?:resources|sharedassets\d+|globalgamemanagers)\.assets|globalgamemanagers)$'}
foreach ($asset in $assetFiles) { $audit.Unity($asset.FullName) }
foreach ($builtIn in 'unity default resources','unity_builtin_extra') {
    $audit.Unity((Join-Path $dataPath ("Resources\"+$builtIn)))
}
foreach ($ttc in 'msyh.ttc','msyhbd.ttc','msyhl.ttc') {
    $file=Join-Path $env:windir ("Fonts\"+$ttc)
    if (Test-Path -LiteralPath $file -PathType Leaf) { $audit.Collection($file) }
    elseif ($ttc -eq 'msyh.ttc') { throw "System YaHei regular font missing: $file" }
}
$report=Join-Path $project 'reports\Fonts.md'
$null=New-Item -ItemType Directory -Force -Path (Split-Path -Parent $report)
$result=$audit.Report()
[IO.File]::WriteAllText($report,$result,[Text.UTF8Encoding]::new($true))
$result
