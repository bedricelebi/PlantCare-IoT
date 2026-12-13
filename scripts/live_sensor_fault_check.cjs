// Real custom-chip fault input -> ESP32 ADC fault -> live/current/history NULLs.
const {chromium}=require('../.dart_tool/qa/node_modules/playwright');
const {createClient}=require('@supabase/supabase-js');
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const root=path.resolve(__dirname,'..'),id='00000000-0000-0000-0000-000000000001';
const cfg=JSON.parse(fs.readFileSync(path.join(root,'config/supabase.json'))),session=JSON.parse(fs.readFileSync(path.join(root,'config/owner-session.private.json')));
const c=createClient(cfg.SUPABASE_URL,cfg.SUPABASE_PUBLISHABLE_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
const report={checks:[],errors:[]};const pass=s=>{report.checks.push(s);console.log('PASS '+s)};
async function wait(f,name,timeout=75000){const deadline=Date.now()+timeout;while(Date.now()<deadline){if(await f())return;await new Promise(r=>setTimeout(r,500));}throw new Error('Timed out: '+name)}
async function device(){const r=await c.from('devices').select('last_seen,mode,pump_on,led_on,fan_on,heater_on,sensor_fault,sensor_fault_detail,current_moisture').eq('id',id).single();assert.ifError(r.error);return r.data}
async function main(){
 const a=await c.auth.setSession({access_token:session.access_token,refresh_token:session.refresh_token});assert.ifError(a.error);
 const chrome=await chromium.connectOverCDP('http://127.0.0.1:56173'),vscode=await chromium.connectOverCDP('http://127.0.0.1:42600');let fault;
 try{
  const reboot=JSON.parse(fs.readFileSync(path.join(root,'build/integration/reboot-check-start.json'))).restartedAt;
  await wait(async()=>Date.parse((await device()).last_seen)>Date.parse(reboot),'heartbeat after reboot');
  await new Promise(r=>setTimeout(r,10000));
  const events=await c.from('device_events').select('id').eq('device_id',id).eq('event_type','pump_start').gte('recorded_at',reboot);assert.ifError(events.error);assert.deepEqual(events.data,[]);
  const d=await device();assert.ok(!d.pump_on&&!d.led_on&&!d.fan_on&&!d.heater_on);pass('reboot preserves the pump counter baseline without replaying historical watering');
  const sim=vscode.contexts()[0].pages()[0];await sim.waitForTimeout(900);const f=sim.frames().find(f=>f.url().startsWith('https://wokwi.com/vscode/wcode'));assert.ok(f);
  await f.locator('#soil').click();fault=f.locator('input[type="range"][max="1"]');await fault.press('End');
  const faultAt=Date.now();await wait(async()=>{const row=await device();return row.sensor_fault&&row.current_moisture===null&&!row.pump_on},'fresh sensor fault and null moisture');
  const page=chrome.contexts()[0].pages().find(p=>p.url().startsWith('http://127.0.0.1:4174'));await page.goto('http://127.0.0.1:4174/#/overview',{waitUntil:'networkidle'});await page.evaluate(()=>document.querySelector('flt-semantics-placeholder')?.click());
  await wait(()=>page.getByRole('button',{name:'Water now',exact:true}).isDisabled(),'fault disables watering');
  await page.screenshot({path:path.join(root,'build/integration/live-sensor-fault.png')});pass('custom-chip ADC fault reaches Flutter as a fault with NULL moisture and blocked watering');
  const s=await c.from('device_settings').select('manual_pump_req_id').eq('device_id',id).single();assert.ifError(s.error);
  const blocked=await c.from('device_settings').update({manual_pump_req_id:s.data.manual_pump_req_id+1}).eq('device_id',id);assert.equal(blocked.error?.code,'23514');pass('PostgreSQL rejects watering while the actual device reports a sensor fault');
  console.log('READY_FOR_SERIAL: fast on');
  await wait(async()=>{const r=await c.from('sensor_readings').select('moisture,recorded_at').eq('device_id',id).gte('recorded_at',new Date(faultAt-1000).toISOString()).is('moisture',null);assert.ifError(r.error);return r.data.length>0},'fault-aware historical NULL sample');
  pass('historical samples captured during the fault contain NULL instead of an old healthy reading');
  await fault.press('Home');await wait(async()=>{const row=await device();return !row.sensor_fault&&row.current_moisture!==null},'sensor recovery');pass('sensor recovery restores fresh telemetry');report.passed=true;
 }finally{
  if(fault)await fault.press('Home').catch(()=>{});
  await chrome.close();await vscode.close();c.realtime.disconnect();
 }
}
main().catch(e=>{report.passed=false;report.errors.push(e.name+': '+e.message.slice(0,350));console.error('Sensor fault check stopped; sanitized report saved.');process.exitCode=1}).finally(()=>fs.writeFileSync(path.join(root,'build/integration/sensor-fault-check.json'),JSON.stringify(report,null,2)));
