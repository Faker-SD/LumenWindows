import 'package:flutter/material.dart';

import '../core/sources/failure.dart';
import '../core/tv_box.dart';
import '../ui/look.dart';
import 'source_page.dart' show SettingLine, tell;

/// "Start Vesper with the TV" and "Use Vesper as the home screen", for a TV.
/// They act on an Android box. Elsewhere, such as a PC in TV mode, they show
/// what they are but can't be turned on.
class BoxSettings extends StatefulWidget {
  const BoxSettings({super.key, this.box});

  /// For tests; the app's own box otherwise.
  final TvBox? box;

  @override
  State<BoxSettings> createState() => _BoxSettingsState();
}

class _BoxSettingsState extends State<BoxSettings> {
  late final TvBox _box = widget.box ?? tvBox;
  late final AppLifecycleListener _back;

  @override
  void initState() {
    super.initState();
    _box.state.addListener(_changed);
    // Coming back from the box's own settings, what it allows may have changed.
    _back = AppLifecycleListener(onResume: _box.refresh);
    _box.refresh();
  }

  @override
  void dispose() {
    _back.dispose();
    _box.state.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _allow() async {
    if (!await _box.askToOpenItself() && mounted) tell(context, noOverlayScreenText);
  }

  Future<void> _chooseHome() async {
    if (!await _box.askForHome() && mounted) tell(context, noHomeScreenText);
  }

  String _startNote(BoxState? b) {
    if (b == null) return 'Opens Vesper when the TV turns on. Works on an Android TV box.';
    if (!b.startWithTv) return 'Opens Vesper when the box starts or the TV wakes from sleep, in place of the box\'s own home screen.';
    if (!b.canOpenItself) return 'One more step: let Vesper open over other apps, so it can come up by itself.';
    return 'Vesper opens when the box starts or the TV wakes from sleep.';
  }

  String _homeNote(BoxState? b) {
    if (b == null) return 'Lets the Home button bring you to Vesper. Works on an Android TV box.';
    if (!b.home) return 'Lets the Home button bring you to Vesper. An Apps page joins the menu, so your other apps are still a press away.';
    return switch (b.homeGoes) {
      HomeGoes.vesper => 'The Home button opens Vesper. Your other apps are on the Apps page.',
      HomeGoes.ask => 'Press Home and pick Vesper, then Always.',
      HomeGoes.box => switch (b.kind) {
        BoxKind.fire => 'Fire TV keeps the Home button for its own screen, and Amazon does not let apps change that. Start Vesper with the TV may still help.',
        BoxKind.googleTv || BoxKind.androidTv => 'This box keeps the Home button for its own screen. To change that, install Button Mapper from the box\'s Play Store and set the Home button to open Vesper.',
        BoxKind.other => 'This box keeps the Home button for its own screen. Its settings may let you choose Vesper instead.',
      },
    };
  }

  @override
  Widget build(BuildContext context) {
    final b = _box.state.value;
    final able = b != null;
    final needsLeave = b != null && b.startWithTv && !b.canOpenItself;
    final canChoose = b != null && b.home && (b.homeGoes == HomeGoes.ask || (b.homeGoes == HomeGoes.box && b.kind == BoxKind.other));
    return Group0(

      children: [
        SettingLine(
          'Start Vesper with the TV',
          note: _startNote(b),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (needsLeave) ...[Action0('Allow', main: true, onTap: _allow), const SizedBox(width: 12)],
              Switch(key: const Key('box-start'), value: b?.startWithTv ?? false, onChanged: able ? (v) => _box.setStartWithTv(v) : null),
            ],
          ),
        ),
        SettingLine(
          'Use Vesper as the home screen',
          note: _homeNote(b),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (canChoose) ...[Action0('Choose', onTap: _chooseHome), const SizedBox(width: 12)],
              Switch(key: const Key('box-home'), value: b?.home ?? false, onChanged: able ? (v) => _box.setHome(v) : null),
            ],
          ),
        ),
      ],
    );
  }
}
