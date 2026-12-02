import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { resolveGameVersion } from './game-version.mjs'
const expected = resolveGameVersion({production:true})
const manifest = JSON.parse(await readFile('dist/version.json','utf8'))
assert.deepEqual(manifest,expected)
const browserBundle = await readFile('dist/main.js','utf8')
assert.ok(browserBundle.includes(expected.label), 'Compiled sidebar version missing')
assert.ok(browserBundle.includes(expected.commit), 'Compiled commit identity missing')
console.log('Build version verified:', expected.label, expected.commit)
