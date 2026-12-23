import 'dart:math' as math;

import 'package:d1_partner/src/robot.dart';
import 'package:flutter/services.dart';

const _sticks = EventChannel('cn.qyrobot.remotecontrol/sticks');

const _buttons = EventChannel('cn.qyrobot.remotecontrol/buttons');

Stream<GamepadKey?> androidGamepadKeys() =>
    _buttons.receiveBroadcastStream().map(decodeGamepadKey);

GamepadKey? decodeGamepadKey(Object? message) {
  if (message case [int time, String name, bool down]) {
    // A delayed release must still close the microphone.
    final age = DateTime.now().millisecondsSinceEpoch - time;
    if (down && (age < 0 || age > 250)) return null;
    for (final button in GamepadButton.values) {
      if (button.name == name) return (button: button, down: down);
    }
  }
  return null;
}

Stream<GamepadSample?> androidGamepad() =>
    _sticks.receiveBroadcastStream().map(decodeSticks);

/// Reject queued input after a pause. Android Y increases downwards.
GamepadSample? decodeSticks(Object? message) {
  if (message case [int time, double x, double y, double z]) {
    final age = DateTime.now().millisecondsSinceEpoch - time;
    if (age < 0 || age > 250 || !x.isFinite || !y.isFinite || !z.isFinite) {
      return null;
    }
    final left = Offset(x, -y);
    return (
      left: left / math.max(1.0, left.distance),
      turn: z.clamp(-1.0, 1.0),
    );
  }
  return null;
}
