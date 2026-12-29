import 'dart:ui' as ui;
import 'package:flutter/material.dart';

const activeLinkBackground = Color(0xff115031);
const onlineLinkColor = Color(0xff60ec9a);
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
    required this.onPressed,
    this.enabled = true,
    this.compact = false,
    this.phone = false,
    this.monitorOnly = false,
    this.symbolsOnly = false,
    this.peerVideo = false,
  });
  final bool local,
      enabled,
      compact,
      phone,
      monitorOnly,
      symbolsOnly,
      peerVideo;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: peerVideo && !local
        ? '视频 P2P 直连 · 控制走云端'
        : monitorOnly
        ? (local ? '返回云端监看，不接管' : '返回局域网监看，不接管')
        : local
        ? '连接模式 · 局域网'
        : '连接模式 · 云端',
    child: FilledButton(
      key: const Key('desktop-connection-mode'),
      style: FilledButton.styleFrom(
        backgroundColor: activeLinkBackground,
        foregroundColor: onlineLinkColor,
        disabledForegroundColor: Colors.white70,
        disabledBackgroundColor: consoleSurface,
        minimumSize: Size(
          symbolsOnly
              ? 48
              : compact
              ? 90
              : 112,
          symbolsOnly
              ? 40
              : phone
              ? 34
              : 38,
        ),
        padding: EdgeInsets.symmetric(
          horizontal: phone
              ? 8
              : compact
              ? 10
              : 14,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(symbolsOnly ? 8 : 10),
        ),
        textStyle: TextStyle(
          fontSize: phone
              ? 12
              : compact
              ? 14
              : 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      onPressed: enabled ? onPressed : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (peerVideo && !local && symbolsOnly)
            const Text(
              'P2P',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            )
          else
            Icon(
              local
                  ? Icons.lan_outlined
                  : peerVideo
                  ? Icons.swap_horiz_rounded
                  : Icons.cloud_outlined,
              size: phone ? 16 : 19,
            ),
          if (!symbolsOnly) ...[
            SizedBox(width: phone ? 5 : 7),
            Text(
              local
                  ? '局域网'
                  : peerVideo
                  ? 'P2P'
                  : '云端',
            ),
          ],
          SizedBox(width: phone ? 5 : 8),
          Icon(Icons.expand_more_rounded, size: phone ? 17 : 19),
        ],
      ),
    ),
  );
}

enum ConnectionChoice { peer, cloud, lan }

/// Shared by the live video overlay and the disconnected device page.
class ConnectionModePicker extends StatelessWidget {
  const ConnectionModePicker({
    super.key,
    required this.local,
    required this.onSelect,
    required this.onClose,
    this.monitorOnly = false,
    this.peerAuto,
    this.videoRoute,
  });

  final bool local, monitorOnly;
  final bool? peerAuto;
  final String? videoRoute;
  final ValueChanged<ConnectionChoice> onSelect;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final choice = local
        ? ConnectionChoice.lan
        : peerAuto == true
        ? ConnectionChoice.peer
        : ConnectionChoice.cloud;
    final actual = switch (videoRoute) {
      'peerDirect' => 'P2P 直连',
      'cloudRelay' => '云端',
      'lanDirect' => '局域网',
      _ => null,
    };
    Widget option(ConnectionChoice mode, String label, IconData icon) {
      final selected = mode == choice;
      final enabled = mode != ConnectionChoice.peer || peerAuto != null;
      return Expanded(
        child: Semantics(
          selected: selected,
          child: FilledButton(
            key: Key('mode-${mode.name}'),
            onPressed: !enabled
                ? null
                : selected &&
                      (mode != ConnectionChoice.peer ||
                          videoRoute == 'peerDirect')
                ? onClose
                : () => onSelect(mode),
            style: FilledButton.styleFrom(
              backgroundColor: selected ? activeLinkBackground : consoleBorder,
              foregroundColor: selected ? onlineLinkColor : Colors.white,
              disabledForegroundColor: Colors.white38,
              disabledBackgroundColor: consoleBorder,
              minimumSize: const Size(0, 52),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 20),
                  const SizedBox(width: 7),
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (selected) ...[
                    const SizedBox(width: 6),
                    const Icon(Icons.check_rounded, size: 18),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 444),
          child: ConsolePanel(
            key: const Key('mode-picker'),
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '连接模式',
                          style: TextStyle(
                            fontSize: 17,
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭连接模式',
                        onPressed: onClose,
                        color: consoleMuted,
                        icon: const Icon(Icons.close_rounded, size: 21),
                      ),
                    ],
                  ),
                  if (monitorOnly)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        '仅切换监看，不接管设备',
                        style: TextStyle(color: consoleMuted, fontSize: 14),
                      ),
                    ),
                  if (actual != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        '当前视频 · $actual',
                        key: const Key('mode-actual'),
                        style: const TextStyle(
                          color: onlineLinkColor,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      option(
                        ConnectionChoice.peer,
                        'P2P',
                        Icons.swap_horiz_rounded,
                      ),
                      const SizedBox(width: 8),
                      option(
                        ConnectionChoice.cloud,
                        '云端',
                        Icons.cloud_outlined,
                      ),
                      const SizedBox(width: 8),
                      option(ConnectionChoice.lan, '局域网', Icons.lan_outlined),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    peerAuto == null
                        ? '该设备暂不支持 P2P'
                        : local
                        ? '当前优先使用局域网'
                        : peerAuto!
                        ? '自动优先 P2P，直连不可用时使用云端'
                        : '已固定云端，选择 P2P 恢复自动切换',
                    style: const TextStyle(color: consoleMuted, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
