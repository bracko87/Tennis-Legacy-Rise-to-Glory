import assert from 'node:assert/strict'
import {startPreview} from './native-preview-server.mjs'
import {nativeCalendarRows} from './native-calendar-adapter.mjs'
import {readFileSync} from 'node:fs'
import {createRequire} from 'node:module'
const require=createRequire(import.meta.url)
const {chromium}=require(process.env.PLAYWRIGHT_MODULE||'playwright')
const manifest=JSON.parse(readFileSync(new URL('./candidates_v2.json',import.meta.url)))
const snapshot=JSON.parse(readFileSync(new URL('./preview-data.json',import.meta.url)))
const server=await startPreview(0)
const url='http://127.0.0.1:'+server.address().port
let browser
try {
  assert.equal((await fetch(url,{method:'POST'})).status,405)
  assert.equal((await fetch(url+'/.env')).status,404)
  assert.match((await fetch(url)).headers.get('content-security-policy'),/connect-src 'none'/)
  let launch={headless:true,...(process.env.CHROMIUM_EXECUTABLE?{executablePath:process.env.CHROMIUM_EXECUTABLE,args:['--no-sandbox']}: {})}
  if(process.env.CHROMIUM_MODULE){
    const c=require(process.env.CHROMIUM_MODULE)
    launch={...launch,executablePath:await c.executablePath(),args:c.args}
  }
  browser=await chromium.launch(launch)
  const page=await browser.newPage({viewport:{width:1440,height:1000}})
  const errors=[],external=[]
  page.on('pageerror',e=>errors.push(e.message))
  page.on('request',r=>{if(!r.url().startsWith(url+'/')&&!r.url().startsWith('data:'))external.push(r.url())})
  await page.route('**/*',route=>route.request().url().startsWith(url+'/')?route.continue():route.abort())
  await page.goto(url)
  await page.locator('.tlg-tournament-calendar').waitFor()
  const months=['January','February','March','April','May','June','July','August','September','October','November','December']
  const rows=page.locator('a.tlg-tournament-row-link')
  let total=0
  for(const season of [1,2])for(const world of ['ATP','WTA']){
    await page.getByLabel('Season',{exact:true}).selectOption(String(season))
    await page.getByLabel('World',{exact:true}).selectOption(world)
    assert.equal(await page.getByTestId('season-count').innerText(),(season===1?35:70)+' expansion tournaments · '+world)
    let count=0
    for(let i=0;i<12;i++){
      await page.getByRole('tab',{name:months[i],exact:true}).click()
      const expected=nativeCalendarRows(manifest,snapshot,season,world,i+1)
      await page.waitForFunction(({n,month})=>document.querySelector('.tlg-tournament-month-summary strong')?.textContent?.trim()===n+' tournament'+(n===1?'':'s')&&document.querySelector('.tlg-tournament-month-summary span')?.textContent===month,{n:expected.length,month:months[i]})
      const actual=await rows.evaluateAll(links=>links.map(a=>a.getAttribute('href')))
      assert.deepEqual(actual.map(h=>h.split('/').pop().split('?')[0]).sort(),expected.map(r=>r.competition_id).sort())
      count+=actual.length
    }
    assert.equal(count,season===1?35:70);total+=count
    await page.getByRole('tab',{name:'July',exact:true}).click()
    await rows.first().waitFor()
    const before=await rows.first().getAttribute('href')
    const event=manifest.tournaments.find(t=>before.includes(t.slug))
    const tier=snapshot.tiers[event.category_code]
    await rows.first().click()
    await page.getByRole('heading',{name:'Registration'}).waitFor()
    assert.equal(await page.locator('.tlg-detail-rewards-row').count(),9)
    assert.match(await page.locator('.preview-detail').innerText(),new RegExp(tier.pool.toLocaleString('en-US')))
    assert.equal(await page.locator('button').count(),0)
    await page.getByRole('link',{name:'Back to tournament calendar'}).click()
    await rows.first().waitFor()
    assert.equal(await rows.first().getAttribute('href'),before)
    assert.equal(await page.getByRole('tab',{name:'July',exact:true}).getAttribute('aria-selected'),'true')
    console.log('PASS native browser',season,world,count,'calendar rows, detail/payouts, back')
  }
  assert.equal(total,210)
  // Every category must show the exact frozen prize table, not just the first row.
  for(const [code,tier] of Object.entries(snapshot.tiers)){
    const event=manifest.tournaments.find(t=>t.category_code===code)
    await page.getByRole('tab',{name:months[event.calendar_month-1],exact:true}).click()
    await page.locator('a.tlg-tournament-row-link[href*="'+event.slug+'"]').click()
    await page.getByRole('heading',{name:'Registration'}).waitFor()
    const detail=page.locator('.preview-detail')
    assert.match(await detail.innerText(),new RegExp(tier.pool.toLocaleString('en-US')))
    const cells=await page.locator('.tlg-detail-rewards-row:not(.tlg-detail-rewards-head)').evaluateAll(rows=>rows.map(r=>Array.from(r.children,c=>c.textContent.trim())))
    assert.deepEqual(cells,tier.payouts.map(p=>[p.label,String(p.count),new Intl.NumberFormat('en-US',{style:'currency',currency:'USD',maximumFractionDigits:0}).format(p.amount)]))
    assert.equal(await page.locator('.preview-grid').last().locator('article').count(),6)
    if(process.env.PREVIEW_SCREENSHOT_DIR&&code==='challenger_50')await page.screenshot({path:process.env.PREVIEW_SCREENSHOT_DIR+'/detail.png',fullPage:true})
    await page.getByRole('link',{name:'Back to tournament calendar'}).click()
    await rows.first().waitFor()
  }
  await page.getByRole('tab',{name:'July',exact:true}).click()
  await rows.first().waitFor()
  await page.mouse.move(0,0)
  if(process.env.PREVIEW_SCREENSHOT_DIR)await page.screenshot({path:process.env.PREVIEW_SCREENSHOT_DIR+'/desktop.png',fullPage:true})
  await page.setViewportSize({width:390,height:844})
  await page.waitForTimeout(100)
  assert(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+1),'Mobile document overflow')
  if(process.env.PREVIEW_SCREENSHOT_DIR)await page.screenshot({path:process.env.PREVIEW_SCREENSHOT_DIR+'/mobile.png',fullPage:true})
  await page.setViewportSize({width:1440,height:1000})
  await page.getByLabel('Season',{exact:true}).selectOption('2')
  await page.getByRole('link',{name:'All tournament logos'}).click()
  const gallery=page.locator('.preview-gallery-grid a')
  assert.equal(await gallery.count(),70)
  const logoPaths=await gallery.locator('img').evaluateAll(imgs=>imgs.map(img=>img.getAttribute('src')))
  assert.equal(new Set(logoPaths).size,70)
  for(const [index,event] of manifest.tournaments.entries()){
    const expected='/tournament-logos/expansion70/'+event.slug+'.webp'
    assert.equal(logoPaths[index],expected)
    const response=await fetch(url+expected)
    assert.equal(response.status,200)
    assert.match(response.headers.get('content-type'),/^image\/webp/)
    await gallery.nth(index).click()
    const img=page.locator('.preview-detail-logo')
    await img.waitFor()
    assert.equal(await img.getAttribute('src'),expected)
    assert.equal(await img.getAttribute('alt'),event.city+(event.category_code==='challenger_50'?' Challenger':' Futures')+' logo')
    await img.evaluate(async image=>{await image.decode();if(!image.naturalWidth)throw Error('Missing artwork')})
    await page.getByRole('link',{name:'Back to tournament logos'}).click()
    await gallery.first().waitFor()
  }
  await page.setViewportSize({width:390,height:844})
  assert(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+1),'Gallery mobile overflow')
  await page.getByLabel('Season',{exact:true}).selectOption('1')
  assert.equal(await gallery.count(),35)
  assert.equal((await fetch(url+'/tournament-logos/expansion70/expansion70-71.webp')).status,404)
  console.log('PASS: 70 unique logos served and decoded on individual detail pages, season 1/2 gallery counts and mobile width')
  assert.deepEqual(errors,[])
  assert.deepEqual(external,[])
  console.log('PASS: 48 monthly selections, 210 rendered rows, 4 detail round trips, mobile width, zero external requests or JS errors; POST denied')
}finally{await browser?.close();await new Promise(r=>server.close(r))}
