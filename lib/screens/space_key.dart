import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Space pauses and plays again in a player on a PC, wherever the focus sits (the owner, 2026-12-03):
/// a button clicked last no longer takes Space for itself. Typing in a box keeps its spaces.
class SpaceKey {
  SpaceKey(this.toggle, this.player);
  final VoidCallback toggle;
  /// The player's own key node: with the focus in it, the player's keys take Space themselves, and this one
  /// would pause it a second time (the owner, 2026-12-23: Space did nothing, paused and played at once).
  final FocusNode player;

  bool _on(KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.space) return false;
    final f = FocusManager.instance.primaryFocus;
    if (f != null && (f == player || f.ancestors.contains(player))) return false;
    final ctx = f?.context;
    // a box being typed in keeps its spaces; one left focused on the page under the player doesn't (the owner,
    // 2026-12-23: Space did nothing in a film, a search box behind it had kept the keyboard)
    final typing = ctx != null && (ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null);
    if (typing && (ModalRoute.of(ctx)?.isCurrent ?? true)) return false;
    toggle();
    return true;
  }

  void start() => HardwareKeyboard.instance.addHandler(_on);
  void stop() => HardwareKeyboard.instance.removeHandler(_on);
}
