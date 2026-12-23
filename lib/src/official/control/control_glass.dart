import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Frosted surface used by the controls over the live video feed.
class ControlGlass extends StatelessWidget {
  const ControlGlass({super.key, required this.child, this.circular = false});

  static const ink = Color(0xfff5f5f6);
  static const edge = Color(0x55ffffff);
  static final _blur = ui.ImageFilter.blur(sigmaX: 19, sigmaY: 19);
  static final _dialBlur = ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10);
  static const _radius = BorderRadius.all(Radius.circular(24));

  final Widget child;
  final bool circular;

  @override
  Widget build(BuildContext context) {
    final surface = BackdropFilter(
      filter: circular ? _dialBlur : _blur,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: circular ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: circular ? null : _radius,
          border: Border.all(color: edge),
          gradient: circular
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0x8fe6faf7),
                    Color(0x73466365),
                    Color(0x85284045),
                    Color(0x87bdd9d4),
                  ],
                  stops: [0, .34, .73, 1],
                )
              : const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xf0232326), Color(0xdd18181a)],
                ),
        ),
        child: child,
      ),
    );
    return circular
        ? ClipOval(child: surface)
        : ClipRRect(borderRadius: _radius, child: surface);
  }
}
