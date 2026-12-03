import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../core/services/photo_access.dart';
import '../../core/theme/spacing.dart';
import '../../core/widgets/micut_back_button.dart';
import '../../core/widgets/micut_button.dart';

class PermissionScreen extends StatefulWidget {
  const PermissionScreen({super.key, required this.notifications});
  final bool notifications;

  @override
  State<PermissionScreen> createState() => _PermissionScreenState();
}

class _PermissionScreenState extends State<PermissionScreen>
    with WidgetsBindingObserver {
  bool? _allowed;
  bool _busy = false;
  String? _error;
  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    if (!_android || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final allowed = widget.notifications
          ? (await Permission.notification.status).isGranted
          : await Gal.hasAccess();
      if (mounted) setState(() => _allowed = allowed);
    } catch (_) {
      if (mounted) setState(() => _error = '권한 상태를 확인하지 못했어요. 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _request() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final allowed = widget.notifications
          ? (await Permission.notification.request()).isGranted
          : await Gal.requestAccess();
      if (mounted) {
        setState(() {
          _allowed = allowed;
          if (!allowed) _error = '권한이 허용되지 않았어요. 기기 설정에서 변경할 수 있어요.';
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = '권한을 요청하지 못했어요. 기기 설정에서 확인해 주세요.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            leading: const MiCutBackButton(),
            title: Text(widget.notifications ? '알림 설정' : '사진 저장 권한')),
        body:
            ListView(padding: const EdgeInsets.all(Spacing.screenH), children: [
          Text(widget.notifications ? '기기 알림 권한' : '사진첩에 저장하기',
              style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: Spacing.lg),
          Text(widget.notifications
              ? '기기에서 미컷의 알림을 허용할지 설정해요. 현재 버전은 알림을 발송하지 않아요.'
              : '사진을 저장할 때 필요한 접근만 확인해요. Android 버전에 따라 별도 권한 없이 저장할 수 있어요.'),
          const SizedBox(height: Spacing.xl),
          Semantics(
              liveRegion: true,
              child: Text(!_android
                  ? 'Android 앱에서 권한을 설정할 수 있어요.'
                  : _busy
                      ? '확인 중…'
                      : _allowed == null
                          ? '상태 확인 필요'
                          : _allowed!
                              ? (widget.notifications ? '알림 허용됨' : '사진 저장 가능')
                              : '권한 허용 필요')),
          if (_error != null) ...[
            const SizedBox(height: Spacing.lg),
            Semantics(liveRegion: true, child: Text(_error!)),
          ],
          if (_android) ...[
            const SizedBox(height: Spacing.xl),
            if (_allowed != true)
              MiCutButton(
                  label: _allowed == null ? '다시 확인' : '권한 요청',
                  loading: _busy,
                  onPressed: _allowed == null ? _refresh : _request),
            const SizedBox(height: Spacing.lg),
            MiCutButton(
                label: '기기 설정 열기',
                type: MiCutButtonType.secondary,
                onPressed:
                    _busy ? null : () => openPermissionSettings(context)),
          ],
        ]),
      );
}
