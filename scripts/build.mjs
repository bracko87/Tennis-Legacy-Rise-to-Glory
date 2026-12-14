import * as esbuild from 'esbuild'
import { cp, readFile, writeFile } from 'node:fs/promises'
import { tennisVoteLocalEnabled, tennisVoteReleaseEnabled } from './tennis-vote-build-guard.mjs'
import { resolveGameVersion } from './game-version.mjs'
import { rimraf } from 'rimraf'
import stylePlugin from 'esbuild-style-plugin'
import autoprefixer from 'autoprefixer'
import tailwindcss from 'tailwindcss'

const args = process.argv.slice(2)
const isProd = args[0] === '--production'
const compileLocal = args[0] === '--compile-local'
const gameVersion = resolveGameVersion({ production: isProd })

const configuredUrl = process.env.TL_SUPABASE_URL?.trim() ?? ''
const configuredKey = process.env.TL_SUPABASE_PUBLISHABLE_KEY?.trim() ?? ''
if (Boolean(configuredUrl) !== Boolean(configuredKey)) {
  throw new Error('Set BOTH TL_SUPABASE_URL and TL_SUPABASE_PUBLISHABLE_KEY for local backend testing.')
}
if (isProd && (configuredUrl || configuredKey)) {
  throw new Error('A production build must not override the configured live backend. Remove local test variables.')
}
if (!isProd && !configuredUrl) {
  console.warn('LOCALHOST NOTICE: Connecting to the existing LIVE Supabase project. Test purchases, travel and finance actions here will affect live game records. Use npm run dev:private-life only when you intentionally want the isolated local database.')
}
const voteLocal = tennisVoteLocalEnabled({production:isProd,requested:process.env.TL_VOTE_LOCAL_TEST,url:configuredUrl,key:configuredKey})
const browserBackendUrl = configuredUrl || 'https://cwfznmroiqcyhfkfcrow.supabase.co'
const browserBackendKey = configuredKey || 'sb_publishable_FpDi8rEB6r1Ai49UMS_R2Q__UAGburi'

const voteRelease = tennisVoteReleaseEnabled({production:isProd,requested:process.env.TL_VOTE_RELEASE,localRequested:process.env.TL_VOTE_LOCAL_TEST,url:browserBackendUrl,key:browserBackendKey})
if (isProd) console.log('Tennis Voting Challenge: '+(voteRelease?'INCLUDED (server controls rewards)':'explicitly excluded (TL_VOTE_RELEASE=0)'))

await rimraf('dist')

// Static marketing/game assets live in public/ and must be available from the
// site root in both local esbuild serve mode and production builds.
await cp('public', 'dist', { recursive: true })
await writeFile('dist/version.json', JSON.stringify(gameVersion, null, 2) + '\n')
console.log('Tennis Legacy build:', gameVersion.label, gameVersion.commit?.slice(0, 7) ?? 'development')

/**
 * @type {esbuild.BuildOptions}
 */
const esbuildOpts = {
  color: true,
  entryPoints: ['src/main.tsx', 'index.html'],
  outdir: 'dist',
  entryNames: '[name]',
  write: true,
  bundle: true,
  format: 'iife',
  sourcemap: isProd ? false : 'linked',
  minify: isProd,
  treeShaking: true,
  jsx: 'automatic',
  // Root-relative mock and marketing assets are copied from public/ to dist/ above.
  // Preserve both URL families for the browser instead of asking esbuild to resolve
  // /marketing/... against a local file path during CSS bundling.
  external: ['/mock/*', '/marketing/*'],
  loader: {
    '.html': 'copy',
    '.png': 'file',
    '.webp': 'file',
  },
  // esbuild substitutes these at compile time, without browser-exposed secrets.
  define: {
    __TL_VOTE_PREVIEW__: JSON.stringify(!isProd),
    // Local isolation or standard production release; the database independently gates new rewards.
    __TL_VOTE_REWARDS__: JSON.stringify(voteLocal || voteRelease),
    __TL_GAME_VERSION__: JSON.stringify(gameVersion.version),
    __TL_GAME_VERSION_LABEL__: JSON.stringify(gameVersion.label),
    __TL_GAME_BUILD_COMMIT__: JSON.stringify(gameVersion.commit),
    __TL_SUPABASE_URL__: JSON.stringify(browserBackendUrl),
    __TL_SUPABASE_PUBLISHABLE_KEY__: JSON.stringify(browserBackendKey),
  },
  plugins: [
    stylePlugin({
      postcss: {
        plugins: [tailwindcss, autoprefixer],
      },
    }),
  ],
}

if (isProd || compileLocal) {
  await esbuild.build(esbuildOpts)
  if (isProd) {
    // Check the actual uploadable artifact, not only the build exit code.
    const bundle=await readFile('dist/main.js','utf8')
    if (voteRelease) {
      for (const required of ['tlg-vote-trigger','tennis-vote-claim','tlg-vote-reward-popup','Coins received!','trackedProviders','tlg-vote-day-summary','tlg-vote-accept-button','tlg-vote-custom-icon','All available activities confirmed!']) {
        if (!bundle.includes(required)) throw new Error('Production Voting Challenge artifact missing: '+required)
      }
    }
    await writeFile('dist/voting-release.json',JSON.stringify({commit:gameVersion.commit,interfaceIncluded:voteRelease,fullChecklistIncluded:voteRelease,rewardsControlledByServer:true},null,2)+'\n')
    console.log('Verified Voting Challenge release artifact: '+(voteRelease?'INCLUDED':'EXCLUDED'))
  }
} else {
  const ctx = await esbuild.context(esbuildOpts)
  await ctx.watch()
  const localPort = Number(process.env.TL_DEV_PORT || '8000')
  if (!Number.isInteger(localPort) || localPort < 1 || localPort > 65535) {
    throw new Error('TL_DEV_PORT must be a valid port between 1 and 65535.')
  }
  const { hosts, port } = await ctx.serve({
    servedir: 'dist',
    fallback: 'index.html',
    port: localPort,
  })
  console.log(`Running on:`)
  hosts.forEach((host) => {
    console.log(`http://${host}:${port}`)
  })
}
