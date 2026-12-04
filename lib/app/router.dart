import 'dart:async';

import '../features/settings/legal_list_screen.dart';
import '../features/settings/permission_screen.dart';
import '../features/auth/legal_preview_screen.dart';
import '../features/capture/capture_crop.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/widgets/micut_loading.dart';
import '../core/widgets/micut_tab_bar.dart';
import '../data/auth/api_auth_gateway.dart';
import '../data/auth/providers.dart';
import '../data/backend_warmup.dart';
import '../features/capture/camera_screen.dart';
import '../features/capture/capture_guide_screen.dart';
import '../features/capture/confirm_screen.dart';
import '../features/capture/failed_screen.dart';
import '../features/capture/processing_screen.dart';
import '../features/capture/result_screen.dart';
import '../features/collection/card_detail_screen.dart';
import '../features/collection/collection_screen.dart';
import '../features/gallery/gallery_screen.dart';
import '../features/gallery/photo_detail_screen.dart';
import '../features/home/home_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/auth/auth_providers.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/onboarding_screens.dart';

/// 경로 이름. 화면에서 문자열을 직접 쓰지 말고 이 상수를 쓴다.
abstract final class Routes {
  static const legal = '/settings/legal';
  static const terms = '/settings/legal/terms';
  static const privacy = '/settings/legal/privacy';
  static const notificationPermission = '/settings/notifications';
  static const photoPermission = '/settings/photos';
  static const home = '/';
  static const boot = '/boot';
  static const login = '/login';
  static const onboardingNickname = '/onboarding/nickname';
  static const onboardingTerms = '/onboarding/terms';
  static const sessionExpired = '/session-expired';
  static const gallery = '/gallery';
  static const photoDetail = '/gallery/:id';

  static const collection = '/collection';
  static const cardDetail = '/collection/:id';
  static const cardStory = '/collection/:id/story';

  static const settings = '/settings';

  // 촬영 스택 (탭바 없음)
  static const captureGuide = '/capture';
  static const captureCamera = '/capture/camera';
  static const captureConfirm = '/capture/confirm';
  static const captureProcessing = '/capture/processing/:jobId';
  static const captureFailed = '/capture/failed/:jobId';
  static const captureResult = '/capture/result/:jobId';

  static String photoDetailOf(String id) => '/gallery/$id';
  static String cardDetailOf(String id) => '/collection/$id';
  static String cardStoryOf(String id) => '/collection/$id/story';
  static String processingOf(String jobId) => '/capture/processing/$jobId';
  static String failedOf(String jobId) => '/capture/failed/$jobId';
  static String resultOf(String jobId) => '/capture/result/$jobId';
}

/// 실제 로그인 빌드에서 로그인 상태에 맞는 화면으로 보낸다. 이미 맞으면 null.
///
/// 앞으로 가는 이동(로그인 → 닉네임 → 약관 → 홈)은 유진님 화면이 직접 한다.
/// 라우터는 상태마다 열려 있으면 안 되는 화면만 막는다.
///  - 읽는 중: 부트 / 로그아웃: 로그인
///  - 온보딩 필요: 로그인·닉네임·약관 (앱을 다시 켜면 닉네임부터)
///  - 세션 만료: 만료 화면·로그인 / 로그인 완료: 로그인 쪽 화면 밖 전부
String? authRedirect(AsyncValue<AuthSession> auth, String location) {
  if (auth.isLoading) return location == Routes.boot ? null : Routes.boot;
  final session = auth.valueOrNull ?? AuthSession.signedOut;
  const onboarding = {Routes.onboardingNickname, Routes.onboardingTerms};
  switch (session) {
    case AuthSession.signedIn:
      final inAuth = location == Routes.boot ||
          location == Routes.login ||
          location == Routes.sessionExpired ||
          onboarding.contains(location);
      return inAuth ? Routes.home : null;
    case AuthSession.needsOnboarding:
      return location == Routes.login || onboarding.contains(location)
          ? null
          : Routes.onboardingNickname;
    case AuthSession.expired:
      return location == Routes.sessionExpired || location == Routes.login
          ? null
          : Routes.sessionExpired;
    case AuthSession.signedOut:
      return location == Routes.login ? null : Routes.login;
  }
}

final _rootKey = GlobalKey<NavigatorState>();

final routerProvider = Provider<GoRouter>((ref) {
  final authOn = ref.watch(authEnabledProvider);
  // routerProvider 를 다시 만들면 화면 스택이 날아가므로 로그인 상태는 watch 하지 않고
  // refreshListenable 로만 알려, 같은 GoRouter 가 redirect 를 다시 돌게 한다.
  final authChanged = ValueNotifier<int>(0);
  ref.onDispose(authChanged.dispose);
  if (authOn) {
    ref.listen(authSessionProvider, (_, __) => authChanged.value++);
  }
  return GoRouter(
    navigatorKey: _rootKey,
    initialLocation: authOn
        ? Routes.boot
        : (ref.read(authPreviewProvider) ? Routes.login : Routes.home),
    refreshListenable: authOn ? authChanged : null,
    redirect: authOn
        ? (_, state) =>
            authRedirect(ref.read(authSessionProvider), state.matchedLocation)
        : null,
    routes: [
      GoRoute(
          path: Routes.boot,
          builder: (_, __) =>
              const Scaffold(body: SafeArea(child: Center(child: MiCutLoading())))),
      GoRoute(path: Routes.login, builder: (_, __) => const LoginScreen()),
      GoRoute(
          path: Routes.onboardingNickname,
          builder: (_, __) => const NicknameScreen()),
      GoRoute(
          path: Routes.onboardingTerms,
          redirect: (_, __) => ref.read(onboardingNicknameProvider).isEmpty
              ? Routes.onboardingNickname
              : null,
          builder: (_, __) => const TermsScreen()),
      GoRoute(
          path: Routes.sessionExpired,
          builder: (_, __) => const SessionExpiredScreen()),
      // 탭 3개: 홈 · (촬영 버튼) · 갤러리
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => _TabShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: Routes.home,
              builder: (_, __) => const HomeScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: Routes.gallery,
              builder: (_, __) => const GalleryScreen(),
            ),
          ]),
        ],
      ),

      // 탭바 없는 전체 화면들 (root navigator)
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.photoDetail,
        builder: (_, s) => PhotoDetailScreen(id: s.pathParameters['id']!),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.collection,
        builder: (_, __) => const CollectionScreen(),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.cardDetail,
        builder: (_, s) => CardDetailScreen(id: s.pathParameters['id']!),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.settings,
        builder: (_, __) => const SettingsScreen(),
      ),

      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.cardStory,
        builder: (_, s) =>
            CardDetailScreen(id: s.pathParameters['id']!, story: true),
      ),
      GoRoute(
          parentNavigatorKey: _rootKey,
          path: Routes.legal,
          builder: (_, __) => const LegalListScreen()),
      GoRoute(
          parentNavigatorKey: _rootKey,
          path: Routes.terms,
          builder: (_, __) => const LegalPreviewScreen(title: '이용약관')),
      GoRoute(
          parentNavigatorKey: _rootKey,
          path: Routes.privacy,
          builder: (_, __) => const LegalPreviewScreen(title: '개인정보 처리방침')),
      GoRoute(
          parentNavigatorKey: _rootKey,
          path: Routes.notificationPermission,
          builder: (_, __) => const PermissionScreen(notifications: true)),
      GoRoute(
          parentNavigatorKey: _rootKey,
          path: Routes.photoPermission,
          builder: (_, __) => const PermissionScreen(notifications: false)),
      // 촬영 스택
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.captureGuide,
        builder: (_, __) => const CaptureGuideScreen(),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.captureCamera,
        builder: (_, __) => CameraScreen(
          onPrepareUpload: () =>
              unawaited(ref.read(backendWarmupProvider).prepareGpu()),
        ),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.captureConfirm,
        builder: (_, s) => ConfirmScreen(draft: s.extra! as CaptureDraft),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.captureProcessing,
        builder: (_, s) => ProcessingScreen(jobId: s.pathParameters['jobId']!),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.captureFailed,
        builder: (_, s) => FailedScreen(jobId: s.pathParameters['jobId']!),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.captureResult,
        builder: (_, s) => ResultScreen(jobId: s.pathParameters['jobId']!),
      ),
    ],
  );
});

class _TabShell extends ConsumerWidget {
  const _TabShell({required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: shell.currentIndex == 1 &&
              ref.watch(galleryEditingProvider)
          ? null
          : MiCutTabBar(
              currentIndex: shell.currentIndex,
              onTabSelected: (i) =>
                  shell.goBranch(i, initialLocation: i == shell.currentIndex),
              onCapture: () => context.push(Routes.captureGuide),
            ),
    );
  }
}
