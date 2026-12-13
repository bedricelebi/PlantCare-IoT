"""Loopback-only TLS bridge for the private local Wokwi simulator.

The ESP32 emulator's slow certificate arithmetic can exceed Cloudflare handshake
limits. All external traffic is HTTPS with system certificate/hostname checks.
This bridge has no admin key, exposes only the three fixed device RPC routes,
authenticates its local caller and never logs headers, payloads, or responses.
"""
from datetime import datetime, timezone
import hmac
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import ssl
import urllib.request
import urllib.error
from supabase_cli import ROOT, PROJECT

config=json.loads((ROOT/'config/device.private.json').read_text())
local=json.loads((ROOT/'config/gateway.private.json').read_text())
assert config['SUPABASE_URL']==f'https://{PROJECT}.supabase.co'
routes={'/rest/v1/rpc/'+n for n in ['device_heartbeat_and_get_settings','device_ingest_readings','device_ingest_events']}
context=ssl.create_default_context()
log=ROOT/'build/integration/local-gateway.log'

class Handler(BaseHTTPRequestHandler):
    def log_message(self,*args):pass
    def do_GET(self):
        self.send_error(405)
    def do_POST(self):
        if self.path not in routes or self.headers.get('Origin') or not hmac.compare_digest(
                self.headers.get('X-PlantCare-Gateway',''),local['token']):
            self.send_error(403);return
        try:
            size=int(self.headers.get('Content-Length','0'))
            if not 0<size<=1049600:raise ValueError()
            body=self.rfile.read(size)
            data=json.loads(body)
            if not isinstance(data,dict) or data.get('p_device_id')!=config['DEVICE_ID'] or not hmac.compare_digest(
                str(data.get('p_device_secret','')),config['DEVICE_SECRET']):
                self.send_error(403);return
        except (ValueError,TypeError):self.send_error(400);return
        key=config['SUPABASE_ANON']
        request=urllib.request.Request(config['SUPABASE_URL']+self.path,data=body,method='POST',headers={
            'Content-Type':'application/json','apikey':key,'Authorization':'Bearer '+key})
        try:
            with urllib.request.urlopen(request,context=context,timeout=8) as response:
                status=response.status;result=response.read(16385)
        except urllib.error.HTTPError as error:
            status=error.code;result=b'{"error":"device_rpc_rejected"}'
        except (OSError,urllib.error.URLError):status=502;result=b'{"error":"cloud_unavailable"}'
        if len(result)>16384:status=502;result=b'{"error":"cloud_response_too_large"}'
        with log.open('a',encoding='utf8') as out:out.write(f'{datetime.now(timezone.utc).isoformat()} {self.path.rsplit("/",1)[-1]} {status}\n')
        self.send_response(status);self.send_header('Content-Type','application/json')
        self.send_header('Content-Length',str(len(result)));self.send_header('Cache-Control','no-store')
        self.end_headers();self.wfile.write(result)

print('Private Wokwi gateway listening on 127.0.0.1:4149; outbound Supabase TLS verification enabled.',flush=True)
ThreadingHTTPServer(('127.0.0.1',4149),Handler).serve_forever()
