import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/sources/failure.dart' show notHeardText;
import '../core/voice.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'source_page.dart' show tell;

const _pause = Duration(milliseconds: 160);

/// Goes to the search that covers everything, carrying the words across.
void searchEverything(BuildContext context, String text) => context.go('/search?q=${Uri.encodeQueryComponent(text)}');

/// The button a page offers when its own search finds nothing, or runs out.
class SearchEverything extends StatelessWidget {
  const SearchEverything(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Action0('Search everything', icon: Icons.search_rounded, onTap: () => searchEverything(context, text));
}

/// The search box in a page's header. It follows the words once typing pauses,
/// so every key stays instant. A TV gets a mic beside it, where typing is slow.
class PageSearch extends StatefulWidget {
  const PageSearch({super.key, required this.hint, required this.controller, this.onSearch, this.onSubmit});
  final String hint;

  /// The page's own, so it can clear the box from Back.
  final TextEditingController controller;
  final ValueChanged<String>? onSearch;
  final ValueChanged<String>? onSubmit;
  @override
  State<PageSearch> createState() => _PageSearchState();
}

class _PageSearchState extends State<PageSearch> {
  Timer? _typing;
  bool _listening = false;

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  void _typed(String text) {
    _typing?.cancel();
    _typing = Timer(_pause, () {
      if (mounted) widget.onSearch?.call(text.trim());
    });
  }

  void _clear() {
    _typing?.cancel();
    widget.controller.clear();
    widget.onSearch?.call('');
  }

  Future<void> _speak() async {
    if (_listening) return;
    setState(() => _listening = true);
    try {
      final said = await voice.listen();
      if (!mounted) return;
      if (said == null) return tell(context, notHeardText);
      widget.controller.text = said;
      widget.onSearch?.call(said.trim());
      widget.onSubmit?.call(said.trim());
    } on VoiceFailure catch (e) {
      if (mounted) tell(context, e.message);
    } finally {
      if (mounted) setState(() => _listening = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: voice.able, builder: (_, _) => Row(
    children: [
      if (isTv && voice.able.value) ...[
        Card0(
          onTap: _speak,
          radius: 18,
          pad: const EdgeInsets.all(9),
          child: Icon(Icons.mic_rounded, size: 18, color: _listening ? context.accent : Ink0.text),
        ),
        const SizedBox(width: 8),
      ],
      Expanded(
        child: TvField(
          child: ListenableBuilder(
            listenable: widget.controller,
            builder: (_, _) => TextField(
              controller: widget.controller,
              onChanged: _typed,
              onSubmitted: (t) => widget.onSubmit?.call(t.trim()),
              style: ts(14),
              decoration: InputDecoration(
                isDense: true,
                hintText: widget.hint,
                prefixIcon: const Icon(Icons.search_rounded, size: 17),
                prefixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 32),
                suffixIcon: widget.controller.text.isEmpty || isTv ? null : IconButton(tooltip: 'Clear', iconSize: 15, visualDensity: VisualDensity.compact, onPressed: _clear, icon: const Icon(Icons.close_rounded)),
                suffixIconConstraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              ),
            ),
          ),
        ),
      ),
    ],
  ));
}
