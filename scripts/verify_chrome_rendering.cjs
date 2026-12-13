// Inspect the actual app with Chrome DevTools, screenshots, and painted-pixel checks.
// CHROME_CDP=http://127.0.0.1:<port> APP_URL=http://localhost:5180 node scripts/verify_chrome_rendering.cjs
const {chromium} = require('../.dart_tool/qa/node_modules/playwright');
const {PNG} = require('../.dart_tool/qa/node_modules/pngjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const base = process.env.APP_URL || 'http://127.0.0.1:4173';
const output = path.resolve(process.env.QA_OUTPUT || path.resolve(__dirname, '../build/qa/rendering'));
const routes = [
  ['overview', 'Overview', 'A little care. A lot of growth.'],
  ['analytics', 'Analytics', 'Growth, in perspective.'],
  ['automation', 'Automation', 'Care, on your terms.'],
  ['activity', 'Activity', 'Life around your plant.'],
  ['settings', 'Settings', 'Your space, thoughtfully set.'],
];
const report = {base, errors:[], screenshots:[], checks:[]};
const sleep = ms => new Promise(resolve=>setTimeout(resolve,ms));

function paintedBody(buffer, width, height) {
  const png = PNG.sync.read(buffer);
  const left = width >= 1024 ? 224 : 0;
  const top = 90, bottom = height - (width >= 1024 ? 10 : 75);
  const sample = (top * png.width + left + 4) * 4;
  const background = [...png.data.subarray(sample,sample+3)];
  let contrast = 0, count = 0;
  for(let y=top;y<bottom;y+=2) for(let x=left+5;x<width-5;x+=2) {
    const i=(y*png.width+x)*4;
    const diff=Math.abs(png.data[i]-background[0])+Math.abs(png.data[i+1]-background[1])+Math.abs(png.data[i+2]-background[2]);
    if(diff>65)contrast++;
    count++;
  }
  assert.ok(contrast/count > .001, `Body is visually blank: ${(contrast/count*100).toFixed(3)}% contrast pixels`);
  return Number((contrast/count).toFixed(4));
}

async function main() {
  fs.mkdirSync(output,{recursive:true});
  const attached=!!process.env.CHROME_CDP;
  const browser=attached ? await chromium.connectOverCDP(process.env.CHROME_CDP) :
    await chromium.launch({channel:'chrome',headless:process.env.HEADED!=='1'});
  const context=attached ? browser.contexts()[0] : await browser.newContext({viewport:{width:1440,height:1000}});
  const page=attached ? context.pages().find(p=>p.url().startsWith(base)) || await context.newPage() : await context.newPage();
  await page.bringToFront();
  const devtools=await context.newCDPSession(page);
  await devtools.send('Log.clear');
  await devtools.send('Runtime.discardConsoleEntries');
  devtools.on('Runtime.exceptionThrown',e=>report.errors.push({type:'runtime',detail:e.exceptionDetails}));
  devtools.on('Log.entryAdded',e=>{if(e.entry.level==='error')report.errors.push({type:'devtools',detail:e.entry})});
  page.on('console',m=>{if(m.type()==='error'||/EXCEPTION CAUGHT|RenderFlex overflowed|Error while building/.test(m.text()))report.errors.push({type:'console',text:m.text()})});
  await devtools.send('Runtime.enable');await devtools.send('Log.enable');
  // A hash-route navigation can keep an older build resident in memory.
  // Inspect the current served release, including after rebuilding locally.
  await devtools.send('Network.enable');
  await devtools.send('Network.setCacheDisabled',{cacheDisabled:true});
  await devtools.send('Network.setBypassServiceWorker',{bypass:true});
  const semantics=async()=>{await page.evaluate(()=>document.querySelector('flt-semantics-placeholder')?.click());await sleep(100)};
  const top=async()=>{await page.mouse.move(page.viewportSize().width-100,250);await page.mouse.wheel(0,-5000);await sleep(200)};
  const goto=async(route)=>{
    await page.goto(`${base}/#/${route}`,{waitUntil:'networkidle'});
    await semantics();
  };
  const capture=async(name)=>{
    const size=page.viewportSize();
    const buffer=await page.screenshot({path:path.join(output,name+'.png')});
    const contrast=paintedBody(buffer,size.width,size.height);
    report.screenshots.push({name,size,contrast});
    console.log(`VISUAL ${name} · body contrast ${(contrast*100).toFixed(1)}%`);
  };
  try {
    await goto('overview');
    await page.reload({waitUntil:'networkidle'});await semantics();
    for(const [label,size] of [['desktop',{width:1440,height:1000}],['mobile',{width:390,height:844}]]) {
      await page.setViewportSize(size);
      await goto('overview');
      for(const [route,nav,title] of routes) {
        if(route!=='overview') await page.getByRole(label==='desktop'?'button':'tab',{name:nav,exact:true}).click();
        await page.getByText(title,{exact:true}).waitFor();
        await top();
        assert.match(await page.locator('body').innerText(),new RegExp(title.replace(/[.*+?^${}()|[\]\\]/g,'\\$&')));
        await capture(`${label}-${route}`);
        const content=page.locator('body');
        fs.writeFileSync(path.join(output,`${label}-${route}.txt`),await content.innerText());
        await page.mouse.move(size.width-100,400);await page.mouse.wheel(0,650);await sleep(250);
        await capture(`${label}-${route}-lower`);
      }
      report.checks.push(`${label}: all five navigation pages visibly rendered`);
    }
    // Cold-start with reduced motion and repeatedly revisit Overview.
    await page.emulateMedia({reducedMotion:'reduce'});
    await page.setViewportSize({width:1440,height:1000});
    await goto('overview');await page.reload({waitUntil:'networkidle'});await semantics();
    await page.getByText('Soil moisture',{exact:true}).waitFor();
    await capture('desktop-reduced-motion');
    for(let i=0;i<3;i++) {
      await page.getByRole('button',{name:'Analytics',exact:true}).click();
      await page.getByText('Growth, in perspective.',{exact:true}).waitFor();
      await page.getByRole('button',{name:'Overview',exact:true}).click();
      await page.getByText('Soil moisture',{exact:true}).waitFor();
      await capture(`overview-revisit-${i+1}`);
    }
    report.checks.push('cold start, reduced motion, and three Overview revisits visibly render');
    await page.emulateMedia({reducedMotion:'no-preference'});
    await page.setViewportSize({width:1440,height:1000});
    await goto('overview');await top();
    assert.deepEqual(report.errors,[]);
    report.passed=true;
  } finally {
    fs.writeFileSync(path.join(output,'report.json'),JSON.stringify(report,null,2));
    if(!attached) await browser.close();
  }
  console.log('Chrome DevTools and painted rendering verification passed.');
}
main().then(()=>process.exit(0)).catch(e=>{console.error(e);process.exit(1)});
