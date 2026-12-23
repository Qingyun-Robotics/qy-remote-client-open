import 'package:d1_partner/src/robot.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:d1_partner/src/gamepad.dart';

void main() {
  test('按键只接受新的按下事件，延迟松键仍然有效', () {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final button in GamepadButton.values) {
      expect(decodeGamepadKey([now, button.name, true]), (
        button: button,
        down: true,
      ));
      expect(decodeGamepadKey([now - 500, button.name, false]), (
        button: button,
        down: false,
      ));
    }
    for (final bad in [
      null,
      [now, 'unknown', true],
      [now - 500, 'a', true],
      [now + 500, 'up', true],
      [now, 'x', 1],
    ]) {
      expect(decodeGamepadKey(bad), isNull);
    }
  });

  test('GR0006 X/Y 移动，Z 转向，左杆圆形限幅和虚拟摇杆一致', () {
    int now() => DateTime.now().millisecondsSinceEpoch;
    expect(decodeSticks([now(), -.6, -.8, .5]), (
      left: const Offset(-.6, .8),
      turn: .5,
    ));
    final diagonal = decodeSticks([now(), 1.0, 1.0, -2.0])!;
    expect(diagonal.left.distance, closeTo(1, .00001));
    expect(diagonal.left.dx, closeTo(.7071, .0001));
    expect(diagonal.left.dy, closeTo(-.7071, .0001));
    expect(diagonal.turn, -1);
  });

  test('过期、失焦、异常和未识别的摇杆事件都中断输入', () {
    final time = DateTime.now().millisecondsSinceEpoch;
    for (final event in [
      null,
      [time - 300, 1.0, 0.0, 0.0],
      [time + 10000, 1.0, 0.0, 0.0],
      [time, double.nan, 0.0, 0.0],
      [time, 0.0, double.infinity, 0.0],
      [time, 0.0, 0.0, double.negativeInfinity],
      [time, 0.0, 1.0],
    ]) {
      expect(decodeSticks(event), isNull);
    }
  });
}
