const $=id=>document.getElementById(id);
const examples={
 store:{document:{store:{book:[{title:"Systems",price:9.5},{title:"Networks",price:28},{title:"Databases",price:12}]}},query:"$.store.book[?@.price < 15].title",mode:"nodes"},
 config:{document:{services:[{id:"api",owner:"team-a"},{id:"worker",owner:null},{id:"legacy"}]},query:"$.services[?@.owner == null].id",mode:"nodes"},
 logs:{document:[{level:"INFO",message:"ready"},{level:"ERROR",message:"disk full"},{level:"WARN",message:"slow"}],query:"$[?match(@.level, 'ERROR|WARN')].message",mode:"nodes"},
 union:{document:{events:[{id:"A"},{id:"B"},{id:"C"},{id:"D"},{id:"E"}]},query:"$.events[4,0,4,-1].id",mode:"nodes"}
};
let active=null,serial=0,output="";
function status(message,error=false){$("status").textContent=message;$("status").className=error?"error":"";}
function finish(ticket,result,elapsed){if(active?.ticket!==ticket)return;clearTimeout(active.timer);active.worker.terminate();active=null;$("run").disabled=false;output=JSON.stringify(result.ok?result.result:result.error,null,2);$("output").textContent=output;$("metrics").textContent=result.ok?`${result.count} · ${elapsed.toFixed(2)} ms`:"执行失败";status(result.ok?"查询完成":"错误："+result.error.kind,!result.ok);$("copy").disabled=false;}
function run(){
 if(active){clearTimeout(active.timer);active.worker.terminate();active=null;}
 const query=$("query").value,doc=$("document").value,mode=$("mode").value;
 output="";$("output").textContent="";$("copy").disabled=true;$("run").disabled=false;
 if(query.length>1024||doc.length>65536){$("metrics").textContent="执行失败";status("超过演示输入限制",true);return;}
 let worker;try{worker=new Worker("./worker.mjs",{type:"module"});}catch(e){$("metrics").textContent="执行失败";status("无法启动引擎："+e.message,true);return;}
 const ticket=++serial;
 active={worker,ticket,phase:"loading",timer:setTimeout(()=>finish(ticket,{ok:false,error:{kind:"engine_load_timeout",message:"引擎资源加载超时；请检查网络后重试。"}},0),20000)};
 $("run").disabled=true;$("copy").disabled=true;$("metrics").textContent="加载中";status("正在加载 MoonBit 引擎…");
 worker.onmessage=({data})=>{
  if(active?.ticket!==ticket)return;
  if(data.kind==="ready"&&active.phase==="loading"){
   clearTimeout(active.timer);active.phase="running";
   active.timer=setTimeout(()=>finish(ticket,{ok:false,error:{kind:"timeout",message:"演示执行超时，已停止；请缩小输入或查询范围。"}},0),3000);
   $("metrics").textContent="运行中";status("正在本地执行 MoonBit 引擎…");
   worker.postMessage({id:ticket,document:doc,query,mode});return;
  }
  if(active.phase==="running"&&data.id===ticket)finish(ticket,data.result,data.elapsed);
 };
 worker.onerror=()=>finish(ticket,{ok:false,error:{kind:"engine_load",message:"引擎初始化或执行失败；请确认示例通过 HTTP(S) 打开。"}},0);
}

function load(){const e=examples[$("example").value];$("document").value=JSON.stringify(e.document,null,2);$("query").value=e.query;$("mode").value=e.mode;run();}
$("load").addEventListener("click",load);$("run").addEventListener("click",run);$("copy").addEventListener("click",async()=>{try{await navigator.clipboard.writeText(output);status("已复制结果");}catch{status("无法操作剪贴板，请手动选择结果复制。",true);}});document.addEventListener("keydown",e=>{if((e.ctrlKey||e.metaKey)&&e.key==="Enter"){e.preventDefault();run();}});load();
