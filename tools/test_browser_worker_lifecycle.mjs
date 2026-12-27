import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const text=fs.readFileSync(new URL('../web/app.mjs',import.meta.url),'utf8');
const nodes=new Map();const timers=new Map();const made=[];let seq=0;
const el=(id)=>{if(!nodes.has(id))nodes.set(id,{value:id==='example'?'store':'',disabled:false,textContent:'',className:'',events:new Map(),addEventListener(n,f){this.events.set(n,f)}});return nodes.get(id)};
class WorkerMock{constructor(url,opts){assert.equal(url,'./worker.mjs');assert.equal(opts.type,'module');this.sent=[];this.terminated=false;made.push(this)}postMessage(x){this.sent.push(x)}terminate(){this.terminated=true}emit(d){this.onmessage({data:d})}}
const realm={document:{getElementById:el,addEventListener(){}},navigator:{clipboard:{writeText:async()=>{}}},Worker:WorkerMock,setTimeout(fn,ms){let id=++seq;timers.set(id,{fn,ms});return id},clearTimeout(id){timers.delete(id)}};
vm.runInNewContext(text,realm);
const click=id=>el(id).events.get('click')(); const timeout=(ms)=>{const entries=[...timers].filter(([,v])=>v.ms===ms);assert.equal(entries.length,1);timers.delete(entries[0][0]);entries[0][1].fn()};
let w=made.at(-1);assert.equal(w.sent.length,0);assert.equal(el('metrics').textContent,'加载中');assert.deepEqual([...timers.values()].map(x=>x.ms),[20000]);
w.emit({kind:'ready'});assert.equal(w.sent.length,1);assert.equal(w.sent[0].query,'$.store.book[?@.price < 15].title');assert.deepEqual([...timers.values()].map(x=>x.ms),[3000]);assert.equal(el('metrics').textContent,'运行中');
w.emit({kind:'ready'});assert.equal(w.sent.length,1);w.emit({id:w.sent[0].id,result:{ok:true,result:['Systems','Databases'],count:2},elapsed:12});assert.equal(el('status').textContent,'查询完成');assert.equal(el('metrics').textContent,'2 · 12.00 ms');assert.equal(w.terminated,true);assert.equal(timers.size,0);assert.equal(el('run').disabled,false);
click('run');const old=made.at(-1);timeout(20000);assert.equal(old.terminated,true);assert.equal(el('status').textContent,'错误：engine_load_timeout');assert.equal(el('run').disabled,false);
click('run');w=made.at(-1);old.emit({kind:'ready'});assert.equal(w.sent.length,0);assert.equal(old.sent.length,0);w.emit({kind:'ready'});timeout(3000);assert.equal(w.terminated,true);assert.equal(el('status').textContent,'错误：timeout');assert.equal(el('run').disabled,false);
click('run');w=made.at(-1);w.onerror();assert.equal(el('status').textContent,'错误：engine_load');assert.equal(w.terminated,true);assert.equal(timers.size,0);
click('run');const cancelled=made.at(-1);click('run');w=made.at(-1);assert.equal(cancelled.terminated,true);cancelled.emit({kind:'ready'});assert.equal(w.sent.length,0);w.emit({kind:'ready'});const id=w.sent[0].id;w.emit({id:id-1,result:{ok:true,result:['stale'],count:1},elapsed:1});assert.equal(el('metrics').textContent,'运行中');w.emit({id,result:{ok:true,result:[],count:0},elapsed:1});assert.equal(el('status').textContent,'查询完成');assert.equal(timers.size,0);
el('query').value='x'.repeat(1025);const before=made.length;click('run');assert.equal(made.length,before);assert.equal(el('status').textContent,'超过演示输入限制');assert.equal(el('run').disabled,false);console.log('Worker lifecycle: ready, independent timeouts, retry, stale message, cancellation, engine error, input limit PASS');
