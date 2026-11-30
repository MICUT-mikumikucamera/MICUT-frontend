import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:micut/app/router.dart';
import 'package:micut/core/theme/theme.dart';
import 'package:micut/data/jobs/fake_job_repository.dart';
import 'package:micut/data/jobs/job.dart';
import 'package:micut/data/jobs/job_repository.dart';
import 'package:micut/data/jobs/providers.dart';
import 'package:micut/features/capture/result_screen.dart';

/// 결과 화면 테스트용. 서버 대신 고정된 작업을 돌려주고 retry 호출을 센다.
class _StubJobs extends JobRepository {
  _StubJobs(this.job);
  Job job;
  int retries = 0;
  bool failRetry = false;

  @override
  Future<Job> getJob(String jobId) async => job;

  @override
  Future<Job> retry(String jobId) async {
    retries++;
    if (failRetry) throw StateError('409 RETRY_NOT_ALLOWED');
    return job = job.copyWith(
        status: JobStatus.processing, retriesLeft: job.retriesLeft - 1);
  }

  @override
  Future<Job> createJob(XFile photo, CaptureInfo capture) =>
      throw UnimplementedError();

  @override
  Future<Job> selectPerson(String jobId, {String? personId}) =>
      throw UnimplementedError();

  @override
  Future<void> discard(String jobId) async {}

  /// 빈 경로면 사진 대신 회색 자리만 그린다 (테스트에서 이미지 디코딩을 피한다).
  @override
  String resolveImageUrl(String path) => '';
}

Job _done({int retriesLeft = 2, JobError? error}) => Job(
      jobId: 'j1',
      photo: '/uploads/j1.jpg',
      capture: const CaptureInfo(w: 3, h: 4, rotation: 0),
      status: JobStatus.done,
      attempt: 1,
      result: const JobResult(
          imageUrl: '/results/j1.jpg', tags: [], cardIds: []),
      error: error,
      retriesLeft: retriesLeft,
      createdAt: DateTime(2026, 11, 30),
      updatedAt: DateTime(2026, 11, 30),
    );

Widget _app(_StubJobs jobs) {
  final router = GoRouter(
    initialLocation: Routes.resultOf('j1'),
    routes: [
      GoRoute(
          path: Routes.captureResult,
          builder: (_, s) => ResultScreen(jobId: s.pathParameters['jobId']!)),
      GoRoute(
          path: Routes.captureProcessing,
          builder: (_, s) => Text('처리 중 ${s.pathParameters['jobId']}')),
    ],
  );
  return ProviderScope(
    overrides: [jobRepositoryProvider.overrideWithValue(jobs)],
    child: MaterialApp.router(theme: buildMiCutTheme(), routerConfig: router),
  );
}

void main() {
  test('서버 응답의 retries_left 를 읽는다 (없으면 0)', () {
    Map<String, dynamic> json({int? retriesLeft}) => {
          'job_id': 'j1',
          'photo': '/uploads/j1.jpg',
          'capture': {'w': 3, 'h': 4, 'rotation': 0},
          'status': 'done',
          'attempt': 1,
          'result': {
            'image_url': '/results/j1.jpg',
            'tags': [],
            'card_ids': [],
            'new_card_ids': [],
          },
          'error': null,
          'created_at': '2026-11-30T15:00:00+09:00',
          'updated_at': '2026-11-30T15:00:15+09:00',
          if (retriesLeft != null) 'retries_left': retriesLeft,
        };
    expect(Job.fromJson(json(retriesLeft: 4)).retriesLeft, 4);
    expect(Job.fromJson(json()).retriesLeft, 0);
  });

  test('Fake: 첫 결과에 후보 3개, 바꾸면 하나 줄고 새 결과로 끝난다', () async {
    final repo =
        FakeJobRepository(processingDelay: const Duration(seconds: 1));
    final job = await repo.createJob(
        XFile.fromData(Uint8List.fromList(const [1, 2, 3])),
        const CaptureInfo(w: 3, h: 4, rotation: 0));
    await Future<void>.delayed(const Duration(milliseconds: 1300));
    final done = await repo.getJob(job.jobId);
    expect(done.status, JobStatus.done);
    expect(done.retriesLeft, FakeJobRepository.fakeCandidates);

    final swapping = await repo.retry(job.jobId);
    expect(swapping.status, JobStatus.processing);
    expect(swapping.retriesLeft, FakeJobRepository.fakeCandidates - 1);
    expect(swapping.result, isNotNull, reason: '새 결과가 나올 때까지 이전 결과를 둔다');

    await Future<void>.delayed(const Duration(milliseconds: 1300));
    final swapped = await repo.getJob(job.jobId);
    expect(swapped.status, JobStatus.done);
    expect(swapped.attempt, 2);
    expect(swapped.retriesLeft, FakeJobRepository.fakeCandidates - 1);
  });

  group('결과 화면 포즈 바꾸기', () {
    testWidgets('후보가 남아 있으면 다시 찍기 자리에 포즈 바꾸기', (tester) async {
      await tester.pumpWidget(_app(_StubJobs(_done(retriesLeft: 2))));
      await tester.pumpAndSettle();
      expect(find.text('포즈 바꾸기'), findsOneWidget);
      expect(find.text('다시 찍기'), findsNothing);
    });

    testWidgets('후보를 다 쓰면 다시 찍기로 돌아간다', (tester) async {
      await tester.pumpWidget(_app(_StubJobs(_done(retriesLeft: 0))));
      await tester.pumpAndSettle();
      expect(find.text('다시 찍기'), findsOneWidget);
      expect(find.text('포즈 바꾸기'), findsNothing);
    });

    testWidgets('저장 전에 누르면 먼저 묻고, 취소하면 그대로', (tester) async {
      final jobs = _StubJobs(_done());
      await tester.pumpWidget(_app(jobs));
      await tester.pumpAndSettle();
      await tester.tap(find.text('포즈 바꾸기'));
      await tester.pumpAndSettle();
      expect(find.text('다른 포즈로 바꿀까요?'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(jobs.retries, 0);
      expect(find.text('포즈 바꾸기'), findsOneWidget);
    });

    testWidgets('바꾸기를 누르면 서버에 요청하고 처리 중 화면으로 간다', (tester) async {
      final jobs = _StubJobs(_done());
      await tester.pumpWidget(_app(jobs));
      await tester.pumpAndSettle();
      await tester.tap(find.text('포즈 바꾸기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('바꾸기'));
      await tester.pumpAndSettle();
      expect(jobs.retries, 1);
      expect(find.text('처리 중 j1'), findsOneWidget);
    });

    testWidgets('요청이 거절되면 결과 화면에 남아 안내', (tester) async {
      final jobs = _StubJobs(_done())..failRetry = true;
      await tester.pumpWidget(_app(jobs));
      await tester.pumpAndSettle();
      await tester.tap(find.text('포즈 바꾸기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('바꾸기'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('다른 포즈로 바꾸지 못했어요'), findsOneWidget);
      expect(find.text('포즈 바꾸기'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('서버에서 바꾸기가 실패해 이전 사진으로 돌아오면 안내', (tester) async {
      await tester.pumpWidget(_app(_StubJobs(_done(
          retriesLeft: 1,
          error: const JobError(
              code: 'RENDER_FAILED', message: '렌더링 실패', retryable: true)))));
      await tester.pump();
      await tester.pump();
      expect(find.text('다른 포즈로 바꾸지 못했어요'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('다른 포즈로 바꾸지 못했어요'), findsNothing);
    });
  });
}
