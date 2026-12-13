"""Configure this authorized project without printing any private credentials."""
import json
from pathlib import Path
import urllib.request
import urllib.error
from supabase_cli import PROJECT, ROOT, read_query, private_write, api_keys

URL = f"https://{PROJECT}.supabase.co"
DEVICE = "00000000-0000-0000-0000-000000000001"


def auth_request(path, body, key):
    request = urllib.request.Request(URL + '/auth/v1/' + path,
        data=json.dumps(body).encode(), method='POST',
        headers={'Content-Type':'application/json','apikey':key,'Authorization':'Bearer ' + key})
    try:
        with urllib.request.urlopen(request,timeout=30) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        raise RuntimeError(f"Auth operation failed (HTTP {error.code}); response suppressed") from None


def main():
    keys = api_keys()
    public = next(k['api_key'] for k in keys if k['type']=='publishable')
    anon = next(k['api_key'] for k in keys if k['id']=='anon')
    service = next(k['api_key'] for k in keys if k['id']=='service_role')
    sql=ROOT/'build/integration/device-configuration-readonly.sql'
    sql.write_text("select d.id,d.owner_id,d.device_secret,u.email,u.email_confirmed_at is not null as confirmed "
        "from public.devices d join auth.users u on u.id=d.owner_id where d.id='"+DEVICE+"'::uuid",encoding='utf8')
    owners=read_query(sql)
    if len(owners)!=1 or not owners[0]['confirmed'] or len(owners[0]['device_secret'])<32:
        raise RuntimeError('Expected one confirmed device owner with a strong device secret')
    owner=owners[0]
    # Derive the current web origin at runtime so PKCE's verifier remains in
    # the same browser storage for both debug and release preview origins.
    config={'APP_MODE':'live','SUPABASE_URL':URL,'SUPABASE_PUBLISHABLE_KEY':public}
    private_write(ROOT/'config/supabase.json',json.dumps(config,indent=2)+'\n')
    firmware={'SUPABASE_URL':URL,'SUPABASE_ANON':anon,'DEVICE_ID':DEVICE,'DEVICE_SECRET':owner['device_secret']}
    private_write(ROOT/'config/device.private.json',json.dumps(firmware,indent=2)+'\n')
    # A one-time admin-generated link signs in the existing owner for authorized
    # integration testing. It sends no email, changes no password, creates no user.
    link=auth_request('admin/generate_link',{'type':'magiclink','email':owner['email']},service)
    token=link.get('hashed_token') or link.get('properties',{}).get('hashed_token')
    if not token:raise RuntimeError('Auth admin returned no one-time token')
    session=auth_request('verify',{'type':'magiclink','token_hash':token},public)
    if session['user']['id']!=owner['owner_id']:raise RuntimeError('Unexpected authenticated identity')
    private_write(ROOT/'config/owner-session.private.json',json.dumps(session))
    print(json.dumps({'project':PROJECT,'device':DEVICE,'owner_verified':True,
        'public_flutter_config_written':True,'private_firmware_config_written':True,
        'owner_test_session_created':True,'emails_sent':0,'passwords_changed':0,'users_created':0}))


if __name__=='__main__':main()
