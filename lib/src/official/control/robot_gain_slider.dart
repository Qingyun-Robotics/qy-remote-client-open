import 'package:flutter/material.dart';
import 'control_glass.dart';
import 'control_workspace.dart';

/// 拖动期间只更新预览值。每次松手向 SDK 提交一次。
class RobotGainSlider extends StatefulWidget {
  const RobotGainSlider({
    super.key,
    required this.label,
    required this.confirmed,
    required this.onApply,
    this.status,
  });
  final String label;
  final double? confirmed;
  final ValueChanged<double>? onApply;
  final String? status;
  @override
  State<RobotGainSlider> createState() => _RobotGainSliderState();
}

class _RobotGainSliderState extends State<RobotGainSlider> {
  double? _preview;
  @override
  void didUpdateWidget(RobotGainSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onApply == null) _preview = null;
  }

  @override
  Widget build(BuildContext context) {
    final value = _preview ?? widget.confirmed ?? 0.0;
    const ink = ControlGlass.ink;
    const accent = ControlWorkspace.accent;
    final status = _preview != null
        ? '目标 ${value.round()}%'
        : widget.status ??
              (widget.confirmed == null ? '上装未确认' : '当前 ${value.round()}%');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.label,
                style: TextStyle(
                  color: ink,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            SizedBox(width: 8),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: ink.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                status,
                style: TextStyle(
                  color: accent,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 3,
            activeTrackColor: accent.withValues(alpha: 0.8),
            inactiveTrackColor: ink.withValues(alpha: 0.17),
            thumbColor: accent,
            overlayColor: accent.withValues(alpha: 0.15),
          ),
          child: Slider(
            value: value,
            min: 0,
            max: 100,
            divisions: 100,
            semanticFormatterCallback: (candidate) =>
                candidate == value ? status : '目标 ${candidate.round()}%',
            onChanged: widget.onApply == null
                ? null
                : (next) => setState(() => _preview = next),
            onChangeEnd: (next) {
              setState(() => _preview = null);
              widget.onApply?.call(next);
            },
          ),
        ),
      ],
    );
  }
}
