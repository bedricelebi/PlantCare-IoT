"""Local Wokwi RFC2217 monitor. stdin forwards authorized serial test commands."""
import sys
import threading
from datetime import datetime,timezone
from pathlib import Path
import serial

log=Path(__file__).resolve().parents[1]/'build/integration/esp32-serial.log'
port=serial.serial_for_url('rfc2217://127.0.0.1:4000',baudrate=115200,timeout=0.3)
running=True
def read():
    partial=b''
    with log.open('a',encoding='utf8',buffering=1) as out:
        while running:
            data=port.read(4096)
            partial+=data
            while b'\n' in partial:
                line,partial=partial.split(b'\n',1)
                value=line.decode('utf8',errors='replace').rstrip('\r')
                out.write(datetime.now(timezone.utc).isoformat()+' '+value+'\n')
                print(value,flush=True)
threading.Thread(target=read,daemon=True).start()
print('Local Wokwi serial monitor ready.',flush=True)
try:
    for line in sys.stdin:
        if line.strip()=='exit':break
        port.write(line.strip().encode()+b'\n')
finally:
    running=False
    port.close()
