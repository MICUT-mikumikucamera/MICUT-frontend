import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:micut/app/app.dart';
import 'package:micut/browser_preview.dart';
import 'package:micut/data/auth/api_auth_gateway.dart';
import 'package:micut/data/auth/providers.dart';
import 'package:micut/data/local/local_store.dart';
import 'package:micut/features/auth/login_screen.dart';
import 'package:micut/features/auth/onboarding_screens.dart';

class _FakeGoogle implements GoogleIdTokenSource {
  bool cancel = false;
  int signOuts = 0;

  @override
  Future<String> idToken() async {
    if (cancel) throw const SignInCanceled();
    return 'google-id-token';
  }

  @override
  Future<void> signOut() async => signOuts++;
}

/// 백엔드(micut-backend routers/auth.py)를 흉내 내는 서버. 받은 요청을 [requests] 에 남긴다.
class _Server {
  final requests = <http.Request>[];
  bool onboarded = false;
  String? nickname;
  bool expired = false;
  bool nicknameTaken = false;

  http.Response _json(Object body, [int status = 200]) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  http.Response _error(String code, int status) => _json({
        'status': 'failed',
        'error': {'code': code, 'message': code, 'retryable': false},
      }, status);

  Future<http.Response> handle(http.Request req) async {
    requests.add(req);
    final authed =
        req.headers['Authorization'] == 'Bearer server-token' && !expired;
    switch ((req.method, req.url.path)) {
      case ('POST', '/api/v1/auth/google'):
        return _json({
          'token': 'server-token',
          'needs_onboarding': !onboarded,
          'nickname': nickname,
        });
      case ('GET', '/api/v1/me'):
        if (!authed) return _error('UNAUTHORIZED', 401);
        return _json({'needs_onboarding': !onboarded, 'nickname': nickname});
      case ('POST', '/api/v1/me/onboarding'):
        if (!authed) return _error('UNAUTHORIZED', 401);
        if (nicknameTaken) return _error('NICKNAME_TAKEN', 409);
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        nickname = body['nickname'] as String;
        onboarded = true;
        return _json({'needs_onboarding': false, 'nickname': nickname});
      case ('POST', '/api/v1/auth/logout'):
        return http.Response('', 204);
    }
    return http.Response('not found', 404);
  }
}

void main() {
  group('ApiAuthGateway', () {
    late Directory dir;
    late _Server server;
    late _FakeGoogle google;

    ApiAuthGateway gateway({http.Client? client}) => ApiAuthGateway(
          baseUrl: 'https://api.test',
          store: LocalStore(directory: dir),
          google: google,
          deviceId: () async => 'device-1',
          client: client ?? MockClient(server.handle),
        );

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('micut-auth');
      server = _Server();
      google = _FakeGoogle();
    });

    tearDown(() => dir.delete(recursive: true));

    test('첫 로그인 → 온보딩 필요. 닉네임과 두 동의는 한 번에 보낸다', () async {
      final auth = gateway();
      expect(await auth.restore(), AuthSession.signedOut);

      expect(await auth.signInWithGoogle(), isTrue);
      final login = server.requests.single;
      expect(login.url.path, '/api/v1/auth/google');
      expect(jsonDecode(login.body), {'id_token': 'google-id-token'});
      expect(login.headers['X-Device-Id'], 'device-1');
      expect(await auth.token(), 'server-token');
      expect(auth.session, AuthSession.needsOnboarding);

      await auth.completeOnboarding(
          nickname: '연오', termsAccepted: true, privacyAccepted: true);
      final onboarding = server.requests.last;
      expect(onboarding.headers['Authorization'], 'Bearer server-token');
      expect(jsonDecode(onboarding.body), {
        'nickname': '연오',
        'terms_accepted': true,
        'privacy_accepted': true,
      });
      expect(auth.session, AuthSession.signedIn);
      expect(auth.nickname, '연오');

      // 앱을 다시 켜도 로그인 상태가 남는다.
      expect(await gateway().restore(), AuthSession.signedIn);
    });

    test('이미 가입한 계정은 온보딩 없이 바로 로그인', () async {
      server
        ..onboarded = true
        ..nickname = '미쿠팬';
      final auth = gateway();
      expect(await auth.signInWithGoogle(), isFalse);
      expect(auth.session, AuthSession.signedIn);
    });

    test('계정 선택 창을 닫으면 SignInCanceled, 서버는 안 부른다', () async {
      google.cancel = true;
      await expectLater(
          gateway().signInWithGoogle(), throwsA(isA<SignInCanceled>()));
      expect(server.requests, isEmpty);
    });

    test('닉네임 중복(409)이면 NicknameTaken, 로그인은 유지', () async {
      final auth = gateway();
      await auth.signInWithGoogle();
      server.nicknameTaken = true;
      await expectLater(
          auth.completeOnboarding(
              nickname: '미쿠', termsAccepted: true, privacyAccepted: true),
          throwsA(isA<NicknameTaken>()));
      expect(auth.session, AuthSession.needsOnboarding);
      expect(await auth.token(), 'server-token');
    });

    test('온보딩 중 토큰이 만료(401)되면 SessionExpired, 토큰도 지운다', () async {
      final auth = gateway();
      await auth.signInWithGoogle();
      server.expired = true;
      await expectLater(
          auth.completeOnboarding(
              nickname: '미쿠미쿠', termsAccepted: true, privacyAccepted: true),
          throwsA(isA<SessionExpired>()));
      expect(await auth.token(), isNull);
    });

    test('저장된 토큰이 만료(401)면 expired, 토큰도 지운다', () async {
      server.onboarded = true;
      await gateway().signInWithGoogle();
      server.expired = true;
      final auth = gateway();
      expect(await auth.restore(), AuthSession.expired);
      expect(await auth.token(), isNull);
    });

    test('서버가 응답하지 않으면 저장된 상태로 들어간다', () async {
      server.onboarded = true;
      await gateway().signInWithGoogle();
      final offline = gateway(
          client:
              MockClient((_) async => throw const SocketException('offline')));
      expect(await offline.restore(), AuthSession.signedIn);
    });

    test('서버가 늦게 깨면 기다리지 않고 저장된 상태로 들어간다', () async {
      server.onboarded = true;
      await gateway().signInWithGoogle();
      final sleepy = ApiAuthGateway(
        baseUrl: 'https://api.test',
        store: LocalStore(directory: dir),
        google: google,
        client: MockClient((req) async {
          await Future<void>.delayed(const Duration(seconds: 2));
          return server.handle(req);
        }),
        restoreTimeout: const Duration(milliseconds: 100),
      );
      expect(await sleepy.restore(), AuthSession.signedIn);
      expect(await sleepy.token(), 'server-token');
    });

    test('로그아웃하면 서버·구글 모두 로그아웃, 토큰 삭제', () async {
      final auth = gateway();
      await auth.signInWithGoogle();
      await auth.signOut();
      expect(server.requests.last.url.path, '/api/v1/auth/logout');
      expect(server.requests.last.headers['Authorization'],
          'Bearer server-token');
      expect(google.signOuts, 1);
      expect(await auth.token(), isNull);
      expect(await gateway().restore(), AuthSession.signedOut);
    });
  });

  group('실제 로그인 화면 흐름 (유진님 화면 + 서버)', () {
    late _Server server;
    late BrowserPreviewStore store;

    Widget app() {
      final gateway = ApiAuthGateway(
        baseUrl: 'https://api.test',
        store: store,
        google: _FakeGoogle(),
        deviceId: store.deviceId,
        client: MockClient(server.handle),
      );
      return ProviderScope(overrides: [
        authEnabledProvider.overrideWithValue(true),
        localStoreProvider.overrideWithValue(store),
        apiAuthGatewayProvider.overrideWithValue(gateway),
      ], child: const MiCutApp());
    }

    setUp(() {
      server = _Server();
      store = BrowserPreviewStore();
    });

    testWidgets('처음: 로그인 → 닉네임 → 약관 → 홈', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);

      await tester.tap(find.text('Google로 시작하기'));
      await tester.pumpAndSettle();
      expect(find.byType(NicknameScreen), findsOneWidget);

      await tester.enterText(find.byType(TextField), '미쿠미쿠');
      await tester.pump();
      await tester.tap(find.text('다음으로'));
      await tester.pumpAndSettle();
      expect(find.byType(TermsScreen), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('consent-전체 동의')));
      await tester.pump();
      await tester.tap(find.text('동의하고 시작하기'));
      await tester.pumpAndSettle();

      expect(server.onboarded, isTrue);
      expect(server.nickname, '미쿠미쿠');
      expect(find.text('최근 사진'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('저장된 로그인이 있으면 바로 홈', (tester) async {
      server
        ..onboarded = true
        ..nickname = '미쿠팬';
      await store.saveAuthState(
          {'token': 'server-token', 'needs_onboarding': false});
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text('최근 사진'), findsOneWidget);
    });

    testWidgets('저장된 토큰이 만료됐으면 세션 만료 화면', (tester) async {
      server.expired = true;
      await store.saveAuthState(
          {'token': 'server-token', 'needs_onboarding': false});
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.byType(SessionExpiredScreen), findsOneWidget);
    });
  });
}
