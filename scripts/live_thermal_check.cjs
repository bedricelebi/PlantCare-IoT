// Real ESP32 temperature guard, using the teammate's existing serial injection.
const {createClient}=require('@supabase/supabase-js');
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const root=path.resolve(__dirname,'..'),id='00000000-0000-0000-0000-000000000001';
const cfg=JSON.parse(fs.readFileSync(path.join(root,'config/supabase.json')));
const session=JSON.parse(fs.readFileSync(path.join(root,'config/owner-session.private.json')));
const c=createClient(cfg.SUPABASE_URL,cfg.SUPABASE_PUBLISHABLE_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
const report={checks:[],errors:[]};
const pass=name=>{report.checks.push(name);console.log('PASS '+name)};
async function device(){const r=await c.from('devices').select('last_seen,mode,current_temperature,heater_on,fan_on').eq('id',id).single();assert.ifError(r.error);return r.data}
async function wait(f,name){const deadline=Date.now()+90000;while(Date.now()<deadline){if(await f())return;await new Promise(r=>setTimeout(r,500));}throw new Error('Timed out: '+name)}
async function settings(patch){const r=await c.from('device_settings').update(patch).eq('device_id',id);assert.ifError(r.error)}
async function main(){
  const a=await c.auth.setSession({access_token:session.access_token,refresh_token:session.refresh_token});assert.ifError(a.error);
  try{
    await settings({mode:'manual',manual_led:false,manual_fan:false,manual_heater:false});
    await wait(async()=>{const d=await device();return d.mode==='manual'&&!d.fan_on&&!d.heater_on&&d.current_temperature<30},'manual baseline');
    await settings({manual_heater:true,manual_climate_updated_at:new Date().toISOString()});
    await wait(async()=>(await device()).heater_on,'initial heater activation');
    console.log('READY_FOR_SERIAL: inject temp 36');
    await wait(async()=>{const d=await device();return d.current_temperature>=35&&!d.heater_on},'35-degree heater cutoff');
    pass('ESP32 heater switches off at or above 35 degrees despite an active manual request');
    const renewal=await c.from('device_settings').update({manual_heater:true,manual_climate_updated_at:new Date().toISOString()}).eq('device_id',id);
    assert.equal(renewal.error?.code,'23514');pass('PostgreSQL rejects heater renewal at the reported safety cutoff');
    await settings({manual_heater:false});
    console.log('READY_FOR_SERIAL: inject temp 23');
    await wait(async()=>{const d=await device();return d.current_temperature<30&&!d.heater_on&&!d.fan_on},'baseline temperature restored');
    pass('baseline temperature and safe output state restored');report.passed=true;
  }finally{await settings({mode:'auto',manual_led:false,manual_fan:false,manual_heater:false});c.realtime.disconnect()}
}
main().catch(e=>{report.passed=false;report.errors.push(e.name+': '+e.message.slice(0,300));process.exitCode=1}).finally(()=>fs.writeFileSync(path.join(root,'build/integration/thermal-check.json'),JSON.stringify(report,null,2)));
