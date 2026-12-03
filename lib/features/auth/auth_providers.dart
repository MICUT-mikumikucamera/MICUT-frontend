import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/auth/providers.dart';

/// A UI-only preview never creates a token or persists an authenticated session.
const kAuthPreview = bool.fromEnvironment('MICUT_AUTH_PREVIEW');
final authPreviewProvider = Provider<bool>((ref) => kAuthPreview);
final onboardingNicknameProvider = StateProvider<String>((ref) => '');

/// Implement against the agreed backend contract; no guessed OAuth endpoints.
abstract interface class AuthGateway {
  /// True when the signed-in account needs onboarding, false for an existing user.
  Future<bool> signInWithGoogle();
  Future<void> completeOnboarding(
      {required String nickname,
      required bool termsAccepted,
      required bool privacyAccepted});
}

/// 실제 로그인(`AUTH_ENABLED` + `API_BASE_URL`)으로 빌드하면 서버에 붙은 구현
/// (`data/auth/` 의 [AuthSessionController] → `ApiAuthGateway`), 아니면 null.
final authGatewayProvider = Provider<AuthGateway?>((ref) =>
    ref.watch(authEnabledProvider)
        ? ref.watch(authSessionProvider.notifier)
        : null);

abstract final class AuthLegalLinks {
  static const terms = String.fromEnvironment('MICUT_TERMS_URL');
  static const privacy = String.fromEnvironment('MICUT_PRIVACY_URL');
  static Uri? validUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
        ? uri
        : null;
  }
}
