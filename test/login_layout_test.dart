import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micut/core/theme/appearance.dart';
import 'package:micut/core/theme/theme.dart';
import 'package:micut/core/widgets/micut_button.dart';
import 'package:micut/features/auth/auth_providers.dart';
import 'package:micut/features/auth/login_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final fonts = FontLoader('Pretendard')
      ..addFont(rootBundle.load('assets/fonts/Pretendard-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Pretendard-SemiBold.ttf'));
    await fonts.load();
  });

  for (final size in [const Size(320, 640), const Size(390, 844)]) {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets(
          'login ${size.width.toInt()} ${mode.name} stays fixed with 1.5x text, loading and errors',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final gateway = _PendingGateway();
        final preview = GlobalKey();
        await tester.pumpWidget(ProviderScope(
          overrides: [
            authPreviewProvider.overrideWithValue(true),
            authGatewayProvider.overrideWithValue(gateway),
            initialAppearanceProvider.overrideWithValue(mode),
          ],
          child: MaterialApp(
            theme: buildMiCutTheme(),
            darkTheme: buildMiCutDarkTheme(),
            themeMode: mode,
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                padding: const EdgeInsets.only(top: 24, bottom: 24),
                textScaler: const TextScaler.linear(1.5),
                disableAnimations: true,
              ),
              child: RepaintBoundary(key: preview, child: const LoginScreen()),
            ),
          ),
        ));
        await tester.runAsync(() async {
          for (final image in tester.widgetList<Image>(find.byType(Image))) {
            await precacheImage(image.image, preview.currentContext!);
          }
        });
        await tester.pumpAndSettle();
        for (final image
            in tester.widgetList<RawImage>(find.byType(RawImage))) {
          expect(image.image, isNotNull,
              reason: 'Login artwork must be loaded');
        }
        expect(tester.takeException(), isNull);
        final button = find.byType(MiCutButton);
        final initial = tester.getRect(button);
        expect(initial.top, greaterThanOrEqualTo(24));
        expect(initial.bottom, lessThanOrEqualTo(size.height - 24));
        expect(initial.left, greaterThanOrEqualTo(0));
        expect(initial.right, lessThanOrEqualTo(size.width));
        expect(button.hitTestable(), findsOneWidget);
        expect(find.byType(Scrollable), findsNothing);

        if (size.width == 320 && const bool.fromEnvironment('WRITE_PREVIEWS')) {
          final boundary = preview.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            final bytes =
                await image.toByteData(format: ui.ImageByteFormat.png);
            await Directory('build/design-previews').create(recursive: true);
            await File('build/design-previews/login320-${mode.name}.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }

        await tester.drag(find.byType(LoginScreen), const Offset(0, -180));
        await tester.pumpAndSettle();
        expect(tester.getRect(button), initial);
        await tester.tap(button);
        await tester.pump();
        expect(tester.widget<MiCutButton>(button).loading, isTrue);
        expect(tester.getRect(button), initial);
        expect(tester.takeException(), isNull);
        await tester.drag(find.byType(LoginScreen), const Offset(0, 180));
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.getRect(button), initial);

        gateway.result.completeError(StateError('offline'));
        await tester.pumpAndSettle();
        expect(find.text('네트워크 연결을 확인해 주세요.'), findsOneWidget);
        expect(tester.widget<MiCutButton>(button).loading, isFalse);
        expect(tester.getRect(button), initial);
        expect(button.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.drag(find.byType(LoginScreen), const Offset(0, -180));
        await tester.pumpAndSettle();
        expect(tester.getRect(button), initial);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}

class _PendingGateway implements AuthGateway {
  final result = Completer<bool>();

  @override
  Future<bool> signInWithGoogle() => result.future;

  @override
  Future<void> completeOnboarding({
    required String nickname,
    required bool termsAccepted,
    required bool privacyAccepted,
  }) async {}
}
