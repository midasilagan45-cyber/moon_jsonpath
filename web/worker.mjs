import { evaluate } from "./evaluate.mjs";

self.onmessage = ({ data }) => {
  try {
    const start = performance.now();
    const result = evaluate(data);
    self.postMessage({ id: data.id, result, elapsed: performance.now() - start });
  } catch (error) {
    self.postMessage({
      id: data.id,
      result: { ok: false, error: { kind: "runtime", message: String(error?.message ?? error) } },
      elapsed: 0,
    });
  }
};

// Start the query timer only after importing the compiled engine.
self.postMessage({ kind: "ready" });
