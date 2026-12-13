# Navigation responsiveness

The previous `ShellRoute` replaced its single destination on each switch. This discarded the analytics metric, activity filter, automation draft and plant view, rebuilt page trees, and used the default route transitions. The shared controller already owned data and Realtime; Chrome showed normal polling rather than a new subscription per navigation. Broad controller watches also rebuilt the shell and historical analytics on the one-second status clock.

The five destinations now use lazily created, retained `StatefulShellRoute` branches with `NoTransitionPage`. The shell remains mounted. A small 180 ms entrance transition starts with content already visible; navigation indicators also use 180 ms. Reduced-motion preferences bypass the page transition. Inactive branches cannot receive focus, tick, paint or trigger Riverpod widget rebuilds. The existing controller, polling, Realtime connection and command safety checks are unchanged. Page contents reset when account/device identity changes.

The shell, workspace container, analytics and range selector watch only the values they display. The plant animates through the painter's repaint listener instead of rebuilding widgets each frame; its animation stops when Overview is inactive and resumes with its retained rotation/zoom.

## Chrome measurements

`scripts/verify_navigation.cjs` measures ten warmed section switches at each viewport size in the existing Chrome browser. Latency runs from pointer-down to the destination heading becoming available, including browser automation overhead. Frame intervals come from `requestAnimationFrame`; they are a responsiveness sample, not a guarantee for every physical device.

| Chrome viewport | Previous median | Updated published median | Updated published frame interval p95 |
| --- | ---: | ---: | ---: |
| Desktop, 1440 × 1000 | 140.9 ms | 65.7 ms | 16.7 ms |
| Mobile width, 390 × 844 | 131.4 ms | 53.5 ms | 13.3 ms |

Both updated viewports retained their analytics metric and activity filter, had no long tasks during the measured switches, and opened no additional Realtime subscriptions. Requests during navigation were the existing periodic device/settings/event refreshes. All five pages were inspected in desktop and mobile screenshots. Original chart gaps are preserved. The same release was first checked locally (49.2/46.4 ms desktop/mobile median), deployed once, and then measured at the public URL. Production JavaScript hashes match the local release.

Raw local results and screenshots: `build/navigation/before/` and `build/navigation/after/`. Deployment checks are recorded separately in `build/navigation/deployed/`.

## Focused validation

- `test/navigation_test.dart`: desktop/mobile filter, draft, scroll, shell and plant-state retention; no navigation-induced reads/subscriptions; no shell/chart rebuild on the status clock; hidden plant animation pauses and resumes.
- `test/responsive_test.dart`: existing five-page layouts, reduced motion, dark theme and simulated watering.
- `test/workspace_states_test.dart`: existing startup/error/empty states and scrollbar attachment.
- `test/sensor_chart_gaps_test.dart`: genuine missing-reading intervals remain disconnected.
- Static analysis of the changed Dart files passed. One release web build was produced for local Chrome validation and Cloudflare Pages deployment.
