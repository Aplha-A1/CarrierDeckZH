using System;
using System.IO;
using System.Text;
using Mono.Cecil;
using Mono.Cecil.Cil;
class ReadIL {
 public static string Esc(string x){return x.Replace("\n","\\n").Replace("\r","\\r").Replace("\t","\\t");}
 static void Main(string[] args){
 foreach(string file in args){
 string name=Path.GetFileNameWithoutExtension(file);
 using(var m=ModuleDefinition.ReadModule(file))
 using(var f=new StreamWriter("extracted/"+name+".il",false,Encoding.UTF8))
 using(var l=new StreamWriter("extracted/"+name+".tsv",false,Encoding.UTF8)){
 foreach(var t in m.GetTypes()){
 f.WriteLine("CLASS "+t+" : "+t.BaseType);
 foreach(var field in t.Fields) {f.WriteLine("FIELD "+field);if(field.Constant is string) l.WriteLine(t+"\t"+field.Name+"\t"+Esc((string)field.Constant));}
 foreach(var method in t.Methods) if(method.HasBody){
 f.WriteLine("METHOD "+method.FullName);
 foreach(var i in method.Body.Instructions){
 f.WriteLine(Esc(i.ToString()));
 if(i.OpCode.Code==Code.Ldstr)l.WriteLine(t+"\t"+method.Name+"\t"+Esc((string)i.Operand));
 }}}}}}
}
