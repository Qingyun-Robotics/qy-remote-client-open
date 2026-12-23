import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../branding.dart';

class ProductPhoto extends StatelessWidget {
  const ProductPhoto.module({super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Trim only the sides of the workshop. Keep all four antenna tips
      // and the bottom mounting tabs visible even on short landscape screens.
      return Center(
        child: AspectRatio(
          aspectRatio: box.biggest.aspectRatio
              .clamp(.95, 1882 / 836)
              .toDouble(),
          child: Image.asset(
            'assets/img/d1_module.png',
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            semanticLabel: '$d1DisplayName 黑橙双色上装模组',
          ),
        ),
      );
    },
  );
}

class PatrolDogRender extends StatelessWidget {
  const PatrolDogRender({super.key, this.formLeft});

  /// Left edge of the overlaid login card. Standalone artwork has no card.
  final double? formLeft;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth, h = box.maxHeight;
      final inset = math.min(w * .042, h * .085);
      // The robot occupies x=14–42% and y=20–86% of the 2:1 panorama.
      // Frame it in the space before the card, keeping the floor continuous.
      final available = formLeft ?? w;
      final center = formLeft == null
          ? w / 2
          : math.min(w * .278, available / 2);
      final imageHeight = math.min(
        math.min(h * 1.30, available * 1.52),
        math.max(w / 2, h * 1.22),
      );
      final imageWidth = 2 * imageHeight;
      final dx = (center - imageWidth * .281)
          .clamp(math.min(0.0, w - imageWidth), 0.0)
          .toDouble();
      return Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: dx,
            top: (h - imageHeight) * .52,
            width: imageWidth,
            height: imageHeight,
            child: Image.asset(
              'assets/img/patrol_dog_render.png',
              fit: BoxFit.cover,
              semanticLabel: '搭载黑橙双色${d1DisplayName}的巡检机器狗',
              filterQuality: FilterQuality.medium,
            ),
          ),
          if (formLeft != null)
            Positioned(
              left: inset,
              top: inset,
              width: math.min(center - inset - 8, math.min(w * .187, h * .35)),
              height: box.maxHeight * .17,
              child: const FittedBox(
                alignment: Alignment.topLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 43,
                      height: 4,
                      child: ColoredBox(color: Color(0xff08d8bd)),
                    ),
                    SizedBox(height: 15),
                    Text(
                      d1DisplayName,
                      style: TextStyle(
                        color: Color(0xfff4f7f7),
                        fontSize: 58,
                        fontWeight: FontWeight.w900,
                        height: 1.15,
                      ),
                    ),
                    SizedBox(height: 9),
                    Text(
                      '机器人超视距安防模组',
                      style: TextStyle(
                        color: Color(0xffc3cdd3),
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 3,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
