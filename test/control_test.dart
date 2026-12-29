import 'dart:async';

import 'package:d1_partner/src/control.dart';
import 'package:d1_partner/src/robot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 仅使用离线演示。记录的是公开 SDK 调用，不需要联网或启动机器人。
class _Robot extends RobotSdk {
  @override
  bool get demo => true;
  @override
  Future<String?> readPreferences(String key) async => null;
  final motions = <List<double>>[];
  final events = <String>[];
  bool video = true, dog = true, failStop = false, expired = false;
  bool stopRecovering = false, reportRecoveryError = false;
  bool videoRecovering = false;
  int videoEpoch = 0;
  bool rejectMove = false;
  String? error;
  Map<String, dynamic>? chassis;
  bool omitChassis = false, starting = false;
  Completer<void>? release, openMic, moving, stopping, statusGate;
  Completer<void>? actionResult;

  @override
  Future<Map<String, dynamic>> status() async {
    if (statusGate != null) await statusGate!.future;
    if (expired) throw const RobotException('登录过期', expired: true);
    if (starting) {
      return {
        'ready': false,
        'video': false,
        'dog': false,
        'error': error ?? '',
      };
    }
    final snapshot = await super.status();
    snapshot['videoEpoch'] = videoEpoch;
    snapshot['videoRecovering'] = videoRecovering;
    if (!video) snapshot['video'] = false;
    if (!dog) snapshot['dog'] = false;
    if (stopRecovering) {
      snapshot['stopRecovering'] = true;
      snapshot['dog'] = false;
    }
    if (error != null) snapshot['error'] = error!;
    if (chassis != null) snapshot['chassis'] = chassis;
    if (omitChassis) snapshot.remove('chassis');
    return snapshot;
  }

  @override
  Future<void> move(List<double> axes) async {
    if (rejectMove) throw const RobotException('运动通道未就绪');
    motions.add(axes);
    await moving?.future;
  }

  @override
  Future<void> camera(String mode) async {
    events.add('camera:$mode');
  }

  @override
  Future<void> stop() async {
    events.add('stop');
    await stopping?.future;
    if (reportRecoveryError) throw const RobotException('正在恢复停车确认');
    if (failStop) throw const RobotException('设备离线');
  }

  @override
  Future<void> emergency() async {
    events.add('emergency');
    await super.emergency();
  }

  @override
  Future<void> mic(bool enabled) async {
    events.add('mic:$enabled');
    if (enabled) await openMic?.future;
  }

  @override
  Future<void> action(String name, [String value = '']) async {
    events.add('$name:$value');
    if (actionResult != null) await actionResult!.future;
    await super.action(name, value);
  }

  @override
  Future<void> leave() async {
    events.add('leave');
    await release?.future;
    await super.leave();
  }
}

Future<_Robot> _open(
  WidgetTester t, {
  Size size = const Size(390, 844),
  bool compact = true,
  int sample = 0,
  bool starting = false,
  Map<String, dynamic>? chassis,
}) async {
  final r = _Robot()
    ..chassis = chassis
    ..starting = starting;
  await r.login('demo', 'demo');
  final d = chassis == null
      ? (await r.devices())[sample]
      : RobotDevice(
          sn: 'DEMO-X1',
          name: '测试底盘',
          online: true,
          capabilities: {'chassis': chassis},
        );
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      routes: {
        '/control': (_) => ControlPage(robot: r, device: d, compact: compact),
      },
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).pushNamed('/control'),
            child: const Text('进入'),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('进入'));
  await t.pumpAndSettle();
  expect(
    compact ? find.text('按住方向键操作，松开停止') : find.byKey(const Key('stick-left')),
    findsOneWidget,
  );
  return r;
}

Future<TestGesture> _press(WidgetTester t, String label) =>
    t.startGesture(t.getCenter(find.byKey(ValueKey('hold-$label'))));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final compact in [false, true]) {
    testWidgets('控制页左上角使用设备名称 compact=$compact', (t) async {
      await _open(t, compact: compact, size: const Size(920, 540));
      final label = t.widget<Text>(
        find.byKey(const Key('control-device-label')),
      );
      expect(label.data, '巡检一号');
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('按住方向持续更新，滑出和取消触点后停止', (t) async {
    final r = await _open(t);
    final press = await _press(t, '前进');
    await t.pump(const Duration(milliseconds: 210));
    expect(r.motions.length, greaterThanOrEqualTo(2));
    expect(r.motions.first, [0, .4, 0, 0]);
    await press.moveBy(const Offset(130, 0));
    await t.pump();
    expect(r.events, ['stop']);
    final count = r.motions.length;
    await t.pump(const Duration(milliseconds: 300));
    expect(r.motions.length, count);
    await press.up();
    final next = await _press(t, '左转');
    expect(r.motions.last, [0, 0, -.4, 0]);
    await next.cancel();
    await t.pump();
    expect(r.events, ['stop', 'stop']);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('急停立即取消按住状态，重新入场前锁定运动', (t) async {
    final r = await _open(t);
    final press = await _press(t, '右移');
    await t.pump();
    await t.tap(find.byKey(const Key('emergency')));
    await t.pump();
    expect(r.events, containsAllInOrder(['stop', 'emergency']));
    expect(find.textContaining('已请求急停'), findsOneWidget);
    await press.up();
    final count = r.motions.length;
    await (await _press(t, '前进')).up();
    await t.pump(const Duration(milliseconds: 800));
    expect(r.motions.length, count);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('停止未确认时锁定输入，保留急停入口', (t) async {
    final r = await _open(t);
    r.failStop = true;
    await (await _press(t, '后退')).up();
    await t.pump();
    expect(find.textContaining('停止未确认'), findsOneWidget);
    await (await _press(t, '前进')).up();
    expect(r.motions.length, 1);
    await t.tap(find.byKey(const Key('emergency')));
    await t.pump();
    expect(r.events.last, 'emergency');
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('第二触点不切换面板，故障状态覆盖就绪标志', (t) async {
    final r = await _open(t);
    final press = await _press(t, '前进');
    await t.tap(find.byKey(const Key('tools')));
    await t.pump();
    expect(find.text('快捷操作'), findsNothing);
    r.error = '控制连接已中断';
    await t.pump(const Duration(milliseconds: 410));
    expect(r.events, ['stop']);
    expect(find.text('控制连接已中断'), findsOneWidget);
    final sent = r.motions.length;
    await press.up();
    await (await _press(t, '右转')).up();
    expect(r.motions.length, sent);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('控制权仍在时，断流也要停，画面恢复不重放', (t) async {
    final r = await _open(t);
    final press = await _press(t, '后退');
    r.video = false;
    await t.pump(const Duration(milliseconds: 450));
    expect(r.events, ['stop']);
    final count = r.motions.length;
    r.video = true;
    await t.pump(const Duration(milliseconds: 800));
    expect(r.motions.length, count);
    await press.up();
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('失焦取消运动，后台退出等到 SDK 释放后才返回', (t) async {
    final r = await _open(t);
    final press = await _press(t, '左移');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(r.events, ['stop']);
    await press.up();
    r.release = Completer<void>();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    expect(r.events, ['stop', 'leave']);
    expect(find.byType(ControlPage), findsOneWidget);
    r.release!.complete();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('进入'), findsOneWidget);
  });

  testWidgets('切换机身镜头先停止，等待新画面时禁止运动', (t) async {
    final r = await _open(t);
    await t.tap(find.byKey(const Key('tools')));
    await t.pumpAndSettle();
    r.video = false;
    await t.tap(find.text('机身 · 高清'));
    await t.pumpAndSettle();
    expect(r.events, ['stop', 'camera:hd']);
    expect(find.text('等待实时画面，运动已禁用'), findsOneWidget);
    await (await _press(t, '前进')).up();
    expect(r.motions, isEmpty);
    r.video = true;
    await t.pump(const Duration(milliseconds: 450));
    await (await _press(t, '前进')).up();
    await t.pump();
    expect(r.motions.single, [0, .4, 0, 0]);
    await t.tap(find.byKey(const Key('tools')));
    await t.pumpAndSettle();
    await t.tap(find.text('机身 · 自动'));
    await t.pumpAndSettle();
    expect(r.events, ['stop', 'camera:hd', 'stop', 'stop', 'camera:auto']);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('对讲松开后收到迟到的开麦结果，保持关闭', (t) async {
    final r = await _open(t);
    r.openMic = Completer<void>();
    final press = await _press(t, '按住说话');
    await press.up();
    await t.pump();
    expect(r.events, ['mic:true', 'mic:false']);
    r.openMic!.complete();
    await t.pump();
    expect(r.events.last, 'mic:false');
    expect(find.textContaining('对讲中'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('横竖屏、机身操作、播报及系统返回', (t) async {
    final r = await _open(t);
    for (final size in [
      const Size(320, 568),
      const Size(568, 320),
      const Size(520, 248),
      const Size(640, 320),
      const Size(1080, 1920),
      const Size(1200, 760),
    ]) {
      t.view.physicalSize = size;
      await t.pumpAndSettle();
      expect(find.byKey(const Key('hold-前进')), findsOneWidget);
      expect(find.byKey(const Key('emergency')), findsOneWidget);
      await t.tap(find.byKey(const Key('tools')));
      await t.pumpAndSettle();
      expect(find.text('机身 · 自动'), findsOneWidget);
      expect(find.text('机身 · 高清'), findsOneWidget);
      await t.tap(find.byKey(const Key('tools')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
    await t.tap(find.text('播报'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '  前方施工  ');
    await t.tap(find.text('发送播报'));
    await t.pumpAndSettle();
    expect(r.events, ['speak:前方施工']);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(r.events.last, 'leave');
    expect(find.text('进入'), findsOneWidget);
  });

  const landscape = Size(960, 480);
  final left = find.byKey(const Key('stick-left'));
  final right = find.byKey(const Key('stick-right'));
  final emergency = find.byKey(const Key('official-emergency'));

  Future<TestGesture> drag(WidgetTester t, Finder side, Offset delta) async {
    final gesture = await t.startGesture(t.getCenter(side));
    await gesture.moveBy(delta);
    await t.pump();
    return gesture;
  }

  Future<void> selectHD(WidgetTester t) async {
    await t.tap(find.byTooltip('切换镜头'));
    await t.pumpAndSettle();
    await t.tap(find.text('高清优先'));
    await t.pumpAndSettle();
  }

  for (final compact in [true, false]) {
    testWidgets('${compact ? '方向键' : '摇杆'}断画重连期间禁止运动，恢复后丢弃旧触点', (t) async {
      final r = await _open(t, compact: compact, size: landscape, sample: 1);
      Future<TestGesture> press() =>
          compact ? _press(t, '前进') : drag(t, left, const Offset(0, -15));
      final hand = await press();
      r.videoEpoch++;
      r.videoRecovering = true;
      r.video = false;
      await t.pump(const Duration(milliseconds: 410));
      await t.pump();
      expect(find.textContaining('画面中断，正在重连'), findsWidgets);
      expect(r.events, isEmpty, reason: '原生已负责停车与回执检查');
      final count = r.motions.length;
      expect(r.controlVideoEpoch, 1);
      if (compact) {
        await (await press()).up();
      } else {
        expect(left.hitTestable(), findsNothing);
        await t.tap(find.text('趴下'));
        expect(r.events, isEmpty);
      }
      r.video = true;
      r.videoRecovering = false;
      await t.pump(const Duration(milliseconds: 410));
      await t.pump();
      expect(find.textContaining('画面已恢复，请松手后重新操作'), findsWidgets);
      await hand.moveBy(const Offset(0, -10));
      await t.pump(const Duration(milliseconds: 250));
      expect(r.motions, hasLength(count));
      await hand.up();
      await (await press()).up();
      await t.pump();
      expect(r.motions, hasLength(count + 1));
      expect(r.events, ['stop']);
      await t.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('${compact ? '方向键' : '摇杆'}两次轮询之间画面中断并恢复也不能续发', (t) async {
      final r = await _open(t, compact: compact, size: landscape, sample: 1);
      final hand = compact
          ? await _press(t, '前进')
          : await drag(t, left, const Offset(0, -15));
      final other = compact ? null : await t.startGesture(t.getCenter(right));
      r.videoEpoch += 2;
      await t.pump(const Duration(milliseconds: 410));
      await t.pump();
      expect(find.textContaining('画面已恢复，请松手后重新操作'), findsWidgets);
      expect(r.controlVideoEpoch, 2);
      final count = r.motions.length;
      await hand.moveBy(const Offset(0, -10));
      await other?.moveBy(const Offset(15, 0));
      await t.pump(const Duration(milliseconds: 220));
      expect(r.motions, hasLength(count));
      await hand.up();
      await other?.up();
      await t.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('${compact ? '方向键' : '摇杆'}停车恢复期间丢弃旧触点，确认后必须重新按下', (t) async {
      final r = await _open(t, compact: compact, size: landscape, sample: 1);
      Future<TestGesture> press() =>
          compact ? _press(t, '前进') : drag(t, left, const Offset(0, -15));
      final hand = await press();
      r.stopRecovering = true;
      await t.pump(const Duration(milliseconds: 410));
      await t.pump();
      expect(find.textContaining('正在恢复停车确认'), findsOneWidget);
      expect(r.events, isEmpty, reason: '零速重试由 SDK 负责');
      final count = r.motions.length;
      r.stopRecovering = false;
      await t.pump(const Duration(milliseconds: 410));
      await t.pump();
      await hand.moveBy(const Offset(0, -10));
      await t.pump(const Duration(milliseconds: 250));
      expect(r.motions, hasLength(count));
      await hand.up();
      await (await press()).up();
      await t.pump();
      expect(r.motions, hasLength(count + 1));
      expect(r.events, ['stop']);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('断画时关闭对讲，恢复后旧手指不能重开麦克风', (t) async {
    final r = await _open(t);
    final hand = await _press(t, '按住说话');
    r.videoEpoch++;
    await t.pump(const Duration(milliseconds: 410));
    await t.pump();
    expect(r.events, ['mic:true', 'mic:false']);
    await hand.up();
    await (await _press(t, '按住说话')).up();
    expect(r.events, ['mic:true', 'mic:false', 'mic:true', 'mic:false']);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('断画之前按住的姿态按钮在恢复后松手不触发，重新点击才发送', (t) async {
    final r = await _open(t, compact: false, size: landscape, sample: 1);
    final hand = await t.startGesture(t.getCenter(find.text('趴下')));
    r.videoEpoch++;
    await t.pump(const Duration(milliseconds: 410));
    await t.pump();
    await hand.up();
    await t.pump();
    expect(r.events, isEmpty);
    await t.tap(find.text('趴下'));
    await t.pump();
    expect(r.events, ['lie:']);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('状态已更新但按钮未重绘时松开旧触点也不能发出姿态指令', (t) async {
    final r = await _open(t, compact: false, size: landscape, sample: 1);
    final hand = await t.startGesture(t.getCenter(find.text('趴下')));
    r.statusGate = Completer<void>();
    r.videoEpoch++;
    await t.pump(const Duration(milliseconds: 410));
    r.statusGate!.complete();
    await t.idle();
    expect(r.controlVideoEpoch, 1);
    await hand.up();
    await t.pump();
    expect(r.events, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('重连早于轮询，续发被拒后按原生停车状态等待，不误报停止未确认', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    final hand = await drag(t, left, const Offset(0, -15));
    r.videoEpoch++;
    r.video = false;
    r.rejectMove = r.failStop = r.videoRecovering = true;
    await t.pump(const Duration(milliseconds: 110));
    await t.pump();
    expect(find.textContaining('画面中断，正在重连'), findsOneWidget);
    expect(r.events, ['stop']);
    r.video = true;
    r.rejectMove = r.failStop = r.videoRecovering = false;
    await t.pump(const Duration(milliseconds: 410));
    await hand.moveBy(const Offset(0, -5));
    await t.pump(const Duration(milliseconds: 230));
    expect(r.motions, hasLength(1));
    await hand.up();
    await (await drag(t, left, const Offset(0, -15))).up();
    expect(r.motions, hasLength(2));
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('断画时已退出控制页，迟到的动作错误不能再访问旧页面', (t) async {
    final r = await _open(t, compact: false, size: landscape, sample: 1);
    r.actionResult = Completer<void>();
    await t.tap(find.text('站立'));
    await t.pump();
    expect(r.events, ['stand:']);
    await t.pumpWidget(const SizedBox.shrink());
    r.actionResult!.completeError(const RobotException('画面已中断'));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(r.events, ['stand:', 'leave']);
  });

  testWidgets('断画重连并发失权时保留硬故障，忽略恢复后的正常状态', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    final hand = await drag(t, left, const Offset(0, -15));
    r.videoEpoch++;
    r.videoRecovering = true;
    r.error = '控制权已失效';
    await t.pump(const Duration(milliseconds: 410));
    await t.pump();
    expect(r.events, ['stop']);
    r.error = null;
    r.videoRecovering = false;
    await t.pump(const Duration(milliseconds: 410));
    expect(find.textContaining('控制权已失效'), findsOneWidget);
    expect(left.hitTestable(), findsNothing);
    expect(emergency.hitTestable(), findsOneWidget);
    await hand.up();
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('切换镜头等待停车时断画，取消这次切换，恢复后不重放', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    await t.tap(find.byTooltip('切换镜头'));
    await t.pumpAndSettle();
    r.video = false;
    r.videoEpoch++;
    r.failStop = r.videoRecovering = true;
    await t.tap(find.text('高清优先'));
    await t.pumpAndSettle();
    expect(find.textContaining('画面中断，正在重连'), findsWidgets);
    expect(r.events, ['stop']);
    r.video = true;
    r.failStop = r.videoRecovering = false;
    await t.pump(const Duration(milliseconds: 410));
    await t.pump();
    expect(r.events, ['stop']);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('重连即使短暂收到画面也禁用控制，保留急停且恢复不解锁', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    r.videoEpoch++;
    r.videoRecovering = true;
    await t.pump(const Duration(milliseconds: 410));
    await t.pump();
    expect(left.hitTestable(), findsNothing);
    expect(emergency.hitTestable(), findsOneWidget);
    await t.tap(emergency);
    await t.pump();
    r.videoRecovering = false;
    await t.pump(const Duration(milliseconds: 410));
    expect(find.textContaining('已请求急停'), findsOneWidget);
    expect(left.hitTestable(), findsNothing);
    expect(r.events, ['emergency']);
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final timeout in [false, true]) {
    testWidgets('松手停车${timeout ? '超时' : '异常'}时核实 SDK 恢复状态，保留接管', (t) async {
      final r = await _open(t);
      final press = await _press(t, '前进');
      r.stopRecovering = true;
      if (timeout) {
        r.stopping = Completer<void>();
      } else {
        r.reportRecoveryError = true;
      }
      await press.up();
      if (timeout) await t.pump(const Duration(milliseconds: 3010));
      await t.pump();
      expect(find.textContaining('正在恢复停车确认'), findsOneWidget);
      await (await _press(t, '后退')).up();
      expect(r.motions, hasLength(1));
      r.stopping?.complete();
      r.reportRecoveryError = r.stopRecovering = false;
      await t.pump(const Duration(milliseconds: 410));
      await t.pump();
      await (await _press(t, '后退')).up();
      expect(r.motions, hasLength(2));
      expect(r.events, ['stop', 'stop']);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('双摇杆回中停车异常时撤销两侧输入，恢复后不重放', (t) async {
    final r = await _open(t, compact: false, size: landscape, sample: 1);
    final hand = await drag(t, left, const Offset(0, -20));
    final other = await t.startGesture(t.getCenter(right));
    final beforeStop = r.motions.length;
    r.reportRecoveryError = r.stopRecovering = true;
    await hand.moveBy(const Offset(0, 20));
    await t.pump();
    expect(find.textContaining('正在恢复停车确认'), findsOneWidget);
    expect(r.events, ['stop']);
    r.reportRecoveryError = r.stopRecovering = false;
    await t.pump(const Duration(milliseconds: 410));
    await hand.moveBy(const Offset(0, -10));
    await other.moveBy(const Offset(15, 0));
    await t.pump(const Duration(milliseconds: 150));
    expect(r.motions, hasLength(beforeStop));
    await hand.up();
    await other.up();
    await (await drag(t, right, const Offset(10, 0))).up();
    expect(r.motions, hasLength(beforeStop + 1));
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('仅错误文案相同不能判定为停车恢复', (t) async {
    final r = await _open(t);
    r.reportRecoveryError = true;
    await (await _press(t, '后退')).up();
    await t.pump();
    expect(find.textContaining('停止未确认'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 410));
    await (await _press(t, '前进')).up();
    expect(r.motions, hasLength(1));
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('停车恢复期间仍可急停，后续正常状态不能覆盖急停', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    r.stopRecovering = true;
    await t.pump(const Duration(milliseconds: 410));
    await t.tap(emergency);
    await t.pump();
    r.stopRecovering = false;
    await t.pump(const Duration(milliseconds: 410));
    expect(find.textContaining('已请求急停'), findsOneWidget);
    expect(left.hitTestable(), findsNothing);
    expect(r.events, ['emergency']);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('停车恢复不能覆盖硬故障，也不能接着切换画面', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    await t.tap(find.byTooltip('切换镜头'));
    await t.pumpAndSettle();
    r.reportRecoveryError = r.stopRecovering = true;
    await t.tap(find.text('高清优先'));
    await t.pumpAndSettle();
    expect(r.events, ['stop']);
    expect(find.textContaining('正在恢复停车确认'), findsWidgets);
    r.error = '控制连接已中断';
    await t.pump(const Duration(milliseconds: 410));
    r.error = null;
    r.stopRecovering = false;
    await t.pump(const Duration(milliseconds: 410));
    expect(find.textContaining('控制连接已中断'), findsOneWidget);
    expect(left.hitTestable(), findsNothing);
    expect(emergency.hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('续发先于状态轮询被拒绝，手指未松开时不能在恢复后续发', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    final hand = await drag(t, left, const Offset(0, -20));
    r.rejectMove = r.reportRecoveryError = r.stopRecovering = true;
    await t.pump(const Duration(milliseconds: 110));
    await t.pump();
    expect(find.textContaining('正在恢复停车确认'), findsOneWidget);
    expect(r.events, ['stop']);
    r.rejectMove = r.reportRecoveryError = r.stopRecovering = false;
    await t.pump(const Duration(milliseconds: 410));
    await hand.moveBy(const Offset(0, -5));
    await t.pump(const Duration(milliseconds: 300));
    expect(r.motions, hasLength(1));
    await hand.up();
    await (await drag(t, left, const Offset(0, -12))).up();
    expect(r.motions, hasLength(2));
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('触摸不移动，左杆水平为平移，右杆垂直无效，右杆水平为转向', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    final a = await t.startGesture(t.getCenter(left) + const Offset(-14, 7));
    await t.pump(const Duration(milliseconds: 110));
    expect(r.motions, isEmpty);
    await a.moveBy(const Offset(-15, 0));
    await t.pump();
    expect(r.motions.last, [lessThan(0), 0, 0, 0]);
    await a.up();
    await t.pump();
    final b = await drag(t, right, const Offset(0, -15));
    expect(r.motions, hasLength(1));
    await b.moveBy(const Offset(14, 0));
    await t.pump();
    expect(r.motions.last, [0, 0, greaterThan(0), 0]);
    await b.up();
    await t.pump();
    expect(r.events, ['stop', 'stop']);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('机器人音量百分比经过协议往返不丢失且不可越界', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    for (var value = 0; value <= 100; value++) {
      await r.setRobotVolumePercent(value);
      expect(await r.robotVolumePercent(), value);
      expect(r.events.last, 'speakerGain:' + (value / 10).toStringAsFixed(1));
    }
    expect(() => r.setRobotVolumePercent(-1), throwsRangeError);
    expect(() => r.setRobotVolumePercent(101), throwsRangeError);
    expect(r.events.length, 101);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('音量初始读取上装，松手提交后重新核对', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    await t.tap(find.byTooltip('音量'));
    await t.pumpAndSettle();
    expect(find.text('机器人音量'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(find.text('当前 10%'), findsOneWidget);
    expect(t.widget<Slider>(find.byType(Slider)).max, 100);
    expect(t.widget<Slider>(find.byType(Slider)).value, 10);
    final g = await t.startGesture(t.getCenter(find.byType(Slider).first));
    await g.moveBy(const Offset(20, 0));
    await t.pump();
    expect(r.events, isEmpty);
    await g.up();
    await t.pumpAndSettle();
    expect(r.events.single, startsWith('speakerGain:'));
    final percent = (double.parse(r.events.single.split(':').last) * 10)
        .round();
    expect(find.text('当前 $percent%'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('全屏双摇杆同时控制，单侧松手只清该侧，双侧松手立即停车', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    final a = await drag(t, left, const Offset(12, -20));
    await t.pump();
    expect(r.motions.single, [greaterThan(0), greaterThan(0), 0, 0]);
    final b = await drag(t, right, const Offset(30, -15));
    await t.pump(const Duration(milliseconds: 110));
    expect(r.motions.last, [greaterThan(0), greaterThan(0), greaterThan(0), 0]);
    expect(r.motions.expand((a) => a).every((v) => v.abs() <= .4), isTrue);
    await a.up();
    await t.pump();
    expect(r.motions.last, [0, 0, greaterThan(0), 0]);
    await b.up();
    await t.pump();
    expect(r.events, ['stop']);
    final count = r.motions.length;
    await t.pump(const Duration(milliseconds: 220));
    expect(r.motions.length, count);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('摇杆滑出后仍响应系统取消、断流和急停', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    final a = await drag(t, left, const Offset(0, -20));
    await t.pump();
    await a.moveBy(const Offset(150, 0));
    await t.pump();
    expect(r.events, isEmpty);
    await a.cancel();
    await t.pump(const Duration(milliseconds: 110));
    expect(r.events, ['stop']);
    expect(r.motions, hasLength(1));
    final b = await drag(t, right, const Offset(-150, 0));
    r.video = false;
    await t.pump(const Duration(milliseconds: 410));
    expect(r.events, ['stop', 'stop']);
    final count = r.motions.length;
    r.video = true;
    await t.pump(const Duration(milliseconds: 410));
    await b.moveBy(const Offset(10, 0));
    await t.pump(const Duration(milliseconds: 110));
    expect(r.motions.length, count);
    await b.up();
    final c = await drag(t, left, const Offset(10, -150));
    await t.pump();
    await t.tap(emergency);
    await t.pump();
    await c.cancel();
    expect(r.events, ['stop', 'stop', 'stop', 'emergency']);
    expect(find.textContaining('已请求急停'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('全屏对讲滑动关闭、切换清晰度、灯光、喊话及面板中的急停', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    final talk = await t.startGesture(
      t.getCenter(find.byKey(const Key('official-ptt'))),
    );
    await t.pump();
    await talk.moveBy(const Offset(0, -100));
    await talk.up();
    await t.pump();
    expect(r.events, ['mic:true', 'mic:false']);
    await selectHD(t);
    expect(r.events.last, 'camera:hd');
    await t.tap(find.byTooltip('灯光'));
    await t.pumpAndSettle();
    await t.tap(find.text('近光灯'));
    await t.pumpAndSettle();
    expect(r.events.last, 'nearOn:');
    await t.tap(find.text('近光灯'));
    await t.pumpAndSettle();
    expect(r.events.last, 'nearOff:');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('文字喊话'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), ' 请让行 ');
    await t.tap(find.text('发送'));
    await t.pumpAndSettle();
    expect(r.events.last, 'speak:请让行');
    await t.tap(emergency);
    await t.pump();
    expect(r.events.last, 'emergency');
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('全屏控制页在横屏、窄屏、平板和输入法弹出时保留急停', (t) async {
    await _open(t, compact: false, size: landscape);
    for (final size in const [
      Size(320, 568),
      Size(568, 320),
      Size(520, 248),
      Size(568, 270),
      Size(600, 320),
      Size(720, 360),
      Size(1280, 800),
    ]) {
      t.view.physicalSize = size;
      await t.pumpAndSettle();
      expect(emergency.hitTestable(), findsOneWidget);
      expect(left.hitTestable(), findsOneWidget);
      await t.tap(find.byTooltip('音量'));
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
    t.view.physicalSize = const Size(640, 320);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('文字喊话'));
    await t.pumpAndSettle();
    t.view.viewInsets = const FakeViewPadding(bottom: 180);
    await t.pumpAndSettle();
    expect(emergency.hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('圆盘外起按无效，盘内拖出持续限幅，滑到另一个摇杆也不换杆', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    final corner = t.getTopLeft(left) + const Offset(3, 3);
    final a = await t.startGesture(corner);
    await a.moveTo(t.getCenter(left) + const Offset(0, -20));
    await t.pump(const Duration(milliseconds: 120));
    await a.up();
    expect(r.motions, isEmpty);
    final b = await drag(t, left, const Offset(0, -150));
    await t.pump(const Duration(milliseconds: 210));
    expect(r.motions.length, greaterThan(1));
    expect(r.motions, everyElement(equals([0, .4, 0, 0])));
    await b.moveTo(t.getCenter(right));
    await t.pump(const Duration(milliseconds: 110));
    expect(r.motions.last, [.4, 0, 0, 0]);
    expect(r.events, isEmpty);
    await b.up();
    await t.pump();
    expect(r.events, ['stop']);
    final sent = r.motions.length;
    await t.pump(const Duration(milliseconds: 210));
    expect(r.motions.length, sent);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('滑出后回到按下原点停车，继续拖动仍由同一根手指控制', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    final origin = t.getCenter(left) + const Offset(15, -8);
    final hand = await t.startGesture(origin);
    await hand.moveBy(const Offset(160, -120));
    await t.pump();
    expect(r.motions.last, [closeTo(.32, .001), closeTo(.24, .001), 0, 0]);
    await hand.moveTo(origin);
    await t.pump();
    expect(r.events, ['stop']);
    await hand.moveBy(const Offset(0, 15));
    await t.pump();
    expect(r.motions.last, [0, lessThan(0), 0, 0]);
    await hand.up();
    await t.pump();
    expect(r.events, ['stop', 'stop']);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('另一侧居中，松开移动摇杆时不等待在途运动返回', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    r.moving = Completer<void>();
    final a = await drag(t, left, const Offset(0, -20));
    final b = await t.startGesture(t.getCenter(right));
    await a.up();
    await t.pump();
    expect(r.events, ['stop']);
    r.moving!.complete();
    await t.pump(const Duration(milliseconds: 210));
    expect(r.motions, hasLength(1));
    await b.up();
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('全屏控制期间登录失效会先停车，再退出接管', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    final a = await drag(t, left, const Offset(0, -20));
    r.expired = true;
    await t.pump(const Duration(milliseconds: 410));
    await t.pumpAndSettle();
    expect(r.events, ['stop', 'leave']);
    expect(find.text('进入'), findsOneWidget);
    await a.up();
  });

  testWidgets('切换画面前停止失败会锁定控制并阻止切换', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    r.failStop = true;
    await selectHD(t);
    expect(r.events, ['stop']);
    expect(find.textContaining('停止未确认'), findsOneWidget);
    expect(emergency.hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('等待停车时允许急停，保持锁定到再次确认退出', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    r.stopping = Completer<void>();
    final gesture = await drag(t, left, const Offset(0, -10));
    await t.tap(find.byTooltip('结束控制'));
    await t.pump();
    expect(r.events, ['stop']);
    await t.tap(emergency);
    await t.pump();
    expect(r.events, ['stop', 'emergency']);
    r.stopping!.complete();
    await gesture.up();
    await t.pumpAndSettle();
    expect(find.textContaining('已请求急停'), findsOneWidget);
    await t.tap(find.byTooltip('结束控制'));
    await t.pumpAndSettle();
    expect(r.events, ['stop', 'emergency', 'leave']);
  });

  testWidgets('停止超时保持锁定，迟到的回执不解锁', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    r.stopping = Completer<void>();
    final gesture = await drag(t, left, const Offset(0, -10));
    await gesture.up();
    await t.pump(const Duration(seconds: 4));
    r.stopping!.complete();
    await t.pumpAndSettle();
    expect(find.textContaining('停止未确认'), findsOneWidget);
    expect(emergency.hitTestable(), findsOneWidget);
    expect(left.hitTestable(), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('切换链路必须确认并先停车，关闭工具后重新读取状态', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    await t.tap(find.byTooltip('连接状态'));
    await t.pumpAndSettle();
    expect(find.text('当前网络　Wi-Fi'), findsOneWidget);
    await t.tap(find.text('切换到蜂窝网络'));
    await t.pumpAndSettle();
    expect(r.events, isEmpty);
    await t.tap(find.text('确认切换'));
    await t.pumpAndSettle();
    expect(r.events, ['stop']);
    expect(find.text('当前网络　蜂窝网络'), findsOneWidget);
    await t.tap(find.byTooltip('收起工具'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('连接状态'));
    await t.pumpAndSettle();
    expect(find.text('切换到 Wi-Fi'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('网络切换等待停车时可急停，忽略后到的结果', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    r.stopping = Completer<void>();
    await t.tap(find.byTooltip('连接状态'));
    await t.pumpAndSettle();
    await t.tap(find.text('切换到蜂窝网络'));
    await t.pumpAndSettle();
    await t.tap(find.text('确认切换'));
    await t.pump();
    await t.binding.handlePopRoute();
    await t.pump();
    expect(find.byTooltip('收起工具'), findsOneWidget);
    await t.tap(emergency);
    await t.pump();
    r.stopping!.complete();
    await t.pumpAndSettle();
    expect(r.events, ['stop', 'emergency']);
    expect(find.textContaining('已请求急停'), findsOneWidget);
    expect(find.textContaining('已切换到'), findsNothing);
    expect(left.hitTestable(), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('播报快捷语保留输入草稿，机身离线覆盖旧通知', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    await t.tap(find.byTooltip('文字喊话'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '未发布的草稿');
    await t.ensureVisible(find.text('前方施工，请绕行'));
    await t.pumpAndSettle();
    await t.tap(find.text('前方施工，请绕行'));
    await t.pumpAndSettle();
    expect(r.events.last, 'speak:前方施工，请绕行');
    expect(find.text('未发布的草稿'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.text('站立'));
    await t.pumpAndSettle();
    r.dog = false;
    await t.pump(const Duration(milliseconds: 410));
    expect(find.text('运动通道未就绪'), findsOneWidget);
    expect(find.text('控制中'), findsNothing);
    expect(left.hitTestable(), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  void expectPostureRow(WidgetTester t, List<String> labels) {
    Offset? previous;
    for (final label in labels) {
      final button = find.text(label);
      expect(button.hitTestable(), findsOneWidget);
      final center = t.getCenter(button);
      if (previous != null) {
        expect(center.dx, greaterThan(previous.dx), reason: labels.join(' → '));
        expect(center.dy, closeTo(previous.dy, 1));
      }
      previous = center;
    }
  }

  testWidgets('巡检一号横竖屏都能在站立和移动之间点击趴下，不切换模式', (t) async {
    final r = await _open(t, compact: false, size: landscape);
    for (final size in const [landscape, Size(360, 740)]) {
      t.view.physicalSize = size;
      await t.pumpAndSettle();
      expectPostureRow(t, ['站立', '趴下', '移动', '低速']);
      await t.tap(find.text('趴下'));
      await t.pumpAndSettle();
    }
    expect(r.events, ['lie:', 'lie:']);
    await t.tap(find.text('移动'));
    await t.pumpAndSettle();
    expectPostureRow(t, ['站立', '趴下', '原地', '低速']);
    expect(r.events.last, 'stay:');
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('智身低速挡排在模式切换后，摇杆按住和急停时禁止趴下', (t) async {
    const xg = {
      'driver': 'genisom_sdk',
      'model': 'XGW',
      'generation': 'g1',
      'state': 'ready',
      'actions': ['joystick', 'lowSpeed', 'move', 'stay', 'lie', 'stand'],
    };
    final r = await _open(t, compact: false, size: landscape, chassis: xg);
    expectPostureRow(t, ['站立', '趴下', '移动', '低速']);
    final hand = await drag(t, left, const Offset(0, -20));
    await t.tap(find.text('趴下'));
    await t.pump();
    expect(r.events, isEmpty);
    await hand.up();
    await t.pumpAndSettle();
    await t.tap(find.text('趴下'));
    await t.pumpAndSettle();
    expect(r.events, ['stop', 'lie:']);
    await t.tap(emergency);
    await t.pumpAndSettle();
    await t.tap(find.text('趴下'));
    await t.pump();
    expect(r.events.last, 'emergency');
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('X1 点足按能力显示站立、趴下与移动模式，忽略 stay 并在撤销后隐藏趴下', (t) async {
    const x1 = {
      'driver': 'dobot_x1',
      'model': 'miniQuad',
      'variant': 'legged',
      'generation': 'l1',
      'transport': 'http',
      'state': 'ready',
      'actions': [
        'joystick',
        'stand',
        'move',
        'stay',
        'lie',
        'stop',
        'emergency',
      ],
    };
    final r = await _open(t, compact: false, size: landscape, chassis: x1);
    expectPostureRow(t, ['站立', '趴下', '移动模式']);
    await t.tap(find.text('趴下'));
    await t.pumpAndSettle();
    expect(r.events, ['lie:']);
    r.chassis = {
      ...x1,
      'actions': ['joystick', 'stand', 'move', 'stay', 'stop', 'emergency'],
    };
    await t.pump(const Duration(milliseconds: 410));
    expect(find.text('趴下'), findsNothing);
    expectPostureRow(t, ['站立', '移动模式']);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Go2 全屏与小屏只提供可用姿态，控制期间代际切换锁定并停止', (t) async {
    final r = await _open(t, compact: false, size: landscape, sample: 1);
    expect(find.text('移动'), findsNothing);
    for (final size in const [
      Size(320, 568),
      Size(568, 270),
      Size(1024, 768),
    ]) {
      t.view.physicalSize = size;
      await t.pumpAndSettle();
      expectPostureRow(t, ['站立', '趴下', '平衡站立']);
      expect(emergency.hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    }
    for (final label in ['站立', '平衡站立', '趴下']) {
      await t.tap(find.text(label));
      await t.pumpAndSettle();
    }
    expect(r.events, ['stand:', 'stay:', 'lie:']);
    final hand = await drag(t, left, const Offset(0, -20));
    await t.pump();
    final live = (await r.status())['chassis'] as Map;
    r.chassis = {...live, 'generation': 'changed'};
    await t.pump(const Duration(milliseconds: 410));
    expect(r.events.last, 'stop');
    expect(find.textContaining('重新接管'), findsOneWidget);
    final count = r.motions.length;
    r.chassis = null;
    await t.pump(const Duration(milliseconds: 410));
    await hand.up();
    await t.tap(find.text('站立'));
    await t.pump();
    expect(r.events.last, 'stop');
    expect(r.motions.length, count);
    expect(left.hitTestable(), findsNothing);
    expect(emergency.hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('X1 轮足按实时能力显示单独移动入口，摇杆权限收回后停车并锁定', (t) async {
    const x1 = {
      'driver': 'dobot_x1',
      'model': 'miniQuadW',
      'variant': 'wheeled',
      'generation': 'w1',
      'transport': 'http',
      'state': 'ready',
      'actions': ['joystick', 'move', 'lie', 'stop', 'emergency'],
    };
    final r = await _open(t, compact: false, size: landscape, chassis: x1);
    expect(find.text('站立'), findsNothing);
    expectPostureRow(t, ['趴下', '移动模式']);
    expect(find.byKey(const Key('movement-mode')), findsNothing);
    await t.tap(find.text('移动模式'));
    await t.pumpAndSettle();
    expect(r.events, ['move:']);
    final hand = await drag(t, left, const Offset(0, -20));
    await t.pump();
    r.chassis = {
      ...x1,
      'actions': ['lie'],
    };
    await t.pump(const Duration(milliseconds: 410));
    await hand.up();
    await t.pumpAndSettle();
    expect(r.events.last, 'stop');
    expect(left.hitTestable(), findsNothing);
    expect(find.text('移动模式'), findsNothing);
    expect(find.text('趴下'), findsNothing);
    expect(find.textContaining('只读'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('简版 Go2 不显示旧版模式，状态丢失禁止回退，急停仍可用', (t) async {
    final r = await _open(t, sample: 1);
    await t.tap(find.byKey(const Key('tools')));
    await t.pumpAndSettle();
    expect(find.text('原地模式'), findsNothing);
    await t.tap(find.text('平衡站立'));
    await t.pumpAndSettle();
    expect(r.events, ['stay:']);
    r.omitChassis = true;
    await t.pump(const Duration(milliseconds: 410));
    expect(r.events.last, 'stop');
    await (await _press(t, '前进')).up();
    expect(r.motions, isEmpty);
    await t.tap(find.byKey(const Key('emergency')));
    await t.pump();
    expect(r.events.last, 'emergency');
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('SDK 报告停车未确认时持续锁定，迟到的正常帧无法解锁', (t) async {
    final r = await _open(t);
    r.error = '停车未确认，请现场检查';
    await t.pump(const Duration(milliseconds: 410));
    r.error = null;
    await t.pump(const Duration(milliseconds: 410));
    expect(find.textContaining('停车未确认'), findsOneWidget);
    await (await _press(t, '前进')).up();
    expect(r.motions, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Go2 原生确认与协商超过一分钟时持续等待，只在本次会话就绪后开放动作', (t) async {
    final r = await _open(
      t,
      compact: false,
      size: landscape,
      sample: 1,
      starting: true,
    );
    r.error = '上一会话已结束';
    await t.pump(const Duration(milliseconds: 410));
    r.error = null;
    await t.pump(const Duration(seconds: 65));
    expect(find.text('正在等待控制连接'), findsOneWidget);
    expect(left.hitTestable(), findsNothing);
    expect(r.events, isEmpty);
    r.starting = false;
    await t.pump(const Duration(milliseconds: 410));
    await t.pumpAndSettle();
    expect(left.hitTestable(), findsOneWidget);
    expect(find.text('平衡站立').hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
