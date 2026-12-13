"""Read-only owner isolation, complete grants, defaults and function verification."""
import json
from pathlib import Path
from pglast import parse_sql
from supabase_cli import ROOT, read_query, run_cli

audit=read_query(ROOT/'supabase/audit_live.sql')[0]['plantcare_audit']
if isinstance(audit,str):audit=json.loads(audit)
checks=[]
def check(condition,name):
    if not condition:raise AssertionError(name)
    checks.append(name)

tables={'devices','device_settings','sensor_readings','device_events'}
check({t['name'] for t in audit['tables']}==tables,'all four contract tables exist')
check(all(t['rls'] for t in audit['tables']),'RLS enabled on all contract tables')
settings_writable={'mode','moisture_start','moisture_stop','max_pump_sec','light_threshold','light_start_hour',
    'light_end_hour','max_light_hours','temp_cool_start','temp_cool_stop','temp_heat_start','temp_heat_stop',
    'heater_cutoff_temp','adc_dry','adc_wet','manual_pump_req_id','manual_led','manual_fan','manual_heater',
    'manual_climate_updated_at','updated_at'}
for permission in audit['column_permissions']:
    t,c,r=permission['table'],permission['column'],permission['role']
    readable=r=='authenticated' and not(t=='devices' and c=='device_secret')
    writable=r=='authenticated' and ((t=='devices' and c in {'name','plant_name'}) or (t=='device_settings' and c in settings_writable))
    check(permission['select']==readable and permission['update']==writable and not permission['insert'],
          f'effective column privileges: {r}.{t}.{c}')
expected={}
for stmt in parse_sql((ROOT/'supabase/migrations/202612130001_harden_contract.sql').read_text(encoding='utf8')):
    s=stmt.stmt
    if type(s).__name__=='CreateFunctionStmt':
        for o in s.options:
            if o.defname=='as':expected[s.funcname[-1].sval]=o.arg[0].sval
function_sql=ROOT/'build/integration/function-definitions-readonly.sql'
function_sql.write_text("select proname,prosrc from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and proname in ('device_heartbeat_and_get_settings','device_ingest_readings','device_ingest_events','plantcare_validate_settings')",encoding='utf8')
for f in read_query(function_sql):
    check(f['prosrc'].replace('\r\n','\n')==expected[f['proname']],f['proname']+' deployed function body matches reviewed SQL')
for f in audit['functions']:
    check(f['security_definer'] and f['config']==['search_path=""'] and not f['public_execute'],f['name']+' pinned search path and revoked PUBLIC execution')
    firmware=f['name'].startswith('device_')
    check(f['anon_execute']==firmware and f['authenticated_execute']==firmware,f['name']+' explicit callable roles')
check(len(audit['triggers'])==1 and audit['triggers'][0]['name']=='plantcare_settings_guard' and audit['triggers'][0]['enabled']=='O','settings guard trigger enabled')
check(len(audit['policies'])==6 and all(p['roles']==['authenticated'] for p in audit['policies']),'six owner-scoped authenticated policies')
check({p['tablename'] for p in audit['publication']}=={'devices','device_events'},'Realtime publication contains devices and events')
defaults={'mode':'auto','moisture_start':30,'moisture_stop':40,'max_pump_sec':5,'light_threshold':1000,'light_start_hour':7,'light_end_hour':21,'max_light_hours':14,'temp_cool_start':28,'temp_cool_stop':25,'temp_heat_start':18,'temp_heat_stop':21,'heater_cutoff_temp':35,'adc_dry':3000,'adc_wet':1400,'manual_pump_req_id':0,'manual_led':False,'manual_fan':False,'manual_heater':False,'manual_climate_updated_at':None}
columns={c['name']:c for c in audit['columns'] if c['table']=='device_settings'}
for name,value in defaults.items():
    expression=columns[name]['default']
    if isinstance(value,bool):matches=expression==str(value).lower()
    elif isinstance(value,(int,float)):matches=float(expression.split('::')[0].strip("'() "))==value
    elif value is None:matches=expression is None
    else:matches=expression.split('::')[0].strip("' ")==value
    check(matches,'database automation default: '+name)
owner=audit['devices'][0]['owner_id']
check(any(u['id']==owner and u['confirmed'] and not u['anonymous'] for u in audit['registered_users']),'device owner is a confirmed registered user')
advisors=run_cli('db','advisors','--remote=aejwolodpbdzzxczgydp','--type','security')['results']
report={'project':'aejwolodpbdzzxczgydp','read_only':True,'checks':checks,'passed':True,'advisors':advisors,
    'migration_applied_by_this_script':False,'role_impersonation':'not used; read-only Management API role cannot SET ROLE; isolation is tested with real Auth sessions by verify_live.cjs',
    'initial_row_defaults_match':all(audit['settings'][0][k]==v for k,v in defaults.items()),
    'unvalidated_legacy_constraints':[c['name'] for c in audit['constraints'] if not c['validated']]}
(ROOT/'build/integration/catalog-verification.json').write_text(json.dumps(report,indent=2)+'\n',encoding='utf8')
print(json.dumps({'passed':True,'checks':len(checks),'advisor_warnings':len(advisors),'read_only':True,'unvalidated_legacy_constraints':report['unvalidated_legacy_constraints']}))
