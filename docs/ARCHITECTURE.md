# Architecture and contract decisions

## Structure

`lib/core` holds configuration, design tokens, shared widgets, and Istanbul time formatting. Feature folders separate devices (domain/data/application), controls (domain/presentation), dashboard, authentication, automation, analytics, activity, and settings. `app.dart` owns GoRouter's persistent responsive shell. Riverpod owns the controller lifecycle and injectable repository. The controller coordinates asynchronous work; widgets never query tables directly.

`PlantRepository` isolates Supabase and the simulated device. Generation counters prevent old requests from contaminating another device or signed-out account. Realtime subscriptions are removed when changing device or disposing the controller. Auth token refresh does not reset in-flight commands. Polling supplies a five-second fallback; minute refreshes load recorded history. The one-second UI clock expires online status and pending commands without waiting for another server event.

## Data and commands

| Concern | Contract source | Behavior |
|---|---|---|
| Live environment and outputs | `devices` | Explicit safe column selection; Realtime invalidates and re-fetches the projected row |
| Online | `devices.last_seen` | Strictly younger than 20 seconds, with up to five seconds of tolerated local clock skew into the future |
| History | `sensor_readings` | Ascending original `recorded_at`, 500-row pagination, no fabricated interpolation through missing intervals |
| Automation | `device_settings` | Full documented defaults, validation, compare-and-swap using `updated_at` and pump request ID |
| Watering | `manual_pump_req_id + 1` | No arbitrary pump-on flag; three-second firmware pulse and sixty-second cooldown |
| LED | `manual_led` | Confirmed manual mode required |
| Climate | `manual_fan`, `manual_heater`, `manual_climate_updated_at` | Mutual exclusion, valid temperature, cutoff capped at 35°C, ten-minute firmware expiry |
| Activity | `device_events` | Latest 200 rows; Realtime and polling refresh; event details readable on demand |
| Offline queue | `devices.offline_queue_count` | ESP32 buffer count only; app never queues offline hardware commands |

Command phases are requested, pending, confirmed, rejected, and timed out. Telemetry/event evidence must be newer than the request. A successful settings write only advances to pending. A lost network response is reported as unknown outcome because the write might have committed. Timed-out watering attempts retain a local cooldown to discourage an unsafe immediate retry.

**Acknowledgement limitation:** the firmware supplies neither a command ID in events nor the processed pump counter in telemetry. Therefore confirmation is inferred from subsequent matching output state or event type/time. Multiple clients or automatic activity can produce matching events; causality cannot be proven. This limitation is explicit in the UI and is not concealed by inventing database columns. A future version could add request IDs to firmware events with the hardware team's agreement. A short pump pulse may be missed by five-second telemetry; its `pump_start` event confirms it occurred, while visual watering still requires actual fresh `pump_on = true`.

The app leaves final actuator safety and automatic climate expiry to the ESP32. The UI counts down the reported manual climate window; it never fabricates an OFF telemetry state when a timer expires. Off commands remain possible during faults when the device is online and confirmed manual mode is active.

If the ESP32 reverts to automatic mode while the requested settings still say manual, Automation offers “Reapply manual mode” with all requested outputs reset and a new server-owned manual timestamp. This starts a fresh request without misrepresenting the current device mode. Auth callbacks use Supabase's app-links handler; Flutter's competing native deep-link handler is disabled as recommended in the [Flutter deep-linking guide](https://docs.flutter.dev/ui/navigation/deep-linking).

## Documentation differences

The contract maps the soil sensor to a slide potentiometer. The final report describes the newer `chip-soil` custom chip at the same GPIO34 with the same ADC calibration. Both produce the same cloud fields, so no application or database changes are necessary. The report's fan LED color differs from the older table; actuator identity comes from the documented telemetry fields, not LED color.

The baseline schema publishes only devices and events. Rather than adding undocumented subscriptions to settings/history, the app refreshes settings every five seconds and historical readings every minute. The report states cloud tests are pending and firmware cloud integration is disabled; no end-to-end result is claimed without a connected project.

The original heartbeat nulls missing readings. This behavior is intentionally retained: copying an old sensor value into a new heartbeat could present stale data as current. Numeric out-of-range readings are normalized to NULL in the compatible hardened ingestion functions; fault telemetry remains available. The app also treats non-finite and invalid percentage/light readings as missing.

The contract does not support cross-midnight light windows. The form requires start < end on the same day, integer hours, and a daily cap fitting inside that window. Climate settings require non-overlapping ordered hysteresis bands. These are intentionally stronger safety checks than the minimal baseline constraints.

Device creation requires an administrator because no `device_settings` insert policy exists in the original contract. An app-only “add device” flow would be incomplete and could expose firmware secrets. The migration restricts provisioning to administrators and the application explains empty accounts clearly.

## Visualization and performance

See `ASSETS.md` for rendering evaluation and limitations. The original procedural plant supports rotation, zoom, idle movement, pot shading, veins, and telemetry-driven water/light/fan/heat effects. Animation is isolated behind a repaint boundary. Reduced-motion preferences disable idle/effect animation. Effects stop when a heartbeat becomes stale. The scene is illustrative and does not diagnose plant health. Environment descriptions derive from the user's actual thresholds and available sensor values.

The design system uses forest green, sage, warm surfaces, Manrope typography, 24-pixel surface radii, and restrained transitions. Light and dark appearance persist locally. Desktop uses a persistent sidebar; tablet/mobile use bottom navigation. All dates are explicitly shown in Istanbul time (UTC+3); CSV timestamps are UTC for interchange.
