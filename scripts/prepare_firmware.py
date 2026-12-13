"""Derive a private local build; never alter or publish the upstream firmware."""
import hashlib
import argparse
import json
import re
import shutil
import secrets
from pathlib import Path
from supabase_cli import ROOT, private_write

arguments=argparse.ArgumentParser()
arguments.add_argument('--direct-tls',action='store_true',help='Build a separate physical-device profile with direct verified HTTPS')
options=arguments.parse_args()
source=ROOT/'firmware/upstream'
target=ROOT/('firmware/hardware' if options.direct_tls else 'firmware/local')
target.mkdir(parents=True,exist_ok=True)
manifest=json.loads((source/'import-manifest.json').read_text())
for entry in manifest['files']:
    raw=(source/entry['name']).read_bytes()
    if hashlib.sha256(raw).hexdigest()!=entry['sha256']:raise RuntimeError('Upstream snapshot changed')
    if entry['name']!='sketch.ino':shutil.copyfile(source/entry['name'],target/entry['name'])
sketch=(source/'sketch.ino').read_text(encoding='utf8')
start=sketch.index('#define SUPABASE_ENABLED false')
end=sketch.index('\n',sketch.index('const char* DEVICE_SECRET',start))
sketch=sketch[:start]+'#include "plantcare_config.private.h"'+sketch[end:]
start=sketch.index('#if SUPABASE_ENABLED\nint postSupabaseRpc')
end=sketch.index('\n#endif',start)+len('\n#endif')
sketch=sketch[:start]+'#if SUPABASE_ENABLED\n#include "plantcare_cloud.h"\n#endif'+sketch[end:]
old='''if (WiFi.status() == WL_CONNECTED && (now - lastHeartbeatMs >= HEARTBEAT_PERIOD_MS)) {
lastHeartbeatMs = now;
syncHeartbeatAndSettings();
flushQueuesToSupabase();
}'''
if sketch.count(old)!=1:raise RuntimeError('Unexpected cloud loop; refusing broad replacement')
sketch=sketch.replace(old,'serviceSupabaseCloud();')
# Preserve validity at the time of sampling: the original queue retained last
# good sensor values during faults. ArduinoJson serializes these NaNs as null.
old_sample='''getCurrentEpoch(),
s.moisture,
s.temperature,
s.airHumidity,
s.lightLux,
s.waterOk'''
new_sample='''getCurrentEpoch(),
s.soilFault ? NAN : s.moisture,
s.tempFault ? NAN : s.temperature,
s.tempFault ? NAN : s.airHumidity,
s.lightFault ? NAN : s.lightLux,
s.waterOk'''
if sketch.count(old_sample)!=1:raise RuntimeError('Unexpected historical queue format')
sketch=sketch.replace(old_sample,new_sample)
(target/'src').mkdir(exist_ok=True)
# Use a C++ compilation unit with forward declarations, avoiding Arduino's .ino
# prototype generator for this original multi-struct sketch.
declarations='void enqueueEvent(const char*, const char*);\nvoid runAutomation();\n'
sketch=sketch.replace('#include <time.h>','#include <time.h>\n'+declarations)
(target/'src/main.cpp').write_text(sketch,encoding='utf8')
shutil.copyfile(ROOT/'firmware/plantcare_cloud.h',target/'src/plantcare_cloud.h')
config=json.loads((ROOT/'config/device.private.json').read_text())
header='#pragma once\n#define SUPABASE_ENABLED true\n#define PLANTCARE_LOCAL_GATEWAY_ENABLED '+str(not options.direct_tls).lower()+'\n'
if not options.direct_tls:
    gateway_file=ROOT/'config/gateway.private.json'
    if not gateway_file.exists():private_write(gateway_file,json.dumps({'token':secrets.token_urlsafe(32)}))
    gateway=json.loads(gateway_file.read_text())
    header+='static const char* PLANTCARE_LOCAL_GATEWAY_URL = "http://host.wokwi.internal:4149";\n'
    header+='static const char* PLANTCARE_GATEWAY_TOKEN = '+json.dumps(gateway['token'])+';\n'
for name,value in config.items():
    if options.direct_tls or name in ['DEVICE_ID','DEVICE_SECRET']:
        header+='static const char* '+name+' = '+json.dumps(value)+';\n'
if options.direct_tls:
    root=(ROOT/'firmware/supabase-root-ca.pem').read_text(encoding='ascii')
    header+='static const char* PLANTCARE_ROOT_CA_PEM = R"PLANTCARE_CA('+root+')PLANTCARE_CA";\n'
private_write(target/'src/plantcare_config.private.h',header)
(target/'platformio.ini').write_text('''[platformio]
default_envs = esp32

[env:esp32]
platform = espressif32@8.0.0
board = esp32dev
framework = arduino
board_build.partitions = huge_app.csv
monitor_speed = 115200
lib_deps =
  adafruit/Adafruit BME280 Library@2.3.0
  adafruit/Adafruit BusIO@1.17.4
  adafruit/Adafruit Unified Sensor@1.1.15
  claws/BH1750@1.3.0
  bblanchon/ArduinoJson@7.4.3
  marcoschwartz/LiquidCrystal_I2C@1.1.4
''',encoding='utf8')
(target/'wokwi.toml').write_text('''[wokwi]
version = 1
firmware = '.pio/build/esp32/firmware.bin'
elf = '.pio/build/esp32/firmware.elf'
rfc2217ServerPort = 4000

[[chip]]
name = 'bme280'
binary = 'bme280.chip.wasm'
[[chip]]
name = 'bh1750'
binary = 'bh1750.chip.wasm'
[[chip]]
name = 'soil'
binary = 'soil.chip.wasm'
''',encoding='utf8')
print(json.dumps({'upstream_files_verified':len(manifest['files']),'private_local_build_prepared':True,
    'supabase_enabled':True,'direct_tls':options.direct_tls,'original_public_project_modified':False}))
