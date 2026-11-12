import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:window_manager/window_manager.dart' show DragToMoveArea;

import '../core/data/addon_data.dart' show AddonData;
import '../core/data/settings_data.dart';
import '../core/db.dart';
import '../ui/logo.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'add_source.dart';
import 'for_you_setup.dart' show offerForYouSetup;
import 'source_edit.dart' show showChooseGroups;
import 'source_guide.dart' show showGuideSetup;
import 'watch/watch_account.dart';

/// First run: what HomeScreen shows while there are no sources.
///
/// Saving a source makes `hasSource` true, and Home swaps this widget out at
/// that moment. So the loading step opens as its own route on top, and the flow
/// carries on no matter what Home does underneath.
class WelcomeFlow extends StatefulWidget {
  const WelcomeFlow({super.key});
  @override
  State<WelcomeFlow> createState() => _WelcomeFlowState();
}

class _WelcomeFlowState extends State<WelcomeFlow> {
  void _loading(Future<String?> import) {
    final nav = Navigator.of(context, rootNavigator: true);
    final id = context.storeOnce.sql('SELECT max(id) AS id FROM source').first['id'] as int;
    nav.push(PageRouteBuilder<void>(pageBuilder: (_, _, _) => WelcomeLoading(sourceId: id, import: import), transitionDuration: Duration.zero));
  }

  // Sign in to a Vesper account from the first screen (the owner, 2026-11-11):
  // a new TV then fetches the sources, profiles and addons the account keeps,
  // and Home takes over by itself once a source has arrived.
  void _account() {
    final nav = Navigator.of(context, rootNavigator: true);
    nav.push(
      MaterialPageRoute<void>(
        builder: (c) => Material(
          color: Ink0.solid,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Padding(padding: const EdgeInsets.fromLTRB(28, 36, 28, 0), child: WatchAccount(onBack: () => Navigator.of(c).maybePop())),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 920),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const VesperLogo(height: 40, words: false),
                  const SizedBox(height: 16),
                  Text('Welcome to Vesper', style: ts(32, w: FontWeight.w700)),
                  const SizedBox(height: 10),
                  Text('A player for the IPTV service you already have. It has no channels of its own.', style: ts(16, c: Ink0.dim)),
                  const SizedBox(height: 26),
                  const _Steps(0),
                  // Addons need no TV source, so their part is open already.
                  if (context.store.watchAddons().isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('Your addons are ready in Movies & Shows.', style: ts(15, c: Ink0.dim)),
                    const SizedBox(height: 12),
                    Action0('Go to Movies & Shows', icon: Icons.movie_outlined, onTap: () => context.go('/watch')),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 44),
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Card0(
                    pad: const EdgeInsets.all(22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Add your source', style: ts(20, w: FontWeight.w600)),
                        const SizedBox(height: 14),
                        AddSourceForm(onAdded: _loading),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(child: Text('Have a Vesper account? This device gets your sources, profiles and addons.', style: ts(14, c: Ink0.dim))),
                      const SizedBox(width: 12),
                      Action0('Sign in', icon: Icons.person_rounded, onTap: _account),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Steps extends StatelessWidget {
  const _Steps(this.at);
  final int at;
  static const _names = ['Add a source', 'Verify it', 'Load channels', 'Clean up', 'Watch'];
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < _names.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: i <= at ? context.accent.withValues(alpha: i == at ? 1 : 0.22) : Ink0.raised),
                child: i < at ? Icon(Icons.check_rounded, size: 15, color: context.accent) : Text('${i + 1}', style: ts(13, w: FontWeight.w500, c: i == at ? Ink0.bg : Ink0.faint)),
              ),
              const SizedBox(width: 12),
              Text(_names[i], style: ts(15, w: i == at ? FontWeight.w600 : FontWeight.w400, c: i <= at ? Ink0.text : Ink0.faint)),
            ],
          ),
        ),
    ],
  );
}

/// Watches the import as it lands, then offers clean-up and the way in.
class WelcomeLoading extends StatefulWidget {
  const WelcomeLoading({super.key, required this.sourceId, required this.import});
  final int sourceId;
  final Future<String?> import;
  @override
  State<WelcomeLoading> createState() => _WelcomeLoadingState();
}

class _WelcomeLoadingState extends State<WelcomeLoading> {
  bool _done = false;
  String? _error;
  final _way = FocusNode(debugLabel: 'way in');

  @override
  void dispose() {
    _way.dispose();
    super.dispose();
  }

  // Home fills in under this page as channels land, and its first button would
  // take the remote with it, to a screen nobody can see yet.
  void _keepRemote() {
    if (!isTv) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _way.context != null && !FocusScope.of(context).hasFocus) _way.requestFocus();
    });
  }

  @override
  void initState() {
    super.initState();
    widget.import.then((err) {
      if (mounted) {
        setState(() {
          _done = true;
          _error = err;
        });
      }
    });
  }

  // The first source is in: the For You setup comes next, once.
  void _leave(String path) {
    final router = GoRouter.maybeOf(context);
    final root = Navigator.of(context, rootNavigator: true).context;
    Navigator.of(context).pop();
    router?.go(path);
    offerForYouSetup(root);
  }

  Future<void> _startAgain() async {
    final s = context.storeOnce;
    final nav = Navigator.of(context);
    await s.forgetSource(widget.sourceId);
    nav.pop();
  }

  Widget _row(String label, String value, {required bool ready, required bool busy}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        SizedBox.square(
          dimension: 20,
          child: ready ? const Icon(Icons.check_circle_rounded, size: 20, color: Ink0.good) : (busy ? CircularProgressIndicator(strokeWidth: 2, color: context.accent) : const Icon(Icons.circle_outlined, size: 20, color: Ink0.faint)),
        ),
        const SizedBox(width: 12),
        Text(label, style: ts(16, w: FontWeight.w600)),
        const Spacer(),
        Text(value, style: ts(16, c: Ink0.dim)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final counts = s.libraryCounts();
    final channels = counts['live'] ?? 0;
    final movies = counts['movie'] ?? 0;
    final series = counts['series'] ?? 0;
    final stage = s.stage ?? '';
    final inGuide = stage.contains('guide');
    final usable = channels > 0;
    final failed = _done && !usable;
    final Row0 title = s.sourceRow(widget.sourceId) ?? {'name': 'your source'};
    if (usable) _keepRemote();
    return Scaffold(
      body: Column(
        children: [
          SizedBox(height: 34, child: isTv ? null : const DragToMoveArea(child: SizedBox.expand())),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(28),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 920),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 4,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(usable ? 'Channels are arriving' : 'Connected', style: ts(32, w: FontWeight.w700)),
                            const SizedBox(height: 10),
                            Text(usable ? 'You can start now. The rest keeps loading in the background.' : 'Loading from ${title['name']}.', style: ts(16, c: Ink0.dim)),
                            const SizedBox(height: 26),
                            _Steps(_done ? 3 : 2),
                          ],
                        ),
                      ),
                      const SizedBox(width: 44),
                      Expanded(
                        flex: 5,
                        child: Card0(
                          pad: const EdgeInsets.all(22),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _row('Channels', '$channels', ready: usable, busy: !_done),
                              _row('Movies', '$movies', ready: _done || inGuide, busy: !_done && usable),
                              _row('Series', '$series', ready: _done || inGuide, busy: !_done && usable),
                              _row('Guide', inGuide && s.stageCount > 0 ? '${s.stageCount}' : '', ready: _done, busy: inGuide),
                              if (_error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(usable ? 'Your channels are ready, but not everything loaded. ${plainErrorText(_error)}' : plainErrorText(_error), style: ts(14.5, c: Ink0.live))),
                              if (failed && _error == null) Text('That source has no channels in it.', style: ts(14.5, c: Ink0.live)),
                              const SizedBox(height: 16),
                              if (failed)
                                Action0('Try another source', main: true, start: true, onTap: _startAgain)
                              else if (usable)
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 10,
                                  children: [
                                    Action0('Start watching', main: true, start: true, focusNode: _way, icon: Icons.play_arrow_rounded, onTap: () => _leave('/home')),
                                    Action0('Choose groups', icon: Icons.checklist_rounded, onTap: () => showChooseGroups(context, widget.sourceId)),
                                    Action0('Set up the guide', icon: Icons.view_timeline_rounded, onTap: () => showGuideSetup(context, widget.sourceId, review: false)),
                                    Action0('Clean up channels', icon: Icons.cleaning_services_rounded, onTap: () => _leave('/live')),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
