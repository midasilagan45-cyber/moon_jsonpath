import { run_jsonpath } from "./engine.mjs";
self.onmessage = ({data}) => {
  try {
    const start=performance.now();
    const result=JSON.parse(run_jsonpath(data.document,data.query,data.mode));
    self.postMessage({id:data.id,result,elapsed:performance.now()-start});
  } catch(e) {
    self.postMessage({id:data.id,result:{ok:false,error:{kind:"runtime",message:String(e?.message??e)}},elapsed:0});
  }
};

// Engine import and message handler are ready before the query timer starts.
self.postMessage({kind:"ready"});
