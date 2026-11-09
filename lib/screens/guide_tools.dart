import 'package:flutter/material.dart';

import '../core/data/guide_data.dart';
import '../core/guide_kind.dart';
import '../ui/look.dart';
import '../ui/tv.dart';

const guideTintPref = 'guide.tint';
const guideNoEmptyPref = 'guide.no_empty';
const guideStarsFirstPref = 'guide.stars_first';

/// Minus and plus around a guide time, in steps of a quarter hour.
class ShiftKeys extends StatelessWidget {
  const ShiftKeys({super.key, required this.value, required this.onChange, this.what = ''});
  final int value;
  final ValueChanged<int> onChange;

  /// Tells a remote or screen reader which of two rows this is.
  final String what;
  @override
  Widget build(BuildContext context) => Container(
    decoration: ShapeDecoration(color: Ink0.raised, shape: squircle(10)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(tooltip: '15 minutes earlier$what', iconSize: 15, visualDensity: VisualDensity.compact, onPressed: value <= -guideShiftMost ? null : () => onChange(value - guideShiftStep), icon: const Icon(Icons.remove_rounded)),
        SizedBox(width: 62, child: Text(guideShiftLabel(value), textAlign: TextAlign.center, style: ts(13.5, c: value == 0 ? Ink0.dim : Ink0.text).copyWith(fontFeatures: tabular))),
        IconButton(tooltip: '15 minutes later$what', iconSize: 15, visualDensity: VisualDensity.compact, onPressed: value >= guideShiftMost ? null : () => onChange(value + guideShiftStep), icon: const Icon(Icons.add_rounded)),
      ],
    ),
  );
}

/// The Guide time for everything.
class GuideShiftKeys extends StatelessWidget {
  const GuideShiftKeys({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    return ShiftKeys(value: s.guideShift, onChange: s.setGuideShift);
  }
}

/// The Guide time for one channel, on top of the one for everything.
class ChannelShiftKeys extends StatelessWidget {
  const ChannelShiftKeys(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    return ShiftKeys(value: s.channelShift(id), what: ', this channel', onChange: (m) => s.setChannelShift(id, m));
  }
}

/// Sits in the Time menu, and stays open while the keys are pressed.
class GuideShiftEntry extends PopupMenuEntry<int> {
  const GuideShiftEntry({super.key});
  @override
  double get height => 44;
  @override
  bool represents(int? value) => false;
  @override
  State<GuideShiftEntry> createState() => _GuideShiftEntryState();
}

class _GuideShiftEntryState extends State<GuideShiftEntry> {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    child: Row(
      children: [
        Text('Guide time', style: ts(14)),
        const SizedBox(width: 14),
        const Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: GuideShiftKeys())),
      ],
    ),
  );
}

// A popup menu stops at 280 wide, and this grid has to stay inside it.
const _hourW = 60.0;
const _hourH = 32.0;
const _hourGap = 6.0;
const _perRow = 4;

/// Every hour of the day at once, the one on now marked.
class GuideHourGrid extends PopupMenuEntry<int> {
  const GuideHourGrid({super.key, required this.day, required this.today});
  final int day;
  final int today;
  @override
  double get height => 24 / _perRow * (_hourH + _hourGap) + 12;
  @override
  bool represents(int? value) => false;
  @override
  State<GuideHourGrid> createState() => _GuideHourGridState();
}

class _GuideHourGridState extends State<GuideHourGrid> {
  String _label(int h) => '${h % 12 == 0 ? 12 : h % 12} ${h < 12 ? 'AM' : 'PM'}';

  @override
  Widget build(BuildContext context) {
    final current = widget.day == widget.today ? DateTime.now().hour : -1;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: SizedBox(
        width: _perRow * _hourW + (_perRow - 1) * _hourGap,
        child: Wrap(
          spacing: _hourGap,
          runSpacing: _hourGap,
          children: [
            for (var h = 0; h < 24; h++)
              SizedBox(
                width: _hourW,
                height: _hourH,
                child: Card0(
                  onTap: () => Navigator.pop(context, hourOf(widget.day, h)),
                  autofocus: isTv && h == (current < 0 ? 0 : current),
                  radius: 8,
                  color: h == current ? Ink0.hover : Ink0.raised,
                  pad: EdgeInsets.zero,
                  child: Center(child: Text(_label(h), maxLines: 1, softWrap: false, style: ts(13, w: h == current ? FontWeight.w600 : FontWeight.w400))),
                ),
              ),
          ],
        ),
      ),
    );
  }

}

/// A switch in a popover. It stays open, so the next one is a press away.
class _SwitchLine extends StatelessWidget {
  const _SwitchLine(this.label, this.pref, {required this.onByDefault});
  final String label;
  final String pref;
  final bool onByDefault;
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final v = s.pref(pref);
    final on = onByDefault ? v != '0' : v == '1';
    // The whole line is the control, so a remote has one stop that names itself.
    return Card0(
      onTap: () => s.setPref(pref, on ? '0' : '1'),
      radius: 9,
      color: Colors.transparent,
      pad: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: Row(
        children: [
          Expanded(child: Text(label, style: ts(14))),
          const SizedBox(width: 18),
          ExcludeFocus(child: IgnorePointer(child: Switch(value: on, onChanged: (_) {}))),
        ],
      ),
    );
  }
}

/// A body for a popover that opens from the toolbar.
abstract class _Popover extends PopupMenuEntry<void> {
  const _Popover({super.key});
  Widget body(BuildContext context);
  @override
  bool represents(void value) => false;
  @override
  State<_Popover> createState() => _PopoverState();
}

class _PopoverState extends State<_Popover> {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
    child: SizedBox(width: 252, child: widget.body(context)),
  );
}

class GuideOptions extends _Popover {
  const GuideOptions({super.key});
  @override
  double get height => 130;
  @override
  Widget body(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Options', style: ts(15, w: FontWeight.w600)),
      const SizedBox(height: 6),
      const _SwitchLine('Hide channels without a guide', guideNoEmptyPref, onByDefault: false),
      const _SwitchLine('Starred first', guideStarsFirstPref, onByDefault: false),
    ],
  );
}

class GuideLook extends _Popover {
  const GuideLook({super.key});
  @override
  double get height => 380;
  @override
  Widget body(BuildContext context) {
    final s = context.store;
    final colorful = s.pref(guideTintPref) == 'color';
    final known = s.pref(guideKindsPref) == '1';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Style', style: ts(15, w: FontWeight.w600)),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Picker0<bool>(items: const {true: 'Colorful', false: 'Grayscale'}, value: colorful, onPick: (v) => s.setPref(guideTintPref, v ? 'color' : 'gray')),
        ),
        const SizedBox(height: 8),
        Text(
          !known
              ? 'Your guide has not listed any categories yet. Refresh your source to look again.'
              : (colorful ? 'Programmes take a tint from their category. One with no category stays plain.' : 'Programmes stay plain. Colorful gives each category its own tint.'),
          style: ts(13, c: Ink0.dim).copyWith(height: 1.35),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 5,
          children: [
            for (final e in programmeKinds.entries)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 11, height: 11, decoration: ShapeDecoration(color: colorful ? guideTints[e.key]! : Ink0.hover, shape: squircle(3))),
                  const SizedBox(width: 6),
                  Text(e.value, style: ts(12.5, c: colorful ? Ink0.dim : Ink0.faint)),
                ],
              ),
          ],
        ),
        const SizedBox(height: 8),
        const Divider(),
        const _SwitchLine('Channel numbers', 'guide.numbers', onByDefault: true),
        const _SwitchLine('Channel logos', 'guide.logos', onByDefault: true),
        const _SwitchLine('Time left', 'guide.left', onByDefault: true),
        const _SwitchLine('Mark sports', 'guide.sports', onByDefault: true),
      ],
    );
  }
}
