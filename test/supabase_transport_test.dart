import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:plantcare/features/devices/application/plant_controller.dart';
import 'package:plantcare/features/devices/data/plant_repository.dart';
import 'package:plantcare/features/devices/domain/models.dart';

class RecordedChannel extends RealtimeChannel {
  RecordedChannel(RealtimeClient client) : super('realtime:unit-test', client);
  final registrations = <Map<String, dynamic>>[];
  void Function(dynamic)? systemCallback;
  @override
  RealtimeChannel onSystemEvents(void Function(dynamic) callback) {
    systemCallback = callback;
    return this;
  }

  @override
  RealtimeChannel onPostgresChanges({
    required PostgresChangeEvent event,
    String? schema,
    String? table,
    PostgresChangeFilter? filter,
    List<PostgresChangeFilter>? filters,
    List<String>? select,
    required void Function(PostgresChangePayload payload) callback,
  }) {
    registrations.add({
      'event': event,
      'schema': schema,
      'table': table,
      'filter': filter.toString(),
      'select': select,
    });
    return this;
  }

  @override
  RealtimeChannel subscribe([
    void Function(RealtimeSubscribeStatus, Object?)? callback,
    Duration? timeout,
  ]) {
    callback?.call(RealtimeSubscribeStatus.subscribed, null);
    return this; // No WebSocket and no external service.
  }
}

class MockCloudClient extends SupabaseClient {
  MockCloudClient(http.Client transport)
    : super(
        'https://unit-test.supabase.co',
        'sb_publishable_test_public_key',
        httpClient: transport,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
  final recordedChannels = <RecordedChannel>[];
  @override
  RealtimeChannel channel(
    String name, {
    RealtimeChannelConfig opts = const RealtimeChannelConfig(),
  }) {
    final channel = RecordedChannel(realtime);
    recordedChannels.add(channel);
    return channel;
  }

  @override
  Future<String> removeChannel(RealtimeChannel channel) async => 'ok';
}

http.Response jsonResponse(Object value, {int status = 200}) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json'},
);

http.Client mockTransport(
  Future<http.Response> Function(http.Request) handler,
) => MockClient((request) async {
  final response = await handler(request);
  return http.Response.bytes(
    response.bodyBytes,
    response.statusCode,
    headers: response.headers,
    request: request,
  );
});

void main() {
  test(
    'history requests chronological pages and retains samples beyond 500 rows',
    () async {
      final requests = <http.Request>[];
      final start = DateTime.utc(2026, 12, 1);
      final samples = List.generate(
        501,
        (index) => {
          'id': index,
          'device_id': 'device',
          'recorded_at': start
              .add(Duration(minutes: index * 10))
              .toIso8601String(),
          'moisture': 45,
        },
      );
      final client = MockCloudClient(
        mockTransport((request) async {
          requests.add(request);
          return jsonResponse(
            requests.length == 1
                ? samples.take(500).toList()
                : samples.skip(500).toList(),
          );
        }),
      );
      addTearDown(client.dispose);
      final history = await SupabasePlantRepository(client)
          .readings('device', start);
      expect(history, hasLength(501));
      expect(requests, hasLength(2));
      for (final request in requests) {
        expect(
          request.url.queryParameters['order'],
          contains('recorded_at.asc'),
        );
      }
      expect(history.first.at, start);
      expect(history.last.at, start.add(const Duration(minutes: 5000)));
      for (var i = 1; i < history.length; i++) {
        expect(history[i].at.isAfter(history[i - 1].at), isTrue);
      }
    },
  );

  test('REST requests project safe columns; watering update uses exact compare-and-swap', () async {
    final requests = <http.Request>[];
    final client = MockCloudClient(
      mockTransport((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/devices')) {
          return jsonResponse([
            {'id': 'device', 'name': 'Plant'},
          ]);
        }
        return jsonResponse([
          {
            ...DeviceSettings.defaults,
            'device_id': 'device',
            'updated_at': 'new-version',
            'manual_pump_req_id': 8,
          },
        ]);
      }),
    );
    addTearDown(client.dispose);
    final repository = SupabasePlantRepository(client);
    await repository.devices();
    expect(requests.first.url.queryParameters['select'], PlantDevice.columns);
    expect(
      requests.first.url.queryParameters['select'],
      isNot(contains('device_secret')),
    );
    expect(requests.first.headers['apikey'], 'sb_publishable_test_public_key');
    await repository.updateSettings(
      DeviceSettings({
        ...DeviceSettings.defaults,
        'device_id': 'device',
        'updated_at': 'old-version',
        'manual_pump_req_id': 7,
      }),
      {'manual_pump_req_id': 8},
    );
    final update = requests.last;
    expect(update.method, 'PATCH');
    expect(update.url.queryParameters['updated_at'], 'eq.old-version');
    expect(update.url.queryParameters['manual_pump_req_id'], 'eq.7');
    expect(jsonDecode(update.body)['manual_pump_req_id'], 8);
    expect(update.url.path, endsWith('/device_settings'));
  });

  test(
    'Realtime receives identifiers only and avoids DELETE subscriptions',
    () async {
      final client = MockCloudClient(
        mockTransport((_) async => jsonResponse([])),
      );
      addTearDown(client.dispose);
      final repository = SupabasePlantRepository(client);
      bool connected = false;
      await repository.subscribe(
        'device',
        () {},
        () {},
        (value) => connected = value,
      );
      final subscriptions = client.recordedChannels.single.registrations;
      expect(subscriptions[0]['event'], PostgresChangeEvent.update);
      expect(subscriptions[0]['select'], ['id']);
      expect(subscriptions[0]['filter'], 'id=eq.device');
      expect(subscriptions[1]['event'], PostgresChangeEvent.insert);
      expect(subscriptions[1]['select'], ['id', 'device_id']);
      expect(
        connected,
        isFalse,
      ); // Joining the socket does not establish replication.
      client.recordedChannels.single.systemCallback?.call({
        'extension': 'system',
        'status': 'ok',
        'message': 'Replication connection established',
      });
      expect(connected, isTrue);
      client.recordedChannels.single.systemCallback?.call({
        'extension': 'postgres_changes',
        'status': 'error',
      });
      expect(connected, isFalse);
      await repository.unsubscribe();
    },
  );

  test(
    'zero-row optimistic update is a conflict rather than a successful command',
    () async {
      final client = MockCloudClient(
        mockTransport((_) async => jsonResponse([])),
      );
      addTearDown(client.dispose);
      final repo = SupabasePlantRepository(client);
      await expectLater(
        repo.updateSettings(
          DeviceSettings({
            ...DeviceSettings.defaults,
            'device_id': 'device',
            'updated_at': 'old',
          }),
          {'manual_pump_req_id': 1},
        ),
        throwsStateError,
      );
    },
  );

  test('changing authenticated users clears cached rows before the new load finishes', () async {
    const userA = '11111111-1111-4111-8111-111111111111';
    const userB = '22222222-2222-4222-8222-222222222222';
    String active = userA;
    final secondLoad = Completer<http.Response>();
    String token(String user) {
      String part(Object value) =>
          base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
      return '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': user, 'role': 'authenticated', 'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600})}.unit-test';
    }

    final client = MockCloudClient(
      mockTransport((request) async {
        if (request.url.path.endsWith('/token')) {
          active = jsonDecode(request.body)['refresh_token'] == 'user-b'
              ? userB
              : userA;
          return jsonResponse({
            'access_token': token(active),
            'refresh_token': 'refresh-$active',
            'token_type': 'bearer',
            'expires_in': 3600,
            'user': {
              'id': active,
              'aud': 'authenticated',
              'role': 'authenticated',
              'email': 'test@example.test',
              'app_metadata': {},
              'user_metadata': {},
              'created_at': '2026-12-13T00:00:00Z',
            },
          });
        }
        if (request.url.path.endsWith('/devices')) {
          if (active == userB) return secondLoad.future;
          return jsonResponse([
            {'id': 'device-a', 'name': 'Private A', 'owner_id': userA},
          ]);
        }
        if (request.url.path.endsWith('/device_settings')) {
          return jsonResponse({
            ...DeviceSettings.defaults,
            'device_id': 'device-a',
            'updated_at': 'v1',
          });
        }
        return jsonResponse([]);
      }),
    );
    addTearDown(client.dispose);
    await client.auth.setSession('user-a');
    final controller = PlantController(cloudClient: client);
    addTearDown(controller.dispose);
    for (var attempt = 0; attempt < 100 && controller.loading; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(controller.error, isNull);
    expect(controller.device!.name, 'Private A');
    expect(controller.demo, isFalse);
    await client.auth.setSession('user-b');
    await Future<void>.delayed(Duration.zero);
    expect(controller.device, isNull);
    expect(controller.devices, isEmpty);
    expect(controller.history, isEmpty);
    expect(controller.events, isEmpty);
    secondLoad.complete(jsonResponse([]));
    await Future<void>.delayed(Duration.zero);
  });
}
