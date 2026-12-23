import 'dart:ui' as ui;
import 'package:flutter/material.dart';

const consoleTeal = Color(0xff008d7e);
const consoleAccent = Color(0xff04dec1);
const consoleBlack = Color(0xff111113);
const consoleHeader = Color(0xff0e0e10);
const consoleBorder = Color(0xff414144);
const consoleMuted = Color(0xffb6b6bb);
const consoleText = Color(0xfff5f5f6);

class ConsolePanel extends StatelessWidget {
  const ConsolePanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(24),
  });
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: consoleSurface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: consoleBorder),
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

const consoleSurface = Color(0xff212124);

final _consoleLabel = ThemeData.dark().textTheme.labelLarge!;
final consoleTheme = ThemeData(
  brightness: Brightness.dark,
  colorScheme: const ColorScheme.dark(
    primary: consoleAccent,
    onPrimary: Colors.black,
    surface: consoleSurface,
    surfaceContainerHighest: Color(0xff343438),
    surfaceContainer: consoleSurface,
    surfaceContainerLow: Color(0xff1b1b1e),
    onSurfaceVariant: consoleMuted,
    outlineVariant: consoleBorder,
    error: Color(0xffff948e),
    onSurface: Color(0xfffafafa),
    secondaryContainer: Color(0xff008870),
    onSecondaryContainer: Colors.white,
    outline: Colors.white24,
  ),
  scaffoldBackgroundColor: consoleBlack,
  dividerColor: consoleBorder,
  dividerTheme: const DividerThemeData(color: consoleBorder, thickness: 1),
  appBarTheme: AppBarTheme(
    backgroundColor: consoleHeader,
    foregroundColor: consoleText,
    surfaceTintColor: Colors.transparent,
    shape: const Border(bottom: BorderSide(color: Color(0xff29292b))),
    titleSpacing: 0,
    centerTitle: false,
    titleTextStyle: _consoleLabel.copyWith(
      fontSize: 20,
      fontWeight: FontWeight.w600,
      color: consoleText,
    ),
  ),
  dialogTheme: DialogThemeData(
    backgroundColor: consoleSurface,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: consoleBorder),
    ),
  ),
  bottomSheetTheme: const BottomSheetThemeData(
    backgroundColor: consoleSurface,
    surfaceTintColor: Colors.transparent,
  ),
  progressIndicatorTheme: const ProgressIndicatorThemeData(
    color: consoleAccent,
    linearTrackColor: Color(0xff434347),
  ),
  snackBarTheme: const SnackBarThemeData(
    backgroundColor: Color(0xff303034),
    contentTextStyle: TextStyle(color: consoleText),
    actionTextColor: consoleAccent,
  ),
  textSelectionTheme: const TextSelectionThemeData(
    cursorColor: consoleAccent,
    selectionColor: Color(0x5500bfad),
    selectionHandleColor: consoleAccent,
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      foregroundColor: consoleText,
      iconColor: consoleAccent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      side: const BorderSide(color: Color(0xff69696d)),
      minimumSize: const Size(64, 42),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: consoleTeal,
      foregroundColor: Colors.white,
      textStyle: _consoleLabel.copyWith(
        fontSize: 18,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  ),
  chipTheme: ChipThemeData(
    backgroundColor: const Color(0xff313134),
    selectedColor: const Color(0xff008a72),
    side: BorderSide.none,
    showCheckmark: false,
    labelStyle: _consoleLabel.copyWith(color: Colors.white, fontSize: 15),
  ),
  sliderTheme: SliderThemeData(
    showValueIndicator: ShowValueIndicator.never,
    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 11),
    trackHeight: 4,
    tickMarkShape: SliderTickMarkShape.noTickMark,
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: const Color(0x0effffff),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    disabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: consoleBorder),
    ),
    prefixIconColor: Colors.white,
    hintStyle: const TextStyle(color: Colors.white54),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Colors.white24),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: consoleAccent, width: 1.5),
    ),
  ),
);

final consoleApplyStyle = FilledButton.styleFrom(
  disabledBackgroundColor: const Color(0xff126f60),
  disabledForegroundColor: const Color(0xe6ffffff),
);

final phoneApplyStyle = consoleApplyStyle.copyWith(
  textStyle: const WidgetStatePropertyAll(
    TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
  ),
);

class ConsoleGlass extends StatelessWidget {
  const ConsoleGlass({super.key, required this.child, this.radius = 20});
  final Widget child;
  final double radius;
  @override
  Widget build(BuildContext context) {
    final corners = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: corners,
        boxShadow: const [
          BoxShadow(
            color: Color(0x55000000),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: corners,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 19, sigmaY: 19),
          child: Material(
            color: const Color(0xc21b1b1e),
            shape: RoundedRectangleBorder(
              side: const BorderSide(color: Colors.white38),
              borderRadius: corners,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class DesktopConnectionMode extends StatelessWidget {
  const DesktopConnectionMode({
    super.key,
    required this.local,
    required this.onChanged,
    this.enabled = true,
    this.compact = false,
    this.phone = false,
    this.monitorOnly = false,
    this.symbolsOnly = false,
  });
  final bool local, enabled, compact, phone, monitorOnly, symbolsOnly;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: monitorOnly
        ? (local ? '返回云端监看，不接管' : '返回局域网监看，不接管')
        : local
        ? '切换到云端'
        : '切换到局域网',
    child: FilledButton(
      key: const Key('desktop-connection-mode'),
      style: FilledButton.styleFrom(
        backgroundColor: consoleTeal,
        foregroundColor: Colors.white,
        disabledForegroundColor: Colors.white70,
        disabledBackgroundColor: consoleSurface,
        minimumSize: Size(
          symbolsOnly
              ? 48
              : compact
              ? 90
              : 112,
          phone ? 34 : 38,
        ),
        padding: EdgeInsets.symmetric(
          horizontal: phone
              ? 8
              : compact
              ? 10
              : 14,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: TextStyle(
          fontSize: phone
              ? 12
              : compact
              ? 14
              : 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      onPressed: enabled ? () => onChanged(!local) : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            local ? Icons.lan_outlined : Icons.cloud_outlined,
            size: phone ? 16 : 19,
          ),
          if (!symbolsOnly) ...[
            SizedBox(width: phone ? 5 : 7),
            Text(local ? '局域网' : '云端'),
          ],
          SizedBox(width: phone ? 5 : 8),
          Icon(Icons.swap_horiz_rounded, size: phone ? 15 : 17),
        ],
      ),
    ),
  );
}
