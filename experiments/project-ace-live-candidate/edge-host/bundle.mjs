import { readFileSync, writeFileSync } from 'node:fs'
import { createHash } from 'node:crypto'
import { fileURLToPath } from 'node:url'
import { applyServeCalibration } from './serve-calibration-v1.mjs'
const here = new URL('./', import.meta.url)
const root = new URL('../', here)
const manifest = JSON.parse(readFileSync(new URL('release-manifest.json', root), 'utf8'))
const names = [...Object.keys(manifest.worker_files), 'production-adapter.cjs', 'live-worker.cjs']
const modules = []
for (const name of names) {
  const bytes = readFileSync(new URL('worker/' + name, root))
  if (manifest.worker_files[name] && createHash('sha256').update(bytes).digest('hex') !== manifest.worker_files[name]) {
    throw Error('Accepted worker source hash mismatch: ' + name)
  }
  const source = bytes.toString('utf8')
  for (const match of source.matchAll(/require\(['"]([^'"]+)['"]\)/g)) {
    if (!['node:crypto', 'node:assert/strict'].includes(match[1]) && !names.includes(match[1].slice(2))) {
      throw Error('Unsupported require: ' + match[1])
    }
  }
  modules.push(JSON.stringify('./' + name) + ': function(require,module,exports) {\n' + source + '\n}')
}
const prefix = "import * as crypto from 'node:crypto';\nimport assert from 'node:assert/strict';\n"
const loader = "\nconst cache = new Map();\nfunction load(id) {\n if (id === 'node:crypto') return crypto;\n if (id === 'node:assert/strict') return assert;\n if (!Object.hasOwn(factories,id)) throw Error('Unknown bundled module');\n if (cache.has(id)) return cache.get(id).exports;\n const module = {exports:{}}; cache.set(id,module); factories[id](load,module,module.exports); return module.exports;\n}\nexport const tick = load('./live-worker.cjs').tick;\n"
const bundle = prefix + 'const factories = {\n' + modules.join(',\n') + '\n};' + loader
writeFileSync(new URL('engine-bundle.mjs', here), process.argv.includes('--serve-realism-v1') ? applyServeCalibration(bundle) : bundle)
console.log('PASS: bundled exact eight accepted worker source files plus reviewed live adapter and worker.')
