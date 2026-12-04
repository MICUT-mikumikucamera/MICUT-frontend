import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'jobs/providers.dart';

final backendWarmupProvider = Provider<BackendWarmup>((ref) {
  final warmup = BackendWarmup(baseUrl: kApiBaseUrl);
  ref.onDispose(warmup.close);
  return warmup;
});

/// Wake the HTTP backend while the user navigates or chooses a photo.
/// Only GET /health is used: this never submits an AI job or keeps a GPU alive.
class BackendWarmup {
  BackendWarmup({
    required this.baseUrl,
    http.Client Function()? clientFactory,
    DateTime Function()? now,
    this.timeout = const Duration(seconds: 75),
  })  : _clientFactory = clientFactory ?? http.Client.new,
        _now = now ?? DateTime.now;

  final String baseUrl;
  final Duration timeout;
  final http.Client Function() _clientFactory;
  final DateTime Function() _now;
  Future<void>? _inFlight;
  http.Client? _activeClient;
  DateTime? _lastSuccess;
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

  void close() {
    _closed = true;
    _activeClient?.close();
  }
}
