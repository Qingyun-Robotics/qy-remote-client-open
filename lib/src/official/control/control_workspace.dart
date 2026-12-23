import 'package:flutter/material.dart';
import '../desktop_style.dart';

class ControlWorkspace extends StatelessWidget {
  const ControlWorkspace({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.preview,
  });

  static const background = consoleBlack;
  static const surface = consoleSurface;
  static const surfaceActive = Color(0xff104e47);
  static const surfaceMuted = Color(0xff2d2d30);
  static const text = consoleText;
  static const textMuted = consoleMuted;
  static const border = consoleBorder;
  static const accent = consoleAccent;
  static const danger = Color(0xffff908a);
  static const radius = 12.0;

  final String title;
  final Widget child;
  final Widget? preview;
  final List<Widget> actions;

  static Future<void> open(BuildContext context, WidgetBuilder builder) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/control/workspace'),
          builder: builder,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: consoleTheme,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: consoleHeader,
          foregroundColor: text,
          surfaceTintColor: Colors.transparent,
          shape: const Border(bottom: BorderSide(color: border)),
          centerTitle: false,
          toolbarHeight: 48,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: '关闭',
            onPressed: () => Navigator.maybePop(context),
          ),
          title: Text(
            title,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
          ),
          actions: actions,
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: preview == null
                  ? SizedBox.expand(child: child)
                  : LayoutBuilder(
                      builder: (context, box) {
                        final split =
                            box.maxWidth >= 590 &&
                            box.maxWidth > box.maxHeight * .95;
                        final frame = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              '遥控画面',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Expanded(
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: AspectRatio(
                                  aspectRatio: 16 / 9,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: ColoredBox(
                                      color: const Color(0xff182624),
                                      child: preview!,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                        if (split) {
                          return Row(
                            children: [
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    16,
                                    6,
                                    16,
                                  ),
                                  child: frame,
                                ),
                              ),
                              Expanded(child: child),
                            ],
                          );
                        }
                        return Column(
                          children: [
                            if (box.maxHeight > 340)
                              SizedBox(
                                height: (box.maxHeight * .35)
                                    .clamp(128.0, 300.0)
                                    .toDouble(),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    10,
                                    16,
                                    0,
                                  ),
                                  child: frame,
                                ),
                              ),
                            Expanded(child: child),
                          ],
                        );
                      },
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
