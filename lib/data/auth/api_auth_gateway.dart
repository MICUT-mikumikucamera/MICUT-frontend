import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../features/auth/auth_providers.dart';
import '../local/local_store.dart';

/// 사용자가 구글 계정 선택 창을 닫았을 때. 로그인 화면은 오류 문구를 띄우지 않는다.
class SignInCanceled implements Exception {
  const SignInCanceled();
}

/// 구글 쪽에서 로그인이 실패했을 때. 콘솔 설정(패키지 이름·SHA-1)이 안 맞거나
/// 테스트 사용자가 아니면 여기로 온다. 로그인 화면에 [code] 를 같이 보여 원인을 찾는다.
class GoogleSignInFailed implements Exception {
  const GoogleSignInFailed(this.code, [this.detail]);
  final String code;
  final String? detail;

  @override
  String toString() =>
      'GoogleSignInFailed($code${detail == null ? '' : ', $detail'})';
}

/// 다른 계정이 이미 쓰는 닉네임 (서버 409 `NICKNAME_TAKEN`).
class NicknameTaken implements Exception {
  const NicknameTaken();
}

/// 로그인 토큰이 만료됐거나 틀렸을 때 (서버 401 `UNAUTHORIZED`).
/// 라우터가 세션 만료 화면으로 보낸다.
class SessionExpired implements Exception {
  const SessionExpired();
}

/// 구글에서 ID 토큰을 받아 오는 부분. 실제 구현은 `google_id_token.dart`,
/// 테스트에서는 가짜를 넣는다.
abstract class GoogleIdTokenSource {
  /// 계정 선택 창을 띄우고 ID 토큰을 돌려준다. 닫으면 [SignInCanceled].
  Future<String> idToken();

  Future<void> signOut();
}

/// 서버 기준 로그인 상태. 라우터가 이 값으로 화면을 정한다 (`authRedirect`).
enum AuthSession { signedOut, needsOnboarding, signedIn, expired }

/// 유진님 [AuthGateway] 의 실제 구현. 백엔드 계약 (micut-backend main, 11/26):
///
/// - `POST /api/v1/auth/google` `{id_token}` + `X-Device-Id`
///   → `{token, needs_onboarding, nickname}`. 기기로 모은 카드는 서버가 계정으로 옮긴다.
/// - `GET /api/v1/me` (Bearer) → `{needs_onboarding, nickname}`
/// - `POST /api/v1/me/onboarding` (Bearer) `{nickname, terms_accepted, privacy_accepted}`
///   → `{needs_onboarding, nickname}`. 닉네임 중복 409, 규칙 위반 422.
/// - `POST /api/v1/auth/logout` (Bearer) → 204
///
/// 받은 토큰은 기기에 저장하고, 앱을 켤 때 [restore] 로 서버에 다시 확인한다.
class ApiAuthGateway implements AuthGateway {
  ApiAuthGateway({
    required this.baseUrl,
    required LocalStore store,
    required GoogleIdTokenSource google,
    Future<String> Function()? deviceId,
    http.Client? client,
    this.restoreTimeout = const Duration(seconds: 5),
  })  : _store = store,
        _google = google,
        _deviceId = deviceId,
        _client = client ?? http.Client();

  final String baseUrl;
  final LocalStore _store;
  final GoogleIdTokenSource _google;
  final Future<String> Function()? _deviceId;
  final http.Client _client;

  /// 앱을 켤 때 `/me` 를 기다리는 시간. Render 무료 서버는 잠들어 있으면 깨는 데
  /// 1분쯤 걸려서, 그동안 부트 화면에 묶이지 않고 저장된 상태로 들어간다.
  final Duration restoreTimeout;

  String? _token;
  String? _nickname;
  bool _needsOnboarding = true;
  bool _loaded = false;

  /// 서버 요청에 붙일 토큰. 로그인 전이면 null.
  Future<String?> token() async {
    await _load();
    return _token;
  }

  /// 지금 닉네임. 온보딩 전이면 null.
  String? get nickname => _nickname;

  /// 마지막으로 확인한 상태. 서버에 다시 묻지 않는다.
  AuthSession get session {
    if (_token == null) return AuthSession.signedOut;
    return _needsOnboarding
        ? AuthSession.needsOnboarding
        : AuthSession.signedIn;
  }

  Uri _u(String path) => Uri.parse('$baseUrl$path');

  Map<String, String> get _auth => {
        if (_token != null) 'Authorization': 'Bearer $_token',
      };

  Future<void> _load() async {
    if (_loaded) return;
    final saved = await _store.loadAuthState();
    _token = saved?['token'] as String?;
    _nickname = saved?['nickname'] as String?;
    _needsOnboarding = saved?['needs_onboarding'] as bool? ?? true;
    _loaded = true;
  }

  Future<void> _save() => _store.saveAuthState({
        if (_token != null) 'token': _token,
        if (_nickname != null) 'nickname': _nickname,
        'needs_onboarding': _needsOnboarding,
      });

  Future<void> _clear() async {
    _token = null;
    _nickname = null;
    _needsOnboarding = true;
    await _save();
  }

  void _applyMe(Map<String, dynamic> json) {
    _needsOnboarding = json['needs_onboarding'] as bool? ?? true;
    _nickname = json['nickname'] as String?;
  }

  Map<String, dynamic> _json(http.Response res) =>
      jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;

  /// 앱을 켤 때. 저장된 토큰이 있으면 `/me` 로 확인한다.
  /// 서버가 잠들어 있거나(응답이 [restoreTimeout] 보다 늦으면) 오프라인이면
  /// 마지막으로 저장한 상태로 들어간다.
  Future<AuthSession> restore() async {
    await _load();
    if (_token == null) return AuthSession.signedOut;
    try {
      final res = await _client
          .get(_u('/api/v1/me'), headers: _auth)
          .timeout(restoreTimeout);
      if (res.statusCode == 401) {
        await _clear();
        return AuthSession.expired;
      }
      if (res.statusCode < 400) {
        _applyMe(_json(res));
        await _save();
      }
    } catch (_) {
      // 오프라인: 저장된 상태 그대로.
    }
    return session;
  }

  /// 구글 계정 선택 → 서버 로그인. 온보딩(닉네임·약관)이 필요하면 true.
  @override
  Future<bool> signInWithGoogle() async {
    final idToken = await _google.idToken();
    await _load();
    final device = _deviceId;
    final res = await _client.post(
      _u('/api/v1/auth/google'),
      headers: {
        'Content-Type': 'application/json',
        if (device != null) 'X-Device-Id': await device(),
      },
      body: jsonEncode({'id_token': idToken}),
    );
    if (res.statusCode >= 400) {
      throw HttpException('${res.statusCode} ${res.request?.url}');
    }
    final json = _json(res);
    _token = json['token'] as String;
    _applyMe(json);
    await _save();
    return _needsOnboarding;
  }

  /// 닉네임과 두 동의를 한 번에 보낸다 (약관 화면의 "동의하고 시작하기").
  /// 닉네임 중복이면 [NicknameTaken], 토큰 만료면 [SessionExpired].
  @override
  Future<void> completeOnboarding({
    required String nickname,
    required bool termsAccepted,
    required bool privacyAccepted,
  }) async {
    await _load();
    final res = await _client.post(
      _u('/api/v1/me/onboarding'),
      headers: {'Content-Type': 'application/json', ..._auth},
      body: jsonEncode({
        'nickname': nickname,
        'terms_accepted': termsAccepted,
        'privacy_accepted': privacyAccepted,
      }),
    );
    if (res.statusCode == 401) {
      await _clear();
      throw const SessionExpired();
    }
    if (res.statusCode == 409) throw const NicknameTaken();
    if (res.statusCode >= 400) {
      throw HttpException('${res.statusCode} ${res.request?.url}');
    }
    _applyMe(_json(res));
    await _save();
  }

  /// 서버·구글 모두 로그아웃하고 토큰을 지운다.
  /// 서버에 못 알려도 기기에서는 로그아웃한다.
  Future<void> signOut() async {
    await _load();
    if (_token != null) {
      try {
        await _client.post(_u('/api/v1/auth/logout'), headers: _auth);
      } catch (_) {}
    }
    try {
      await _google.signOut();
    } catch (_) {}
    await _clear();
  }
}
