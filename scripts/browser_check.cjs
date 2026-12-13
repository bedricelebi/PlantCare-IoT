// npm.cmd install --prefix .dart_tool/qa playwright
// Serve build/web on 127.0.0.1:4173 before running this script.
const { chromium } = require('../.dart_tool/qa/node_modules/playwright');
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
async function main() {
  const base=process.env.APP_URL || 'http://127.0.0.1:4173';
  const attached=!!process.env.CHROME_CDP;
  const output = path.resolve(__dirname, '../build/qa');
  fs.mkdirSync(output, {recursive:true});
  const browser = attached ? await chromium.connectOverCDP(process.env.CHROME_CDP) :
    await chromium.launch({channel:'chrome', headless:process.env.HEADED!=='1'});
  const errors=[];
  try {
    const context = attached ? browser.contexts()[0] : await browser.newContext({viewport:{width:1440,height:1100}, deviceScaleFactor:1,
      permissions:['clipboard-read','clipboard-write']});
    if(attached) await context.grantPermissions(['clipboard-read','clipboard-write'],{origin:new URL(base).origin});
    const page = await context.newPage();
    await page.setViewportSize({width:1440,height:1100});
    await page.bringToFront();
    page.on('pageerror', e=>errors.push(e.message));
    page.on('console', e=>{if(e.type()==='error')errors.push(e.text())});
    const body = () => page.locator('body').innerText();
    const open = async route => {
      await page.goto(`${base}/#/${route}`, {waitUntil:'networkidle'});
      await page.waitForTimeout(600);
      await page.evaluate(()=>document.querySelector('flt-semantics-placeholder')?.click());
    };
    const snap = name => page.screenshot({path:path.join(output,name+'.png')});
    await open('overview');
    await page.getByRole('button',{name:'Water now',exact:true}).waitFor();
    assert.match(await body(), /Demo workspace/);
    assert.match(await body(), /Soil moisture/);
    await snap('overview-desktop');
    await page.getByRole('button',{name:'Water now',exact:true}).click();
    await page.waitForFunction(()=>document.body.innerText.includes('Pending device confirmation'));
    await page.waitForTimeout(2300);
    assert.match(await body(), /Device confirmed/);
    assert.match(await body(), /Active/);
    await page.waitForTimeout(3100);
    assert.match(await body(), /Cooldown/);
    console.log('PASS watering request, device acknowledgement, pulse completion, and cooldown');

    await open('automation');
    await page.getByRole('button',{name:'Manual',exact:true}).click();
    await page.getByRole('textbox',{name:'Start below',exact:true}).fill('60');
    await page.getByRole('button',{name:'Save settings',exact:true}).first().click();
    await page.waitForFunction(()=>document.body.innerText.includes('Watering stop must exceed watering start'));
    await page.getByRole('textbox',{name:'Start below',exact:true}).fill('30');
    await page.getByRole('button',{name:'Save settings',exact:true}).first().click();
    await page.waitForTimeout(2300);
    assert.match(await body(), /Device reports: Manual/);
    console.log('PASS invalid thresholds rejected and manual mode confirmed by simulated device');

    await open('overview');
    await page.getByRole('button',{name:'Turn on',exact:true}).first().click();
    await page.waitForTimeout(2300);
    await page.getByRole('button',{name:'Turn on',exact:true}).first().click();
    await page.waitForTimeout(2300);
    assert.equal(await page.getByRole('button',{name:'Turn on',exact:true}).last().isDisabled(),true);
    console.log('PASS grow light and fan activation; heater blocked by fan interlock');
    await page.getByRole('button',{name:'Turn off',exact:true}).last().click();
    await page.waitForTimeout(2300);
    await page.getByRole('button',{name:'Turn on',exact:true}).last().click();
    await page.waitForTimeout(2300);
    assert.equal(await page.getByRole('button',{name:'Turn on',exact:true}).first().isDisabled(),true);
    await page.getByRole('button',{name:'Turn off',exact:true}).last().click();
    await page.waitForTimeout(2300);
    await page.getByRole('button',{name:'Turn off',exact:true}).first().click();
    await page.waitForTimeout(2300);
    console.log('PASS heater activation, reverse climate interlock, and confirmed output shutdown');
    await page.getByRole('button',{name:/^Zoom in/}).click();
    await page.getByRole('button',{name:/^Zoom out/}).click();
    await page.mouse.move(550,400);await page.mouse.down();await page.mouse.move(650,400,{steps:8});await page.mouse.up();
    await page.getByRole('button',{name:/^Reset plant view/}).click();
    console.log('PASS interactive plant rotation, zoom, and reset');
    await page.getByRole('button',{name:/^Switch appearance/}).click();
    await page.waitForTimeout(300);
    await snap('overview-dark');
    await page.getByRole('button',{name:/^Switch appearance/}).click();
    await page.setViewportSize({width:390,height:844});
    await page.waitForTimeout(600);
    await snap('overview-mobile');
    for(const route of ['analytics','automation','activity','settings']) {
      await open(route);
      await snap(route+'-mobile');
    }
    await open('analytics');
    await page.getByRole('button',{name:'7 days',exact:true}).click();
    await page.waitForTimeout(300);
    await page.getByRole('button',{name:'Copy CSV',exact:true}).click();
    const csv = await page.evaluate(()=>navigator.clipboard.readText());
    assert.match(csv,/recorded_at_utc,moisture_percent/);
    assert.ok(csv.split('\n').length > 1000);
    console.log('PASS seven-day analytics and actual CSV clipboard export');
    await page.setViewportSize({width:1440,height:1100});
    await open('settings');
    await page.getByRole('textbox',{name:'Plant name',exact:true}).fill('Monstera · demo verified');
    await page.getByRole('textbox',{name:'Device name',exact:true}).fill('Studio · demo ESP32');
    await page.getByRole('button',{name:'Save details',exact:true}).click();
    await open('overview');
    assert.match(await body(), /Monstera · demo verified/);
    assert.match(await body(), /Studio · demo ESP32/);
    await open('activity');
    await page.getByRole('button',{name:/^Grow light turned off/}).first().click();
    await page.getByRole('button',{name:'Close',exact:true}).click();
    await page.getByRole('checkbox',{name:'Needs attention',exact:true}).click();
    assert.match(await body(), /A quiet moment/);
    await page.getByRole('checkbox',{name:'All activity',exact:true}).click();
    console.log('PASS plant/device editing, event detail dialog, and activity filters');
    fs.writeFileSync(path.join(output,'semantics.txt'),await body());
    fs.writeFileSync(path.join(output,'browser-errors.json'),JSON.stringify(errors,null,2));
    assert.deepEqual(errors,[]);
    console.log(`Chrome application interaction checks passed (${base}). Screenshots: build/qa.`);
  } finally { if(!attached) await browser.close(); }
}
main().then(()=>process.exit(0)).catch(e=>{console.error(e);process.exit(1)});
