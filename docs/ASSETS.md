# Visualization, branding, and licenses

## Rendering evaluation

Evaluated for this project's Flutter 3.50.3 / Dart 3.14.3 environment:

| Approach | Web / Android / iOS | Decision |
|---|---|---|
| [model_viewer_plus](https://pub.dev/packages/model_viewer_plus) | Package advertises all three; browser `<model-viewer>` / mobile WebView | Suitable for a future GLB model. Requires a vetted model, compatible embedded browsers, CORS for remote assets, and additional scene/effect integration. |
| [flutter_scene](https://pub.dev/packages/flutter_scene) | Current package advertises all three, including a WebGL2 backend on web | Full PBR/lighting/animation option; introduces a pre-1.0 engine, GPU setup, and asset pipeline. Worth a separate performance/visual evaluation when a final model is chosen. |
| Procedural Flutter Canvas projection | Same Flutter rendering API on all three targets | Selected as the documented temporary visualization: local geometry, no downloaded textures or third-party plant license, low dependency and startup cost. Web validated in Chrome; native rendering API compatibility follows Flutter, while iOS device testing is pending. |

**Current limitation:** the plant is a stylized procedural 3D projection, not a photorealistic GLB asset or a physically based renderer. Leaf/pot geometry is shaded and rotated in code; there is no full scene graph, environmental HDR lighting, mesh self-shadowing, or scientifically modeled leaf condition. A final licensed realistic model remains future work. No externally sourced plant asset is bundled or implied.

Plant geometry and animation: original source in `lib/features/dashboard/presentation/plant_scene.dart`, created for PlantCare. Watering, grow light, fan sway, and heater effects read fresh actuator telemetry; they never react directly to button state. Reduced-motion settings stop idle/effect movement.

## Fonts and icons

- **Manrope**, Google Fonts, bundled locally from [google/fonts/ofl/manrope](https://github.com/google/fonts/tree/main/ofl/manrope). SIL Open Font License 1.1, included at `assets/fonts/OFL.txt`. No runtime Google Fonts request is needed.
- **Lucide**, via [lucide_icons_flutter](https://pub.dev/packages/lucide_icons_flutter), MIT package license and upstream [Lucide license](https://lucide.dev/license). Package license is included by Flutter's license registry. The older starter `lucide_icons 0.257.0` does not compile on this SDK because it extends final `IconData`; the maintained package uses constants directly.
- **PlantCare mark**, original SVG at `assets/brand/mark.svg`. Platform icon files are renders of that source. No external plant photography or paid asset is required.

Remaining third-party dependency notices are available through Settings → Open-source licenses. Manrope's bundled OFL is also registered in the application.
