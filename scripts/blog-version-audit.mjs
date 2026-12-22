import { execFileSync } from 'node:child_process'
import { VERSION_BASE, VERSION_BASE_COMMIT } from './game-version.mjs'
const git = (...args) => execFileSync('git', args, { encoding: 'utf8' }).trim()
if (git('rev-parse','--is-shallow-repository') !== 'false') throw new Error('Full Git history required')
const history = git('log','--first-parent','--format=%H%x09%cI%x09%s','origin/main').split('\n')
const base = history.findIndex(line => line.startsWith(VERSION_BASE_COMMIT+'\t'))
if (base < 0) throw new Error('Version baseline missing')
const [major,minor,patch] = VERSION_BASE.split('.').map(Number)
console.log('Version\tCommit\tCommit date\tSubject')
for (let i=0;i<=base;i++) {
 const total=patch+base-i
 console.log(`${major}.${minor+Math.floor(total/20)}.${total%20}\t${history[i]}`)
}
console.error('Git versions are candidate build versions, not evidence of Netlify publication.')
