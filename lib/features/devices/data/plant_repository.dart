import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/models.dart';

abstract class PlantRepository {
  Future<List<PlantDevice>> devices();
  Future<PlantDevice?> device(String id);
  Future<DeviceSettings?> settings(String id);
  Future<DeviceSettings> updateSettings(DeviceSettings previous, Json changes);
  Future<void> rename(String id, String name, String plantName);
  Future<List<SensorReading>> readings(String id, DateTime since);
  Future<List<DeviceEvent>> events(String id);
  Future<void> subscribe(
    String id,
    void Function() onDevice,
    void Function() onEvents,
    void Function(bool) onConnection,
  );
  Future<void> unsubscribe();
  void dispose();
}

class SupabasePlantRepository implements PlantRepository {
  SupabasePlantRepository(this.client);
  final SupabaseClient client;
  RealtimeChannel? _channel;
  int _subscriptionGeneration = 0;
  @override
  Future<List<PlantDevice>> devices() async =>
      (await client
              .from('devices')
              .select(PlantDevice.columns)
              .order('created_at')
              .timeout(const Duration(seconds: 12)))
          .map(PlantDevice.new)
          .toList();
  @override
  Future<PlantDevice?> device(String id) async {
    final row = await client
        .from('devices')
        .select(PlantDevice.columns)
        .eq('id', id)
        .maybeSingle()
        .timeout(const Duration(seconds: 12));
    return row == null ? null : PlantDevice(row);
  }

  @override
  Future<DeviceSettings?> settings(String id) async {
    final row = await client
        .from('device_settings')
        .select()
        .eq('device_id', id)
        .maybeSingle()
        .timeout(const Duration(seconds: 12));
    return row == null ? null : DeviceSettings(row);
  }

  @override
  Future<DeviceSettings> updateSettings(
    DeviceSettings previous,
    Json changes,
  ) async {
    // Compare-and-swap: prevents lost pump increments and concurrent settings writes.
    final rows = await client
        .from('device_settings')
        .update({
          ...changes,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('device_id', previous.deviceId)
        .eq('updated_at', previous.data['updated_at'])
        .eq('manual_pump_req_id', previous.pumpRequest)
        .select()
        .timeout(const Duration(seconds: 12));
    if (rows.isEmpty) {
      throw StateError(
        'Settings changed on another client. Refresh and try again.',
      );
    }
    return DeviceSettings(rows.single);
  }

  @override
  Future<void> rename(String id, String name, String plantName) async {
    final rows = await client
        .from('devices')
        .update({'name': name, 'plant_name': plantName})
        .eq('id', id)
        .select('id')
        .timeout(const Duration(seconds: 12));
    if (rows.isEmpty) throw StateError('The device could not be updated.');
  }

  @override
  Future<List<SensorReading>> readings(String id, DateTime since) async {
    final output = <SensorReading>[];
    // Seven days contain 1,008 readings; do not truncate at PostgREST's 1,000-row limit.
    for (var offset = 0; ; offset += 500) {
      final rows = await client
          .from('sensor_readings')
          .select(SensorReading.columns)
          .eq('device_id', id)
          .gte('recorded_at', since.toUtc().toIso8601String())
          .order('recorded_at', ascending: true)
          .range(offset, offset + 499)
          .timeout(const Duration(seconds: 12));
      output.addAll(rows.map(SensorReading.new));
      if (rows.length < 500) break;
    }
    return output;
  }

  @override
  Future<List<DeviceEvent>> events(String id) async =>
      (await client
              .from('device_events')
              .select(DeviceEvent.columns)
              .eq('device_id', id)
              .order('recorded_at', ascending: false)
              .limit(200)
              .timeout(const Duration(seconds: 12)))
          .map(DeviceEvent.new)
          .toList();
  @override
  Future<void> subscribe(
    String id,
    void Function() onDevice,
    void Function() onEvents,
    void Function(bool) onConnection,
  ) async {
    final generation = ++_subscriptionGeneration;
    final previous = _channel;
    _channel = null;
    if (previous != null) await client.removeChannel(previous);
    if (generation != _subscriptionGeneration) return;
    _channel = client
        .channel(
          'plantcare:$id',
          opts: const RealtimeChannelConfig(replicationReady: true),
        )
        .onSystemEvents((payload) {
          if (generation != _subscriptionGeneration || payload is! Map) return;
          final status = RealtimeSystemPayload.fromJson(
            Map<String, dynamic>.from(payload),
          );
          if (status.status == 'error') {
            onConnection(false);
          } else if (status.extension == 'system' && status.status == 'ok') {
            onConnection(true);
            onDevice();
            onEvents();
          }
        })
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'devices',
          select: const ['id'],
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: id,
          ),
          callback: (_) {
            if (generation == _subscriptionGeneration) onDevice();
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'device_events',
          select: const ['id', 'device_id'],
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'device_id',
            value: id,
          ),
          callback: (_) {
            if (generation == _subscriptionGeneration) onEvents();
          },
        )
        .subscribe((status, error) {
          if (generation != _subscriptionGeneration) return;
          if (status != RealtimeSubscribeStatus.subscribed) onConnection(false);
          if (status == RealtimeSubscribeStatus.subscribed) {
            onDevice();
            onEvents();
          }
        });
  }

  @override
  Future<void> unsubscribe() async {
    _subscriptionGeneration++;
    final channel = _channel;
    _channel = null;
    if (channel != null) await client.removeChannel(channel);
  }

  @override
  void dispose() {
    unawaited(unsubscribe());
  }
}
