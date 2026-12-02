import { execFileSync } from 'node:child_process'

// Last main revision before automatic game versioning was introduced.
// Keep this immutable; a new main revision advances the patch number.
export const VERSION_BASE_COMMIT = 'd78a449d7573e6e8cd64c47f3433db4f191de47b'
export const VERSION_BASE = '1.1.9'

export function resolveGameVersion({ cwd = process.cwd(), production = false, baseline = VERSION_BASE_COMMIT } = {}) {
  const git = (...args) => execFileSync('git', args, { cwd, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim()
  let commit = null
  try {
    commit = git('rev-parse', 'HEAD')
    // A shallow or unrelated checkout must never silently produce a misleading release version.
    if (git('rev-parse', '--is-shallow-repository') !== 'false') throw new Error('Shallow Git history')
    const firstParent = git('rev-list', '--first-parent', 'HEAD').split('\n')
    const offset = firstParent.indexOf(baseline)
    if (offset < 0) throw new Error('Version baseline not on the first-parent history')
    const [major, minor, patch] = VERSION_BASE.split('.').map(Number)
    // Patch values run from 0 to 19, then advance the minor version.
    const totalPatch = patch + offset
    const version = `${major}.${minor + Math.floor(totalPatch / 20)}.${totalPatch % 20}`
    return { version, label: `v${version}`, commit }
  } catch (error) {
    if (production) throw new Error('Cannot determine the game release version. Build from a full Git checkout containing the version baseline.', { cause: error })
    return { version: VERSION_BASE, label: `v${VERSION_BASE}-dev`, commit }
  }
}
