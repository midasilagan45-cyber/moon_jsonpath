import { run_iregexp } from "./iregexp-engine.mjs";

self.onmessage = ({ data }) => {
  try {
    const result = JSON.parse(run_iregexp(data.pattern, data.text));
    self.postMessage({ kind: "result", result });
  } catch {
    self.postMessage({ kind: "error" });
  }
};

self.postMessage({ kind: "ready" });
