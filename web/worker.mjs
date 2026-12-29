import { evaluate } from "./evaluate.mjs";

self.onmessage = ({ data }) => {
  try {
    const start = performance.now();
    const result = evaluate(data);
    const elapsed = performance.now() - start;
    // The timing above covers the selected query only. The preset comparison
    // uses both node lists, even when the editor requests just values.
    const review = result.ok && data.review
      ? data.review.map(query => evaluate({ ...data, query, mode: "nodes" }))
      : undefined;
    self.postMessage({ id: data.id, result, elapsed, review });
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
