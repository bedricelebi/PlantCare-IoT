// Actual headed Chrome -> Flutter -> Supabase -> local ESP32 -> telemetry.
const {chromium}=require('../.dart_tool/qa/node_modules/playwright');
const {createClient}=require('@supabase/supabase-js');
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const root=path.resolve(__dirname,'..');
const config=JSON.parse(fs.readFileSync(path.join(root,'config/supabase.json')));
const session=JSON.parse(fs.readFileSync(path.join(root,'config/owner-session.private.json')));
const id='00000000-0000-0000-0000-000000000001';
const client=createClient(config.SUPABASE_URL,config.SUPABASE_PUBLISHABLE_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
const report={checks:[],errors:[],startedAt:new Date().toISOString()};
const pass=name=>{report.checks.push(name);console.log('PASS '+name)};
async function wait(check,name,timeout=45000){const deadline=Date.now()+timeout;while(Date.now()<deadline){if(await check())return;await new Promise(r=>setTimeout(r,400));}throw new Error('Timed out: '+name)}
async function device(){const r=await client.from('devices').select('id,last_seen,mode,pump_on,led_on,fan_on,heater_on,sensor_fault,current_moisture,current_temperature').eq('id',id).single();assert.ifError(r.error);return r.data}
async function main(){
  const a=await client.auth.setSession({access_token:session.access_token,refresh_token:session.refresh_token});assert.ifError(a.error);
  const browser=await chromium.connectOverCDP('http://127.0.0.1:56173');
  try{
    const context=browser.contexts()[0],page=context.pages().find(p=>p.url().startsWith('http://127.0.0.1:4174'))||await context.newPage();
    page.on('pageerror',e=>report.errors.push(e.name+': '+e.message.slice(0,300)));
    page.on('console',m=>{if(m.type()==='error')report.errors.push(m.text().slice(0,300))});
    await page.bringToFront();await page.setViewportSize({width:1440,height:1100});
    const go=async route=>{await page.goto('http://127.0.0.1:4174/#/'+route,{waitUntil:'networkidle'});await page.evaluate(()=>document.querySelector('flt-semantics-placeholder')?.click());};
    const control=async(title,on)=>{
      const label=page.getByText(title,{exact:true});await label.scrollIntoViewIfNeeded();
      const position=await label.boundingBox();
      for(const button of await page.getByRole('button',{name:on?'Turn on':'Turn off',exact:true}).all()){
        const box=await button.boundingBox();
        if(box&&Math.abs(box.x-position.x)<30&&box.y>position.y&&box.y-position.y<180)return button;
      }
      return null;
    };
    const toggle=async(title,on)=>{let button;await wait(async()=>{button=await control(title,on);return button&&await button.isEnabled()},title+' browser control ready');await button.click()};
    await go('overview');
    await wait(async()=>{const d=await device();return d.last_seen&&Date.now()-Date.parse(d.last_seen)<15000&&!d.sensor_fault&&d.current_moisture!==null},'first real ESP32 heartbeat',180000);
    pass('real ESP32 heartbeat and sensor readings reach the live Flutter workspace');
    await go('automation');
    const settings=await client.from('device_settings').select('mode').eq('device_id',id).single();assert.ifError(settings.error);
    if(settings.data.mode!=='manual'){
      await page.getByRole('button',{name:'Manual',exact:true}).click();
      await page.getByRole('button',{name:'Save settings',exact:true}).first().click();
    }
    await wait(async()=>(await device()).mode==='manual','manual mode telemetry acknowledgement');
    pass('Flutter automation save reaches the ESP32 and manual mode is reported back');
    await go('overview');
    const water=page.getByRole('button',{name:'Water now',exact:true});
    await wait(()=>water.isEnabled(),'watering enabled after fresh telemetry');
    const requestedAt=Date.now();await water.click();
    await wait(async()=>{const r=await client.from('device_events').select('id,event_type,recorded_at').eq('device_id',id).eq('event_type','pump_start').gte('recorded_at',new Date(requestedAt-5000).toISOString());assert.ifError(r.error);return r.data.length>0},'ESP32 pump start event');
    await wait(async()=>{const r=await client.from('device_events').select('id,event_type,recorded_at').eq('device_id',id).eq('event_type','pump_stop').gte('recorded_at',new Date(requestedAt-5000).toISOString());assert.ifError(r.error);return r.data.length>0},'ESP32 pump completion event');
    await wait(async()=>(await device()).pump_on===false,'confirmed pump stopped');
    pass('watering completes through the real command/event/telemetry path');
    await wait(()=>water.isDisabled(),'watering cooldown UI');pass('watering cooldown prevents a second browser request');
    await toggle('Grow light',true);await wait(async()=>(await device()).led_on,'grow light telemetry');
    pass('grow light activation confirmed by ESP32 telemetry');
    await toggle('Grow light',false);await wait(async()=>!(await device()).led_on,'grow light shutdown');
    await toggle('Cooling fan',true);await wait(async()=>(await device()).fan_on,'fan telemetry');
    await wait(async()=>{const button=await control('PTC heater',true);return button&&await button.isDisabled()},'heater interlock shown');
    pass('cooling fan confirmed; browser heater activation blocked by interlock');
    await toggle('Cooling fan',false);await wait(async()=>!(await device()).fan_on,'fan shutdown');
    await toggle('PTC heater',true);await wait(async()=>(await device()).heater_on,'heater telemetry');
    pass('heater activation confirmed after fan shutdown');
    await page.screenshot({path:path.join(root,'build/integration/live-heater-desktop.png')});
    await toggle('PTC heater',false);await wait(async()=>!(await device()).heater_on,'heater shutdown');
    pass('all four outputs confirmed off after browser tests');
    await go('automation');await page.getByRole('button',{name:'Automatic',exact:true}).click();await page.getByRole('button',{name:'Save settings',exact:true}).first().click();
    await wait(async()=>(await device()).mode==='auto','automatic mode restored');
    await go('overview');await page.screenshot({path:path.join(root,'build/integration/live-overview-desktop.png')});
    await page.setViewportSize({width:390,height:844});await page.screenshot({path:path.join(root,'build/integration/live-overview-mobile.png')});
    await page.setViewportSize({width:1440,height:1000});
    assert.deepEqual(report.errors,[]);report.passed=true;
  }finally{
    // Failed assertions must never leave a test output requested on.
    const shutdown=await client.from('device_settings').update({mode:'auto',manual_led:false,manual_fan:false,manual_heater:false}).eq('device_id',id);
    if(shutdown.error)report.errors.push('Safety cleanup request failed');
    await browser.close();client.realtime.disconnect();
  }
}
main().catch(e=>{report.passed=false;report.errors.push(e.name+': '+e.message.slice(0,400));console.error('Live browser controls stopped; sanitized report saved.');process.exitCode=1}).finally(()=>{fs.writeFileSync(path.join(root,'build/integration/browser-controls.json'),JSON.stringify(report,null,2))});
