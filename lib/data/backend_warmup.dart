import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'auth/providers.dart';
import 'jobs/providers.dart';
import 'local/local_store.dart';

final backendWarmupProvider = Provider<BackendWarmup>((ref) {
  final warmup = BackendWarmup(
    baseUrl: kApiBaseUrl,
    requestHeaders: () async {
      final device = await ref.read(localStoreProvider).deviceId();
      final token = await ref.read(authTokenProvider)();
      return {
        'X-Device-Id': device,
        if (token != null) 'Authorization': 'Bearer $token',
      };
    },
  );
  ref.onDispose(warmup.close);
  return warmup;
});

/// Wake the HTTP backend while the user navigates or chooses a photo.
/// App lifecycle uses only GET /health. Capture actions explicitly call
/// prepareGpu(), which can bill a bounded GPU warmup even if capture is cancelled.
class BackendWarmup {
  BackendWarmup({
    required this.baseUrl,
    http.Client Function()? clientFactory,
    DateTime Function()? now,
    Future<Map<String, String>> Function()? requestHeaders,
    this.timeout = const Duration(seconds: 75),
  })  : _clientFactory = clientFactory ?? http.Client.new,
        _now = now ?? DateTime.now,
        _requestHeaders = requestHeaders;

  final String baseUrl;
  final Duration timeout;
  final http.Client Function() _clientFactory;
  final DateTime Function() _now;
  final Future<Map<String, String>> Function()? _requestHeaders;
  Future<void>? _inFlight;
  Future<void>? _gpuInFlight;
  http.Client? _activeClient;
  http.Client? _gpuClient;
  DateTime? _lastSuccess;
  DateTime? _lastGpuAttempt;
  bool _closed = false;

  Future<void> warmUp() {
    if (_closed || baseUrl.isEmpty) return Future.value();
    if (_inFlight != null) return _inFlight!;
    final last = _lastSuccess;
    if (last != null && _now().difference(last) < const Duration(minutes: 2)) {
      return Future.value();
    }
    return _inFlight = _ping().whenComplete(() => _inFlight = null);
  }

  Future<void> _ping() async {
    final client = _activeClient = _clientFactory();
    try {
      final base = baseUrl.replaceFirst(RegExp(r'/+$'), '');
      final response =
          await client.get(Uri.parse('$base/health')).timeout(timeout);
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        if (body is Map && body['status'] == 'ok') _lastSuccess = _now();
      }
    } catch (_) {
      // Best effort only. Offline/slow warmup must not block camera or upload.
    } finally {
      client.close();
      _activeClient = null;
    }
  }

  Future<void> prepareGpu() {
    if (_closed || baseUrl.isEmpty) return Future.value();
    if (_gpuInFlight != null) return _gpuInFlight!;
    final last = _lastGpuAttempt;
    if (last != null && _now().difference(last) < const Duration(minutes: 1)) {
      return Future.value();
    }
    _lastGpuAttempt = _now();
    return _gpuInFlight = _prepareGpu().whenComplete(() => _gpuInFlight = null);
  }

  Future<void> _prepareGpu() async {
    try {
      final headers = await _requestHeaders?.call() ?? const <String, String>{};
      if (_closed) return;
      final client = _gpuClient = _clientFactory();
      final base = baseUrl.replaceFirst(RegExp(r'/+$'), '');
      await client
          .post(Uri.parse('$base/api/v1/ai/warmup'), headers: headers)
          .timeout(timeout);
    } catch (_) {
      // No retry and no upload dependency. Old/offline/demo-closed backends
      // continue to use the normal photo submission path.
    } finally {
      _gpuClient?.close();
      _gpuClient = null;
    }
  }

  void close() {
    _closed = true;
    _activeClient?.close();
    _gpuClient?.close();
  }
}
