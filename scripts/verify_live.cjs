// Authorized live contract/security checks. No migrations, deletes, synthetic
// sensor heartbeats, account creation, password changes, or actuator activation.
const {createClient}=require('@supabase/supabase-js');
const fs=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const {execFileSync}=require('node:child_process');
const root=path.resolve(__dirname,'..');
const config=JSON.parse(fs.readFileSync(path.join(root,'config/supabase.json')));
const firmware=JSON.parse(fs.readFileSync(path.join(root,'config/device.private.json')));
const sessionPath=path.join(root,'config/owner-session.private.json');
const session=JSON.parse(fs.readFileSync(sessionPath));
const report={project:'aejwolodpbdzzxczgydp',checks:[],errors:[]};
const clients=[];
const client=()=>{const c=createClient(config.SUPABASE_URL,config.SUPABASE_PUBLISHABLE_KEY,
  {auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});clients.push(c);return c};
const pass=name=>{report.checks.push(name);console.log('PASS '+name)};
const denied=(result,name,code='42501')=>{assert.equal(result.error?.code,code,name);pass(name)};
async function subscribe(c,name,table,event,select,filter,output){
  return new Promise((resolve,reject)=>{
    const ch=c.channel(name,{config:{postgres_changes_options:{wait:true,timeout:15000}}})
      .on('system',{},payload=>{if(payload.status==='error')report.errors.push({type:'realtime_system',message:String(payload.message).slice(0,400)})})
      .on('postgres_changes',{event,schema:'public',table,select,filter},payload=>output.push(payload));
    const timer=setTimeout(()=>reject(new Error('Realtime subscription timed out: '+name)),22000);
    ch.subscribe(status=>{if(status==='SUBSCRIBED'){clearTimeout(timer);resolve(ch)}else if(status==='CHANNEL_ERROR'){clearTimeout(timer);reject(new Error('Realtime subscription rejected: '+name))}});
  });
}
async function main(){
  const owner=client(),anon=client();
  const auth=await owner.auth.setSession({access_token:session.access_token,refresh_token:session.refresh_token});
  assert.ifError(auth.error);assert.equal(auth.data.user.id,session.user.id);
  fs.writeFileSync(sessionPath,JSON.stringify(auth.data.session));
  pass('registered owner authenticated using a one-time administrative test session');
  const device=await owner.from('devices').select('id,owner_id,name,plant_name,last_seen,mode').eq('id',firmware.DEVICE_ID).single();
  assert.ifError(device.error);assert.equal(device.data.owner_id,session.user.id);pass('registered user owns the provisioned ESP32 device');
  for(const table of ['devices','device_settings','sensor_readings','device_events']){
    denied(await anon.from(table).select(table==='device_settings'?'device_id':'id'),'anonymous SELECT denied: '+table);
  }
  const outsider=client();
  const fixture=JSON.parse(fs.readFileSync(path.join(root,'config/security-session.private.json')));
  const foreignAuth=await outsider.auth.setSession({access_token:fixture.access_token,refresh_token:fixture.refresh_token});assert.ifError(foreignAuth.error);
  for(const table of ['devices','device_settings','sensor_readings','device_events']){
    const result=await outsider.from(table).select(table==='device_settings'?'device_id':'id');
    assert.ifError(result.error);assert.deepEqual(result.data,[]);pass('unrelated signed-in user sees zero rows: '+table);
  }
  const foreignWrite=await outsider.from('device_settings').update({mode:'manual'}).eq('device_id',firmware.DEVICE_ID).select('device_id');
  assert.ifError(foreignWrite.error);assert.deepEqual(foreignWrite.data,[]);pass('unrelated signed-in user cannot change owner settings');
  denied(await owner.from('devices').select('device_secret'),'device secret cannot be read by the owner');
  for(const patch of [{pump_on:true},{owner_id:'ffffffff-ffff-4fff-8fff-ffffffffffff'},{device_secret:'blocked-secret-probe'}]){
    denied(await owner.from('devices').update(patch).eq('id',firmware.DEVICE_ID),'protected device column rejected: '+Object.keys(patch)[0]);
  }
  denied(await owner.from('device_settings').update({manual_fan:true,manual_heater:true}).eq('device_id',firmware.DEVICE_ID),'fan/heater exclusion enforced in PostgreSQL','23514');
  denied(await owner.from('device_settings').update({heater_cutoff_temp:36}).eq('device_id',firmware.DEVICE_ID),'heater cutoff cannot exceed 35 degrees','23514');
  denied(await owner.from('device_settings').update({moisture_start:80,moisture_stop:20}).eq('device_id',firmware.DEVICE_ID),'invalid moisture hysteresis rejected','23514');
  const settings=await owner.from('device_settings').select().eq('device_id',firmware.DEVICE_ID).single();assert.ifError(settings.error);
  const conflict=await owner.from('device_settings').update({mode:settings.data.mode}).eq('device_id',firmware.DEVICE_ID).eq('updated_at','2000-01-01T00:00:00Z').select();
  assert.ifError(conflict.error);assert.deepEqual(conflict.data,[]);pass('stale compare-and-swap returns zero rows');
  for(const [rpc,arg] of [['device_heartbeat_and_get_settings','p_payload'],['device_ingest_readings','p_readings'],['device_ingest_events','p_events']]){
    denied(await anon.rpc(rpc,{p_device_id:firmware.DEVICE_ID,p_device_secret:'invalid-secret-security-test',[arg]:arg==='p_payload'?{}:[]}),rpc+' rejects an invalid secret');
  }
  for(const [rpc,arg] of [['device_ingest_readings','p_readings'],['device_ingest_events','p_events']]){
    const result=await anon.rpc(rpc,{p_device_id:firmware.DEVICE_ID,p_device_secret:firmware.DEVICE_SECRET,[arg]:[]});assert.ifError(result.error);assert.equal(result.data,0);pass(rpc+' accepts the real device identity with an empty batch');
  }
  const deviceEvents=[],insertEvents=[];
  await subscribe(owner,'security-device-'+Date.now(),'devices','UPDATE',['id'],'id=eq.'+firmware.DEVICE_ID,deviceEvents);
  await subscribe(owner,'security-events-'+Date.now(),'device_events','INSERT',['id','device_id'],'device_id=eq.'+firmware.DEVICE_ID,insertEvents);
  pass('owner Realtime UPDATE and INSERT subscriptions established');
  const foreignEvents=[];
  await subscribe(outsider,'security-outsider-'+Date.now(),'devices','UPDATE',['id'],'id=eq.'+firmware.DEVICE_ID,foreignEvents);
  const update=await owner.from('devices').update({name:device.data.name}).eq('id',firmware.DEVICE_ID).select('id');assert.ifError(update.error);
  const insert=await anon.rpc('device_ingest_events',{p_device_id:firmware.DEVICE_ID,p_device_secret:firmware.DEVICE_SECRET,p_events:[{recorded_at:new Date().toISOString(),event_type:'integration_check',details:{message:'Authorized API and Realtime security verification',source:'integration_verification'}}]});assert.ifError(insert.error);assert.equal(insert.data,1);
  const deadline=Date.now()+15000;while((!deviceEvents.length||!insertEvents.length)&&Date.now()<deadline)await new Promise(resolve=>setTimeout(resolve,100));
  assert.ok(deviceEvents.length,'Realtime device update missing');assert.ok(insertEvents.length,'Realtime event insert missing');
  for(const payload of deviceEvents){assert.deepEqual(Object.keys(payload.new),['id']);assert.ok(!JSON.stringify(payload).includes('device_secret'));}
  for(const payload of insertEvents){assert.deepEqual(Object.keys(payload.new).sort(),['device_id','id']);}
  pass('actual Realtime updates arrive with only explicitly permitted identifiers');
  await new Promise(resolve=>setTimeout(resolve,1200));
  assert.deepEqual(foreignEvents,[]);pass('unrelated authenticated Realtime subscriber receives no owner updates');
  await outsider.auth.signOut({scope:'global'});
  const keys=JSON.parse(execFileSync(process.execPath,[path.join(root,'node_modules/supabase/dist/supabase.js'),
    'projects','api-keys','--remote=aejwolodpbdzzxczgydp','--reveal','--output-format','json'],
    {encoding:'utf8',stdio:['ignore','pipe','pipe']})).keys;
  const admin=createClient(config.SUPABASE_URL,keys.find(k=>k.id==='service_role').api_key,{auth:{persistSession:false,autoRefreshToken:false}});
  const ban=await admin.auth.admin.updateUserById(fixture.user.id,{ban_duration:'876000h'});assert.ifError(ban.error);
  admin.realtime.disconnect();pass('isolated security fixture sessions revoked and fixture disabled without deleting records');
  report.passed=true;
}
main().catch(e=>{report.passed=false;report.errors.push({name:e.name,message:String(e.message).replaceAll(firmware.DEVICE_SECRET,'[REDACTED]').slice(0,400)});console.error('Live verification stopped; see sanitized report.');process.exitCode=1}).finally(async()=>{
  for(const c of clients){await c.removeAllChannels();c.realtime.disconnect();}
  fs.mkdirSync(path.join(root,'build/integration'),{recursive:true});
  fs.writeFileSync(path.join(root,'build/integration/api-verification.json'),JSON.stringify(report,null,2));
});
