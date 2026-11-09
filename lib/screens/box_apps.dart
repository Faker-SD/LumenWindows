import 'package:flutter/material.dart';

import '../core/sources/failure.dart';
import '../core/tv_box.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'source_page.dart' show tell;

/// The box's other apps, for when Vesper is its home screen and the box's own
/// screen is out of the way. In the rail only while that setting is on.
class BoxAppsScreen extends StatefulWidget {
  const BoxAppsScreen({super.key, this.box});

  /// For tests; the app's own box otherwise.
  final TvBox? box;

  @override
  State<BoxAppsScreen> createState() => _BoxAppsScreenState();
}

class _BoxAppsScreenState extends State<BoxAppsScreen> {
  late final TvBox _box = widget.box ?? tvBox;
  List<BoxApp>? _apps;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final apps = await _box.apps();
    if (mounted) setState(() => _apps = apps);
  }

  Future<void> _open(BoxApp a) async {
    if (!await _box.open(a.package) && mounted) {
      tell(context, appWontOpenText);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final apps = _apps;
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 30),
      children: [
        Text('Apps', style: titleStyle),
        const SizedBox(height: 6),
        Text('Everything else on this box.', style: ts(15, c: Ink0.dim)),
        const SizedBox(height: 18),
        TvStart(
          child: Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              // Most boxes list their own Settings among the apps; this is for those that don't.
              if (apps != null && !apps.any((a) => a.package.endsWith('.settings')))
                _Tile(key: const Key('box-settings'), label: 'Box settings', onTap: () => _box.openBoxSettings(), child: const Icon(Icons.settings_rounded, size: 40, color: Ink0.text)),
              if (apps != null)
                for (final a in apps)
                  _Tile(
                    key: Key('box-app ${a.package}'),
                    label: a.label,
                    onTap: () => _open(a),
                    child: a.banner ? Image.memory(a.picture, fit: BoxFit.cover, gaplessPlayback: true) : Image.memory(a.picture, width: 64, height: 64, gaplessPlayback: true),
                  ),
            ],
          ),
        ),
        if (apps == null) ...[const SizedBox(height: 18), Text('Finding your apps.', style: ts(14, c: Ink0.dim))],
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.label, required this.onTap, required this.child});
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 224,
    child: Card0(
      onTap: onTap,
      pad: EdgeInsets.zero,
      radius: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            child: SizedBox(height: 126, child: ColoredBox(color: Ink0.raised, child: Center(child: child))),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 11),
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w500)),
          ),
        ],
      ),
    ),
  );
}
