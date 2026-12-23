import 'package:flutter/material.dart';

/// Secondary actions keep their native Tab order and Enter handling. A cue
/// follows focus without moving adjacent controls or adding another tab stop.
extension KeyboardActionHint on Widget {
  Widget withEnterHint(bool desktop) {
    if (!desktop) return this;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      child: Builder(
        builder: (context) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: this),
            const SizedBox(width: 3),
            Visibility.maintain(
              visible: Focus.of(context).hasFocus,
              child: const KeyHint('Enter'),
            ),
          ],
        ),
      ),
    );
  }
}

/// A visual shortcut on the owning control, never a second tap or focus target.
class KeyHint extends StatelessWidget {
  const KeyHint(
    this.label, {
    super.key,
    this.color,
    this.backgroundColor,
    this.compact = false,
  });

  final String label;
  final bool compact;
  final Color? color;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final symbol = const {'⇧', '⌥', '↵', '↑', '↓', '←', '→'}.contains(label);
    return ExcludeSemantics(
      child: Container(
        constraints: BoxConstraints(
          minWidth: compact
              ? 18
              : dark
              ? 26
              : 20,
        ),
        height: compact
            ? 18
            : dark
            ? 27
            : 20,
        padding: EdgeInsets.symmetric(horizontal: compact ? 2 : 4),
        decoration: BoxDecoration(
          color:
              backgroundColor ??
              (dark ? const Color(0xcf343436) : const Color(0xf3274046)),
          borderRadius: BorderRadius.circular(compact && !symbol ? 10 : 5),
          border: Border.all(color: const Color(0x66ffffff), width: .75),
          boxShadow: const [
            BoxShadow(color: Color(0x33101d20), offset: Offset(0, 1)),
          ],
        ),
        child: Center(
          widthFactor: 1,
          child: Text(
            label,
            maxLines: 1,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              color: color ?? const Color(0xfff8fffc),
              fontSize: compact
                  ? 12
                  : dark
                  ? 15
                  : symbol
                  ? 14
                  : 11.5,
              fontWeight: FontWeight.w700,
              height: 1,
              letterSpacing: 0,
            ),
          ),
        ),
      ),
    );
  }
}
