import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/theme.dart';
import '../core/theme/appearance.dart';
import '../data/backend_warmup.dart';
import 'router.dart';

class MiCutApp extends ConsumerStatefulWidget {
  const MiCutApp({super.key});

  @override
  ConsumerState<MiCutApp> createState() => _MiCutAppState();
}

class _MiCutAppState extends ConsumerState<MiCutApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _warmBackend();
  }

  void _warmBackend() => unawaited(ref.read(backendWarmupProvider).warmUp());

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _warmBackend();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'MiCut',
      debugShowCheckedModeBanner: false,
      theme: buildMiCutTheme(),
      darkTheme: buildMiCutDarkTheme(),
      themeMode: ref.watch(appearanceProvider),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
