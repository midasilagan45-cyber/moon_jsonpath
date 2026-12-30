// Run from check_iregexp_heap.py. Each mode gets a new V8 isolate.
import { pathToFileURL } from 'node:url'
import assert from 'node:assert/strict'
const { store_regex, check_regex, store_cache, check_cache } = await import(pathToFileURL(process.argv[2]))
const mode = process.argv[3]
const family = process.argv[4]
assert.ok(['prefix', 'runs'].includes(family))
assert.ok(['raw', 'copy', 'regex', 'cache'].includes(mode))
const count = 24
const bytes = 2 * 1024 * 1024
// Recheck the retained values *after* collection, so they must remain live.
const keep = []
const name = i => 'policyScopeLongLiteral' + String(i).padStart(3, '0')
const tail = i => ['', '.+', '\\p{L}+', '.*'][i % 4]
function pattern (i) {
  if (family === 'prefix') return name(i) + tail(i)
  return i % 2 ? '(' + name(i) + '|alt)-[0-9]+' : name(i) + '[0-9]{2,4}:[a-z]+'
}
function sample (i) {
  if (family === 'prefix') return name(i) + (tail(i) ? '汉' : '')
  return name(i) + (i % 2 ? '-23' : '23:ok')
}
function measure () {
  for (let i = 0; i < 4; i++) global.gc()
  return process.memoryUsage().heapUsed
}
function insert (i) {
  const needle = pattern(i)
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
  else if (mode === 'cache') assert.ok(check_cache(i, pattern(i), sample(i)))
  else assert.equal(keep[i], pattern(i))
}
console.log(JSON.stringify({ mode, family, growth, documents: count * bytes }))
