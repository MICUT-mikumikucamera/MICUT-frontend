import 'dart:convert';
import 'dart:typed_data';
import 'package:cross_file/cross_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:micut/data/jobs/api_job_repository.dart';
import 'package:micut/data/jobs/job.dart';

void main() {
  final bytes = Uint8List.fromList([255, 216, 255, 217]);
  final photo = XFile.fromData(bytes, name: 'capture.jpg');
  const capture = CaptureInfo(w: 40, h: 30, rotation: 0, fx: null);
  final job = jsonEncode({
    'job_id': 'test',
    'status': 'pending',
    'attempt': 1,
    'retries_left': 0,
    'photo': '/uploads/test.jpg',
    'result': null,
    'error': null,
    'capture': {'w': 40, 'h': 30, 'rotation': 0, 'fx': null},
    'created_at': '2026-12-04T00:00:00Z',
    'updated_at': '2026-12-04T00:00:00Z',
  });

  test('direct upload preserves bytes and keeps app credentials off Storage',
      () async {
    final calls = <String>[];
    final repo = ApiJobRepository(
        baseUrl: 'https://api.test',
        deviceId: () async => 'device',
        authToken: () async => 'session',
        client: MockClient((request) async {
          calls.add(request.url.path);
          if (request.url.host == 'storage.test') {
            expect(request.method, 'PUT');
            expect(request.bodyBytes, bytes);
            expect(request.headers.containsKey('Authorization'), false);
            expect(request.headers.containsKey('X-Device-Id'), false);
            return http.Response('{}', 200);
          }
          expect(request.headers['Authorization'], 'Bearer session');
          if (request.url.path.endsWith('/complete')) {
            expect(jsonDecode(request.body), {'ticket': 'receipt'});
            return http.Response(job, 201);
          }
          return http.Response(
              jsonEncode({
                'supported': true,
                'ticket': 'receipt',
                'upload_url': 'https://storage.test/photo?token=signed'
              }),
              200);
        }));
    expect((await repo.createJob(photo, capture)).jobId, 'test');
    expect(calls,
        ['/api/v1/jobs/uploads', '/photo', '/api/v1/jobs/uploads/complete']);
  });

  test('old server falls back to original multipart upload', () async {
    final repo = ApiJobRepository(
        baseUrl: 'https://api.test',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/uploads')) {
            return http.Response('{}', 404);
          }
          expect(request.url.path, '/api/v1/jobs');
          expect(request.headers['content-type'],
              startsWith('multipart/form-data'));
          return http.Response(job, 201);
        }));
    expect((await repo.createJob(photo, capture)).jobId, 'test');
  });
}
