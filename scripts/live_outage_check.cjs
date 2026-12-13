// Exercise the local Wokwi switches, real buffering, RLS-protected telemetry,
// live Flutter offline states, history and CSV. Never edits/saves the diagram.
const {chromium}=require('../.dart_tool/qa/node_modules/playwright');
const {createClient}=require('@supabase/supabase-js');
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const root=path.resolve(__dirname,'..');
const config=JSON.parse(fs.readFileSync(path.join(root,'config/supabase.json')));
const session=JSON.parse(fs.readFileSync(path.join(root,'config/owner-session.private.json')));
const firmware=JSON.parse(fs.readFileSync(path.join(root,'config/device.private.json')));
const id=firmware.DEVICE_ID,base='http://127.0.0.1:4174';
const client=createClient(config.SUPABASE_URL,config.SUPABASE_PUBLISHABLE_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
const report={checks:[],errors:[],startedAt:new Date().toISOString()};
const pass=name=>{report.checks.push(name);console.log('PASS '+name)};
async function wait(check,name,timeout=55000){const deadline=Date.now()+timeout;while(Date.now()<deadline){if(await check())return;await new Promise(r=>setTimeout(r,500));}throw new Error('Timed out: '+name)}
async function device(){const r=await client.from('devices').select('id,last_seen,water_ok,pump_on,led_on,fan_on,heater_on,offline_queue_count').eq('id',id).single();assert.ifError(r.error);return r.data}
async function main(){
  const a=await client.auth.setSession({access_token:session.access_token,refresh_token:session.refresh_token});assert.ifError(a.error);
  const chrome=await chromium.connectOverCDP('http://127.0.0.1:56173');
  const vscode=await chromium.connectOverCDP('http://127.0.0.1:42600');
  let frame,originalWater,originalWifi;
  try{
    const sim=vscode.contexts()[0].pages()[0];await sim.waitForTimeout(800);
    frame=sim.frames().find(f=>f.url().startsWith('https://wokwi.com/vscode/wcode'));assert.ok(frame);
    originalWater=await frame.locator('#sw_water').getAttribute('value');
    originalWifi=await frame.locator('#sw_wifi').getAttribute('value');
    const page=chrome.contexts()[0].pages().find(p=>p.url().startsWith(base));assert.ok(page);
    page.on('pageerror',e=>report.errors.push(e.name+': '+e.message.slice(0,300)));
    await chrome.contexts()[0].grantPermissions(['clipboard-read','clipboard-write'],{origin:base});
    await page.setViewportSize({width:1440,height:1000});
    const go=async route=>{await page.goto(base+'/#/'+route,{waitUntil:'networkidle'});await page.evaluate(()=>document.querySelector('flt-semantics-placeholder')?.click())};
    await frame.locator('#sw_water').click();
    await wait(async()=>!(await device()).water_ok,'empty reservoir telemetry');
    await go('overview');await wait(()=>page.getByRole('button',{name:'Water now',exact:true}).isDisabled(),'watering disabled for empty tank');
    const s=await client.from('device_settings').select('manual_pump_req_id').eq('device_id',id).single();assert.ifError(s.error);
    const blocked=await client.from('device_settings').update({manual_pump_req_id:s.data.manual_pump_req_id+1}).eq('device_id',id);
    assert.equal(blocked.error?.code,'23514');assert.equal((await device()).pump_on,false);
    pass('real reservoir switch blocks watering in firmware telemetry, Flutter and PostgreSQL');
    await frame.locator('#sw_water').click();await wait(async()=>(await device()).water_ok,'full reservoir restored');
    const before=await device();const outageAt=Date.now();
    await frame.locator('#sw_wifi').click();
    await wait(async()=>Date.now()-Date.parse((await device()).last_seen)>=21000,'twenty-second offline boundary');
    await go('overview');await wait(async()=>(await page.locator('body').innerText()).includes('Device offline'),'Flutter offline notice');
    assert.ok(await page.getByRole('button',{name:'Water now',exact:true}).isDisabled());
    await page.screenshot({path:path.join(root,'build/integration/live-device-offline.png')});
    pass('device Wi-Fi outage freezes heartbeats and disables browser hardware requests');
    await new Promise(r=>setTimeout(r,10000));
    const resumeAt=Date.now();await frame.locator('#sw_wifi').click();
    await wait(async()=>{const d=await device();return Date.parse(d.last_seen)>resumeAt-1000&&Date.now()-Date.parse(d.last_seen)<20000},'Wi-Fi reconnection and heartbeat',80000);
    let buffered=[];
    await wait(async()=>{const r=await client.from('sensor_readings').select('recorded_at,created_at,moisture,temperature,air_humidity,light_lux,water_ok').eq('device_id',id).gte('created_at',new Date(resumeAt-1000).toISOString()).order('created_at');assert.ifError(r.error);buffered=r.data.filter(row=>Date.parse(row.recorded_at)<resumeAt-3000);return buffered.length>0},'buffered historical upload',80000);
    report.outage={lastHeartbeatBefore:before.last_seen,outageAt:new Date(outageAt).toISOString(),resumedAt:new Date(resumeAt).toISOString(),bufferedSamples:buffered.length};
    pass('ESP32 reconnects and uploads buffered samples with their original timestamps');
    const duplicate={...buffered[0]};delete duplicate.created_at;
    const repeated=await client.rpc('device_ingest_readings',{p_device_id:id,p_device_secret:firmware.DEVICE_SECRET,p_readings:[duplicate]});assert.ifError(repeated.error);assert.equal(repeated.data,0);
    pass('replaying an actual historical sample inserts zero duplicate rows');
    await go('analytics');await page.getByRole('button',{name:'7 days',exact:true}).click();
    await wait(()=>page.getByRole('button',{name:'Copy CSV',exact:true}).isEnabled(),'real history enables CSV');
    await page.getByRole('button',{name:'Copy CSV',exact:true}).click();
    const csv=await page.evaluate(()=>navigator.clipboard.readText());assert.ok(csv.includes('recorded_at')||csv.includes('timestamp'));assert.ok(csv.split('\n').length>2);
    await page.screenshot({path:path.join(root,'build/integration/live-history-desktop.png')});
    pass('actual buffered sensor history renders in analytics and exports through the browser clipboard');
    await go('overview');report.passed=true;
  }finally{
    if(frame){for(const [selector,original] of [['#sw_water',originalWater],['#sw_wifi',originalWifi]]){
      if(original!=null&&await frame.locator(selector).getAttribute('value')!==original)await frame.locator(selector).click();
    }}
    await chrome.close();await vscode.close();client.realtime.disconnect();
  }
}
main().catch(e=>{report.passed=false;report.errors.push(e.name+': '+e.message.replaceAll(firmware.DEVICE_SECRET,'[REDACTED]').slice(0,400));console.error('Live outage check stopped; sanitized report saved.');process.exitCode=1}).finally(()=>{fs.writeFileSync(path.join(root,'build/integration/outage-check.json'),JSON.stringify(report,null,2))});
