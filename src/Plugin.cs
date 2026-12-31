using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Reflection.Emit;
using BepInEx;
using BepInEx.Logging;
using HarmonyLib;
using UnityEngine;
using UnityEngine.UI;

namespace CarrierDeckZH {
 [BepInPlugin("local.carrierdeck.zh","Carrier Deck ZH","1.0.1")]
 [BepInProcess("CD.exe")]
 public sealed class Plugin : BaseUnityPlugin {
   static ManualLogSource log;
   static Lexicon words;
   static Font font;
   static bool live;
   static bool changing;
   static int errors,drawn;
   sealed class Label {
      public Font original;
      public string source,display;
   }
   static readonly Dictionary<Text,Label> labels=new Dictionary<Text,Label>();
   static readonly HashSet<string> unknown=new HashSet<string>();
   static void Warn(Exception e){if(errors++<5)log.LogWarning(e.ToString());}
   void Awake(){
     log=Logger;
     try {
       if(Application.unityVersion!="2017.4.40f1"){log.LogWarning("Unexpected engine version; skipping.");return;}
       words=new Lexicon(Path.Combine(Path.GetDirectoryName(Info.Location),"translations"));
       foreach(string family in new string[]{"Microsoft YaHei","Microsoft YaHei UI","微软雅黑","SimHei","SimSun"}){
         Font f=Font.CreateDynamicFontFromOSFont(family,28);
         if(f!=null && f.dynamic && f.HasCharacter('舰') && f.HasCharacter('载') && f.HasCharacter('鹞')){
           font=f; font.hideFlags=HideFlags.HideAndDontSave; log.LogInfo("Font: "+family+" / "+f.name); break;
         }
       }
       if(font==null){log.LogWarning("Missing CJK font; keeping original text.");return;}
       Harmony h=new Harmony("local.carrierdeck.zh");
       h.Patch(AccessTools.Method(typeof(Text),"OnPopulateMesh",new Type[]{typeof(VertexHelper)}),null,null,new HarmonyMethod(typeof(Plugin),"Mesh"));
       HarmonyMethod refresh=new HarmonyMethod(typeof(Plugin),"Refresh");
       h.Patch(AccessTools.Method(typeof(Text),"OnEnable"),null,refresh);
       h.Patch(AccessTools.PropertySetter(typeof(Text),"text"),null,refresh);
       h.Patch(AccessTools.PropertySetter(typeof(Text),"font"),null,refresh);
       // Restore before FontUpdateTracker.UntrackText, never after it.
       h.Patch(AccessTools.Method(typeof(Text),"OnDisable"),new HarmonyMethod(typeof(Plugin),"Forget"));
       live=true;
       log.LogInfo("Offline dictionary: "+words.Count+" + "+words.Templates+" patterns; UI ready.");
     }catch(Exception e){Warn(e);}
   }
   static void Forget(Text __instance){
     try {
       Label item;
       if(!labels.TryGetValue(__instance,out item))return;
       labels.Remove(__instance);
       if(__instance!=null && __instance.font==font && item.original!=null){
         changing=true;
         try {__instance.font=item.original;}finally{changing=false;}
       }
     }catch(Exception e){Warn(e);}
   }
   static string Route(Text t){
     Transform p=t.transform;
     string path=p.name;
     while((p=p.parent)!=null)path=p.name+"/"+path;
     return path;
   }
   static void Refresh(Text __instance){
     if(!live||changing)return;
     try {
       Text t=__instance;
       if(t==null || !t.isActiveAndEnabled || t.GetType()!=typeof(Text))return;
       string en=t.text;
       Label item;
       bool had=labels.TryGetValue(t,out item);
       if(had && en==item.source && t.font==font)return;
       if(!Lexicon.HasWords(en)){if(had)Forget(t);return;}
       if(!t.gameObject.scene.IsValid() || t.GetComponentInParent<InputField>()!=null)return;
       string zh=words.Render(en,words.NeedsPath(en)?Route(t):null);
       if(zh==null){
          if(had)Forget(t);
          if(unknown.Count<256 && en.Length<1500 && en.Length>=2 && unknown.Add(en)){
             string path=Route(t);
             if(path.IndexOf("StackTrace",StringComparison.OrdinalIgnoreCase)<0 && path.IndexOf("Exception",StringComparison.OrdinalIgnoreCase)<0)
                log.LogInfo("Unmatched ["+path+"] "+en.Replace("\n","\\n").Replace("\r","\\r"));
          }
          return;
       }
       if(!had){item=new Label();labels.Add(t,item);}
       if(t.font!=font)item.original=t.font;
       item.source=en;item.display=zh;
       if(t.font!=font){
         changing=true;
         try{t.font=font;}finally{changing=false;}
       }
     }catch(Exception e){Warn(e);}
   }
   // Only the string argument within Text.OnPopulateMesh is redirected.
   // No mutation of Text.text, its getter, or any Assembly-CSharp method.
   static IEnumerable<CodeInstruction> Mesh(IEnumerable<CodeInstruction> input){
     int texts=0,settings=0;
     foreach(CodeInstruction ci in input){
       MethodInfo m=ci.operand as MethodInfo;
       if(m!=null && m.DeclaringType==typeof(Text)){
          if(m.Name=="get_text"){ci.opcode=OpCodes.Call;ci.operand=AccessTools.Method(typeof(Plugin),"Display");texts++;}
          if(m.Name=="GetGenerationSettings"){ci.opcode=OpCodes.Call;ci.operand=AccessTools.Method(typeof(Plugin),"Layout");settings++;}
       }
       yield return ci;
     }
     if(texts!=1 || settings!=1)throw new InvalidOperationException("Unknown Unity UI build.");
   }
   public static string Display(Text t){
     string original=t.text;
     try{
       Label item;
       if(live&&labels.TryGetValue(t,out item)&&t.font==font&&item.source==original){
          if(drawn<1){drawn++;log.LogInfo("First translated mesh; resolution "+Screen.width+" x "+Screen.height);}
          return item.display;
       }
     }catch(Exception e){Warn(e);}
     return original;
   }
   public static TextGenerationSettings Layout(Text t,Vector2 rect){
     TextGenerationSettings s=t.GetGenerationSettings(rect);
     try{
       Label item;
       if(!live||!labels.TryGetValue(t,out item)||t.font!=font||t.text!=item.source||rect.x<1||rect.y<1)return s;
       bool paragraph=item.display.Length>32||item.display.IndexOf('\n')>=0;
       int max=s.resizeTextForBestFit?s.resizeTextMaxSize:s.fontSize;
       if(!paragraph){
         // Single line labels use actual glyph bounds to avoid a low CJK baseline.
         s.alignByGeometry=true;
         if(t.gameObject.scene.buildIndex==1 && t.name=="Text" && max>=46)
           max=Math.Min(max,Mathf.RoundToInt(rect.y*0.79f));
       }
       if(max>0){
         s.resizeTextForBestFit=true;
         s.resizeTextMaxSize=max;
         s.resizeTextMinSize=Math.Min(max,Math.Max(12,Mathf.RoundToInt(max*(paragraph?.65f:.60f))));
         s.horizontalOverflow=HorizontalWrapMode.Wrap;
         s.verticalOverflow=VerticalWrapMode.Truncate;
         if(paragraph && s.lineSpacing>1.05f)s.lineSpacing=1.05f;
       }
     }catch(Exception e){Warn(e);}
     return s;
   }
 }
}

