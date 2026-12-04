import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:micut/app/app.dart';
import 'package:micut/data/backend_warmup.dart';

class TrackingClient extends MockClient {
  TrackingClient(super.handler);
  bool closed = false;

  @override
  void close() {
    closed = true;
    super.close();
  }
}

void main() {
  test('capture warmup uses the backend only and coalesces repeated actions',
      () async {
    final response = Completer<http.Response>();
    var requests = 0;
    final client = TrackingClient((request) {
      requests++;
      expect(request.method, 'POST');
      expect(
          request.url.toString(), 'https://backend.example/api/v1/ai/warmup');
      expect(request.headers['X-Device-Id'], 'test-device');
      expect(request.bodyBytes, isEmpty);
      return response.future;
    });
    final warmup = BackendWarmup(
      baseUrl: 'https://backend.example/',
      clientFactory: () => client,
      requestHeaders: () async => {'X-Device-Id': 'test-device'},
    );
    addTearDown(warmup.close);
    final first = warmup.prepareGpu();
    final second = warmup.prepareGpu();
    response.complete(http.Response('{"status":"warming"}', 202));
    await Future.wait([first, second]);
    await warmup.prepareGpu();
    expect(requests, 1);
    expect(client.closed, isTrue);
  });

  test('closed demo never triggers automatic GPU retries', () async {
    var now = DateTime.utc(2026, 12, 4);
    var requests = 0;
    final warmup = BackendWarmup(
      baseUrl: 'https://backend.example',
      now: () => now,
      clientFactory: () => MockClient((_) async {
        requests++;
        return http.Response('{"error":{"code":"DEMO_CLOSED"}}', 503);
      }),
    );
    addTearDown(warmup.close);
    await warmup.prepareGpu();
    await warmup.prepareGpu();
    expect(requests, 1);
    now = now.add(const Duration(minutes: 20));
    expect(requests, 1);
    await warmup.prepareGpu();
    expect(requests, 2);
  });

  test('overlapping triggers share one health GET without auth or AI work',
      () async {
    final response = Completer<http.Response>();
    var requests = 0;
    final client = TrackingClient((request) {
      requests++;
      expect(request.method, 'GET');
      expect(request.url.toString(), 'https://backend.example/health');
      expect(request.headers.containsKey('authorization'), isFalse);
      expect(request.bodyBytes, isEmpty);
      return response.future;
    });
    final warmup = BackendWarmup(
        baseUrl: 'https://backend.example/', clientFactory: () => client);
    addTearDown(warmup.close);

    final first = warmup.warmUp();
    final second = warmup.warmUp();
    response.complete(http.Response('{"status":"ok"}', 200));
    await Future.wait([first, second]);
    await warmup.warmUp();
    expect(requests, 1);
    expect(client.closed, isTrue);
  });

  test('freshness expires only on another user trigger, with no polling',
      () async {
    var now = DateTime.utc(2026, 12, 4);
    var requests = 0;
    final warmup = BackendWarmup(
      baseUrl: 'https://backend.example',
      now: () => now,
      clientFactory: () => MockClient((_) async {
        requests++;
        return http.Response('{"status":"ok"}', 200);
      }),
    );
    addTearDown(warmup.close);
    await warmup.warmUp();
    now = now.add(const Duration(minutes: 1));
    await warmup.warmUp();
    expect(requests, 1);
    now = now.add(const Duration(minutes: 20));
    expect(requests, 1);
    await warmup.warmUp();
    expect(requests, 2);
  });

  test('offline and error responses do not prevent a later attempt', () async {
    var requests = 0;
    final warmup = BackendWarmup(
      baseUrl: 'https://backend.example',
      clientFactory: () => MockClient((_) async {
        requests++;
        if (requests == 1) throw http.ClientException('offline');
        return http.Response('{"status":"ok"}', requests == 2 ? 503 : 200);
      }),
    );
    addTearDown(warmup.close);
    await warmup.warmUp();
    await warmup.warmUp();
    await warmup.warmUp();
    await warmup.warmUp();
    expect(requests, 3);
  });

  test('a stalled health request is bounded and its client is closed',
      () async {
    final response = Completer<http.Response>();
    final client = TrackingClient((_) => response.future);
    final warmup = BackendWarmup(
      baseUrl: 'https://backend.example',
      clientFactory: () => client,
      timeout: const Duration(milliseconds: 10),
    );
    addTearDown(warmup.close);
    await warmup.warmUp();
    expect(client.closed, isTrue);
    response.complete(http.Response('{"status":"ok"}', 200));
  });

  test('a hosting loading page does not count as a ready backend', () async {
    var requests = 0;
    final warmup = BackendWarmup(
      baseUrl: 'https://backend.example',
      clientFactory: () => MockClient((_) async {
        requests++;
        return http.Response(
            requests == 1 ? '<html>Starting</html>' : '{"status":"ok"}', 200);
      }),
    );
    addTearDown(warmup.close);
    await warmup.warmUp();
    await warmup.warmUp();
    await warmup.warmUp();
    expect(requests, 2);
  });

  test('offline preview and disposed service never open a connection',
      () async {
    http.Client unexpectedClient() => throw StateError('Unexpected network');
    final preview = BackendWarmup(baseUrl: '', clientFactory: unexpectedClient);
    await preview.warmUp();
    await preview.prepareGpu();
    preview.close();
    final closed = BackendWarmup(
        baseUrl: 'https://backend.example', clientFactory: unexpectedClient);
    closed.close();
    await closed.warmUp();
    await closed.prepareGpu();
  });

  testWidgets('app renders while warmup is pending and warms again on resume',
      (tester) async {
    final response = Completer<http.Response>();
    final methods = <String>[];
    final paths = <String>[];
    var requests = 0;
    var now = DateTime.utc(2026, 12, 4);
    final warmup = BackendWarmup(
      baseUrl: 'https://backend.example',
      now: () => now,
      clientFactory: () => MockClient((request) {
        methods.add(request.method);
        paths.add(request.url.path);
        requests++;
        return response.future;
      }),
    );
    addTearDown(warmup.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [backendWarmupProvider.overrideWithValue(warmup)],
      child: const MiCutApp(),
    ));
    await tester.pump();
    expect(find.byType(MaterialApp), findsOneWidget);
    expect(requests, 1);
    response.complete(http.Response('{"status":"ok"}', 200));
    await warmup.warmUp();
    await tester.pump();
    now = now.add(const Duration(minutes: 20));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(requests, 2);
    expect(methods, ['GET', 'GET']);
    expect(paths, ['/health', '/health']);
    await tester.pumpWidget(const SizedBox());
  });
}
