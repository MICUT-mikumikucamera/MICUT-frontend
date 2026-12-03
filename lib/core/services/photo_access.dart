import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:permission_handler/permission_handler.dart';

Future<void> openPermissionSettings(BuildContext context) async {
  try {
    if (await openAppSettings()) return;
  } catch (_) {
    // Keep the recovery message visible when the platform cannot open settings.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('설정을 열지 못했어요. 기기 설정에서 미컷의 권한을 확인해 주세요.')));
  }
}

void showPhotoSaveError(BuildContext context, Object error,
    {bool accessDenied = false}) {
  final denied = accessDenied ||
      (error is GalException && error.type == GalExceptionType.accessDenied);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(denied
        ? '사진 저장 권한이 필요해요. 기기 설정에서 허용해 주세요.'
        : '사진을 저장하지 못했어요. 저장 공간을 확인하고 다시 시도해 주세요.'),
    action: denied
        ? SnackBarAction(
            label: '설정 열기', onPressed: () => openPermissionSettings(context))
        : null,
  ));
}

Future<bool> ensurePhotoAccess(BuildContext context) async {
  if (await Gal.hasAccess() || await Gal.requestAccess()) return true;
  if (context.mounted) {
    showPhotoSaveError(context, 'accessDenied', accessDenied: true);
  }
  return false;
}
