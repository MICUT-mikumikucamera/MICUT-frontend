import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/auth_providers.dart';
import '../jobs/providers.dart';
import '../local/local_store.dart';
import 'api_auth_gateway.dart';
import 'google_id_token.dart';

/// 실제 구글 로그인은 빌드할 때 켠다. 기본은 꺼짐이라 평소 APK·GitHub Pages 는 그대로다.
///
///   flutter build apk --release \
///     --dart-define=API_BASE_URL=https://micut-backend.onrender.com \
///     --dart-define=AUTH_ENABLED=true
///
/// 서버 주소가 없으면 켜지지 않는다. 화면만 볼 때는 `MICUT_AUTH_PREVIEW` 를 쓴다.
const bool kAuthEnabled = bool.fromEnvironment('AUTH_ENABLED') && kUseRealApi;

final authEnabledProvider = Provider<bool>((_) => kAuthEnabled);

/// 실제 로그인 구현. 로그인이 꺼져 있으면 null.
final apiAuthGatewayProvider = Provider<ApiAuthGateway?>((ref) {
  if (!ref.watch(authEnabledProvider)) return null;
  final store = ref.watch(localStoreProvider);
  return ApiAuthGateway(
    baseUrl: kApiBaseUrl,
    store: store,
    google: GoogleSignInIdTokenSource(),
    deviceId: store.deviceId,
  );
});

/// 접수·컬렉션 요청에 붙일 로그인 토큰. 로그인 전이거나 꺼져 있으면 null.
final authTokenProvider = Provider<Future<String?> Function()>((ref) {
  final gateway = ref.watch(apiAuthGatewayProvider);
  if (gateway == null) return () async => null;
  return gateway.token;
});

/// 지금 로그인 상태. 라우터가 이 값으로 화면을 보낸다 (`authRedirect`).
///
/// 유진님 로그인·온보딩 화면은 [AuthGateway] 로만 부르므로, 이 컨트롤러가 그 구현이
/// 되어 서버를 부른 뒤 상태를 바꾼다. 다음 화면으로 옮기는 건 화면이 직접 한다.
class AuthSessionController extends AsyncNotifier<AuthSession>
    implements AuthGateway {
  ApiAuthGateway get _api => ref.read(apiAuthGatewayProvider)!;

  @override
  Future<AuthSession> build() async {
    final api = ref.watch(apiAuthGatewayProvider);
    // 로그인이 꺼져 있으면 막지 않는다. 라우터도 이때는 이 값을 보지 않는다.
    if (api == null) return AuthSession.signedIn;
    return api.restore();
  }

  @override
  Future<bool> signInWithGoogle() async {
    final needsOnboarding = await _api.signInWithGoogle();
    state = AsyncData(_api.session);
    return needsOnboarding;
  }

  @override
  Future<void> completeOnboarding({
    required String nickname,
    required bool termsAccepted,
    required bool privacyAccepted,
  }) async {
    try {
      await _api.completeOnboarding(
        nickname: nickname,
        termsAccepted: termsAccepted,
        privacyAccepted: privacyAccepted,
      );
    } on SessionExpired {
      state = const AsyncData(AuthSession.expired);
      rethrow;
    }
    state = AsyncData(_api.session);
  }

  /// 설정의 로그아웃. 라우터가 로그인 화면으로 보낸다.
  Future<void> signOut() async {
    await _api.signOut();
    state = const AsyncData(AuthSession.signedOut);
  }
}

final authSessionProvider =
    AsyncNotifierProvider<AuthSessionController, AuthSession>(
        AuthSessionController.new);
