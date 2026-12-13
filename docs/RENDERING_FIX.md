# Blank Overview investigation and fix

The reported shell-only screen was captured directly from the running Flutter debug Chrome tab through the Chrome DevTools Protocol. The viewport was 809×887. Reloading restored the content without a console exception, so a missing database row or an unavailable Supabase project did not explain the blank pixels.

## Rendering defect

Overview wrapped all its content in `animate(autoPlay: !disableAnimations).fadeIn()`. The effect starts at opacity zero. Disabling playback leaves the complete dashboard transparent; changing autoplay does not restart the package's existing controller. This is a paint/animation failure, so finding widget text or populated demo data does not prove that users can see it.

A regression test reproduced an `AnimationController` paused at `0.000`, with the full dashboard under a zero-opacity `FadeTransition`. That test failed before the change. The full-page fade was removed. The plant and charts retain their own animations; page visibility no longer depends on an animation completing.

## Routing and state changes

- The shell now gives GoRouter's nested Navigator a bounded `Expanded` viewport. The Navigator is no longer placed inside a page scroll view.
- Each routed page owns its scrolling, controller, and lifecycle. A browser hover pass caught an unattached scrollbar controller during the refactor; explicitly sharing the page controller between its Scrollbar and ScrollView fixed it.
- Loading has a labeled progress state. Failed and empty loads show explanations and retry actions. Tests verify that retry recovers into the full demo. Missing settings remain visibly reported during refreshes.
- The default Riverpod startup path is exercised without provider overrides or cloud credentials. No Supabase connection is required for the demo.
- The desktop sidebar appears from 1024 pixels and scrolls safely on short windows. Smaller layouts retain bottom navigation. The Overview uses both plant and sensor columns when its content area permits.
- Renaming now updates both the selected device and header selector. Demo climate timeout stops fan/heater and reports automatic mode, with a tested path to request a fresh manual session.

## Visual and runtime verification

The actual headed Flutter debug Chrome application was inspected through DevTools and screenshots at 1440×1000 and 390×844. All five navigation destinations were opened through their sidebar/bottom-navigation controls. Top and scrolled views were captured and visually inspected, including the plant, three primary sensors, all four actuators, chart, activity, automation fields, and settings.

`scripts/verify_chrome_rendering.cjs` records Runtime/Log errors and analyzes screenshot pixels inside the content area while excluding the shell. This catches a transparent body even when its semantic text exists. It also checks cold loads, reduced-motion browser preference, and three repeated Overview revisits. The debug pass completed with no collected runtime errors. Evidence is under `build/qa/rendering`; the original incident capture is under `build/qa/incident`.

Chrome interaction checks cover the watering pulse and cooldown, threshold rejection, mode acknowledgement, LED/fan/heater activation and shutdown, both climate interlocks, plant drag/zoom/reset, theme changes, seven-day CSV export, device editing, and activity details/filtering. The ten-minute demo expiry is additionally tested with deterministic timer advancement.

To repeat the visual check against a running release server:

```powershell
npm.cmd install --prefix .dart_tool/qa playwright pngjs
node scripts/verify_chrome_rendering.cjs
```

To inspect an already running debug Chrome, set `CHROME_CDP` to that app browser's remote debugging URL and `APP_URL` to its Flutter development origin. Optional `QA_OUTPUT` selects a separate screenshot/report directory. Attach only to the PlantCare browser. `scripts/browser_check.cjs` accepts the same connection variables for interaction checks.
