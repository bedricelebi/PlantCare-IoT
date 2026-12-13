# Local ESP32 integration

The teammate's public project is preserved. `upstream/` is an ignored, hashed snapshot of all nine files. `local/` and `hardware/` are ignored build workspaces containing private configuration and credential-bearing binaries. Never upload these folders to a public project or expose them through the Flutter HTTP server.

The reusable adaptation is `plantcare_cloud.h`; `scripts/prepare_firmware.py` verifies the snapshot hashes before deriving a local build. It preserves the existing relay/sensor/automation routines and three RPC signatures, moves network work onto a worker, and prevents historical pump replay and climate timer renewal. Faulted samples become NULL in historical data.

The local Wokwi profile uses the authenticated loopback gateway in `scripts/local_device_gateway.py`, reached through Wokwi's bundled private network. All external traffic uses verified HTTPS. The gateway accepts only this device and the three contract RPCs and has no admin key. Native TLS arithmetic was too slow in the emulator; this explicit simulation arrangement avoids disabling certificate verification or using the monitored public gateway.

`python scripts/prepare_firmware.py --direct-tls` prepares a separate physical-device profile using direct verified HTTPS and the included public root CA. Both profiles compile with espressif32 8.0.0 / Arduino 3.3.12. Physical-device execution has not been verified or uploaded.

Development tools installed locally: PlatformIO 6.2.0 in `.dart_tool/firmware-venv`, Wokwi CLI 0.29.1 in `.dart_tool/tools`, the Wokwi VS Code extension 5.0.0, and WASI-SDK 25.0 for compiling the original custom chips. Local VS Code simulation uses the owner's activated community license; a separate CI token is not assumed.

Current verification status and limitations are recorded in [the live verification record](../docs/LIVE_VERIFICATION.md). Administrative keys stay in local tooling process memory. The physical profile receives the public anon key and device secret; the local profile receives its device identity/secret and a private loopback token. Normal logging and safe automatic mode are restored after tests.
