// Local PostgreSQL (WASM) regression checks. No cloud credentials are used.
// SQL execution is deliberately gated while the deployment migration awaits approval.
if (!process.argv.includes('--allow-local-sql-execution')) {
  console.error('No SQL executed. Migration approval is required, including for disposable database tests. Use scripts/review_migration.py for non-executing validation.');
  process.exit(2);
}
// npm.cmd install --prefix .dart_tool/qa @electric-sql/pglite
const { PGlite } = require('../.dart_tool/qa/node_modules/@electric-sql/pglite');
const { pgcrypto } = require('../.dart_tool/qa/node_modules/@electric-sql/pglite/dist/contrib/pgcrypto.cjs');
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..');

async function main() {
  const db = new PGlite({ extensions: { pgcrypto } });
  await db.exec(`
    create role anon; create role authenticated; create role service_role bypassrls;
    create schema auth; create table auth.users(id uuid primary key);
    create function auth.uid() returns uuid language sql stable as
      $$select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid$$;
    grant usage on schema public, auth to anon, authenticated;
    grant execute on function auth.uid() to authenticated;
    create publication supabase_realtime;
  `);
  const original = fs.readFileSync(path.join(root, 'supabase_schema.sql'), 'utf8');
  await db.exec(original);
  // Supabase grants these by default. Reproduce them so revocation is exercised.
  await db.exec('grant all on all tables in schema public to anon, authenticated; grant all on all sequences in schema public to anon, authenticated;');
  const migration = fs.readFileSync(path.join(root, 'supabase/migrations/202612130001_harden_contract.sql'), 'utf8');
  await db.exec(migration);
  await db.exec(migration); // Migration is repeatable.
  const owner = '11111111-1111-4111-8111-111111111111';
  const other = '22222222-2222-4222-8222-222222222222';
  const device = '33333333-3333-4333-8333-333333333333';
  const secret = 'TEST_ONLY_EXPLICIT_SECRET_123';
  await db.query('insert into auth.users values ($1),($2)', [owner, other]);
  await db.query(`insert into public.devices(id,owner_id,name,plant_name,device_secret)
    values ($1,$2,'Test ESP32','Test plant',$3)`, [device, owner, secret]);
  await db.query('insert into public.device_settings(device_id) values ($1)', [device]);
  let passed = 0;
  async function check(label, work) { await work(); passed++; console.log(`PASS ${label}`); }
  async function denied(sql, params = []) {
    await assert.rejects(() => db.query(sql, params));
  }
  async function role(name, user) {
    await db.exec('reset role');
    await db.query("select set_config('request.jwt.claim.sub', $1, false)", [user ?? '']);
    if (name) await db.exec(`set role ${name}`);
  }
  await role('anon');
  await check('anon cannot read devices', () => denied('select id from public.devices'));
  await check('wrong hardware secret rejected', () => denied('select public.device_heartbeat_and_get_settings($1,$2,$3)', [device, 'wrong', {}]));
  await check('firmware heartbeat signature and settings response preserved', async () => {
    const result = await db.query('select public.device_heartbeat_and_get_settings($1,$2,$3) as s', [device, secret,
      {mode:'manual',moisture:35,temperature:23,air_humidity:50,light_lux:1000,water_ok:true}]);
    assert.equal(result.rows[0].s.moisture_start, 30);
  });
  await check('firmware historical batches are deduplicated by original timestamp', async () => {
    const readings = [{recorded_at:'2026-12-13T12:00:00Z',moisture:35,temperature:23,light_lux:1000}];
    const first = await db.query('select public.device_ingest_readings($1,$2,$3) as n', [device, secret, readings]);
    const second = await db.query('select public.device_ingest_readings($1,$2,$3) as n', [device, secret, readings]);
    assert.equal(first.rows[0].n, 1); assert.equal(second.rows[0].n, 0);
  });
  await check('sensor-fault sentinels become missing readings without losing the heartbeat', async () => {
    await db.query('select public.device_heartbeat_and_get_settings($1,$2,$3)', [device, secret,
      {mode:'manual',moisture:-1,temperature:'NaN',light_lux:-1,sensor_fault:true,sensor_fault_detail:'Soil ADC disconnected'}]);
    await role('authenticated', owner);
    const result = await db.query('select current_moisture,current_temperature,current_light_lux,sensor_fault from public.devices');
    assert.equal(result.rows[0].current_moisture,null);
    assert.equal(result.rows[0].current_temperature,null);
    assert.equal(result.rows[0].current_light_lux,null);
    assert.equal(result.rows[0].sensor_fault,true);
    await role('anon');
    await db.query('select public.device_heartbeat_and_get_settings($1,$2,$3)', [device, secret,
      {mode:'manual',moisture:35,temperature:23,air_humidity:50,light_lux:1000,water_ok:true,sensor_fault:false}]);
  });
  await role('authenticated', owner);
  await check('owner can read safe telemetry', async () => {
    const result = await db.query('select id, current_moisture from public.devices');
    assert.equal(result.rows.length, 1); assert.equal(result.rows[0].current_moisture, 35);
  });
  await check('secret cannot be selected, even by the owner', () => denied('select device_secret from public.devices'));
  await check('wildcard device selection is denied', () => denied('select * from public.devices'));
  await check('owner cannot forge telemetry', () => denied('update public.devices set pump_on=true where id=$1', [device]));
  await check('owner cannot reassign ownership', () => denied('update public.devices set owner_id=$1 where id=$2', [other, device]));
  await check('owner can rename their device', async () => { await db.query("update public.devices set name='Renamed' where id=$1", [device]); });
  await check('owner cannot provision arbitrary device telemetry', () => denied("insert into public.devices(owner_id) values ($1)", [owner]));
  await check('unsafe settings rejected by direct SQL', async () => {
    await denied('update public.device_settings set manual_fan=true, manual_heater=true where device_id=$1', [device]);
    await denied('update public.device_settings set heater_cutoff_temp=36 where device_id=$1', [device]);
    await denied('update public.device_settings set adc_wet=0 where device_id=$1', [device]);
    await denied('update public.device_settings set temp_heat_stop=29 where device_id=$1', [device]);
    await denied('update public.device_settings set manual_pump_req_id=2 where device_id=$1', [device]);
  });
  await check('safe mode update and exact pump increment succeed', async () => {
    await db.query("update public.device_settings set mode='manual' where device_id=$1", [device]);
    await db.query('update public.device_settings set manual_pump_req_id=manual_pump_req_id+1 where device_id=$1', [device]);
  });
  await check('server owns settings timestamps', async () => {
    await db.query("update public.device_settings set manual_fan=true, manual_climate_updated_at='2099-01-01' where device_id=$1", [device]);
    const result = await db.query('select manual_climate_updated_at < now() + interval \'1 minute\' as safe from public.device_settings');
    assert.equal(result.rows[0].safe, true);
  });
  await role('authenticated', other);
  await check('another user cannot see any owned records or settings', async () => {
    for (const [table, columns] of [['devices','id'], ['device_settings','device_id'], ['sensor_readings','id'], ['device_events','id']]) {
      assert.equal((await db.query(`select ${columns} from public.${table}`)).rows.length, 0);
    }
  });
  await check('another user cannot rename this device', async () => {
    assert.equal((await db.query("update public.devices set name='intruder' where id=$1 returning id", [device])).rows.length, 0);
  });
  await role();
  await db.query("update public.devices set last_seen=now()-interval '21 seconds' where id=$1", [device]);
  await role('authenticated', owner);
  await check('server rejects new offline activations', () => denied('update public.device_settings set manual_heater=true,manual_fan=false where device_id=$1', [device]));
  await role();
  await db.query('update public.devices set last_seen=now(),current_temperature=35,fan_on=false where id=$1', [device]);
  await role('authenticated', owner);
  await check('server enforces heater cutoff at 35 degrees', () => denied('update public.device_settings set manual_heater=true,manual_fan=false where device_id=$1', [device]));
  await role();
  await db.close();
  console.log(`${passed} backend security and firmware contract checks passed.`);
}
main().catch(error => { console.error(error.message); process.exitCode = 1; });
