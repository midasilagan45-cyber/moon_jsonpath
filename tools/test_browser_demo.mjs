import assert from "node:assert/strict";
import {run_jsonpath} from "../web/engine.mjs";
let passed=0;
const run=(doc,q,mode)=>JSON.parse(run_jsonpath(doc,q,mode));
function good(doc,q,mode,result,count){const r=run(doc,q,mode);assert.deepEqual(r,{ok:true, mode,count,result});passed++;}
function bad(doc,q,mode,kind){const r=run(doc,q,mode);assert.equal(r.ok,false);assert.equal(r.error.kind,kind);assert.equal(typeof r.error.message,"string");passed++;}
const doc=JSON.stringify({store:{book:[{title:"Systems",price:9.5},{title:"Networks",price:28},{title:"Databases",price:12}]},flag:null});
good(doc,"$.store.book[?@.price < 15].title","nodes",[{path:"$['store']['book'][0]['title']",value:"Systems"},{path:"$['store']['book'][2]['title']",value:"Databases"}],2);
good(doc,"$.store.book[?@.price < 15].title","paths",["$['store']['book'][0]['title']","$['store']['book'][2]['title']"],2);
good(doc,"$.store.book[*].title","values",["Systems","Networks","Databases"],3);
good(doc,"$.flag","first",{found:true,value:null},1);
good(doc,"$.missing","first",{found:false,value:null},0);
good(doc,"$.flag","exists",true,1);
good(doc,"$.missing","exists",false,0);
good("invalid input","$..title","check",true,1);
bad(doc,"$[?bad_function()]","check","query");
bad("{","$.a","values","json");
bad(doc,"$.a","bad-mode","mode");
good(JSON.stringify({x:["a","b","c","d","e"]}),"$.x[4,0,4,-1]","values",["e","a","e","e"],4);
good(JSON.stringify([{level:"ERROR",message:"disk"},{level:"INFO",message:"ok"},{level:"WARN",message:"slow"}]),"$[?match(@.level, 'ERROR|WARN')].message","values",["disk","slow"],2);
good(JSON.stringify({x:"<script>not executed</script>"}),"$.x","values",["<script>not executed</script>"],1);
good(JSON.stringify({"a'b":"你好🙂"}),'$["a\'b"]',"nodes",[{path:"$['a\\'b']",value:"你好🙂"}],1);
bad(' '.repeat(65537),"$","values","demo_limit");
bad(doc,"$"+".a".repeat(600),"check","demo_limit");
bad(JSON.stringify(Array.from({length:5001},()=>0)),"$[*]","values","demo_limit");
bad(JSON.stringify({x:Array.from({length:100},()=>Array.from({length:10},()=>0))}),"$.x[*]..*","values","demo_limit");
console.log(passed+"/"+passed+" browser-engine contract cases passed");
