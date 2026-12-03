import '../../core/services/photo_access.dart';
import '../../core/theme/colors.dart';
import '../../core/widgets/micut_dialog.dart';
import '../../core/widgets/micut_icon.dart';
import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:go_router/go_router.dart';
import '../../core/services/photo_bytes.dart';
import '../../core/services/photo_download.dart';
import '../../core/services/photo_share.dart';
import '../../core/widgets/new_collection_overlay.dart';
import '../../data/collection/providers.dart';
import '../../data/local/poses.dart';

import '../../app/router.dart';

import '../../core/theme/spacing.dart';

import '../../core/widgets/micut_button.dart';
import 'capture_view.dart';
import '../../data/jobs/job.dart';
import '../../data/jobs/providers.dart';
import '../../data/local/local_store.dart';

/// Figma 06 결과 → 07 저장 완료 (같은 화면, 버튼/토스트만 바뀜)
///
/// 결과 사진과 흰색 안내 영역. 저장 성공 상태는 실제 저장 결과를 따른다.
class ResultScreen extends ConsumerStatefulWidget {
  const ResultScreen({super.key, required this.jobId});
  final String jobId;

  @override
  ConsumerState<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends ConsumerState<ResultScreen> {
  Job? _job;
  String? _imagePath; // 로컬 경로 또는 URL
  bool _saving = false;
  bool _saved = false;
  bool _loadFailed = false;
  GalleryItem? _galleryItem;
  bool _writtenToAlbum = false;
  bool _showSavedBubble = false;

  /// 다른 후보(포즈)로 바꾸는 요청 중.
  bool _swapping = false;

  /// 포즈 바꾸기가 실패했을 때 잠깐 띄우는 안내.
  String? _swapNotice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final repo = ref.read(jobRepositoryProvider);
      final job = await repo.getJob(widget.jobId);
      if (!mounted) return;
      setState(() {
        _job = job;
        _imagePath = job.result == null
            ? null
            : repo.resolveImageUrl(job.result!.imageUrl);
        _loadFailed = job.result == null;
      });
      // 포즈 바꾸기가 실패하면 서버는 이전 결과 그대로 done + error 를 준다.
      if (job.status == JobStatus.done &&
          job.result != null &&
          job.error != null) {
        _flashSwapNotice('다른 포즈로 바꾸지 못했어요');
      }
      await _showNewCollection(job);
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  Future<void> _showNewCollection(Job job) async {
    final result = job.result;
    if (result == null) return;
    // 명세 v0.3: 서버가 이 기기 기준 신규 카드를 new_card_ids 로 알려준다.
    // 서버 없이 도는 Fake 모드에서만 기기 기록과 비교해 직접 고른다.
    var ids = result.newCardIds;
    if (!kUseRealApi && ids.isEmpty && result.cardIds.isNotEmpty) {
      final collected = await ref.read(localStoreProvider).collectedCardIds();
      ids = result.cardIds.where((id) => !collected.contains(id)).toList();
    }
    if (ids.isEmpty) return;
    final pose = poseById(ids.first);
    if (!mounted || pose == null) return;
    await showDialog<void>(
      context: context,
      barrierColor: MiCutColors.modalDim,
      useSafeArea: false,
      barrierLabel: '컬렉션 안내 닫기',
      builder: (dialogContext) => NewCollectionOverlay(
          number: pose.no,
          name: pose.name,
          imagePath: _imagePath,
          onClose: () => Navigator.of(dialogContext).pop()),
    );
  }

  Future<void> _save() async {
    if (_imagePath == null || _saving || _saved) return;
    setState(() => _saving = true);
    try {
      final store = ref.read(localStoreProvider);
      final bytes = await readPhotoBytes(_imagePath!);
      if (kIsWeb) {
        await downloadPhoto(bytes, 'micut-${widget.jobId}.jpg');
      } else if (!_writtenToAlbum) {
        if (!mounted || !await ensurePhotoAccess(context) || !mounted) return;
        await Gal.putImageBytes(bytes, name: 'micut-${widget.jobId}');
        _writtenToAlbum = true;
      }
      // Register collection progress only after the save action succeeds.
      // job_id 를 같이 저장해야 컬렉션 응답의 photos[].job_id 와 맞출 수 있다.
      final item = _galleryItem ??= await store.addFromBytes(bytes,
          jobId: widget.jobId, cardIds: _job?.result?.cardIds ?? const []);
      if (!kIsWeb) await store.markSaved(item.id);
      ref.invalidate(galleryProvider);
      ref.invalidate(collectedCardIdsProvider);
      ref.invalidate(collectionProvider);
      if (!mounted) return;
      setState(() => _saved = true);
      if (!kIsWeb) {
        setState(() => _showSavedBubble = true);
        Future<void>.delayed(const Duration(seconds: 3), () {
          if (mounted) setState(() => _showSavedBubble = false);
        });
      }
    } catch (error) {
      if (mounted) showPhotoSaveError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _flashSwapNotice(String text) {
    setState(() => _swapNotice = text);
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (mounted) setState(() => _swapNotice = null);
    });
  }

  /// 서버가 남겨 둔 다른 후보(포즈)로 결과를 바꾼다 (명세 v0.5 다시 뽑기).
  /// 지금 사진은 되돌릴 수 없어서, 저장 전이면 먼저 묻는다.
  Future<void> _swapPose() async {
    if (_saving || _swapping) return;
    if (!_saved && _imagePath != null) {
      final ok = await showDialog<bool>(
        context: context,
        barrierColor: MiCutColors.modalDim,
        useSafeArea: false,
        builder: (ctx) => MiCutDialog(
            title: '다른 포즈로 바꿀까요?',
            message: '지금 사진은 저장하지 않으면 사라져요.',
            confirmLabel: '바꾸기',
            danger: true,
            onConfirm: () => Navigator.pop(ctx, true)),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _swapping = true);
    try {
      await ref.read(jobRepositoryProvider).retry(widget.jobId);
      // 처리 중 화면이 끝날 때까지 지켜보다가 새 결과 화면으로 보낸다.
      if (mounted) context.pushReplacement(Routes.processingOf(widget.jobId));
    } catch (_) {
      if (mounted) _flashSwapNotice('다른 포즈로 바꾸지 못했어요');
    } finally {
      if (mounted) setState(() => _swapping = false);
    }
  }

  Future<void> _leave(String route) async {
    if (_saving) return;
    if (!_saved && _imagePath != null) {
      final leave = await showDialog<bool>(
        context: context,
        barrierColor: MiCutColors.modalDim,
        useSafeArea: false,
        builder: (ctx) => MiCutDialog(
            title: '저장하지 않고 나갈까요?',
            message: '사진을 저장하지 않으면 컬렉션에 등록되지 않아요.',
            confirmLabel: '확인',
            danger: true,
            onConfirm: () => Navigator.pop(ctx, true)),
      );
      if (leave != true || !mounted) return;
    }
    if (mounted) context.go(route);
  }

  @override
  Widget build(BuildContext context) => CaptureView(
        photoPath: _imagePath,
        topActions: [
          IconButton(
            tooltip: '사진 공유',
            padding: EdgeInsets.zero,
            alignment: Alignment.center,
            icon: const MiCutIcon(Icons.ios_share_outlined, size: 28),
            onPressed: _imagePath == null
                ? null
                : () => sharePhoto(context, _imagePath!),
          )
        ],
        processing: _imagePath == null && !_loadFailed,
        message: _loadFailed
            ? '네트워크 연결을 확인해 주세요.'
            : _imagePath == null
                ? ''
                : '생성 완료!',
        onClose: _saving || _swapping ? null : () => _leave(Routes.home),
        actionNotice: _showSavedBubble ? '사진첩에 저장했어요' : _swapNotice,
        actions: _loadFailed
            ? MiCutButton(
                label: '재시도',
                type: MiCutButtonType.secondary,
                onPressed: () {
                  setState(() => _loadFailed = false);
                  _load();
                })
            : Row(children: [
                // 다른 후보가 남아 있으면 "다시 찍기" 자리에 포즈 바꾸기 (성진님 11/30).
                // 다 쓰면 다시 찍기로 돌아간다. 다시 찍고 싶으면 왼쪽 위 X.
                // TODO(디자인): 문구·모양 시안 오면 맞추기. 긴 문구는 버튼에서 두 줄이 돼서 짧게 둠.
                Expanded(
                    child: (_job?.retriesLeft ?? 0) > 0
                        ? MiCutButton(
                            label: '포즈 바꾸기',
                            type: MiCutButtonType.secondary,
                            loading: _swapping,
                            onPressed: _saving || _swapping ? null : _swapPose)
                        : MiCutButton(
                            label: '다시 찍기',
                            type: MiCutButtonType.secondary,
                            onPressed: _saving || _swapping
                                ? null
                                : () => _leave(Routes.captureCamera))),
                const SizedBox(width: Spacing.md),
                Expanded(
                    child: MiCutButton(
                        label: _saved ? '갤러리 보기' : '저장',
                        loading: _saving,
                        onPressed: _saving || _swapping || _imagePath == null
                            ? null
                            : _saved
                                ? () => context.go(Routes.gallery)
                                : _save)),
              ]),
      );
}
