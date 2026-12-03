import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micut/app/app.dart';
import 'package:micut/app/router.dart';
import 'package:micut/core/services/photo_access.dart';
import 'package:micut/core/theme/appearance.dart';
import 'package:micut/core/theme/theme.dart';
import 'package:micut/data/local/local_store.dart';
import 'package:micut/features/auth/legal_preview_screen.dart';
import 'package:micut/features/settings/permission_screen.dart';
import 'package:micut/features/settings/settings_screen.dart';

Future<void> capture(WidgetTester tester, String name) async {
  if (!const bool.fromEnvironment('WRITE_PREVIEWS')) return;
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      await precacheImage((element.widget as Image).image, element);
    }
    await Future<void>.delayed(const Duration(milliseconds: 150));
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('preview')));
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('build/design-previews/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final fonts = FontLoader('Pretendard');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      fonts.addFont(rootBundle.load('assets/fonts/Pretendard-$weight.ttf'));
    }
    await fonts.load();
    await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
        .load();
  });

  testWidgets(
      'app appearance changes all routes and system mode follows device',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = ProviderContainer(overrides: [
      initialAppearanceProvider.overrideWithValue(ThemeMode.light),
      appearanceWriterProvider.overrideWithValue((_) async {}),
      galleryProvider.overrideWith((ref) async => <GalleryItem>[]),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const RepaintBoundary(
            key: ValueKey('preview'), child: MiCutApp())));
    container.read(routerProvider).go(Routes.settings);
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.byType(SettingsScreen))).brightness,
        Brightness.light);
    final title = tester.widget<RichText>(find.descendant(
        of: find.text('화면 모드'), matching: find.byType(RichText)));
    final titleColor = (title.text as TextSpan).style?.color;
    expect(titleColor, const Color(0xFF09090B),
        reason: 'Light settings title must not inherit white text');
    expect(
        Theme.of(tester.element(find.byType(SettingsScreen)))
            .iconTheme
            .color!
            .computeLuminance(),
        lessThan(.5));
    await capture(tester, 'settings-light');
    await container.read(appearanceProvider.notifier).select(ThemeMode.dark);
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.byType(SettingsScreen))).brightness,
        Brightness.dark);
    await capture(tester, 'settings-dark');
    await tester.tap(find.text('이용약관/개인정보 처리방침'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('개인정보 처리방침'));
    await tester.pumpAndSettle();
    expect(find.text('미컷 개인정보 처리방침 초안'), findsOneWidget);
    expect(Theme.of(tester.element(find.byType(LegalPreviewScreen))).brightness,
        Brightness.dark);
    await capture(tester, 'privacy-dark');
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await container.read(appearanceProvider.notifier).select(ThemeMode.system);
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.byType(LegalPreviewScreen))).brightness,
        Brightness.light);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('notification request denial and settings resume update OS state',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
    var granted = false;
    var requests = 0;
    var settings = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      if (call.method == 'checkPermissionStatus') return granted ? 1 : 0;
      if (call.method == 'requestPermissions') {
        requests++;
        final permission = (call.arguments as List).single as int;
        return <int, int>{permission: 0};
      }
      if (call.method == 'openAppSettings') {
        settings++;
        return true;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(MaterialApp(
        theme: buildMiCutTheme(),
        home: const PermissionScreen(notifications: true)));
    await tester.pumpAndSettle();
    expect(find.text('권한 허용 필요'), findsOneWidget);
    await tester.tap(find.text('권한 요청'));
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(find.textContaining('권한이 허용되지 않았어요'), findsOneWidget);
    await tester.tap(find.text('기기 설정 열기'));
    await tester.pumpAndSettle();
    expect(settings, 1);
    granted = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('알림 허용됨'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
      'photo access skips permission request when saving is already allowed',
      (tester) async {
    const channel = MethodChannel('gal');
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      calls.add(call.method);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    late BuildContext context;
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) {
      context = c;
      return const SizedBox();
    }))));
    expect(await ensurePhotoAccess(context), isTrue);
    expect(calls, ['hasAccess']);
  });

  testWidgets('denied photo access offers settings and does not report success',
      (tester) async {
    const channel = MethodChannel('gal');
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      calls.add(call.method);
      return false;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    late BuildContext context;
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) {
      context = c;
      return const SizedBox();
    }))));
    expect(await ensurePhotoAccess(context), isFalse);
    await tester.pumpAndSettle();
    expect(calls, ['hasAccess', 'requestAccess']);
    expect(find.text('설정 열기'), findsOneWidget);
    expect(find.textContaining('사진 저장 권한이 필요해요'), findsOneWidget);
  });
}
