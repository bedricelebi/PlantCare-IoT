# PlantCare

## PlantCare application

Smart IoT plant care for Istanbul Atlas University, Team 24. Developed by Badri Chalabi, Software Engineering.

Public application: [PlantCare](https://plantcare-smart-garden.pages.dev). Hosted directly on Cloudflare Pages using the existing live web release. Supabase authentication redirects, authenticated database reads and Realtime were verified on the public origin in Chrome; desktop and mobile screenshots were inspected.

Run `flutter run -d chrome` for the labeled, interactive demo workspace. For live Supabase configuration, hardware integration, and verification, read [Setup](docs/SETUP.md).

The live project is configured. [Current live verification](docs/LIVE_VERIFICATION.md) records administrative inspection, real security tests and local ESP32 end-to-end results. Local previews: [live](http://127.0.0.1:4174) and [demo](http://127.0.0.1:4173). The private local simulator uses an authenticated loopback gateway with verified outbound TLS; the separate physical-device build uses direct HTTPS.

- [Architecture and API decisions](docs/ARCHITECTURE.md)
- [Security review and migration](docs/SECURITY_REVIEW.md)
- [Original migration review packet](docs/LIVE_DEPLOYMENT.md)
- [Rendering evaluation and asset licenses](docs/ASSETS.md)
- [QA and acceptance checklist](docs/QA.md)
- [Navigation performance and focused verification](docs/NAVIGATION_PERFORMANCE.md)

The original API contract, SQL schema, Word report and public Wokwi project remain unchanged. No migration or destructive database operation was executed during live verification. Keep the ignored firmware workspaces and private configuration local. Physical-device and iOS acceptance remain separate from the verified local simulation. The approved interactive plant is a documented procedural visualization.
