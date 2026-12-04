import 'dart:convert';
import 'dart:io';
import 'package:cross_file/cross_file.dart';

import 'package:http/http.dart' as http;

import 'job.dart';
import 'job_repository.dart';

/// 실제 서버 구현. 백엔드 명세 v0.3 기준.
///
///   POST   /api/v1/jobs                  multipart(photo, w, h, rotation, fx?, crop JSON)  → Job
///   GET    /api/v1/jobs/{job_id}                                           → Job
///   POST   /api/v1/jobs/{job_id}/person    {mode, person_id}               → Job (계약 2026-11-18)
///   POST   /api/v1/jobs/{job_id}/retry                                     → Job
///   POST   /api/v1/jobs/{job_id}/discard                                   → 204
///
/// 접수에는 `X-Device-Id` 헤더를 같이 보낸다. 그래야 얻은 카드가 이 기기의
/// 컬렉션에 기록되고 `result.new_card_ids` 가 채워진다 (명세 v0.3 §2).
class ApiJobRepository extends JobRepository {
  ApiJobRepository(
      {required this.baseUrl,
      this.deviceId,
      this.authToken,
      http.Client? client})
      : _client = client ?? http.Client();

  final String baseUrl;

  /// 없으면 헤더를 보내지 않는다. 그 경우 카드는 정해지지만 컬렉션에 기록되지 않는다.
  final Future<String> Function()? deviceId;

  /// 로그인했으면 `Authorization: Bearer` 로 보낸다. 서버가 결과를 계정에 붙인다.
  final Future<String?> Function()? authToken;
  final http.Client _client;

  Uri _u(String path) => Uri.parse('$baseUrl$path');

  Future<Map<String, String>> _headers() async {
    final headers = <String, String>{};
    final resolve = deviceId;
    if (resolve != null) {
      try {
        headers['X-Device-Id'] = await resolve();
      } catch (_) {
        // 기기 ID를 못 읽어도 접수 자체는 막지 않는다. 컬렉션 기록만 빠진다.
      }
    }
    final token = await authToken?.call();
    if (token != null) headers['Authorization'] = 'Bearer $token';
    return headers;
  }

  @override
  Future<Job> createJob(XFile photo, CaptureInfo capture) async {
    final headers = await _headers();
    final bytes = await photo.readAsBytes();
    final crop = (capture.crop ??
            CropRegion(x: 0, y: 0, width: capture.w, height: capture.h))
        .toJson();
    final isPng = bytes.length >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50;
    final prepared = await _client.post(_u('/api/v1/jobs/uploads'),
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode({
          'capture': {
            'w': capture.w,
            'h': capture.h,
            'rotation': capture.rotation,
            'fx': capture.fx,
            'crop': crop,
          },
          'extension': isPng ? '.png' : '.jpg',
          'size': bytes.length,
        }));
    // Older/local backends still accept the original multipart contract.
    if (prepared.statusCode != 404 && prepared.statusCode != 405) {
      _checkUpload(prepared);
      final receipt = _json(prepared);
      if (receipt['supported'] == true) {
        final uploaded = await _client.put(
            Uri.parse(receipt['upload_url'] as String),
            headers: {'Content-Type': isPng ? 'image/png' : 'image/jpeg'},
            body: bytes);
        // Do not forward app credentials to Storage or retry with a second job.
        if (uploaded.statusCode >= 400) {
          throw UploadException(JobError(
              code: 'INTERNAL_ERROR',
              message: '사진을 업로드하지 못했어요. 다시 시도해주세요.',
              retryable: true));
        }
        final completed = await _client.post(
            _u('/api/v1/jobs/uploads/complete'),
            headers: {...headers, 'Content-Type': 'application/json'},
            body: jsonEncode({'ticket': receipt['ticket']}));
        _checkUpload(completed);
        return Job.fromJson(_json(completed));
      }
    }
    final req = http.MultipartRequest('POST', _u('/api/v1/jobs'))
      ..headers.addAll(headers)
      ..files.add(http.MultipartFile.fromBytes('photo', bytes,
          filename: photo.name.isEmpty ? 'photo.jpg' : photo.name))
      ..fields['w'] = capture.w.toString()
      ..fields['h'] = capture.h.toString()
      ..fields['rotation'] = capture.rotation.toString()
      ..fields['crop'] = jsonEncode(crop);
    if (capture.fx != null) req.fields['fx'] = capture.fx.toString();
    final res = await http.Response.fromStream(await _client.send(req));
    _checkUpload(res);
    return Job.fromJson(_json(res));
  }

  void _checkUpload(http.Response response) {
    if (response.statusCode >= 400) {
      throw UploadException(
          JobError.fromJson(_json(response)['error'] as Map<String, dynamic>));
    }
  }

  @override
  Future<Job> getJob(String jobId) async {
    final res = await _client.get(_u('/api/v1/jobs/$jobId'));
    _check(res);
    return Job.fromJson(_json(res));
  }

  @override
  Future<Job> retry(String jobId) async {
    final res = await _client.post(_u('/api/v1/jobs/$jobId/retry'));
    _check(res);
    return Job.fromJson(_json(res));
  }

  @override
  Future<Job> selectPerson(String jobId, {String? personId}) async {
    final res = await _client.post(_u('/api/v1/jobs/$jobId/person'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'mode': personId == null ? 'solo' : 'human',
          'person_id': personId,
        }));
    if (res.statusCode == 409 || res.statusCode == 422) {
      String? code;
      try {
        code =
            (_json(res)['error'] as Map<String, dynamic>?)?['code'] as String?;
      } catch (_) {
        // 본문이 JSON 이 아니어도 상태 코드만으로 처리할 수 있다.
      }
      throw PersonSelectException(res.statusCode, code);
    }
    _check(res);
    return Job.fromJson(_json(res));
  }

  @override
  Future<void> discard(String jobId) async {
    final res = await _client.post(_u('/api/v1/jobs/$jobId/discard'));
    _check(res);
  }

  @override
  String resolveImageUrl(String path) =>
      path.startsWith('http') ? path : '$baseUrl$path';

  Map<String, dynamic> _json(http.Response r) =>
      jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;

  void _check(http.Response r) {
    if (r.statusCode >= 400) {
      throw HttpException('${r.statusCode} ${r.request?.url}');
    }
  }
}
