import '../../devices/domain/models.dart';

enum CommandPhase { requested, pending, confirmed, rejected, timedOut }

class HardwareCommand {
  const HardwareCommand({
    required this.actuator,
    required this.target,
    required this.requestedAt,
    this.phase = CommandPhase.requested,
    this.message,
  });
  final Actuator actuator;
  final bool target;
  final DateTime requestedAt;
  final CommandPhase phase;
  final String? message;
  bool get inFlight =>
      phase == CommandPhase.requested || phase == CommandPhase.pending;
  String get label =>
      message ??
      switch (phase) {
        CommandPhase.requested => 'Requesting…',
        CommandPhase.pending => 'Pending device confirmation',
        CommandPhase.confirmed => 'Device confirmed',
        CommandPhase.rejected => 'Command rejected',
        CommandPhase.timedOut => 'Timed out · outcome unknown',
      };
  HardwareCommand withPhase(CommandPhase value, [String? reason]) =>
      HardwareCommand(
        actuator: actuator,
        target: target,
        requestedAt: requestedAt,
        phase: value,
        message: reason,
      );
}

abstract final class HardwareSafety {
  static String? blocked({
    required PlantDevice device,
    required DeviceSettings settings,
    required Actuator actuator,
    required bool target,
    required DateTime now,
    DateTime? lastWatered,
    bool pending = false,
  }) {
    if (!device.onlineAt(now)) {
      return 'Device is offline. Wait for a fresh heartbeat.';
    }
    if (pending) return 'Wait for the current command to finish.';
    if (actuator != Actuator.pump &&
        (settings.mode != 'manual' || device.mode != 'manual')) {
      return 'Switch to manual mode in Automation and wait for the device to apply it.';
    }
    if (!target) return null;
    if (device.sensorFault) {
      return 'Resolve the reported sensor fault before activating hardware.';
    }
    if (actuator == Actuator.pump) {
      if (!device.waterOk) return 'Refill the water reservoir before watering.';
      if (device.moisture == null) {
        return 'A soil moisture reading is required.';
      }
      if (device.active(Actuator.pump)) {
        return 'The water pump is already running.';
      }
      if (lastWatered != null &&
          now.difference(lastWatered) < const Duration(seconds: 60)) {
        return 'Watering is cooling down. Allow 60 seconds between pulses.';
      }
    }
    if (actuator == Actuator.fan || actuator == Actuator.heater) {
      final t = device.temperature;
      if (t == null || t < -10 || t > 60) {
        return 'A valid temperature reading is required.';
      }
      final other = actuator == Actuator.fan ? Actuator.heater : Actuator.fan;
      if (device.active(other) || settings.data[other.setting] == true) {
        return 'Turn off the ${other.label.toLowerCase()} and wait for device confirmation first.';
      }
      if (actuator == Actuator.heater &&
          (t >= 35 || t >= settings.number('heater_cutoff_temp'))) {
        return 'Temperature has reached the heater safety cutoff.';
      }
    }
    if (actuator == Actuator.led &&
        device.lightMinutes >= settings.number('max_light_hours') * 60) {
      return 'The daily lighting limit has been reached.';
    }
    return null;
  }
}
