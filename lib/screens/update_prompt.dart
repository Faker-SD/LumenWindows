import 'dart:io';

import 'package:flutter/material.dart';

import '../core/updates.dart';
import '../ui/logo.dart';
import '../ui/look.dart';
import '../ui/tv.dart';

// On a TV the line stays this wide. On a PC it runs across the top of the page.
const _tvStripWidth = 560.0;

/// A slim line that drops down from the top when an update is out, over any
/// screen, the player included. It takes nothing from what is on screen: on a
/// TV, a long press of OK reaches it, as it does a note. Update now installs
/// it there and then; the ✕ puts it away until Vesper next opens.
class UpdateStrip extends StatelessWidget {
  const UpdateStrip({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([updateAvailable, updateDismissed, updateRun]),
    builder: (context, _) {
      final u = updateAvailable.value;
      // Put away, it stays away, unless an update is already on its way or the person checks again.
      if (u == null || (updateDismissed.value == u.version && !updateRun.busy)) return const SizedBox.shrink();
      return TweenAnimationBuilder<double>(
        key: ValueKey(u.version),
        tween: Tween(begin: 0, end: 1),
        duration: motion(context, glide),
        curve: ease,
        // Drops down from above the window's top edge.
        builder: (_, t, c) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, -44 * (1 - t)), child: c)),
        child: UpdateLine(update: u, onHide: () => updateDismissed.value = u.version),
      );
    },
  );
}

/// Check for updates, for when the line has not appeared on its own. If there
/// is one, the same line drops down at the top. Otherwise it says why not.
class CheckForUpdates extends StatefulWidget {
  const CheckForUpdates({super.key, this.main = false, this.onResult});
  final bool main;

  /// What the check found, in words, for whoever shows it. A short message
  /// at the bottom of the screen when nobody asks.
  final ValueChanged<String>? onResult;
  @override
  State<CheckForUpdates> createState() => _CheckForUpdatesState();
}

class _CheckForUpdatesState extends State<CheckForUpdates> {
  var _looking = false;

  Future<void> _look() async {
    setState(() => _looking = true);
    final u = await checkForUpdateNow();
    if (!mounted) return;
    setState(() => _looking = false);
    final said = u != null
        ? 'Vesper ${u.version} is ready. It is at the top of the screen.'
        : updateFeed.isEmpty
        ? 'This copy of Vesper does not update by itself. A new version comes as a new build.'
        : lastCheckReached
        ? 'Vesper $runningVersion is the newest version.'
        : 'The update page could not be reached. Check the internet connection and try again.';
    if (widget.onResult != null) return widget.onResult!(said);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(said)));
  }

  @override
  Widget build(BuildContext context) => Action0(_looking ? 'Checking' : 'Check for updates', main: widget.main, icon: Icons.system_update_rounded, onTap: _looking ? null : _look);
}

/// The line itself: what is happening, and the one key that does something.
class UpdateLine extends StatelessWidget {
  const UpdateLine({super.key, required this.update, required this.onHide, this.into});
  final Update update;
  final VoidCallback onHide;

  /// Where the download goes. The system's temporary folder unless a test says.
  final Directory? into;

  String _says(UpdateStage stage) {
    final v = update.version;
    if (!update.installable) return 'Vesper $v is out. Update this TV from a computer.';
    return switch (stage) {
      UpdateStage.ready => 'Vesper $v is ready',
      UpdateStage.downloading => updateRun.done == null ? 'Downloading Vesper $v' : 'Downloading Vesper $v, ${(updateRun.done! * 100).round()}%',
      UpdateStage.installing => Platform.isWindows ? 'Installing. Vesper closes and opens again.' : 'Installing Vesper $v',
      UpdateStage.confirm => 'Confirm the update on the screen that opened',
      UpdateStage.allow => 'Allow Vesper to install apps, then press Update now again',
      UpdateStage.failed => updateRun.problem ?? 'The update did not finish.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final stage = updateRun.stage;
    final busy = updateRun.busy;
    final go = update.installable && !busy;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: isTv ? _tvStripWidth : double.infinity),
      child: Material(
        type: MaterialType.transparency,
        child: Glass0(
          radius: 22,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 7, 7, 7),
                child: Row(
                  children: [
                    const VesperLogo(height: 20, words: false),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _says(stage),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(14, w: FontWeight.w500, c: stage == UpdateStage.failed ? Ink0.live : Ink0.text),
                      ),
                    ),
                    if (isTv && go) Padding(padding: const EdgeInsets.only(left: 8), child: Text('Hold OK', style: ts(12.5, c: Ink0.faint))),
                    if (go)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Card0(
                          onTap: () => updateRun.start(update, into: into),
                          radius: 15,
                          color: context.accent,
                          hoverColor: context.accent,
                          pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
                          child: Text(stage == UpdateStage.failed ? 'Try again' : 'Update now', style: ts(13.5, w: FontWeight.w600, c: onAccent(context.accent))),
                        ),
                      ),
                    if (!busy)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Card0(
                          onTap: onHide,
                          radius: 15,
                          color: Colors.transparent,
                          hoverColor: Ink0.text.withValues(alpha: 0.12),
                          pad: const EdgeInsets.all(6),
                          child: const Icon(Icons.close_rounded, size: 16, color: Ink0.dim, semanticLabel: 'Not now'),
                        ),
                      ),
                  ],
                ),
              ),
              // How far the download has come, along the bottom edge.
              if (busy)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 2,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(value: updateRun.done, minHeight: 2.5, color: context.accent, backgroundColor: Colors.transparent),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
