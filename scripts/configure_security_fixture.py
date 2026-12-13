"""Create/reuse an isolated no-device Auth fixture for cross-user RLS testing.

No real email, signup email, or existing password is involved. Verification
revokes its sessions and bans this dedicated fixture after checks; no deletion.
"""
import json
import secrets
import urllib.request
from configure_live import auth_request, URL
from supabase_cli import ROOT, read_query, private_write, api_keys

keys=api_keys()
service=next(k['api_key'] for k in keys if k['id']=='service_role')
public=next(k['api_key'] for k in keys if k['type']=='publishable')
file=ROOT/'build/integration/security-fixture-readonly.sql'
file.write_text("select id,email from auth.users where raw_app_meta_data->>'plantcare_security_fixture'='true'",encoding='utf8')
existing=read_query(file)
password=secrets.token_urlsafe(32)+'aA1!'
if existing:
    user=existing[0]
    request=urllib.request.Request(URL+'/auth/v1/admin/users/'+user['id'],method='PUT',
        data=json.dumps({'password':password,'ban_duration':'none'}).encode(),
        headers={'Content-Type':'application/json','apikey':service,'Authorization':'Bearer '+service})
    with urllib.request.urlopen(request,timeout=30) as response:json.load(response)
else:
    user=auth_request('admin/users',{'email':'plantcare-security-'+secrets.token_hex(8)+'@example.invalid',
        'password':password,'email_confirm':True,'app_metadata':{'plantcare_security_fixture':True}},service)
session=auth_request('token?grant_type=password',{'email':user['email'],'password':password},public)
private_write(ROOT/'config/security-session.private.json',json.dumps(session))
print(json.dumps({'isolated_security_fixture_ready':True,'real_users_modified':False,'fixture_has_no_devices':True,'emails_sent':0}))
