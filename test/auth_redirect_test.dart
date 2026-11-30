import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micut/app/router.dart';
import 'package:micut/data/auth/api_auth_gateway.dart';

void main() {
  String? go(AuthSession s, String at) => authRedirect(AsyncData(s), at);

  test('상태를 읽는 동안은 부트 화면', () {
    expect(authRedirect(const AsyncLoading(), Routes.home), Routes.boot);
    expect(authRedirect(const AsyncLoading(), Routes.boot), isNull);
  });

  test('로그아웃 상태는 로그인 화면만 열린다', () {
    expect(go(AuthSession.signedOut, Routes.boot), Routes.login);
    expect(go(AuthSession.signedOut, Routes.home), Routes.login);
    expect(go(AuthSession.signedOut, Routes.onboardingNickname), Routes.login);
    expect(go(AuthSession.signedOut, Routes.login), isNull);
  });

  test('온보딩 중에는 로그인·닉네임·약관만. 다음 화면으로는 화면이 직접 간다', () {
    expect(go(AuthSession.needsOnboarding, Routes.boot),
        Routes.onboardingNickname);
    expect(go(AuthSession.needsOnboarding, Routes.home),
        Routes.onboardingNickname);
    // 로그인 화면이 구글 로그인 뒤 닉네임 화면을 직접 push 하므로 막지 않는다.
    expect(go(AuthSession.needsOnboarding, Routes.login), isNull);
    expect(go(AuthSession.needsOnboarding, Routes.onboardingNickname), isNull);
    expect(go(AuthSession.needsOnboarding, Routes.onboardingTerms), isNull);
  });

  test('로그인 완료면 로그인 쪽 화면에서 홈으로, 그 밖은 그대로', () {
    for (final at in [
      Routes.boot,
      Routes.login,
      Routes.onboardingNickname,
      Routes.onboardingTerms,
      Routes.sessionExpired,
    ]) {
      expect(go(AuthSession.signedIn, at), Routes.home, reason: at);
    }
    expect(go(AuthSession.signedIn, Routes.home), isNull);
    expect(go(AuthSession.signedIn, Routes.gallery), isNull);
    expect(go(AuthSession.signedIn, Routes.processingOf('job-1')), isNull);
  });

  test('세션 만료는 만료 화면. 거기서 다시 로그인하러 갈 수 있다', () {
    expect(go(AuthSession.expired, Routes.home), Routes.sessionExpired);
    expect(go(AuthSession.expired, Routes.sessionExpired), isNull);
    expect(go(AuthSession.expired, Routes.login), isNull);
  });

  test('상태 읽기에 실패하면 로그아웃으로 본다', () {
    expect(authRedirect(AsyncError('x', StackTrace.empty), Routes.home),
        Routes.login);
  });
}
