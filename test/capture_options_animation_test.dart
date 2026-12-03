import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micut/features/capture/capture_option_picker.dart';

void main() {
  testWidgets('options apply immediately without moving the fixed controls',
      (tester) async {
    final selected = <int>[];
    await tester.pumpWidget(_picker(selected));
    final trigger = find.byKey(const ValueKey('trigger-ratio'));
    final position = tester.getCenter(trigger);
    await tester.tap(trigger);
    await tester.pump();
    expect(tester.getCenter(trigger), position);
    await tester.tap(find.byKey(const ValueKey('option-ratio-1')));
    expect(selected, [1]);
    await tester.pump();
    expect(
        find.byKey(const ValueKey('capture-options-background')), findsNothing);
    expect(tester.getCenter(trigger), position);
  });

  testWidgets('outside tap and back dismiss options without selecting',
      (tester) async {
    final selected = <int>[];
    await tester.pumpWidget(_picker(selected));
    final trigger = find.byKey(const ValueKey('trigger-ratio'));
    await tester.tap(trigger);
    await tester.pump();
    await tester.tapAt(const Offset(300, 300));
    await tester.pump();
    expect(
        find.byKey(const ValueKey('capture-options-background')), findsNothing);
    await tester.tap(trigger);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(
        find.byKey(const ValueKey('capture-options-background')), findsNothing);
    expect(selected, isEmpty);
  });

  testWidgets('reduced motion and keyboard dismiss remain usable',
      (tester) async {
    final selected = <int>[];
    await tester.pumpWidget(_picker(selected, disableAnimations: true));
    await tester.tap(find.byKey(const ValueKey('trigger-ratio')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(
        find.byKey(const ValueKey('capture-options-background')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('trigger-timer')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('option-timer-3')));
    expect(selected, [3]);
    expect(tester.takeException(), isNull);
  });
}

Widget _picker(List<int> selected, {bool disableAnimations = false}) =>
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(320, 720),
          disableAnimations: disableAnimations,
        ),
        child: Scaffold(
          body: CaptureOptionsRail(groups: [
            CaptureOptionGroup(
              id: 'flash',
              tooltip: '플래시 끄기',
              selectedIndex: 0,
              enabled: true,
              options: const [
                CaptureOption(asset: 'flash-off', label: '끄기'),
                CaptureOption(asset: 'flash-on', label: '켜기'),
                CaptureOption(asset: 'flash-auto', label: '자동'),
              ],
              onSelected: selected.add,
            ),
            CaptureOptionGroup(
              id: 'timer',
              tooltip: '타이머 끄기',
              selectedIndex: 0,
              enabled: true,
              options: const [
                CaptureOption(asset: 'timer-0', label: '끄기'),
                CaptureOption(asset: 'timer-3', label: '3초'),
                CaptureOption(asset: 'timer-5', label: '5초'),
                CaptureOption(asset: 'timer-7', label: '7초'),
              ],
              onSelected: selected.add,
            ),
            CaptureOptionGroup(
              id: 'ratio',
              tooltip: '사진 비율 4:3',
              selectedIndex: 0,
              enabled: true,
              options: const [
                CaptureOption(asset: 'ratio-portrait', label: '4:3'),
                CaptureOption(asset: 'ratio-square', label: '1:1'),
                CaptureOption(asset: 'ratio-tall', label: '16:9'),
              ],
              onSelected: selected.add,
            ),
          ]),
        ),
      ),
    );
