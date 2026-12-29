// Run from check_iregexp_heap.py. Each mode gets a new V8 isolate.
import { pathToFileURL } from 'node:url'
import assert from 'node:assert/strict'
const { store_regex, check_regex, store_cache, check_cache } = await import(pathToFileURL(process.argv[2]))
const mode = process.argv[3]
assert.ok(['raw', 'copy', 'regex', 'cache'].includes(mode))
const count = 24
const bytes = 2 * 1024 * 1024
// Recheck the retained values *after* collection, so they must remain live.
const keep = []
const name = i => 'policyScopeLongLiteral' + String(i).padStart(3, '0')
const tail = i => ['', '.+', '\\p{L}+', '.*'][i % 4]
const sample = i => name(i) + (tail(i) ? '汉' : '')
function measure () {
  for (let i = 0; i < 4; i++) global.gc()
  return process.memoryUsage().heapUsed
}
function insert (i) {
  const needle = name(i) + tail(i)
  // The short key is a slice of a different, freshly flattened document.
  const doc = String.fromCharCode(65 + i).repeat(bytes) + needle + 'xxx'
  const key = doc.slice(bytes, bytes + needle.length)
  if (mode === 'regex') store_regex(key)
  else if (mode === 'cache') assert.ok(store_cache(key, sample(i)))
  else keep.push(mode === 'raw' ? key : [...key].join(''))
}
const baseline = measure()
for (let i = 0; i < count; i++) insert(i)
const growth = measure() - baseline
for (let i = 0; i < count; i++) {
  if (mode === 'regex') assert.ok(check_regex(i, sample(i)))
  else if (mode === 'cache') assert.ok(check_cache(i, name(i) + tail(i), sample(i)))
  else assert.equal(keep[i], name(i) + tail(i))
}
console.log(JSON.stringify({ mode, growth, documents: count * bytes }))
