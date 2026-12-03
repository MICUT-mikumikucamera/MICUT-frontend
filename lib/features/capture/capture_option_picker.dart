import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/colors.dart';
import '../../core/widgets/micut_icon.dart';

class CaptureOption {
  const CaptureOption({required this.asset, required this.label});
  final String asset, label;
}

class CaptureOptionGroup {
  const CaptureOptionGroup(
      {required this.id,
      required this.tooltip,
      required this.selectedIndex,
      required this.enabled,
      required this.options,
      required this.onSelected});
  final String id, tooltip;
  final int selectedIndex;
  final bool enabled;
  final List<CaptureOption> options;
  final ValueChanged<int> onSelected;
}

/// Fixed camera controls with an anchored option row.
class CaptureOptionsRail extends StatefulWidget {
  const CaptureOptionsRail({super.key, required this.groups});
  final List<CaptureOptionGroup> groups;
  @override
  State<CaptureOptionsRail> createState() => _CaptureOptionsRailState();
}

class _CaptureOptionsRailState extends State<CaptureOptionsRail> {
  int? _active;
  final _focus = FocusNode();

  @override
  void didUpdateWidget(CaptureOptionsRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_active != null && !widget.groups[_active!].enabled) _active = null;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _close() => setState(() => _active = null);

  @override
  Widget build(BuildContext context) {
    final active = _active;
    final group = active == null ? null : widget.groups[active];
    return PopScope(
      canPop: active == null,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _close();
      },
      child: Focus(
          focusNode: _focus,
          onKeyEvent: (_, event) {
            if (active != null &&
                event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.escape) {
              _close();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Stack(children: [
            if (active != null)
              Positioned.fill(
                  child: GestureDetector(
                      key: const ValueKey('capture-options-dismiss'),
                      behavior: HitTestBehavior.opaque,
                      onTap: _close)),
            Align(
                alignment: Alignment.topCenter,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  ColoredBox(
                      color: MiCutColors.black,
                      child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            for (var i = 0; i < widget.groups.length; i++)
                              _button(
                                  key: ValueKey(
                                      'trigger-${widget.groups[i].id}'),
                                  option: widget.groups[i]
                                      .options[widget.groups[i].selectedIndex],
                                  label: widget.groups[i].tooltip,
                                  selected: active == i,
                                  onTap: widget.groups[i].enabled
                                      ? () {
                                          setState(() =>
                                              _active = active == i ? null : i);
                                          _focus.requestFocus();
                                        }
                                      : null),
                          ])),
                  if (group != null)
                    Material(
                        key: const ValueKey('capture-options-background'),
                        color: const Color(0xE609090B),
                        borderRadius: BorderRadius.circular(12),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          for (var i = 0; i < group.options.length; i++)
                            _button(
                                key: ValueKey('option-${group.id}-$i'),
                                option: group.options[i],
                                label: group.options[i].label,
                                selected: group.selectedIndex == i,
                                onTap: group.enabled
                                    ? () {
                                        _close();
                                        group.onSelected(i);
                                      }
                                    : null),
                        ])),
                ])),
          ])),
    );
  }

  Widget _button(
          {required Key key,
          required CaptureOption option,
          required String label,
          required bool selected,
          VoidCallback? onTap}) =>
      Semantics(
          selected: selected,
          child: IconButton(
              key: key,
              tooltip: label,
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              padding: EdgeInsets.zero,
              onPressed: onTap,
              icon: MiCutIcon.asset(option.asset,
                  size: 24,
                  color: onTap == null
                      ? MiCutColors.gray500
                      : selected
                          ? MiCutColors.cyan200
                          : MiCutColors.textInverse)));
}
