import 'dart:async';

import 'package:d1_partner/main.dart';
import 'package:d1_partner/src/control.dart';
import 'package:d1_partner/src/official/monitor_wall.dart';
import 'package:d1_partner/src/official/desktop_style.dart';
import 'package:d1_partner/src/official/control/key_hint.dart';
import 'package:d1_partner/src/official/control/floating_joystick.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:d1_partner/src/robot.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Desktop extends RobotSdk {
  Completer<bool>? approval;
  @override
  Widget? prepareControlPicture(String sn) =>
      approval == null ? null : Text('preview:$sn');
  @override
  void cancelControlPicture() {
    if (approval != null) events.add('cancel-preview');
  }

  @override
  Future<bool> hasChassisAccess(RobotDevice device) =>
      approval?.future ?? super.hasChassisAccess(device);

  @override
  bool get isDesktop => true;
  @override
  bool get demo => true;

  final motions = <List<double>>[];
  final events = <String>[];
  bool video = true, dual = false;
  bool failMicOff = false, failEmergency = false;
  Completer<void>? resetResponse;
  String? postureError, resetError;
  bool checkedBody = false,
      latched = false,
      rejectReset = false,
      inPlace = false;
  @override
  Future<void> checkedPosture(String sn, String name) async {
    events.add('checked:$name');
    if (postureError != null) throw RobotException(postureError!);
    if (latched) throw const RobotException('急停锁定');
  }

  @override
  Future<void> resetEmergency(String sn, {required bool confirmed}) async {
    expect(confirmed, isTrue);
    expect(sn, 'DEMO-D1-01');
    events.add('reset');
    if (resetError != null) throw RobotException(resetError!);
    if (rejectReset) throw const RobotException('超时');
    await resetResponse?.future;
    latched = false;
  }

  bool talkInterrupted = false, lan = false;
  @override
  bool usesLan(String sn) => lan;
  Completer<void>? openMic, closeMic, stopReply;
  int? count;
  bool go2 = false, detached = false, lateDog = false;
  Map<String, dynamic>? x1;
  final x1Ratios = <int>[];
  @override
  Future<void> moveX1(List<double> axes, int ratio) async {
    motions.add(axes);
    x1Ratios.add(ratio);
  }

  Map<String, dynamic> metrics = {};
  static const go2Chassis = {
    'driver': 'unitree_go2',
    'model': 'Go2',
    'state': 'ready',
    'generation': 'go-2',
    'go2SpeedLevels': true,
    'actions': ['stand', 'lie', 'stay', 'joystick', 'stop', 'emergency'],
  };
  @override
  Future<void> moveGo2(List<double> axes, String level) async {
    motions.add(axes);
    events.add('gear-$level');
  }

  @override
  Future<List<RobotDevice>> devices() async {
    if (x1 != null)
      return [
        RobotDevice(
          sn: 'DEMO-D1-01',
          name: '测试 X1',
          online: true,
          dog: !lan || x1!['readOnly'] != true,
          capabilities: {'control': true, 'chassis': x1, 'bodyPresent': true},
        ),
      ];
    if (detached)
      return const [
        RobotDevice(
          sn: 'DEMO-D1-01',
          name: '上装',
          online: true,
          dog: false,
          capabilities: {'control': true},
        ),
      ];
    if (go2)
      return const [
        RobotDevice(
          sn: 'DEMO-D1-01',
          name: '测试 Go2',
          online: true,
          dog: true,
          capabilities: {'control': true, 'chassis': go2Chassis},
        ),
      ];
    if (count == null) return super.devices();
    return List.generate(
      count!,
      (i) => RobotDevice(
        sn: 'TEST-$i',
        name: '巡检设备 $i',
        remark: i == 8 ? '仓储区' : '',
        online: i != 2,
        enabled: i != 3,
        dog: true,
      ),
    );
  }

  @override
  Future<Map<String, dynamic>> status() async => {
    if (detached) 'ready': true else ...await super.status(),
    if (go2) 'chassis': go2Chassis,
    if (x1 != null) 'chassis': x1,
    'video': video,
    'bodyReceipts': checkedBody,
    if (lan) 'localTools': true,
    if (talkInterrupted) 'talkInterrupted': true,
    'resetInPlace': inPlace,
    'emergencyLatched': latched,
    'videoTracks': 1,
    'videoKbps': 390,
    if (detached) 'dog': lateDog,
    ...metrics,
    if (dual)
      'cameras': {
        'current': video ? 'lowLatency' : null,
        'inset': 'hd',
        'choices': ['hd', 'lowLatency'],
        'canPip': true,
        'split': true,
        'pip': false,
      },
  };

  @override
  Future<void> move(List<double> axes) async {
    motions.add(axes);
    final failure = nextMotionError;
    nextMotionError = null;
    if (failure != null) throw RobotException(failure);
  }

  String? nextMotionError;
  @override
  Future<void> camera(String mode) async {
    events.add('camera:$mode');
    if (!dual) await super.camera(mode);
  }

  @override
  Future<void> action(String name, [String value = '']) async {
    events.add(name);
    if (boardGains != null && boardGains!.containsKey(name)) {
      boardGains![name] = double.parse(value);
    }
    await super.action(name, value);
  }

  Map<String, double>? boardGains;
  Completer<double>? nextRead;
  int gainReads = 0;
  bool noGains = false;
  @override
  Future<double> robotVolume() async {
    gainReads++;
    final delayed = nextRead;
    nextRead = null;
    if (delayed != null) return delayed.future;
    if (noGains) throw const RobotException('未支持');
    return boardGains == null
        ? super.robotVolume()
        : boardGains!['speakerGain']!;
  }

  @override
  Future<void> stop() async {
    events.add('stop');
    await stopReply?.future;
  }

  @override
  Future<void> mic(bool enabled) async {
    events.add('mic:$enabled');
    await (enabled ? openMic : closeMic)?.future;
    if (!enabled && failMicOff) throw const RobotException('关麦失败');
  }

  @override
  Future<void> emergency() async {
    events.add('emergency');
    if (failEmergency) throw const RobotException('超时');
    if (inPlace) latched = true;
  }

  @override
  Future<void> stopMonitors() async => events.add('stopMonitors');
  @override
  Future<void> leave() async {
    events.add('leave');
    await super.leave();
  }
}

Future<_Desktop> _start(
  WidgetTester t, {
  bool enter = false,
  bool lan = false,
  int? count,
  Size size = const Size(1280, 768),
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  final robot = _Desktop()
    ..count = count
    ..lan = lan;
  await t.pumpWidget(PartnerApp(robot: robot));
  await t.tap(find.byKey(const Key('login-submit')));
  await t.pumpAndSettle();
  expect(find.byType(MonitorWall), findsOneWidget);
  if (enter) {
    await t.tap(find.byKey(const Key('monitor-DEMO-D1-01')));
    await t.pumpAndSettle();
    expect(find.text('进入设备控制？'), findsNothing);
    expect(find.text('进入控制'), findsNothing);
    expect(find.byType(ControlPage), findsOneWidget);
    expect(robot.events.removeLast(), 'stopMonitors');
    expect(t.widget<RobotVideo>(find.byType(RobotVideo)).control, isTrue);
    expect(find.text('390 kbps'), findsOneWidget);
    expect(find.textContaining('云端转发'), findsNothing);
    expect(find.textContaining('云端连接'), findsNothing);
    expect(find.textContaining('局域网直连'), findsNothing);
  }
  return robot;
}

List<String> _feeds(WidgetTester t) {
  final videos = t.widgetList<RobotVideo>(
    find.byType(RobotVideo, skipOffstage: false),
  );
  expect(videos.length, lessThanOrEqualTo(16));
  expect(videos.every((v) => !v.control), isTrue);
  return videos.map((v) => v.sn).toList();
}

class _MixedWall extends _Desktop {
  @override
  bool get demo => false;
  @override
  bool usesLan(String sn) => sn == 'TEST-1';
}

class _PhoneConsole extends _Desktop {
  @override
  bool get isPhoneConsole => true;
}

class _PadConsole extends _PhoneConsole {
  final keys = StreamController<GamepadKey?>(sync: true);
  @override
  Stream<GamepadKey?> get gamepadKeys => keys.stream;
  void key(GamepadButton button, bool down) =>
      keys.add((button: button, down: down));
  void press(GamepadButton button) {
    key(button, true);
    key(button, false);
  }

  final sticks = StreamController<GamepadSample?>(sync: true);
  Completer<void>? moveReply;
  @override
  Future<void> move(List<double> axes) async {
    await super.move(axes);
    await moveReply?.future;
  }

  @override
  Stream<GamepadSample?> get gamepad => sticks.stream;
  void push({double x = 0, double y = 0, double turn = 0}) =>
      sticks.add((left: Offset(x, y), turn: turn));
}

Future<_PadConsole> _openPad(
  WidgetTester t, {
  bool lan = false,
  bool go2 = false,
  Map<String, dynamic>? x1,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(920, 412);
  addTearDown(t.view.reset);
  final r = _PadConsole()
    ..lan = lan
    ..x1 = x1
    ..go2 = go2;
  await t.pumpWidget(PartnerApp(robot: r));
  for (final key in ['login-submit', 'monitor-DEMO-D1-01']) {
    await t.tap(find.byKey(Key(key)));
    await t.pumpAndSettle();
  }
  expect(r.sticks.hasListener, isTrue);
  expect(r.keys.hasListener, isTrue);
  addTearDown(r.keys.close);
  if (x1 != null) {
    expect(r.events, ['stopMonitors']);
    expect(r.motions, isEmpty);
  }
  r.events.clear();
  addTearDown(r.sticks.close);
  return r;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('182 手柄两处设置同步，重进控制与重启应用保留选择', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(920, 412);
    addTearDown(t.view.reset);
    final row = find.byKey(const Key('show-virtual-joysticks'));
    Future<void> click(Finder f) async {
      await t.ensureVisible(f);
      await t.tap(f);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }

    Future<void> start() async {
      await t.pumpWidget(PartnerApp(robot: _PhoneConsole()));
      await click(find.byKey(const Key('login-submit')));
    }

    await start();
    await click(find.byIcon(Icons.settings_outlined));
    await click(row);
    expect(t.widget<SwitchListTile>(row).value, isFalse);
    await click(find.byTooltip('关闭'));
    await click(find.byKey(const Key('monitor-DEMO-D1-01')));
    expect(find.byType(FloatingJoystick), findsNothing);
    await click(find.byKey(const Key('desktop-settings')));
    await click(find.byKey(const Key('settings-sticks')));
    expect(t.widget<SwitchListTile>(row).value, isFalse);
    await click(row);
    await click(find.byTooltip('收起工具'));
    expect(find.byType(FloatingJoystick), findsNWidgets(2));
    await click(find.byTooltip('结束控制'));
    await click(find.byIcon(Icons.settings_outlined));
    expect(t.widget<SwitchListTile>(row).value, isTrue);
    await click(row);
    await t.pumpWidget(const SizedBox.shrink());
    await start();
    await click(find.byKey(const Key('monitor-DEMO-D1-01')));
    expect(find.byType(FloatingJoystick), findsNothing);
    expect(find.byKey(const Key('official-emergency')), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final lan in [true, false]) {
    for (final (prefix, label) in [
      ('02A015', '智元 D1'),
      ('01A015', '智身 ZSL-1'),
    ]) {
      testWidgets('163 手柄控制页与调速窗口 $label lan=$lan', (t) async {
        final r = await _openPad(
          t,
          lan: lan,
          x1: {
            'driver': 'genisom_sdk',
            'model': 'XG',
            'state': 'ready',
            'transport': 'genisom_udp',
            'hardwareSn': '${prefix}DEMO00001',
            'generation': 'udp-1',
            'actions': [
              'joystick',
              'stop',
              'stand',
              'lie',
              'emergency',
              'move',
              'lowSpeed',
              'stay',
            ],
          },
        );
        expect(
          t.widget<Text>(find.byKey(const Key('control-body-model'))).data,
          label,
        );
        await t.tap(find.byKey(const Key('genisom-speed')));
        await t.pumpAndSettle();
        expect(find.text('$label 速度档位'), findsOneWidget);
        expect(r.motions, isEmpty);
        expect(r.events, isEmpty);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      });
    }
  }

  const x1 = {
    'driver': 'dobot_x1',
    'model': 'miniQuadW',
    'variant': 'wheeled',
    'state': 'ready',
    'generation': 'http1',
    'transport': 'http',
    'readOnly': false,
    'locked': false,
    'occupied': false,
    'actions': [
      'joystick',
      'stop',
      'emergency',
      'stand',
      'lie',
      'move',
      'lowSpeed',
      'stay',
      'dance',
    ],
  };
  for (final lan in [false, true]) {
    testWidgets('182 隐藏虚拟摇杆移除触摸区，保留实体双杆、松杆停车和急停 lan=$lan', (t) async {
      final r = await _openPad(t, lan: lan, x1: x1);
      r.checkedBody = r.inPlace = true;
      await t.pump(const Duration(milliseconds: 420));
      final sticks = find.byType(FloatingJoystick);
      expect(sticks, findsNWidgets(2));
      final centers = [t.getCenter(sticks.first), t.getCenter(sticks.last)];
      final video = t.element(find.byType(RobotVideo));
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      Future<void> toggle(bool before) async {
        await tap(find.byKey(const Key('desktop-settings')));
        await tap(find.byKey(const Key('settings-sticks')));
        final row = find.byKey(const Key('show-virtual-joysticks'));
        expect(t.widget<SwitchListTile>(row).value, before);
        await tap(row);
        expect(t.widget<SwitchListTile>(row).value, !before);
        await tap(find.byTooltip('收起工具'));
        expect(t.element(find.byType(RobotVideo)), same(video));
      }

      await toggle(true);
      expect(sticks, findsNothing);
      for (final center in centers) {
        await t.dragFrom(center, const Offset(30, -38));
        await t.pump();
      }
      expect(r.motions, isEmpty);
      expect(r.events, isEmpty);
      expect(r.sticks.hasListener, isTrue);
      r.push();
      r.push(y: 1, turn: -1);
      await t.pump();
      expect(r.motions.last, [0.0, 1.0, -1.0, 0.0]);
      r.push();
      await t.pumpAndSettle();
      expect(r.events.last, 'stop');
      await tap(find.byTooltip('切换全屏'));
      expect(sticks, findsNothing);
      await tap(find.byTooltip('退出全屏'));
      await toggle(false);
      expect(sticks, findsNWidgets(2));
      await toggle(true);
      await tap(find.byKey(const Key('official-emergency')));
      expect(r.events, contains('emergency'));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    });
    for (final stand in [false, true]) {
      testWidgets('X1-W ↑ 只在 stand 授权后单发，调速不触发姿态 lan=$lan stand=$stand', (
        t,
      ) async {
        final r = await _openPad(
          t,
          lan: lan,
          x1: {
            ...x1,
            'actions': [
              'joystick',
              'stop',
              'move',
              'lie',
              'emergency',
              if (stand) 'stand',
            ],
          },
        );
        r.checkedBody = true;
        await t.pump(const Duration(milliseconds: 420));
        expect(
          find.byKey(const Key('posture-stand')).hitTestable(),
          stand ? findsOneWidget : findsNothing,
        );
        expect(find.text('站起'), stand ? findsOneWidget : findsNothing);
        for (final key in [
          GamepadButton.up,
          GamepadButton.down,
          GamepadButton.left,
        ]) {
          r.key(key, true);
          await t.pumpAndSettle();
          for (var i = 0; i < 8; i++) {
            r.key(key, true);
            await t.pump(const Duration(milliseconds: 150));
          }
          r.key(key, false);
          await t.pumpAndSettle();
        }
        expect(r.events, [
          if (stand) 'checked:stand',
          'checked:lie',
          'checked:move',
        ]);
        r.events.clear();
        for (final key in [
          GamepadButton.right,
          GamepadButton.down,
          GamepadButton.up,
          GamepadButton.left,
        ]) {
          r.press(key);
          await t.pumpAndSettle();
        }
        expect(find.text('X1 速度档位'), findsNothing);
        expect(r.events, isEmpty);
        r.press(GamepadButton.up);
        await t.pumpAndSettle();
        expect(r.events, [if (stand) 'checked:stand']);
        expect(r.motions, isEmpty);
        await t.pumpWidget(const SizedBox());
      });
    }
    testWidgets('X1 只读保留监看，点击画面和设备信息均不可接管 lan=$lan', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(920, 412);
      addTearDown(t.view.reset);
      final r = _PadConsole()
        ..lan = lan
        ..x1 = {...x1, 'readOnly': true, 'actions': <String>[]};
      // These single-subscription streams deliberately never get a listener.
      addTearDown(() {
        unawaited(r.keys.close());
        unawaited(r.sticks.close());
      });
      await t.pumpWidget(PartnerApp(robot: r));
      await t.tap(find.byKey(const Key('login-submit')));
      await t.pumpAndSettle();
      expect(find.textContaining('X1 轮足 在线 · 只读'), findsOneWidget);
      expect(_feeds(t), ['DEMO-D1-01']);
      await t.tap(find.byKey(const Key('monitor-DEMO-D1-01')));
      await t.pumpAndSettle();
      expect(find.byType(ControlPage), findsNothing);
      expect(find.byKey(const Key('official-emergency')), findsNothing);
      expect(r.sticks.hasListener, isFalse);
      expect(r.keys.hasListener, isFalse);
      expect(r.events, isEmpty);
      await t.tap(find.byKey(const Key('monitor-info-DEMO-D1-01')));
      await t.pumpAndSettle();
      expect(find.text('设备管理'), findsOneWidget);
      expect(find.text('已连接 · 只读'), findsOneWidget);
      expect(find.text('申请控制'), findsNothing);
      expect(find.text('测试上装'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('X1-W 接入即锁定，拒绝保留锁定，解除后新推杆才生效 lan=$lan', (t) async {
      final r = await _openPad(t, lan: lan, x1: x1);
      r.checkedBody = r.inPlace = r.latched = true;
      await t.pump(const Duration(milliseconds: 420));
      expect(find.text('解除急停'), findsOneWidget);
      r.push();
      r.push(y: 1);
      r.press(GamepadButton.up);
      await t.pumpAndSettle();
      expect(r.motions, isEmpty);
      expect(r.events, isEmpty);
      r.push();
      for (final fail in [true, false]) {
        r.resetError = fail ? '上装拒绝解除急停 · 机身明确拒绝' : null;
        await t.tap(find.byKey(const Key('inline-reset')));
        await t.pumpAndSettle();
        final confirm = find.byKey(const Key('confirm-reset'));
        await t.ensureVisible(confirm);
        await t.tap(confirm);
        await t.pumpAndSettle();
        await t.pump(const Duration(milliseconds: 420));
        expect(
          find.textContaining('上装拒绝解除急停'),
          fail ? findsOneWidget : findsNothing,
        );
        expect(
          find.byKey(const Key('inline-reset')),
          fail ? findsOneWidget : findsNothing,
        );
      }
      expect(r.events, ['reset', 'reset']);
      r.push(y: 1);
      await t.pump();
      expect(r.motions, isEmpty);
      r.push();
      await t.tap(find.byKey(const Key('posture-stand')));
      await t.pumpAndSettle();
      expect(r.events, ['reset', 'reset', 'checked:stand', 'stop']);
      expect(r.motions, isEmpty);
      r.push(y: .1);
      await t.pump();
      expect(r.motions.single[1], closeTo(.1, .00001));
      expect(r.x1Ratios.single, 50);
      r.push();
      await t.pumpAndSettle();
      expect(r.events.last, 'stop');
      await t.pumpWidget(const SizedBox());
    });

    for (final kind in ['go2', 'genisom', 'x1']) {
      testWidgets('169 仅持续偏杆 500 ms 时提示，回中、断开立即消失 $kind lan=$lan', (t) async {
        final r = await _openPad(
          t,
          lan: lan,
          go2: kind == 'go2',
          x1: kind == 'x1' ? x1 : null,
        );
        final hint = find.textContaining('请将摇杆回中后再推');
        await t.pump(const Duration(milliseconds: 600));
        expect(hint, findsNothing);
        for (final center in [true, false]) {
          r.sticks.add(null);
          for (var i = 0; i < 5; i++) {
            r.push(y: 1);
            await t.pump(Duration(milliseconds: i == 4 ? 99 : 100));
          }
          expect(hint, findsNothing);
          await t.pump(const Duration(milliseconds: 1));
          expect(hint, findsOneWidget);
          expect(r.motions, isEmpty);
          if (center) {
            r.push();
          } else {
            r.sticks.add(null);
          }
          await t.pump();
          expect(hint, findsNothing);
        }
        r.push(y: 1);
        await t.pump(const Duration(milliseconds: 550));
        expect(hint, findsNothing);
        expect(r.motions, isEmpty);
        r.push();
        r.push(y: 1);
        await t.pump();
        expect(r.motions, isNotEmpty);
        r.push();
        await t.pumpAndSettle();
        expect(hint, findsNothing);
        await t.pumpWidget(const SizedBox());
      });
    }

    testWidgets('X1-W 接管无动作、无站起提示，回中后六向直接推杆 lan=$lan', (t) async {
      final r = await _openPad(t, lan: lan, x1: x1);
      r.checkedBody = r.inPlace = true;
      await t.pump(const Duration(milliseconds: 420));
      expect(find.textContaining('请先按'), findsNothing);
      expect(r.events, isEmpty);
      expect(r.motions, isEmpty);
      for (final sign in [1.0, -1.0]) {
        for (var axis = 0; axis < 3; axis++) {
          r.push();
          r.push(
            x: axis == 0 ? sign : 0,
            y: axis == 1 ? sign : 0,
            turn: axis == 2 ? sign : 0,
          );
          await t.pump();
          expect(r.motions.last, List<double>.filled(4, 0)..[axis] = sign);
          r.push();
          await t.pumpAndSettle();
        }
      }
      expect(r.events, List.filled(6, 'stop'));
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('X1-W 上键与左键均须收到回中确认，只接受回中后的新输入 lan=$lan', (t) async {
      final r = await _openPad(t, lan: lan, x1: x1);
      r.checkedBody = r.inPlace = true;
      await t.pump(const Duration(milliseconds: 420));
      for (final key in [GamepadButton.up, GamepadButton.left]) {
        final action = key == GamepadButton.up ? 'stand' : 'move';
        r.events.clear();
        r.motions.clear();
        // A held stick from before takeover must never start a movement.
        r.push(x: 1);
        r.press(key);
        await t.pumpAndSettle();
        expect(r.events, ['checked:$action']);
        expect(r.motions, isEmpty);
        expect(find.textContaining('回中'), findsNothing);
        r.stopReply = Completer<void>();
        r.push();
        r.push();
        r.push(y: 1);
        await t.pump();
        expect(r.events, ['checked:$action', 'stop']);
        r.stopReply!.complete();
        await t.pumpAndSettle();
        r.stopReply = null;
        r.push(y: 1);
        await t.pump();
        expect(r.motions, isEmpty);
        for (final value in [.1, 1.0]) {
          r.push();
          r.push(y: .049);
          r.push(y: value);
          await t.pump();
          expect(r.motions.last[1], closeTo(value, .00001));
          r.push();
          await t.pumpAndSettle();
        }
        expect(r.events, ['checked:$action', 'stop', 'stop', 'stop']);
        r.press(GamepadButton.down);
        await t.pumpAndSettle();
        expect(r.events.last, 'checked:lie');
      }
      r.motions.clear();
      r.push();
      r.press(GamepadButton.up);
      await t.pumpAndSettle();
      r.postureError = '上装未确认机身受理 · 机身响应超时，结果未知';
      r.press(GamepadButton.down);
      await t.pumpAndSettle();
      expect(find.textContaining('结果未知'), findsOneWidget);
      r.push(y: 1);
      await t.pump();
      expect(r.motions, isEmpty);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('X1-W 五项接管不强制按键，回中失败或被急停抢占不能放行 lan=$lan', (t) async {
      final r = await _openPad(
        t,
        lan: lan,
        x1: {
          ...x1,
          'actions': ['joystick', 'stop', 'move', 'lie', 'emergency'],
        },
      );
      r.checkedBody = r.inPlace = true;
      await t.pump(const Duration(milliseconds: 420));
      expect(find.textContaining('先按 ← 移动'), findsNothing);
      expect(find.textContaining('↑ 站起'), findsNothing);
      r.push();
      r.stopReply = Completer<void>();
      r.press(GamepadButton.left);
      await t.pump();
      r.stopReply!.completeError(const RobotException('回中失败'));
      await t.pumpAndSettle();
      expect(find.textContaining('回中未确认'), findsOneWidget);
      r.push(y: 1);
      await t.pump();
      expect(r.motions, isEmpty);
      r.push();
      r.stopReply = Completer<void>();
      r.press(GamepadButton.left);
      await t.pump();
      await t.tap(find.byKey(const Key('official-emergency')));
      await t.pump();
      r.stopReply!.complete();
      await t.pumpAndSettle();
      expect(find.byKey(const Key('inline-reset')), findsOneWidget);
      expect(r.events, [
        'checked:move',
        'stop',
        'checked:move',
        'stop',
        'emergency',
      ]);
      expect(find.textContaining('已受理，请推摇杆'), findsNothing);
      expect(r.motions, isEmpty);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('176 X1-W 等待停车时采样，只处理确认后的新方向 lan=$lan', (t) async {
      final r = await _openPad(t, lan: lan, x1: x1);
      r.checkedBody = r.inPlace = true;
      await t.pump(const Duration(milliseconds: 420));
      r.push();
      r.press(GamepadButton.up);
      await t.pumpAndSettle();
      r.push(y: 1);
      await t.pump();
      expect(r.motions.single, [0, 1, 0, 0]);
      r.stopReply = Completer<void>();
      r.push();
      // Keep changing directions through a status poll and the 500 ms hint.
      for (var i = 0; i < 8; ++i) {
        r.push(x: i.isEven ? 1 : -1, turn: .6);
        await t.pump(const Duration(milliseconds: 70));
      }
      expect(r.motions, hasLength(1));
      expect(r.events, ['checked:stand', 'stop', 'stop']);
      expect(find.textContaining('请将摇杆回中后再推'), findsNothing);
      r.stopReply!.complete();
      await t.pump(const Duration(milliseconds: 30));
      expect(r.motions, hasLength(1));
      r.push(x: .75, y: -.9, turn: -.4);
      await t.pump();
      expect(r.motions, hasLength(2));
      expect(r.motions.last, [.75, -.9, -.4, 0]);
      expect(r.x1Ratios.last, 50);
      await t.pump(const Duration(milliseconds: 29));
      expect(r.motions, hasLength(2));
      await t.pump(const Duration(milliseconds: 1));
      expect(r.motions, hasLength(3));
      r.push();
      await t.pumpAndSettle();
      expect(r.events, ['checked:stand', 'stop', 'stop', 'stop']);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('176 X1-W 等待中再松杆，回执不能驱动任何旧方向 lan=$lan', (t) async {
      final r = await _openPad(t, lan: lan, x1: x1);
      r.checkedBody = r.inPlace = true;
      await t.pump(const Duration(milliseconds: 420));
      r.push();
      r.push(turn: 1);
      await t.pump();
      r.stopReply = Completer<void>();
      r.push();
      r.push(y: 1);
      r.push();
      r.stopReply!.complete();
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(r.events, ['stop']);
      expect(r.motions, hasLength(1));
      r.push(y: -1);
      expect(r.motions.last, [0, -1, 0, 0]);
      r.push();
      await t.pumpWidget(const SizedBox());
    });

    for (final (profile, body, gain) in [
      ('176 X1-W', x1, 1.0),
      ('178 Go2', _Desktop.go2Chassis, 0.4),
      for (final prefix in ['02A015', '01A015'])
        (
          '178 XG $prefix',
          <String, dynamic>{
            'driver': 'genisom_sdk',
            'model': 'XG',
            'state': 'ready',
            'generation': 'udp-1',
            'hardwareSn': '${prefix}DEMO00001',
            'actions': [
              'joystick',
              'stop',
              'emergency',
              'move',
              'stand',
              'lie',
            ],
          },
          0.5,
        ),
    ]) {
      final wheel = body['driver'] == 'dobot_x1';
      if (!wheel) {
        for (final outcome in [
          'live',
          'released',
          'unverified',
          'changed',
          'recovering',
        ]) {
          testWidgets('$profile 停车接续 $outcome lan=$lan', (t) async {
            final r = await _openPad(t, lan: lan, x1: body);
            r.checkedBody = r.inPlace = true;
            r.metrics['padStopResume'] = outcome != 'unverified';
            await t.pump(const Duration(milliseconds: 420));
            r.push();
            r.push(turn: 1);
            await t.pump();
            expect(r.motions.single, [0, 0, gain, 0]);
            r.stopReply = Completer<void>();
            r.push();
            // Still receiving fresh sticks while one ordinary stop is pending.
            for (var i = 0; i < 8; i++) {
              r.push(x: i.isOdd ? 1 : -1, turn: 1);
              if (outcome == 'changed') r.metrics['padStopResume'] = false;
              if (outcome == 'recovering') {
                r.metrics['stopRecovering'] = true;
                r.metrics['dog'] = false;
              }
              await t.pump(const Duration(milliseconds: 70));
            }
            if (outcome == 'live')
              expect(find.textContaining('请将摇杆回中后再推'), findsNothing);
            if (outcome == 'released') r.push();
            expect(r.events.where((e) => e == 'stop'), hasLength(1));
            r.stopReply!.complete();
            await t.pump(const Duration(milliseconds: 30));
            expect(r.motions, hasLength(1));
            if (outcome != 'released') r.push(y: -1, turn: -.5);
            await t.pump();
            if (outcome == 'live') {
              expect(r.motions.last, [0, -gain, -gain * .5, 0]);
              r.push(x: 1);
              r.push(y: 1, turn: -1);
              await t.pump(const Duration(milliseconds: 19));
              expect(r.motions, hasLength(2));
              await t.pump(const Duration(milliseconds: 1));
              expect(r.motions, hasLength(3));
              expect(r.motions.last, [0, gain, -gain, 0]);
              r.push();
            } else {
              expect(r.motions, hasLength(1));
            }
            await t.pumpWidget(const SizedBox());
          });
        }
      }
      for (final reason in [
        'disconnect',
        'gap',
        'afterAckGap',
        'lostVideo',
        'epoch',
        'emergency',
        'failed',
        'focus',
      ]) {
        testWidgets('$profile $reason 作废停车期间的新推杆 lan=$lan', (t) async {
          final r = await _openPad(t, lan: lan, x1: body);
          r.metrics['padStopResume'] = !wheel;
          r.checkedBody = r.inPlace = true;
          await t.pump(const Duration(milliseconds: 420));
          r.push();
          r.push(x: 1);
          await t.pump();
          r.stopReply = Completer<void>();
          r.push();
          r.push(y: 1);
          await t.pump();
          switch (reason) {
            case 'disconnect':
              r.sticks.add(null);
            case 'gap':
              await t.pump(const Duration(milliseconds: 251));
            case 'lostVideo':
              r.video = false;
              await t.pump(const Duration(milliseconds: 400));
              r.video = true;
              await t.pump(const Duration(milliseconds: 400));
            case 'epoch':
              r.metrics['videoEpoch'] = 9;
              for (var n = 0; n < 6; ++n) {
                r.push(y: 1);
                await t.pump(const Duration(milliseconds: 70));
              }
            case 'emergency':
              await t.tap(find.byKey(const Key('official-emergency')));
              await t.pump();
              expect(r.events, contains('emergency'));
            case 'focus':
              t.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.inactive,
              );
              t.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.resumed,
              );
              await t.pump();
          }
          if (reason == 'failed') {
            r.stopReply!.completeError(const RobotException('停车失败'));
          } else {
            r.stopReply!.complete();
          }
          await t.pump();
          if (reason == 'afterAckGap')
            await t.pump(const Duration(milliseconds: 251));
          for (var n = 0; n < 9; ++n) {
            r.push(y: 1);
            await t.pump(const Duration(milliseconds: 70));
          }
          expect(r.motions, hasLength(1));
          if (reason == 'failed')
            expect(find.textContaining('停止未确认'), findsWidgets);
          if (reason == 'gap' ||
              reason == 'disconnect' ||
              reason == 'afterAckGap') {
            expect(find.textContaining('请将摇杆回中后再推'), findsOneWidget);
            r.push();
            r.push(turn: -1);
            expect(r.motions.last, [0, 0, -gain, 0]);
          }
          await t.pumpWidget(const SizedBox());
        });
      }
    }

    testWidgets('X1-W 三档全轴、调档、回中与急停互锁 lan=$lan', (t) async {
      final r = await _openPad(t, lan: lan, x1: x1);
      r.checkedBody = true;
      r.inPlace = true;
      await t.pump(const Duration(milliseconds: 420));
      Future<void> tap(GamepadButton b) async {
        r.press(b);
        await t.pumpAndSettle();
      }

      expect(find.text('50%'), findsOneWidget);
      expect(find.text('原地'), findsNothing);
      expect(find.text('dance'), findsNothing);
      for (final key in [
        GamepadButton.up,
        GamepadButton.down,
        GamepadButton.left,
      ]) {
        await tap(key);
      }
      expect(r.events, ['checked:stand', 'checked:lie', 'checked:move']);
      r.events.clear();
      r.push();
      await t.pumpAndSettle();
      expect(r.events, ['stop']);
      r.events.clear();
      for (final ratio in [50, 75, 100]) {
        if (ratio > 50) {
          await tap(GamepadButton.right);
          expect(find.text('X1 速度档位'), findsOneWidget);
          expect(find.text('摇杆输出比例'), findsOneWidget);
          expect(find.text('中速'), findsOneWidget);
          expect(find.text('75%'), findsWidgets);
          expect(find.text('30%'), findsNothing);
          expect(find.text('前进 m/s'), findsNothing);
          await tap(GamepadButton.down);
          await tap(GamepadButton.right);
        }
        expect(r.events, isEmpty);
        expect(find.text('$ratio%'), findsOneWidget);
        r.push(x: -.5, y: 1, turn: -1);
        r.press(GamepadButton.right);
        r.press(GamepadButton.down);
        await t.pump();
        expect(find.text('X1 速度档位'), findsOneWidget);
        expect(r.events, isEmpty);
        expect(r.motions.last, [-.5, 1, -1, 0]);
        expect(r.x1Ratios.last, ratio);
        expect(find.textContaining('前进 · 左移 · 左转'), findsOneWidget);
        r.stopReply = Completer<void>();
        r.push();
        r.press(GamepadButton.right);
        await t.pump();
        expect(find.text('X1 速度档位'), findsOneWidget);
        expect(r.events, ['stop']);
        expect(find.text('停车确认中   ← 取消'), findsOneWidget);
        r.stopReply!.complete();
        await t.pumpAndSettle();
        r.press(GamepadButton.left);
        await t.pumpAndSettle();
        expect(find.text('$ratio%'), findsOneWidget);
        r.events.clear();
      }
      await t.tap(find.byKey(const Key('official-emergency')));
      await t.pumpAndSettle();
      expect(r.events, contains('emergency'));
      final count = r.motions.length;
      r.push();
      r.push(y: 1);
      await tap(GamepadButton.up);
      expect(r.motions, hasLength(count));
      expect(r.events, isNot(contains('checked:stand')));
      expect(find.text('50%'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('安卓手柄十字键姿态、档位预选、确认、取消，避免长按连发 lan=$lan', (t) async {
      final r = await _openPad(t, lan: lan, go2: true);
      final labels = t
          .widgetList<KeyHint>(find.byType(KeyHint))
          .map((v) => v.label);
      expect(labels, unorderedEquals(['↑', '↓', '←', '→', 'A', 'B', 'X', 'Y']));
      for (final button in [
        GamepadButton.up,
        GamepadButton.down,
        GamepadButton.left,
      ]) {
        r.key(button, true);
        await t.pumpAndSettle();
        r.key(button, true);
        r.key(button, false);
        await t.pumpAndSettle();
      }
      expect(r.events, ['stand', 'lie', 'stay']);
      r.events.clear();
      Future<void> tap(GamepadButton b) async {
        r.press(b);
        await t.pumpAndSettle();
      }

      await tap(GamepadButton.right);
      expect(find.text('Go2 速度档位'), findsOneWidget);
      await tap(GamepadButton.down);
      await tap(GamepadButton.left);
      expect(find.text('Go2 速度档位'), findsNothing);
      expect(find.text('低速'), findsOneWidget);
      await tap(GamepadButton.right);
      await tap(GamepadButton.down);
      await tap(GamepadButton.down);
      await tap(GamepadButton.up);
      await tap(GamepadButton.right);
      expect(find.text('标准'), findsOneWidget);
      expect(r.events, isEmpty);
      r.push();
      r.push(y: 1);
      expect(r.events, ['gear-standard']);
      r.press(GamepadButton.right);
      r.press(GamepadButton.down);
      await t.pump();
      expect(find.text('Go2 速度档位'), findsOneWidget);
      expect(r.events, isNot(contains('lie')));
      r.push();
      await t.pumpAndSettle();
      await tap(GamepadButton.right);
      expect(find.text('高速'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      expect(r.keys.hasListener, isFalse);
    });

    testWidgets('掌机先判回中再缩放，小幅三轴有效 lan=$lan', (t) async {
      final r = await _openPad(t, lan: lan);
      r.push();
      r.push(x: .049, y: -.049, turn: .049);
      await t.pump();
      expect(r.motions, isEmpty);
      r.push(x: .05, y: -.08, turn: .06);
      await t.pump();
      expect(r.motions.last, [.025, -.04, .03, 0]);
      r.push();
      await t.pumpAndSettle();
      expect(r.events, ['stop']);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('智身掌机三档、组合满杆、预选取消、停车确认与急停 lan=$lan', (t) async {
      final r = await _openPad(t, lan: lan);
      Future<void> press(GamepadButton button) async {
        r.press(button);
        await t.pumpAndSettle();
      }

      expect(find.byKey(const Key('genisom-speed')), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      r.push();
      await press(GamepadButton.right);
      expect(find.text('智身 ZSL-1 速度档位'), findsOneWidget);
      expect(find.text('摇杆输出比例'), findsOneWidget);
      expect(find.text('中速'), findsOneWidget);
      expect(find.text('前进 m/s'), findsNothing);
      await press(GamepadButton.down);
      await press(GamepadButton.left);
      expect(find.text('50%'), findsOneWidget);
      expect(r.events, isEmpty);
      for (final ratio in [50, 75, 100]) {
        if (ratio > 50) {
          await press(GamepadButton.right);
          await press(GamepadButton.down);
          await press(GamepadButton.right);
        }
        expect(find.text('$ratio%'), findsOneWidget);
        expect(r.events, isEmpty);
        final gain = ratio / 100;
        r.push(x: 1, y: -1, turn: 1);
        await t.pump();
        expect(r.motions.last, [gain, -gain, gain, 0]);
        expect(find.textContaining('后退 · 右移 · 右转'), findsOneWidget);
        expect(r.x1Ratios, isEmpty);
        r.press(GamepadButton.right);
        r.press(GamepadButton.up);
        r.push(x: -1, y: 1, turn: -1);
        await t.pump(const Duration(milliseconds: 19));
        expect(r.motions.last, [gain, -gain, gain, 0]);
        await t.pump(const Duration(milliseconds: 1));
        expect(r.motions.last, [-gain, gain, -gain, 0]);
        r.push(x: -.5, y: .25, turn: -.75);
        await t.pump(const Duration(milliseconds: 20));
        expect(r.motions.last, [-.5 * gain, .25 * gain, -.75 * gain, 0]);
        expect(r.events, isEmpty);
        expect(find.text('智身 ZSL-1 速度档位'), findsOneWidget);
        r.stopReply = Completer<void>();
        r.push();
        await press(GamepadButton.right);
        expect(find.text('智身 ZSL-1 速度档位'), findsOneWidget);
        expect(r.events, ['stop']);
        expect(find.text('停车确认中   ← 取消'), findsOneWidget);
        r.stopReply!.complete();
        await t.pumpAndSettle();
        r.stopReply = null;
        r.press(GamepadButton.left);
        await t.pumpAndSettle();
        expect(find.text('$ratio%'), findsOneWidget);
        r.events.clear();
      }
      await t.tap(find.byKey(const Key('genisom-speed')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('genisom-gear-standard')));
      await t.pumpAndSettle();
      expect(find.text('75%'), findsOneWidget);
      final finger = await t.startGesture(
        t.getCenter(find.byKey(const Key('stick-left'))),
      );
      await finger.moveBy(const Offset(0, -120));
      expect(r.motions.last, [0, .75, 0, 0]);
      await finger.up();
      await t.pumpAndSettle();
      expect(r.events, ['stop']);
      await t.tap(find.byKey(const Key('official-emergency')));
      await t.pumpAndSettle();
      final count = r.motions.length;
      r.push();
      r.push(y: 1);
      await press(GamepadButton.right);
      expect(r.motions, hasLength(count));
      expect(r.events, contains('emergency'));
      expect(find.text('智身 ZSL-1 速度档位'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('安卓手柄智身原地移动和三档，B 画面、Y 灯光、X 文字面板，输入不误触 lan=$lan', (t) async {
      final r = await _openPad(t, lan: lan);
      Future<void> tap(GamepadButton b) async {
        r.press(b);
        await t.pumpAndSettle();
      }

      await tap(GamepadButton.left);
      await tap(GamepadButton.left);
      await tap(GamepadButton.right);
      expect(find.text('智身 ZSL-1 速度档位'), findsOneWidget);
      await tap(GamepadButton.left);
      expect(r.events, ['stay', 'move']);
      await tap(GamepadButton.b);
      expect(r.events.last, 'camera:pipOff');
      await tap(GamepadButton.b);
      expect(r.events.last, 'camera:pipOn');
      await tap(GamepadButton.y);
      expect(find.text('近光灯'), findsOneWidget);
      r.events.clear();
      await tap(GamepadButton.up);
      await tap(GamepadButton.a);
      expect(r.events, isEmpty);
      await tap(GamepadButton.y);
      expect(find.text('近光灯'), findsNothing);
      await tap(GamepadButton.x);
      expect(find.text('文字喊话'), findsWidgets);
      await t.enterText(find.byType(TextField).first, 'test');
      await tap(GamepadButton.down);
      await tap(GamepadButton.a);
      await tap(GamepadButton.b);
      expect(r.events, isEmpty);
      expect(r.motions, isEmpty);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('对讲期间调档不关麦，停车回执前不提交预选 lan=$lan', (t) async {
      final r = await _openPad(t, lan: lan);
      Future<void> tap(GamepadButton key) async {
        r.press(key);
        await t.pumpAndSettle();
      }

      r.push();
      r.key(GamepadButton.a, true);
      await t.pump();
      await tap(GamepadButton.right);
      await tap(GamepadButton.down);
      await tap(GamepadButton.right);
      expect(find.text('75%'), findsOneWidget);
      expect(r.events, ['mic:true']);
      r.key(GamepadButton.a, false);
      await t.pumpAndSettle();
      expect(r.events, ['mic:true', 'mic:false']);
      r.push(y: 1);
      await t.pump();
      r.press(GamepadButton.right);
      r.press(GamepadButton.down);
      r.press(GamepadButton.right);
      await t.pump(const Duration(milliseconds: 20));
      expect(r.motions.last, [0, .75, 0, 0]);
      final sent = r.motions.length;
      r.stopReply = Completer<void>();
      r.push();
      await tap(GamepadButton.right);
      r.push(y: 1);
      await t.pump();
      r.stopReply!.complete();
      await t.pumpAndSettle();
      await tap(GamepadButton.right);
      expect(find.text('智身 ZSL-1 速度档位'), findsOneWidget);
      expect(r.motions.length, sent);
      r.push();
      await tap(GamepadButton.right);
      expect(find.text('100%'), findsOneWidget);
      expect(r.motions.length, sent);
      r.push(y: 1);
      await t.pump();
      expect(r.motions.last, [0, 1, 0, 0]);
      r.push();
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('安卓手柄 A 与摇杆、空格、触屏各自释放，失联和后台关麦 lan=$lan', (t) async {
      final r = await _openPad(t, lan: lan);
      r.push();
      r.push(y: 1);
      r.key(GamepadButton.a, true);
      await t.pump();
      r.key(GamepadButton.a, true);
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pump();
      expect(r.events, ['mic:true']);
      r.key(GamepadButton.a, false);
      await t.pump();
      expect(r.events, ['mic:true', 'mic:false']);
      expect(r.motions, isNotEmpty);
      r.push();
      await t.pump();
      expect(r.events.last, 'stop');
      r.events.clear();
      final touch = await t.startGesture(
        t.getCenter(find.byKey(const Key('official-ptt'))),
      );
      await t.pump();
      r.press(GamepadButton.a);
      await t.pump();
      expect(r.events, ['mic:true']);
      await touch.up();
      await t.pump();
      expect(r.events.last, 'mic:false');
      r.events.clear();
      r.key(GamepadButton.a, true);
      await t.pump();
      r.keys.add(null);
      await t.pump();
      expect(r.events, ['mic:true', 'mic:false']);
      r.key(GamepadButton.a, true);
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      r.key(GamepadButton.a, false);
      expect(r.events, ['mic:true', 'mic:false', 'mic:true', 'mic:false']);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('安卓小屏换档时三个档位和确认键提示均可见', (t) async {
    final r = await _openPad(t, go2: true);
    t.view.physicalSize = const Size(640, 320);
    await t.pumpAndSettle();
    r.press(GamepadButton.right);
    await t.pumpAndSettle();
    expect(find.textContaining('→ 确认').hitTestable(), findsOneWidget);
    for (final gear in ['low', 'standard', 'high']) {
      expect(find.byKey(Key('go2-gear-$gear')).hitTestable(), findsOneWidget);
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('罗技 960×540 显示手柄帮助，不显示键盘方向提示', (t) async {
    final r = await _openPad(t, go2: true);
    t.view.physicalSize = const Size(960, 540);
    await t.pumpAndSettle();
    expect(
      t.widgetList<KeyHint>(find.byType(KeyHint)).map((h) => h.label),
      unorderedEquals(['↑', '↓', '←', '→', 'A', 'B', 'X', 'Y']),
    );
    expect(find.text('L'), findsNothing);
    await t.tap(find.byTooltip('手柄快捷键'));
    await t.pumpAndSettle();
    expect(find.text('平衡站立'), findsOneWidget);
    expect(find.text('左摇杆'), findsOneWidget);
    expect(find.text('键盘快捷键'), findsNothing);
    r.press(GamepadButton.up);
    expect(r.events, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  for (final lan in [false, true]) {
    testWidgets('上装独立测试 lan=$lan：入页禁动，禁止热插拔恢复，允许喊话与切镜', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(640, 360);
      addTearDown(t.view.reset);
      final r = _PadConsole()
        ..lan = lan
        ..dual = true
        ..detached = true;
      addTearDown(() {
        unawaited(r.sticks.close());
        unawaited(r.keys.close());
      });
      await t.pumpWidget(PartnerApp(robot: r));
      for (final key in ['login-submit', 'monitor-DEMO-D1-01']) {
        await t.tap(find.byKey(Key(key)));
        await t.pumpAndSettle();
      }
      expect(find.text('仅上装 · 运动已禁用'), findsOneWidget);
      expect(find.byKey(const Key('movement-mode')), findsOneWidget);
      expect(find.byKey(const Key('posture-stand')), findsOneWidget);
      expect(find.byKey(const Key('stick-right')), findsOneWidget);
      expect(find.byKey(const Key('stick-left')), findsOneWidget);
      r.events.clear();
      for (final connected in [false, true]) {
        r.lateDog = connected;
        await t.pump(const Duration(milliseconds: 500));
        for (final button in [
          GamepadButton.up,
          GamepadButton.down,
          GamepadButton.left,
          GamepadButton.right,
        ]) {
          r.press(button);
          await t.pump();
        }
        final finger = await t.startGesture(
          t.getCenter(find.byKey(const Key('stick-left'))),
        );
        await finger.moveBy(const Offset(0, -36));
        await finger.up();
        r.push();
        r.push(y: 1);
        for (final key in [
          LogicalKeyboardKey.keyW,
          LogicalKeyboardKey.digit9,
          LogicalKeyboardKey.altLeft,
        ]) {
          await t.sendKeyEvent(key);
        }
        await t.pump(const Duration(milliseconds: 100));
        r.push();
        expect(r.motions, isEmpty);
        expect(r.events, isEmpty);
        expect(t.widget<Text>(find.byKey(const Key('desktop-body'))).data, '—');
        expect(
          t.widget<Text>(find.byKey(const Key('desktop-battery'))).data,
          '—',
        );
      }
      await t.sendKeyEvent(LogicalKeyboardKey.keyL);
      await t.pumpAndSettle();
      expect(r.events, contains('camera:hd'));
      final talk = await t.startGesture(
        t.getCenter(find.byKey(const Key('official-ptt'))),
      );
      await t.pump(const Duration(milliseconds: 115));
      await talk.up();
      await t.pump();
      expect(r.events, containsAllInOrder(['mic:true', 'mic:false']));
      expect(r.events, isNot(contains('stop')));
      expect(r.motions, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('手机横屏点信号图标，弹窗拦截运动，取消保留原连接', (t) async {
    final r = await _openPad(t);
    for (final size in [
      const Size(915, 412),
      const Size(640, 360),
      const Size(490, 320),
    ]) {
      t.view.physicalSize = size;
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('desktop-network')));
      await t.pumpAndSettle();
      expect(find.text('上装网络'), findsOneWidget);
      expect(find.byKey(const Key('network-ip')).hitTestable(), findsOneWidget);
      await t.tap(find.byKey(const Key('network-cellular')));
      await t.pumpAndSettle();
      expect(find.textContaining('将关闭上装 Wi-Fi'), findsOneWidget);
      r.push(y: 1);
      await t.sendKeyEvent(LogicalKeyboardKey.keyW);
      await t.pump(const Duration(milliseconds: 120));
      r.push();
      expect(r.motions, isEmpty);
      await t.tap(find.byTooltip('关闭网络设置'));
      await t.pumpAndSettle();
      expect(find.text('上装网络'), findsNothing);
      expect(find.text('Wi-Fi'), findsOneWidget);
      expect(t.takeException(), isNull);
    }
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('左上角名称最多四个可见字符，缺省时显示 SN 后四位，不使用备注或旧别名', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(920, 412);
    addTearDown(t.view.reset);
    final r = _PhoneConsole();
    await r.login('demo', 'demo');
    for (final (sn, name, expected) in [
      ('DEMO-D1-01', '  东侧巡逻  ', '东侧巡逻'),
      ('DEMO-D1-02', '    ', '1-02'),
      ('DEMO-D1-01', '', '1-01'),
      ('X7', '', 'X7'),
      ('DEMO-D1-02', ' 未命名 ', '1-02'),
      ('DEMO-D1-01', ' DEMO-D1-01 ', '1-01'),
      ('DEMO-D1-02', ' 越疆 ', '越疆'),
      ('DEMO-D1-02', 'North-2', 'Nort'),
      ('DEMO-D1-01', '这是一条很长的名称用于检查顶部状态栏不会溢出', '这是一条'),
      ('DEMO-D1-02', '巡逻👩‍🚀甲乙', '巡逻👩‍🚀甲'),
    ]) {
      await t.pumpWidget(
        MaterialApp(
          home: ControlPage(
            key: ValueKey(sn),
            robot: r,
            device: RobotDevice(
              sn: sn,
              name: name,
              alias: '旧别名',
              remark: '设备备注',
            ),
          ),
        ),
      );
      await t.pump();
      final title = t.widget<Text>(
        find.byKey(const Key('control-device-label')),
      );
      expect(title.data, expected);
      final label = find.byKey(const Key('control-device-label'));
      final box = find
          .ancestor(of: label, matching: find.byType(FittedBox))
          .first;
      expect(
        t.getSize(box).width,
        lessThanOrEqualTo(4 * title.style!.fontSize!),
      );
      final fullName = name.trim();
      if (fullName != sn && fullName.characters.length > 4) {
        expect(find.byTooltip(fullName), findsOneWidget);
        expect(find.text(fullName), findsNothing);
        await t.longPress(label);
        await t.pump(const Duration(milliseconds: 250));
        expect(find.text(fullName, findRichText: true), findsOneWidget);
        await t.pump(const Duration(seconds: 3));
        await t.pumpAndSettle();
      } else {
        expect(find.byTooltip(expected), findsOneWidget);
      }
      expect(title.maxLines, 1);
      expect(title.overflow, TextOverflow.ellipsis);
      expect(t.takeException(), isNull);
    }
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('六项状态图标与局域网设备名称同屏，缺失值不借用 SoC', (t) async {
    final r = await _openPad(t, lan: true, go2: true);
    r.metrics = const {
      'power': 0,
      'cpuTemperature': 51.24,
      'boardTemperature': 44.1,
      'temperature': 61.89,
      'latencyMs': 0,
      'videoKbps': 2100,
      'network': 'wifi',
      'wifiRssiDbm': -52,
    };
    for (final width in [1280.0, 920.0, 640.0, 490.0]) {
      t.view.physicalSize = Size(width, 360);
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      final bar = find.byKey(const Key('control-status-bar'));
      final text = t
          .widgetList<Text>(
            find.descendant(of: bar, matching: find.byType(Text)),
          )
          .map((w) => w.data)
          .toList();
      expect(
        text,
        containsAll(['-52 dBm', '0%', '51.2°C', '61.9°C', '2.10 Mbps', '0 ms']),
      );
      for (final metric in ['battery', 'cpu', 'body']) {
        final value = t.widget<Text>(find.byKey(Key('desktop-$metric')));
        expect(value.style?.color, Colors.white);
      }
      final icon = find.descendant(
        of: bar,
        matching: find.byIcon(Icons.battery_std_rounded),
      );
      expect(t.widget<Icon>(icon).color, Colors.orangeAccent);
      if (width >= 570) expect(text, contains('测试 G'));
      final metrics = text.where((value) => value != '测试 G');
      expect(metrics.join(), isNot(matches(RegExp(r'[\u3400-\u9fff]'))));
      expect(t.takeException(), isNull);
    }
    r.metrics = const {
      'cpuTemperature': null,
      'temperature': -100,
      'boardTemperature': 42.1,
      'power': 101,
      'videoKbps': -1,
      'latencyMs': -2,
    };
    await t.pump(const Duration(milliseconds: 500));
    await t.pump();
    for (final metric in ['battery', 'cpu', 'body', 'latency', 'rate']) {
      expect(t.widget<Text>(find.byKey(Key('desktop-$metric'))).data, '—');
    }
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final lan in [true, false]) {
    for (final physical in [true, false]) {
      testWidgets('摇杆首帧立即发送，持续 50 Hz，回中立即停车 physical=$physical lan=$lan', (
        t,
      ) async {
        final r = await _openPad(t, lan: lan, go2: true);
        TestGesture? finger;
        if (physical) {
          r.push();
          r.push(y: 1);
        } else {
          finger = await t.startGesture(
            t.getCenter(find.byKey(const Key('stick-left'))),
          );
          await finger.moveBy(const Offset(0, -120));
        }
        expect(r.motions, hasLength(1));
        await t.pump(const Duration(milliseconds: 19));
        expect(r.motions, hasLength(1));
        await t.pump(const Duration(milliseconds: 1));
        expect(r.motions, hasLength(2));
        for (var i = 2; i < 50; i++) {
          // Android 只在轴值变化时发事件，续报与采样时间相互独立。
          if (physical && i % 4 == 0) r.push(y: 1);
          await t.pump(const Duration(milliseconds: 20));
        }
        await t.pump(const Duration(milliseconds: 19));
        expect(r.motions, hasLength(50));
        expect(r.motions, everyElement(equals([0, .4, 0, 0])));
        expect(r.events, everyElement('gear-low'));
        if (physical) {
          r.push();
        } else {
          await finger!.up();
        }
        expect(r.events.last, 'stop');
        await t.pump(const Duration(milliseconds: 300));
        expect(r.motions, hasLength(50));
        await t.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('慢回执时跳过占用周期，只发最新方向，回中不等回执 lan=$lan', (t) async {
      final r = await _openPad(t, lan: lan);
      r.moveReply = Completer<void>();
      r.push();
      r.push(x: 1);
      for (final x in [.8, .2, -.2, -.5]) {
        r.push(x: x);
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(r.motions, [
        [.5, 0, 0, 0],
      ]);
      r.moveReply!.complete();
      await t.pump();
      r.moveReply = Completer<void>();
      await t.pump(const Duration(milliseconds: 20));
      expect(r.motions, [
        [.5, 0, 0, 0],
        [-.25, 0, 0, 0],
      ]);
      r.push();
      expect(r.events, ['stop']);
      r.moveReply!.complete();
      await t.pump(const Duration(milliseconds: 200));
      expect(r.motions, hasLength(2));
      await t.pumpWidget(const SizedBox.shrink());
    });

    for (final go2 in [true, false]) {
      testWidgets('实体摇杆复用虚拟杆轴序、档位和回中停车 lan=$lan go2=$go2', (t) async {
        final r = await _openPad(t, lan: lan, go2: go2);
        r.push(y: 1); // 接管前的偏移不能恢复
        r.push(x: .03, y: -.04, turn: .01);
        expect(r.motions, isEmpty);
        r.push(x: -.5, y: .5, turn: 1);
        final gain = go2 ? .4 : .5;
        expect(r.motions.single, [-gain / 2, gain / 2, gain, 0]);
        if (go2) expect(r.events, contains('gear-low'));
        for (var i = 0; i < 6; i++) {
          r.push(x: -.5, y: .5, turn: 1);
          await t.pump(const Duration(milliseconds: 70));
        }
        expect(r.motions.length, greaterThan(3));
        r.push(turn: -1);
        await t.pump(const Duration(milliseconds: 100));
        expect(r.motions.last, [0, 0, -gain, 0]);
        expect(r.events, isNot(contains('stop')));
        r.push(x: .5, y: -.5);
        await t.pump(const Duration(milliseconds: 100));
        expect(r.motions.last, [gain / 2, -gain / 2, 0, 0]);
        r.push();
        r.push();
        expect(r.events.where((e) => e == 'stop'), hasLength(1));
        final n = r.motions.length;
        await t.pump(const Duration(milliseconds: 330));
        expect(r.motions, hasLength(n));
        await t.pumpWidget(const SizedBox.shrink());
        expect(r.sticks.hasListener, isFalse);
      });
    }
  }

  testWidgets('169 掌机过期先停车，持续偏杆只提示一次，松杆清除，真实错误可见', (t) async {
    final r = await _openPad(t);
    r.nextMotionError = '云端运动指令已过期，请松开后重新操作';
    r.push();
    r.push(y: 1);
    await t.pump();
    expect(r.events, contains('stop'));
    expect(find.textContaining('云端运动指令'), findsNothing);
    for (var i = 0; i < 6; i++) {
      r.push(y: 1);
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(r.motions, hasLength(1));
    expect(find.textContaining('请将摇杆回中后再推'), findsOneWidget);
    r.push();
    await t.pump();
    expect(find.textContaining('回中'), findsNothing);
    r.nextMotionError = '设备已被其他终端控制';
    r.push(x: 1);
    await t.pump();
    expect(r.motions, hasLength(2));
    expect(find.textContaining('设备已被其他终端控制'), findsOneWidget);
    r.push();
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('169 桌面按键过期不重复发送，不残留回中提示，新按键才恢复', (t) async {
    final r = await _start(t, enter: true);
    r.nextMotionError = '云端运动指令已过期，请松开后重新操作';
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyW);
    await t.pump();
    expect(r.events, contains('stop'));
    for (var i = 0; i < 6; i++) {
      await t.sendKeyRepeatEvent(LogicalKeyboardKey.keyW);
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(r.motions, hasLength(1));
    expect(find.textContaining('云端运动指令'), findsNothing);
    expect(find.textContaining('回中'), findsNothing);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyW);
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyD);
    await t.pump();
    expect(r.motions.last, [.4, 0, 0, 0]);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyD);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('实体杆失联、超时或画面中断后保持偏转不能自动恢复', (t) async {
    final r = await _openPad(t);
    for (final interrupted in ['lost', 'timeout', 'video', 'focus']) {
      r.push();
      r.push(y: 1);
      await t.pump();
      expect(r.motions.last, [0, .5, 0, 0]);
      r.events.clear();
      switch (interrupted) {
        case 'lost':
          r.sticks.add(null);
        case 'timeout':
          await t.pump(const Duration(milliseconds: 260));
        case 'video':
          r.video = false;
          for (var i = 0; i < 7; i++) {
            r.push(y: 1);
            await t.pump(const Duration(milliseconds: 70));
          }
          r.video = true;
          await t.pump(const Duration(milliseconds: 450));
        case 'focus':
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }
      await t.pump();
      expect(r.events, contains('stop'), reason: interrupted);
      final n = r.motions.length;
      r.push(x: 1);
      await t.pump(const Duration(milliseconds: 110));
      expect(r.motions, hasLength(n), reason: interrupted);
      r.push();
      r.push(x: 1);
      expect(r.motions.last, [.5, 0, 0, 0], reason: interrupted);
      r.push();
      await t.pump();
    }
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('实体杆与触控不抢占，喊话独立，急停清除实体输入', (t) async {
    final r = await _openPad(t, go2: true, lan: true);
    r.push();
    final left = t.getCenter(find.byKey(const Key('stick-left')));
    final finger = await t.startGesture(left);
    await finger.moveBy(const Offset(0, -120));
    r.push(turn: 1);
    await t.pump(const Duration(milliseconds: 110));
    expect(r.motions.last, [0, .4, 0, 0]);
    await finger.up();
    await t.pump();
    final n = r.motions.length;
    r.push(turn: 1);
    await t.pump();
    expect(r.motions, hasLength(n));
    r.push();
    r.push(turn: 1);
    await t.pump();
    final touch = await t.startGesture(left);
    await touch.moveBy(const Offset(0, -120));
    await touch.up();
    final talk = await t.startGesture(
      t.getCenter(find.byKey(const Key('official-ptt'))),
    );
    await t.pump(const Duration(milliseconds: 115));
    expect(r.events, contains('mic:true'));
    expect(r.motions.last, [0, 0, .4, 0]);
    r.push();
    await t.pump();
    expect(r.events.last, 'stop');
    expect(r.events, isNot(contains('mic:false')));
    await talk.up();
    await t.pump();
    expect(r.events, contains('mic:false'));
    r.push(y: -1);
    await t.pump();
    expect(r.motions.last, [0, -.4, 0, 0]);
    await t.tap(find.byKey(const Key('official-emergency')));
    await t.pump();
    expect(r.events, contains('emergency'));
    final after = r.motions.length;
    r.push(y: -1);
    await t.pump(const Duration(milliseconds: 110));
    expect(r.motions, hasLength(after));
    await t.pumpWidget(const SizedBox.shrink());
  });
  final desktops = TargetPlatformVariant({
    TargetPlatform.windows,
    TargetPlatform.macOS,
  });
  for (final phone in [false, true]) {
    testWidgets('Go2 三档只在松手停车后选择 phone=$phone', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = phone
          ? const Size(640, 320)
          : const Size(1280, 768);
      addTearDown(t.view.reset);
      final robot = (phone ? _PhoneConsole() : _Desktop())
        ..go2 = true
        ..dual = true;
      await t.pumpWidget(PartnerApp(robot: robot));
      Future<void> tap(String key) async {
        final f = find.byKey(Key(key));
        await t.ensureVisible(f);
        await t.tap(f);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }

      await tap('login-submit');
      await tap('monitor-DEMO-D1-01');
      expect(find.byKey(const Key('go2-speed')), findsOneWidget);
      expect(find.text('低速'), findsOneWidget);
      for (final gear in ['low', 'standard', 'high']) {
        if (gear != 'low') {
          final start = robot.motions.length;
          if (phone) {
            await tap('go2-speed');
          } else {
            await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
            await t.pumpAndSettle();
          }
          expect(find.text('3.8'), findsOneWidget);
          await tap('go2-gear-$gear');
          expect(robot.motions.length, start);
        }
        if (!phone) {
          await t.sendKeyDownEvent(LogicalKeyboardKey.keyW);
          await t.pump();
          await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
          await t.pump(const Duration(milliseconds: 110));
          expect(find.text('3.8'), findsNothing);
          expect(robot.events.last, 'gear-$gear');
          expect(robot.motions.last, [0, .4, 0, 0]);
          await t.sendKeyUpEvent(LogicalKeyboardKey.keyW);
          await t.pumpAndSettle();
          expect(robot.events.last, 'stop');
        }
      }
      expect(find.text('高速'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    });
  }
  for (final size in [
    const Size(803, 360),
    const Size(640, 320),
    const Size(920, 412),
  ]) {
    testWidgets('安卓横屏 $size 监看、设置、全屏和解除在同一页完成', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      final robot = _PhoneConsole()
        ..dual = true
        ..checkedBody = true
        ..inPlace = true;
      await t.pumpWidget(PartnerApp(robot: robot));
      expect(find.byKey(const Key('desktop-login-cover')), findsOneWidget);
      final hero = find.descendant(
        of: find.byKey(const Key('desktop-login-cover')),
        matching: find.byType(Image),
      );
      final photo = t.getRect(hero);
      expect(photo.width / photo.height, closeTo(2, .001));
      final caption = t.getRect(find.text('机器人超视距安防模组'));
      final submit = t.getRect(find.byKey(const Key('login-submit')));
      // Leave the antennas right of the title and the feet above the bottom.
      expect(caption.bottom, lessThan(photo.top + photo.height * .33));
      expect(caption.right, lessThan(photo.left + photo.width * .288));
      expect(photo.top + photo.height * .20, greaterThan(0));
      expect(photo.top + photo.height * .86, lessThan(size.height));
      expect(photo.left + photo.width * .14, greaterThan(0));
      expect(photo.left + photo.width * .424, lessThan(submit.left));
      expect(photo.right, greaterThanOrEqualTo(size.width));
      Future<void> tap(Finder target) async {
        await t.ensureVisible(target);
        await t.tap(target);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }

      await tap(find.byKey(const Key('login-submit')));
      expect(find.byType(MonitorWall), findsOneWidget);
      expect(t.widget<Text>(find.text('设备监控')).style!.fontSize, 16);
      await tap(find.byKey(const Key('monitor-DEMO-D1-01')));
      final video = t.element(find.byType(RobotVideo));
      expect(find.text('进入设备控制？'), findsNothing);
      final settings = find.byKey(const Key('desktop-settings'));
      final emergency = find.byKey(const Key('official-emergency'));
      expect(t.getSize(settings).height, 44);
      expect(t.getSize(settings).width, greaterThanOrEqualTo(48));
      expect(t.getSize(find.byTooltip('切换全屏')).width, 48);
      expect(t.getSize(emergency), const Size(104, 42));
      expect(
        t
            .widget<Text>(
              find.descendant(of: settings, matching: find.text('设置')),
            )
            .style!
            .fontSize,
        size.width < 700 ? 12 : 12.5,
      );
      expect(
        t
            .widget<Text>(
              find.descendant(of: emergency, matching: find.text('STOP')),
            )
            .style!
            .fontSize,
        15,
      );
      final ptt = find.byKey(const Key('official-ptt'));
      for (final release in ['up', 'cancel', 'drag']) {
        final before = robot.events.length;
        final press = await t.startGesture(t.getCenter(ptt));
        await t.pump(const Duration(milliseconds: 100));
        expect(robot.events.skip(before), ['mic:true']);
        if (release == 'cancel') {
          await press.cancel();
        } else {
          if (release == 'drag') await press.moveBy(const Offset(0, -80));
          await press.up();
        }
        await t.pump(const Duration(milliseconds: 50));
        expect(robot.events.skip(before), ['mic:true', 'mic:false']);
        expect(t.element(find.byType(RobotVideo)), same(video));
      }
      await tap(find.byTooltip('切换全屏'));
      expect(find.byKey(const Key('official-emergency')), findsOneWidget);
      await tap(find.byTooltip('退出全屏'));
      expect(t.element(find.byType(RobotVideo)), same(video));
      await tap(find.byKey(const Key('desktop-settings')));
      expect(find.text('镜头切换与校准'), findsNothing);
      await tap(find.byKey(const ValueKey('settings-V')));
      expect(find.text('机器人音量'), findsOneWidget);
      expect(find.byKey(const ValueKey('micGain')), findsNothing);
      for (final key in ['speakerGain', 'apply-volume']) {
        final bounds = t.getRect(find.byKey(ValueKey(key)));
        expect(bounds.top, greaterThan(48));
        expect(bounds.bottom, lessThanOrEqualTo(size.height - 52));
      }
      await tap(find.byTooltip('收起工具'));
      await tap(find.byKey(const Key('official-emergency')));
      await tap(find.byKey(const Key('inline-reset')));
      await tap(find.byKey(const Key('confirm-reset')));
      expect(t.element(find.byType(RobotVideo)), same(video));
      expect(robot.events, contains('reset'));
      expect(robot.motions, isEmpty);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('166 进入控制前保持原图，授权拒绝后清除并返回监看', (t) async {
    final robot = await _start(t);
    final approval = robot.approval = Completer<bool>();
    await t.tap(find.byKey(const Key('monitor-DEMO-D1-01')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('preview:DEMO-D1-01'), findsOneWidget);
    expect(find.byType(ControlPage), findsNothing);
    approval.complete(false);
    await t.pumpAndSettle();
    expect(robot.events, contains('cancel-preview'));
    expect(find.text('preview:DEMO-D1-01'), findsNothing);
    expect(find.byType(ControlPage), findsNothing);
    expect(find.byType(MonitorWall), findsOneWidget);
    expect(robot.motions, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('监看墙只标记每台设备的连接方式，不显示全局切换', (t) async {
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final robot = _MixedWall()..count = 2;
    for (final width in [800.0, 960.0, 1280.0, 1440.0]) {
      t.view.physicalSize = Size(width, 720);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MonitorWall(
              robot: robot,
              devices: await robot.devices(),
              onOpen: (_) {},
              onSettings: () {},
              initiallyPaused: true,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const Key('desktop-connection-mode')), findsNothing);
      expect(find.byTooltip('连接方式 · 云端'), findsOneWidget);
      expect(find.byTooltip('连接方式 · 局域网'), findsOneWidget);
      expect(t.takeException(), isNull);
    }
  });
  testWidgets('上装急停时不重复发站立，原页确认解除后仅响应新按键', (t) async {
    final robot = await _start(t, enter: true);
    robot.checkedBody = true;
    await t.pump(const Duration(milliseconds: 420));
    robot.latched = true;
    await t.sendKeyEvent(LogicalKeyboardKey.digit9);
    await t.pump(const Duration(milliseconds: 420));
    expect(find.textContaining('设备已急停'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.digit9);
    await t.sendKeyEvent(LogicalKeyboardKey.keyW);
    expect(robot.motions, isEmpty);
    expect(robot.events, ['checked:stand']);
    await t.sendKeyEvent(LogicalKeyboardKey.keyI);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('inline-reset')));
    await t.pumpAndSettle();
    final accept = find.byKey(const Key('confirm-reset'));
    final check = find.byKey(const Key('site-checked'));
    expect(t.widget<FilledButton>(accept).onPressed, isNotNull);
    expect(check, findsNothing);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyW);
    await t.ensureVisible(accept);
    await t.tap(accept);
    await t.pumpAndSettle();
    expect(robot.events, ['checked:stand']);
    expect(find.textContaining('请松开所有控制键'), findsOneWidget);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyW);
    expect(check, findsNothing);
    await t.tap(accept);
    await t.pumpAndSettle();
    expect(find.textContaining('上装已确认解除急停'), findsOneWidget);
    expect(find.byType(ControlPage), findsOneWidget);
    expect(robot.events, ['checked:stand', 'reset', 'leave']);
    expect(robot.motions, isEmpty);
    await t.sendKeyEvent(LogicalKeyboardKey.digit9);
    expect(robot.events.last, 'checked:stand');
    await t.sendKeyEvent(LogicalKeyboardKey.keyW);
    expect(robot.motions, hasLength(1));
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('本页急停后点解除先刷新授权，现场确认前不发送解除或运动', (t) async {
    final robot = await _start(t, enter: true);
    robot.checkedBody = true;
    await t.pump(const Duration(milliseconds: 420));
    final page = t.state(find.byType(ControlPage));
    final firstKey = t.widget<RobotVideo>(find.byType(RobotVideo)).key;
    final slot = t.getRect(find.byKey(const Key('official-emergency')));
    expect(find.text('RESET'), findsNothing);
    await t.tap(find.byKey(const Key('official-emergency')));
    await t.pumpAndSettle();
    expect(robot.events, ['emergency']);
    expect(find.text('STOP'), findsNothing);
    expect(find.text('RESET'), findsOneWidget);
    expect(t.getRect(find.byKey(const Key('inline-reset'))), slot);
    await t.tap(find.byKey(const Key('inline-reset')));
    await t.pumpAndSettle();
    expect(t.widget<RobotVideo>(find.byType(RobotVideo)).key, isNot(firstKey));
    expect(robot.events, ['emergency', 'leave']);
    await t.sendKeyEvent(LogicalKeyboardKey.digit9);
    await t.sendKeyEvent(LogicalKeyboardKey.keyW);
    expect(robot.motions, isEmpty);
    final accept = find.byKey(const Key('confirm-reset'));
    expect(t.widget<FilledButton>(accept).onPressed, isNotNull);
    expect(find.byKey(const Key('site-checked')), findsNothing);
    await t.ensureVisible(accept);
    await t.tap(accept);
    await t.pumpAndSettle();
    expect(robot.events, ['emergency', 'leave', 'reset', 'leave']);
    expect(t.state(find.byType(ControlPage)), same(page));
    expect(robot.motions, isEmpty);
    expect(find.byKey(const Key('inline-reset')), findsNothing);
    expect(t.getRect(find.byKey(const Key('official-emergency'))), slot);
    await t.sendKeyEvent(LogicalKeyboardKey.digit9);
    expect(robot.events.last, 'checked:stand');
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('云端解除丢回执后原页重试，不重建视频，不自动恢复旧输入', (t) async {
    final robot = await _start(t, enter: true);
    robot.inPlace = robot.checkedBody = robot.rejectReset = true;
    await t.pump(const Duration(milliseconds: 420));
    final original = t.element(find.byType(RobotVideo));
    await t.tap(find.byKey(const Key('official-emergency')));
    await t.pumpAndSettle();
    for (final fail in [true, false]) {
      robot.rejectReset = fail;
      await t.tap(find.byKey(const Key('inline-reset')));
      await t.pumpAndSettle();
      final confirm = find.byKey(const Key('confirm-reset'));
      await t.ensureVisible(confirm);
      await t.tap(confirm);
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 420));
      expect(t.element(find.byType(RobotVideo)), same(original));
      expect(find.textContaining('主画面离线'), findsNothing);
      expect(
        find.textContaining('解除未确认'),
        fail ? findsOneWidget : findsNothing,
      );
      if (fail) await t.sendKeyEvent(LogicalKeyboardKey.keyW);
      expect(robot.motions, isEmpty);
    }
    expect(robot.events, ['emergency', 'reset', 'reset']);
    expect(find.byKey(const Key('official-emergency')), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('急停无回执时保留急停并封锁动作，重试成功后才允许核对解除', (t) async {
    final robot = await _start(t, enter: true, size: const Size(960, 640));
    robot.checkedBody = robot.failEmergency = true;
    await t.pump(const Duration(milliseconds: 420));
    await t.tap(find.byKey(const Key('desktop-settings')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('camera-1-0')));
    await t.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsWidgets);
    await t.tap(find.byKey(const Key('official-emergency')));
    await t.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNothing);
    expect(find.textContaining('急停未确认'), findsOneWidget);
    expect(find.byKey(const Key('inline-reset')), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.keyW);
    await t.sendKeyEvent(LogicalKeyboardKey.digit9);
    expect(robot.motions, isEmpty);
    expect(robot.events, ['emergency']);
    robot.failEmergency = false;
    await t.tap(find.byKey(const Key('official-emergency')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('inline-reset')), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.altLeft);
    await t.pumpAndSettle();
    expect(robot.events, ['emergency', 'emergency', 'emergency']);
    expect(find.byKey(const Key('confirm-reset')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('上装的急停状态已变化，旧的现场确认随之失效', (t) async {
    final robot = await _start(t, enter: true);
    robot.checkedBody = robot.latched = true;
    await t.pump(const Duration(milliseconds: 420));
    await t.tap(find.byKey(const Key('inline-reset')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('site-checked')), findsNothing);
    robot.latched = false;
    await t.pump(const Duration(milliseconds: 420));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('confirm-reset')), findsNothing);
    expect(find.text('RESET'), findsNothing);
    expect(find.byKey(const Key('official-emergency')), findsOneWidget);
    expect(robot.events, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('桌面全屏往返保留控制页和视频，Esc 优先关面板、退全屏，最后退出控制', (t) async {
    const channel = MethodChannel('cn.qyrobot.remotecontrol/window');
    final calls = <String>[];
    final messenger = t.binding.defaultBinaryMessenger;
    bool fullscreen = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'toggleFullscreen') {
        fullscreen = !fullscreen;
        return null;
      }
      expect(call.method, 'restoreWindow');
      final previous = fullscreen;
      fullscreen = false;
      return previous;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final robot = await _start(t, enter: true);
    final page = t.state(find.byType(ControlPage));
    final video = t.element(find.byType(RobotVideo));
    for (final size in [
      const Size(1586, 992),
      const Size(960, 640),
      const Size(1920, 1080),
    ]) {
      await t.tap(find.byTooltip('切换全屏'));
      t.view.physicalSize = size;
      await t.pumpAndSettle();
      expect(t.state(find.byType(ControlPage)), same(page));
      expect(t.element(find.byType(RobotVideo)), same(video));
      expect(robot.events, isEmpty);
    }
    expect(calls, List.filled(3, 'toggleFullscreen'));
    expect(fullscreen, isTrue);
    calls.clear();
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyW);
    await t.pump();
    await t.tap(find.byTooltip('切换全屏'));
    expect(calls, isEmpty);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyW);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.keyF);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(fullscreen, isTrue);
    expect(calls, isEmpty);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(calls, ['restoreWindow']);
    expect(fullscreen, isFalse);
    expect(t.state(find.byType(ControlPage)), same(page));
    expect(t.element(find.byType(RobotVideo)), same(video));
    expect(robot.events, ['stop']);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(robot.events, endsWithPair('stop', 'leave'));
    expect(calls, List.filled(3, 'restoreWindow'));
    await t.pumpWidget(const SizedBox());
  }, variant: desktops);

  testWidgets('解除回执迟到不得覆盖新的急停', (t) async {
    final robot = await _start(t, enter: true);
    robot.checkedBody = robot.latched = true;
    robot.resetResponse = Completer<void>();
    await t.pump(const Duration(milliseconds: 420));
    await t.tap(find.byKey(const Key('inline-reset')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('site-checked')), findsNothing);
    final accept = find.byKey(const Key('confirm-reset'));
    await t.ensureVisible(accept);
    await t.tap(accept);
    await t.pump();
    await t.tap(find.byKey(const Key('official-emergency')));
    await t.pumpAndSettle();
    robot.resetResponse!.complete();
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.digit9);
    expect(robot.events, ['reset', 'emergency']);
    expect(find.byKey(const Key('inline-reset')), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('刷新前设备变更，不能重用刚才的确认', (t) async {
    final robot = await _start(t, enter: true);
    robot.checkedBody = true;
    await t.pump(const Duration(milliseconds: 420));
    await t.tap(find.byKey(const Key('official-emergency')));
    await t.pumpAndSettle();
    robot.count = 1;
    await t.tap(find.byKey(const Key('inline-reset')));
    await t.pumpAndSettle();
    expect(find.textContaining('设备离线、底盘已更换或无控制权限'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.digit9);
    expect(robot.events, ['emergency']);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('断流清除现场确认，解除超时保留锁定和急停入口', (t) async {
    final robot = await _start(t, enter: true);
    robot.checkedBody = robot.latched = robot.rejectReset = true;
    await t.pump(const Duration(milliseconds: 420));
    await t.sendKeyEvent(LogicalKeyboardKey.keyI);
    await t.pumpAndSettle();
    final open = find.byKey(const Key('inline-reset'));
    final check = find.byKey(const Key('site-checked'));
    final accept = find.byKey(const Key('confirm-reset'));
    await t.tap(open);
    await t.pumpAndSettle();
    expect(check, findsNothing);
    robot.video = false;
    await t.pump(const Duration(milliseconds: 410));
    await t.pumpAndSettle();
    expect(accept, findsNothing);
    robot.video = true;
    await t.pump(const Duration(milliseconds: 410));
    await t.pumpAndSettle();
    await t.tap(open);
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(accept).onPressed, isNotNull);
    expect(check, findsNothing);
    await t.ensureVisible(accept);
    await t.tap(accept);
    await t.pumpAndSettle();
    expect(find.textContaining('解除急停未确认'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.digit9);
    await t.sendKeyEvent(LogicalKeyboardKey.altLeft);
    await t.pumpAndSettle();
    expect(robot.events, ['reset', 'emergency']);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('跨端音量同步，草稿与外部更新独立，仅提交本端修改', (t) async {
    final robot = await _start(t, enter: true);
    final board = {'speakerGain': 2.2};
    robot.boardGains = board;
    final other = _Desktop()..boardGains = board;
    expect(robot.gainReads, 0);
    await t.sendKeyEvent(LogicalKeyboardKey.keyV);
    await t.pumpAndSettle();
    expect(find.text('22%'), findsOneWidget);
    final slider = t.widget<Slider>(find.byKey(const ValueKey('speakerGain')));
    expect(slider.max, 100);
    expect(slider.value, 22);
    expect(find.text('机器人音量'), findsOneWidget);
    expect(find.byKey(const ValueKey('micGain')), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.audioVolumeUp);
    await t.sendKeyEvent(LogicalKeyboardKey.audioVolumeDown);
    await t.pumpAndSettle();
    expect(find.text('22%'), findsOneWidget);
    expect(robot.events, isEmpty);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    await other.action('speakerGain', '10.0');
    await t.pump(const Duration(milliseconds: 1250));
    await t.pumpAndSettle();
    expect(find.text('100% → 27%'), findsOneWidget);
    expect(robot.events, isEmpty);
    final reads = robot.gainReads;
    await t.tap(find.byKey(const Key('apply-volume')));
    await t.pumpAndSettle();
    expect(robot.gainReads, reads + 1);
    expect(robot.events, ['speakerGain']);
    expect(await other.robotVolume(), 2.7);
    expect(find.text('27%'), findsOneWidget);
    await other.action('speakerGain', '0');
    await t.pump(const Duration(milliseconds: 1250));
    await t.pumpAndSettle();
    expect(find.text('0%'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    final last = robot.gainReads;
    await t.pump(const Duration(seconds: 4));
    expect(robot.gainReads, last);
    await t.pumpWidget(const SizedBox());
  }, variant: desktops);

  testWidgets('音量回执只认上装，旧读数和失败不能覆盖新值', (t) async {
    final robot = await _start(t, enter: true);
    robot.boardGains = {'speakerGain': 2.0};
    await t.sendKeyEvent(LogicalKeyboardKey.keyV);
    await t.pumpAndSettle();
    final old = Completer<double>();
    robot.nextRead = old;
    await t.pump(const Duration(milliseconds: 1250));
    await t.pumpAndSettle();
    expect(robot.nextRead, isNull);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    final verify = Completer<double>();
    robot.nextRead = verify;
    await t.tap(find.byKey(const Key('apply-volume')));
    await t.pumpAndSettle();
    expect(find.text('正在核对'), findsOneWidget);
    expect(find.text('25%'), findsNothing);
    verify.complete(3.3);
    await t.pumpAndSettle();
    old.complete(2.0);
    await t.pumpAndSettle();
    expect(find.text('33%'), findsOneWidget);
    expect(find.text('以当前读数为准'), findsOneWidget);
    robot.noGains = true;
    await t.pump(const Duration(milliseconds: 1250));
    await t.pumpAndSettle();
    expect(find.text('33%'), findsNothing);
    expect(find.text('未读到机器人音量'), findsOneWidget);
    expect(
      t.widget<Slider>(find.byKey(const ValueKey('speakerGain'))).onChanged,
      isNull,
    );
    robot.noGains = false;
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.text('25%'), findsOneWidget);
    expect(robot.events, ['speakerGain']);
    await t.pumpWidget(const SizedBox());
  }, variant: desktops);

  testWidgets('桌面键帽与实际按键一致，灯光音量和面板可用键盘操作', (t) async {
    final robot = await _start(t, enter: true, size: const Size(960, 640));
    Iterable<String> stickKeys(String side) => t
        .widgetList<KeyHint>(
          find.descendant(
            of: find.byKey(Key('stick-$side')),
            matching: find.byType(KeyHint),
          ),
        )
        .map((key) => key.label);
    expect(stickKeys('left'), ['W', 'S', 'A', 'D']);
    expect(stickKeys('right'), ['Q', 'E']);
    final hints = t
        .widgetList<KeyHint>(find.byType(KeyHint))
        .map((key) => key.label);
    expect(
      hints,
      containsAll([
        '空格',
        'Shift',
        defaultTargetPlatform == TargetPlatform.macOS ? 'Option' : 'Alt',
        'F',
        'T',
        '9',
        '0',
        'B',
        'W',
        'S',
        'Q',
        'E',
        'A',
        'D',
      ]),
    );
    Future<void> press(LogicalKeyboardKey key) async {
      await t.sendKeyEvent(key);
      await t.pumpAndSettle();
    }

    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(LogicalKeyboardKey.tab);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    expect(robot.events, isEmpty);
    await press(LogicalKeyboardKey.keyF);
    expect(find.text('近光灯'), findsOneWidget);
    expect(
      t.widgetList<KeyHint>(find.byType(KeyHint)).map((hint) => hint.label),
      containsAll(['Esc', '1', '2', '3', '4', '5', 'R']),
    );
    await press(LogicalKeyboardKey.digit1);
    expect((await robot.lightStatus()).near, isTrue);
    await press(LogicalKeyboardKey.digit2);
    expect((await robot.lightStatus()).far, isTrue);
    await press(LogicalKeyboardKey.digit3);
    expect((await robot.lightStatus()).warn, isTrue);
    await press(LogicalKeyboardKey.digit4);
    await press(LogicalKeyboardKey.digit5);
    await press(LogicalKeyboardKey.keyR);
    expect((await robot.lightStatus()).warn, isFalse);
    expect((await robot.lightStatus()).near, isFalse);
    expect((await robot.lightStatus()).far, isFalse);
    await press(LogicalKeyboardKey.keyW);
    expect(robot.motions, isEmpty);
    await press(LogicalKeyboardKey.escape);
    await press(LogicalKeyboardKey.keyV);
    await press(LogicalKeyboardKey.arrowUp);
    expect(robot.events, ['nearOn', 'farOn', 'warnOn', 'warnMode', 'allOff']);
    await t.tap(find.byKey(const Key('apply-volume')));
    await t.pumpAndSettle();
    expect(robot.events, [
      'nearOn',
      'farOn',
      'warnOn',
      'warnMode',
      'allOff',
      'speakerGain',
    ]);
    await press(LogicalKeyboardKey.escape);
    await press(LogicalKeyboardKey.keyI);
    expect(find.text('刷新网络'), findsNothing);
    expect(find.text('连接状态'), findsNothing);
    expect(find.byTooltip('连接状态 · I'), findsNothing);
    expect(find.byTooltip('离线演示'), findsOneWidget);
    await press(LogicalKeyboardKey.slash);
    expect(find.text('键盘快捷键'), findsOneWidget);
    await press(LogicalKeyboardKey.escape);
    expect(find.byType(ControlPage), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  }, variant: desktops);

  testWidgets('摄像头仅显示参数表，旧校准和镜头快捷键无效', (t) async {
    final robot = await _start(t, enter: true);
    await t.sendKeyEvent(LogicalKeyboardKey.keyC);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('apply-camera')), findsOneWidget);
    expect(find.byKey(const Key('advanced-camera')), findsNothing);
    for (final label in ['镜头切换与校准', '前后校准', '返回参数', '设置画质', '低延迟', '高清']) {
      expect(find.textContaining(label), findsNothing);
    }
    for (final key in [
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit0,
      LogicalKeyboardKey.keyU,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
    ]) {
      await t.sendKeyEvent(key);
      await t.pumpAndSettle();
    }
    expect(robot.events, isEmpty);
    expect(robot.motions, isEmpty);
    expect(find.byKey(const Key('apply-camera')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('底栏 B 轮换布局，L 交换，空格仅喊话，9 和 0 各触发一次姿态', (t) async {
    final robot = await _start(t, enter: true);
    final video = t.element(find.byType(RobotVideo));
    expect(find.text('双屏'), findsOneWidget);
    for (final (title, mode) in [
      ('单屏', 'pipOff'),
      ('画中画', 'pipOn'),
      ('双屏', 'splitOn'),
    ]) {
      expect(find.text('B'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.keyB);
      await t.pumpAndSettle();
      expect(robot.events, endsWithPair('stop', 'camera:$mode'));
      expect(find.text(title), findsOneWidget);
      expect(t.element(find.byType(RobotVideo)), same(video));
      if (title == '画中画') {
        expect(
          find.descendant(
            of: find.byKey(const Key('swap-inset')),
            matching: find.text('L'),
          ),
          findsOneWidget,
        );
        await t.sendKeyEvent(LogicalKeyboardKey.keyL);
        await t.pumpAndSettle();
        expect(robot.events, endsWithPair('stop', 'camera:rear'));
      }
    }
    robot.events.clear();
    await t.sendKeyEvent(LogicalKeyboardKey.keyX);
    await t.sendKeyEvent(LogicalKeyboardKey.digit1);
    expect(robot.events, isEmpty);
    for (final key in [
      LogicalKeyboardKey.digit9,
      LogicalKeyboardKey.digit0,
      LogicalKeyboardKey.space,
    ]) {
      await t.sendKeyDownEvent(key);
      await t.pump();
      await t.sendKeyRepeatEvent(key);
      await t.pump();
      await t.sendKeyUpEvent(key);
      await t.pumpAndSettle();
    }
    expect(robot.events, ['stand', 'lie', 'mic:true', 'mic:false']);
    expect(robot.motions, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  for (final lan in [false, true]) {
    testWidgets('急停保持视频，四宫格和前后双摄同步侧摄开关 lan=$lan', (t) async {
      final robot = await _start(t, enter: true, lan: lan);
      robot.checkedBody = robot.latched = robot.inPlace = true;
      await t.pump(const Duration(milliseconds: 500));
      final video = t.element(find.byType(RobotVideo));
      for (final title in ['左右双屏', '四宫格', '画中画', '四宫格', '左右双屏']) {
        await t.tap(find.byTooltip('画面布局'));
        await t.pumpAndSettle();
        await t.tap(find.text(title).last);
        await t.pumpAndSettle();
        final sides = (await robot.cameraInfo()).sides!;
        expect(sides, (left: title == '四宫格', right: title == '四宫格'));
        expect(t.element(find.byType(RobotVideo)), same(video));
        expect(robot.latched, isTrue);
        expect(robot.motions, isEmpty);
        expect(robot.events, isNot(contains('reset')));
      }
      await t.pumpWidget(const SizedBox());
    });
    testWidgets('四宫格点选放大经过停车，保持同一会话 lan=$lan', (t) async {
      final robot = await _start(t, enter: true, lan: lan);
      final video = t.element(find.byType(RobotVideo));
      for (final mode in ['left', 'right', 'rear', 'front']) {
        await t.tap(find.byTooltip('画面布局'));
        await t.pumpAndSettle();
        await t.tap(find.text('四宫格'));
        await t.pumpAndSettle();
        expect(robot.events, endsWithPair('stop', 'camera:gridOn'));
        for (final d in ['前', '后', '左', '右']) {
          expect(find.text('模拟${d}摄'), findsOneWidget);
        }
        await t.tap(find.byKey(ValueKey('quad-zoom-$mode')));
        await t.pumpAndSettle();
        expect(robot.events, endsWithPair('stop', 'camera:$mode'));
        expect(find.byKey(ValueKey('quad-zoom-$mode')), findsNothing);
        expect(t.element(find.byType(RobotVideo)), same(video));
      }
      expect(robot.motions, isEmpty);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('桌面双画面、画中画及主副交换保留停车流程', (t) async {
    final robot = await _start(t, enter: true);
    robot.dual = true;
    await t.pump(const Duration(milliseconds: 410));
    await t.pump();
    final video = t.element(find.byType(RobotVideo));
    expect(find.text('双屏'), findsOneWidget);
    await t.tap(find.byTooltip('画面布局'));
    await t.pumpAndSettle();
    expect(find.text('单屏'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
    for (final (key, mode) in [
      (LogicalKeyboardKey.keyB, 'pipOff'),
      (LogicalKeyboardKey.keyP, 'pipOn'),
      (LogicalKeyboardKey.keyL, 'hd'),
    ]) {
      await t.sendKeyEvent(key);
      await t.pumpAndSettle();
      expect(robot.events, endsWithPair('stop', 'camera:$mode'));
      expect(t.element(find.byType(RobotVideo)), same(video));
    }
    expect(robot.motions, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('文字喊话输入快捷字母不会移动，组合键发送后 Esc 收起', (t) async {
    final robot = await _start(t, enter: true);
    await t.sendKeyEvent(LogicalKeyboardKey.keyT);
    await t.pumpAndSettle();
    final field = find.byType(TextField).first;
    await t.enterText(field, '测试消息');
    await t.sendKeyEvent(LogicalKeyboardKey.keyW);
    await t.sendKeyEvent(LogicalKeyboardKey.keyT);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.sendKeyEvent(LogicalKeyboardKey.digit9);
    await t.sendKeyEvent(LogicalKeyboardKey.digit0);
    await t.sendKeyEvent(LogicalKeyboardKey.keyB);
    await t.pump();
    expect(robot.motions, isEmpty);
    expect(robot.events, isEmpty);
    expect(find.byType(TextField), findsWidgets);
    final modifier = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await t.sendKeyDownEvent(modifier);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(modifier);
    await t.pumpAndSettle();
    expect(t.widget<TextField>(field).controller!.text, isEmpty);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(ControlPage), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  }, variant: desktops);

  for (final size in [const Size(1280, 720), const Size(800, 520)]) {
    testWidgets('桌面监看墙仅订阅当前页可见、在线且启用的设备 $size', (t) async {
      await _start(t, count: 10, size: size);
      expect(_feeds(t), hasLength(8));
      expect(find.text('1 / 1'), findsOneWidget);
      expect(
        t
            .widgetList<RobotVideo>(find.byType(RobotVideo))
            .every((v) => v.wallPreview),
        isTrue,
      );
      expect(
        t
            .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
            .selected,
        {12},
      );
      final firstVideo = find.byWidgetPredicate(
        (w) => w is RobotVideo && w.sn == 'TEST-0',
      );
      final firstElement = t.element(firstVideo);
      for (final count in [9, 4, 16, 1]) {
        await t.tap(find.text('$count 格'));
        await t.pump();
        expect(t.element(firstVideo), same(firstElement));
        await t.pumpAndSettle();
        expect(t.element(firstVideo), same(firstElement));
      }
      expect(_feeds(t), ['TEST-0']);
      expect(
        t.widget<RobotVideo>(find.byType(RobotVideo)).wallPreview,
        isFalse,
      );
      await t.tap(find.text('4 格'));
      await t.pumpAndSettle();
      expect(_feeds(t), ['TEST-0', 'TEST-1']);
      await t.tap(find.byTooltip('下一屏'));
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 30));
        expect(_feeds(t).length, lessThanOrEqualTo(4));
      }
      expect(_feeds(t), ['TEST-4', 'TEST-5', 'TEST-6', 'TEST-7']);
      await t.tap(find.text('仅在线'));
      await t.pumpAndSettle();
      expect(_feeds(t), ['TEST-0', 'TEST-1', 'TEST-4', 'TEST-5']);
      await t.enterText(find.byKey(const Key('monitor-search')), '仓储');
      await t.pumpAndSettle();
      expect(_feeds(t), ['TEST-8']);
      await t.enterText(find.byKey(const Key('monitor-search')), '未知');
      await t.pumpAndSettle();
      expect(_feeds(t), isEmpty);
      await t.tap(find.byTooltip('清空搜索'));
      await t.pumpAndSettle();
      expect(_feeds(t), hasLength(4));
      await t.tap(find.text('暂停监看'));
      await t.pumpAndSettle();
      expect(_feeds(t), isEmpty);
      await t.tap(find.text('16 格'));
      await t.pumpAndSettle();
      expect(_feeds(t), isEmpty);
      await t.tap(find.text('恢复监看'));
      await t.pumpAndSettle();
      expect(_feeds(t), hasLength(8));
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('单格监控长按拖到翻页箭头可跨屏排序，不进入控制', (t) async {
    await _start(t, count: 4);
    await t.tap(find.text('1 格'));
    await t.pumpAndSettle();
    final item = find.byKey(const Key('monitor-TEST-0'));
    final drag = await t.startGesture(t.getCenter(item));
    await t.pump(const Duration(milliseconds: 600));
    await drag.moveTo(t.getCenter(find.byTooltip('下一屏')));
    await t.pump();
    await drag.up();
    await t.pumpAndSettle();
    expect(find.text('2 / 4'), findsOneWidget);
    expect(_feeds(t), ['TEST-0']);
    await t.tap(find.byTooltip('上一屏'));
    await t.pumpAndSettle();
    expect(_feeds(t), ['TEST-1']);
    expect(find.byType(ControlPage), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('从监控直接进设置，返回后保留筛选、布局、页码和暂停状态', (t) async {
    await _start(t, count: 10);
    expect(find.byTooltip('返回设备列表'), findsNothing);
    await t.tap(find.text('4 格'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('monitor-search')), 'TEST-');
    await t.tap(find.text('仅在线'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('下一屏'));
    await t.pumpAndSettle();
    final page = _feeds(t);
    expect(page, hasLength(4));
    await t.tap(find.text('暂停监看'));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.settings_outlined));
    await t.pumpAndSettle();
    expect(find.text('退出登录'), findsOneWidget);
    expect(find.byType(MonitorWall, skipOffstage: false), findsNothing);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('TEST-'), findsOneWidget);
    expect(_feeds(t), isEmpty);
    await t.tap(find.text('恢复监看'));
    await t.pumpAndSettle();
    expect(_feeds(t), page);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('普通失焦保留只读监看，隐藏释放，恢复时保持页码与筛选', (t) async {
    final robot = await _start(t, count: 24);
    expect(_feeds(t), hasLength(14));
    await t.tap(find.text('仅在线'));
    await t.pumpAndSettle();
    expect(_feeds(t), hasLength(16));
    await t.tap(find.byTooltip('下一屏'));
    await t.pumpAndSettle();
    final second = _feeds(t);
    expect(second, hasLength(6));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(_feeds(t), second);
    final oldFeeds = t.elementList(find.byType(RobotVideo)).toList();
    expect(robot.events, isEmpty);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    // Flutter 隐藏后可停止绘制，必须在下一帧之前主动关闭媒体会话。
    expect(robot.events, ['stopMonitors']);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(oldFeeds.every((e) => !e.mounted), isTrue);
    expect(_feeds(t), second);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('后摄监看须主动确认，先释放再重建，不改变板端配置或暂停状态', (t) async {
    final robot = await _start(t, count: 10);
    final choice = find.byKey(const Key('monitor-rear'));
    expect(robot.preferRearPreview, isFalse);
    final oldFeeds = t.elementList(find.byType(RobotVideo)).toList();
    await t.tap(choice);
    await t.pumpAndSettle();
    expect(find.textContaining('核对画面方向'), findsOneWidget);
    expect(robot.events, isEmpty);
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(robot.preferRearPreview, isFalse);
    expect(oldFeeds.every((e) => e.mounted), isTrue);
    await t.tap(choice);
    await t.pumpAndSettle();
    await t.tap(find.text('确认切换'));
    await t.pumpAndSettle();
    expect(oldFeeds.every((e) => !e.mounted), isTrue);
    expect(robot.events, ['stopMonitors']);
    expect(robot.preferRearPreview, isTrue);
    expect(_feeds(t), hasLength(8));
    await t.tap(find.text('暂停监看'));
    await t.pumpAndSettle();
    await t.tap(choice);
    await t.pumpAndSettle();
    expect(robot.events, ['stopMonitors', 'stopMonitors']);
    expect(robot.preferRearPreview, isFalse);
    expect(_feeds(t), isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('宽屏设置不重建控制视频，更改码率需应用且先停车', (t) async {
    final robot = await _start(t, enter: true, size: const Size(960, 640));
    final video = find.byType(RobotVideo);
    final original = t.element(video);
    await t.tap(find.byKey(const Key('desktop-settings')));
    await t.pumpAndSettle();
    expect(t.element(video), same(original));
    expect(t.getSize(video).width, 960);
    expect(find.text('设置'), findsNWidgets(2));
    expect(find.text('镜头切换与校准'), findsNothing);
    for (final (lens, values) in [
      (1, ['720p', '30 fps', '1600 kbps']),
      (2, ['720p', '10 fps', '400 kbps']),
    ]) {
      for (final (i, value) in values.indexed) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey('camera-$lens-$i')),
            matching: find.text(value),
          ),
          findsOneWidget,
        );
      }
    }
    final picker = find.byKey(const ValueKey('camera-1-2'));
    await t.ensureVisible(picker);
    await t.tap(picker);
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byType(MenuItemButton),
        matching: find.text('800 kbps'),
      ),
    );
    await t.pumpAndSettle();
    expect((await robot.cameraInfo()).cameras.first.target, isNull);
    expect(robot.events, isEmpty);
    final apply = find.byKey(const Key('apply-camera'));
    await t.ensureVisible(apply);
    await t.tap(apply);
    await t.pumpAndSettle();
    expect(robot.events, ['stop']);
    expect((await robot.cameraInfo()).cameras.first.target?.kbps, 800);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(t.element(video), same(original));
    expect(t.getSize(video).width, 960);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('设置标签保持绿色，关闭时恢复；参数按确认快照依次写入', (t) async {
    final robot = await _start(t, enter: true);
    final button = find.byKey(const Key('desktop-settings'));
    Color? color() => t
        .widget<Material>(
          find.descendant(of: button, matching: find.byType(Material)).first,
        )
        .color;
    expect(color(), consoleSurface);
    await t.tap(button);
    await t.pumpAndSettle();
    expect(color(), consoleTeal);
    await t.tap(find.byKey(const Key('settings-V')));
    await t.pumpAndSettle();
    expect(color(), consoleTeal);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.tap(find.byKey(const Key('settings-C')));
    await t.pumpAndSettle();
    expect(color(), consoleTeal);
    for (final i in [1, 2]) {
      final picker = find.byKey(ValueKey('camera-$i-2'));
      await t.ensureVisible(picker);
      await t.tap(picker);
      await t.pumpAndSettle();
      await t.tap(
        find.descendant(
          of: find.byType(MenuItemButton),
          matching: find.text('1600 kbps'),
        ),
      );
      await t.pumpAndSettle();
    }
    expect(robot.events, isEmpty);
    final apply = find.byKey(const Key('apply-camera'));
    await t.ensureVisible(apply);
    await t.tap(apply);
    await t.pumpAndSettle();
    expect(robot.events, ['stop']);
    final lenses = (await robot.cameraInfo()).cameras;
    expect(lenses.take(2).map((l) => l.target?.kbps), [1600, 1600]);
    expect(lenses.last.target, isNull);
    await t.tap(button);
    await t.pumpAndSettle();
    expect(color(), consoleSurface);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('长按 W 连续续发前进，系统重复按键不插入停车，松开后不重放', (t) async {
    final robot = await _start(t, enter: true);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyW);
    await t.pump();
    for (var i = 0; i < 170; i++) {
      if (i >= 5) await t.sendKeyRepeatEvent(LogicalKeyboardKey.keyW);
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(robot.events, isEmpty);
    expect(robot.motions, hasLength(171));
    expect(robot.motions, everyElement(equals([0, .4, 0, 0])));
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyW);
    await t.pump(const Duration(milliseconds: 600));
    expect(robot.events, ['stop']);
    expect(robot.motions, hasLength(171));
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('桌面按键使用四轴控制，松开只保留其他按键，全部松开停车', (t) async {
    const window = MethodChannel('cn.qyrobot.remotecontrol/window');
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(window, (call) async {
      expect(call.method, 'restoreWindow');
      return false;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(window, null));
    final robot = await _start(t, enter: true);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyW);
    await t.pump();
    expect(robot.motions.last, [0, .4, 0, 0]);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyA);
    await t.pump();
    expect(robot.motions.last, [-.4, .4, 0, 0]);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyE);
    await t.pump();
    expect(robot.motions.last, [-.4, .4, .4, 0]);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyW);
    await t.pump();
    expect(robot.motions.last, [-.4, 0, .4, 0]);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyA);
    await t.pump();
    expect(robot.motions.last, [0, 0, .4, 0]);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyE);
    await t.pump();
    expect(robot.events, ['stop']);
    await t.sendKeyEvent(LogicalKeyboardKey.digit9);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.space);
    await t.pump();
    await t.sendKeyUpEvent(LogicalKeyboardKey.space);
    await t.pump();
    expect(robot.events, ['stop', 'stand', 'stay', 'mic:true', 'mic:false']);
    robot.dual = true;
    await t.pump(const Duration(milliseconds: 410));
    await t.sendKeyEvent(LogicalKeyboardKey.keyL);
    await t.pump();
    expect(robot.events, endsWithPair('stop', 'camera:hd'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(robot.events.last, 'leave');
    expect(find.byType(MonitorWall), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  const move = LogicalKeyboardKey.keyW, talk = LogicalKeyboardKey.space;
  for (final lan in [false, true]) {
    for (final talkFirst in [false, true]) {
      testWidgets('移动与空格独立按松 lan=$lan talkFirst=$talkFirst', (t) async {
        final robot = await _start(t, enter: true, lan: lan);
        final video = t.element(find.byType(RobotVideo));
        final first = talkFirst ? talk : move;
        final second = talkFirst ? move : talk;
        await t.sendKeyDownEvent(first);
        await t.pump();
        await t.sendKeyDownEvent(second);
        await t.pump(const Duration(milliseconds: 120));
        expect(robot.events, ['mic:true']);
        expect(robot.motions.last, [0, .4, 0, 0]);
        await t.sendKeyRepeatEvent(talk);
        await t.sendKeyEvent(LogicalKeyboardKey.keyT);
        await t.sendKeyEvent(LogicalKeyboardKey.digit9);
        await t.sendKeyUpEvent(first);
        await t.pump();
        final samples = robot.motions.length;
        await t.pump(const Duration(milliseconds: 120));
        expect(robot.events, ['mic:true', talkFirst ? 'mic:false' : 'stop']);
        expect(robot.motions.length > samples, talkFirst);
        await t.sendKeyUpEvent(second);
        await t.pump();
        expect(robot.events, [
          'mic:true',
          if (talkFirst) 'mic:false',
          'stop',
          if (!talkFirst) 'mic:false',
        ]);
        expect(t.element(find.byType(RobotVideo)), same(video));
        await t.pumpWidget(const SizedBox.shrink());
      }, variant: desktops);
    }
  }

  for (final lan in [false, true]) {
    testWidgets('安卓 Go2 左杆右后平移、右杆左转，松开右杆只清转向 lan=$lan', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(920, 412);
      addTearDown(t.view.reset);
      final robot = _PhoneConsole()
        ..lan = lan
        ..go2 = true;
      await t.pumpWidget(PartnerApp(robot: robot));
      for (final key in ['login-submit', 'monitor-DEMO-D1-01']) {
        await t.tap(find.byKey(Key(key)));
        await t.pumpAndSettle();
      }
      final left = await t.startGesture(
        t.getCenter(find.byKey(const Key('stick-left'))),
      );
      await left.moveBy(const Offset(16, 12));
      await t.pump();
      final translation = robot.motions.single;
      expect(translation, [greaterThan(0), lessThan(0), 0, 0]);
      final right = await t.startGesture(
        t.getCenter(find.byKey(const Key('stick-right'))),
      );
      await right.moveBy(const Offset(-160, -120));
      await t.pump(const Duration(milliseconds: 110));
      expect(robot.motions.last, [translation[0], translation[1], -.4, 0]);
      await right.up();
      await t.pump();
      expect(robot.motions.last, translation);
      expect(robot.events, isNot(contains('stop')));
      await left.up();
      await t.pump();
      expect(robot.events.last, 'stop');
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('安卓从左杆拖到喊话按钮再松手，只停车不开麦', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(920, 412);
    addTearDown(t.view.reset);
    final robot = _PhoneConsole();
    await t.pumpWidget(PartnerApp(robot: robot));
    for (final key in ['login-submit', 'monitor-DEMO-D1-01']) {
      await t.tap(find.byKey(Key(key)));
      await t.pumpAndSettle();
    }
    robot.events.clear();
    final hand = await t.startGesture(
      t.getCenter(find.byKey(const Key('stick-left'))),
    );
    await hand.moveTo(t.getCenter(find.byKey(const Key('official-ptt'))));
    await t.pump(const Duration(milliseconds: 110));
    expect(robot.motions.last[0], greaterThan(0));
    expect(robot.events, isEmpty);
    await hand.up();
    await t.pump();
    expect(robot.events, ['stop']);
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final talkFirst in [false, true]) {
    testWidgets(
      '安卓摇杆滑出继续移动，喊话滑出关麦，互不影响 talkFirst=$talkFirst',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(920, 412);
        addTearDown(t.view.reset);
        final robot = _PhoneConsole()
          ..dual = true
          ..lan = true
          ..go2 = true;
        await t.pumpWidget(PartnerApp(robot: robot));
        for (final key in ['login-submit', 'monitor-DEMO-D1-01']) {
          await t.tap(find.byKey(Key(key)));
          await t.pumpAndSettle();
        }
        Future<TestGesture> hold(bool voice) async {
          final key = voice ? 'official-ptt' : 'stick-left';
          final g = await t.startGesture(t.getCenter(find.byKey(Key(key))));
          if (!voice) await g.moveBy(const Offset(0, -24));
          await t.pump(const Duration(milliseconds: 110));
          return g;
        }

        final a = await hold(talkFirst);
        final b = await hold(!talkFirst);
        expect(robot.motions.last[1], greaterThan(0));
        expect(robot.events, contains('gear-low'));
        expect(robot.events, contains('mic:true'));
        final before = robot.motions.length;
        await a.moveBy(const Offset(0, -100));
        await t.pump(const Duration(milliseconds: 110));
        expect(robot.motions.length, greaterThan(before));
        expect(robot.events.contains('mic:false'), talkFirst);
        expect(robot.events, isNot(contains('stop')));
        final beforeUp = robot.motions.length;
        await a.up();
        await t.pump(const Duration(milliseconds: 110));
        expect(robot.motions.length > beforeUp, talkFirst);
        expect(robot.events.contains('mic:false'), talkFirst);
        expect(robot.events.contains('stop'), !talkFirst);
        await b.cancel();
        await t.pump();
        for (final event in ['mic:true', 'mic:false', 'stop']) {
          expect(robot.events.where((x) => x == event), hasLength(1));
        }
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant({TargetPlatform.android}),
    );
  }

  testWidgets('开麦或关麦未完成时仍能立即停走，迟到开麦不得恢复喊话', (t) async {
    final robot = await _start(t, enter: true);
    final open = robot.openMic = Completer<void>();
    final close = robot.closeMic = Completer<void>();
    await t.sendKeyDownEvent(talk);
    await t.sendKeyDownEvent(move);
    await t.pump();
    expect(robot.motions, hasLength(1));
    await t.sendKeyUpEvent(talk);
    await t.sendKeyUpEvent(move);
    expect(robot.events, ['mic:true', 'mic:false', 'stop']);
    await t.pump();
    await t.sendKeyDownEvent(move);
    await t.pump();
    close.complete();
    await t.pump();
    open.complete();
    await t.pump(const Duration(milliseconds: 120));
    expect(robot.events.last, 'mic:false');
    expect(robot.motions.length, greaterThan(2));
    expect(find.text('松开结束'), findsNothing);
    await t.sendKeyUpEvent(move);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('停车确认未返回时松开喊话立即关麦', (t) async {
    final robot = await _start(t, enter: true);
    final stop = robot.stopReply = Completer<void>();
    await t.sendKeyDownEvent(move);
    await t.sendKeyDownEvent(talk);
    await t.pump();
    await t.sendKeyUpEvent(move);
    await t.sendKeyUpEvent(talk);
    expect(robot.events, ['mic:true', 'stop', 'mic:false']);
    await t.sendKeyEvent(move);
    expect(robot.motions, hasLength(1));
    stop.complete();
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('对讲单独中断不会清除方向键或重开麦克风', (t) async {
    final robot = await _start(t, enter: true);
    await t.sendKeyDownEvent(move);
    await t.sendKeyDownEvent(talk);
    await t.pump();
    robot.talkInterrupted = true;
    await t.pump(const Duration(milliseconds: 410));
    robot.talkInterrupted = false;
    final count = robot.motions.length;
    await t.sendKeyRepeatEvent(talk);
    await t.pump(const Duration(milliseconds: 110));
    expect(robot.motions.length, greaterThan(count));
    expect(robot.events, ['mic:true', 'mic:false']);
    await t.sendKeyUpEvent(talk);
    await t.sendKeyUpEvent(move);
    await t.pump();
    expect(robot.events.last, 'stop');
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final reason in ['急停', '断画', '失焦']) {
    testWidgets('移动喊话同时进行时$reason，两路立即释放且不自动重启', (t) async {
      final robot = await _start(t, enter: true);
      await t.sendKeyDownEvent(move);
      await t.sendKeyDownEvent(talk);
      await t.pump();
      if (reason == '急停') {
        await t.tap(find.byKey(const Key('official-emergency')));
      } else if (reason == '断画') {
        robot.video = false;
        await t.pump(const Duration(milliseconds: 410));
      } else {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      }
      await t.pump();
      expect(
        robot.events,
        containsAll([
          'mic:true',
          'mic:false',
          'stop',
          if (reason == '急停') 'emergency',
        ]),
      );
      final count = robot.motions.length;
      robot.video = true;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump(const Duration(milliseconds: 410));
      await t.sendKeyRepeatEvent(move);
      await t.sendKeyRepeatEvent(talk);
      await t.sendKeyUpEvent(move);
      await t.sendKeyUpEvent(talk);
      await t.pump();
      expect(robot.motions, hasLength(count));
      expect(robot.events.where((e) => e == 'mic:true'), hasLength(1));
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('桌面端同一次接管连续按松对讲按钮和空格只切换麦克风', (t) async {
    final robot = await _start(t, enter: true);
    final video = find.byType(RobotVideo);
    final original = t.element(video);
    final button = find.byKey(const Key('official-ptt'));
    final expected = <String>[];
    Future<void> checkMic(bool enabled) async {
      await t.pump(const Duration(milliseconds: 25));
      expected.add('mic:$enabled');
      expect(robot.events, expected);
    }

    for (var i = 0; i < 5; i++) {
      final press = await t.startGesture(t.getCenter(button));
      await checkMic(true);
      await press.up();
      await checkMic(false);
      await t.sendKeyDownEvent(LogicalKeyboardKey.space);
      await checkMic(true);
      await t.sendKeyUpEvent(LogicalKeyboardKey.space);
      await checkMic(false);
      expect(t.element(video), same(original));
    }
    await t.pump(const Duration(milliseconds: 410));
    expect(robot.events, expected);
    expect(robot.motions, isEmpty);
    expect(t.element(video), same(original));
    expect(find.text('已锁定'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: desktops);

  testWidgets('喊话通道意外中断后清除按压，收听恢复不会自动发话', (t) async {
    final robot = await _start(t, enter: true);
    await t.sendKeyDownEvent(LogicalKeyboardKey.space);
    await t.pump();
    robot.talkInterrupted = true;
    await t.pump(const Duration(milliseconds: 410));
    await t.pump();
    expect(find.text('对讲已中断，请重新按住喊话'), findsOneWidget);
    robot.talkInterrupted = false;
    await t.pump(const Duration(seconds: 1));
    await t.sendKeyUpEvent(LogicalKeyboardKey.space);
    await t.pump();
    expect(robot.events, ['mic:true', 'mic:false']);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump();
    expect(robot.events, ['mic:true', 'mic:false', 'mic:true', 'mic:false']);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: desktops);

  testWidgets('对讲关闭失败只停用喊话，保留画面和新输入', (t) async {
    final robot = await _start(t, enter: true);
    robot.failMicOff = true;
    await t.sendKeyDownEvent(LogicalKeyboardKey.space);
    await t.pump();
    await t.sendKeyUpEvent(LogicalKeyboardKey.space);
    await t.pumpAndSettle();
    expect(find.text('对讲关闭异常，请检查麦克风'), findsOneWidget);
    expect(find.text('已锁定'), findsNothing);
    expect(find.textContaining('停止未确认'), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump();
    expect(robot.events, ['mic:true', 'mic:false']);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyW);
    await t.pump();
    expect(robot.motions.single, [0, .4, 0, 0]);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyW);
    await t.pump();
    expect(find.byType(ControlPage), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: desktops);

  testWidgets('主画面离线时不换镜头，按 L 只手选仍在线的镜头', (t) async {
    final robot = await _start(t, enter: true);
    robot.dual = true;
    robot.video = false;
    await t.pump(const Duration(milliseconds: 410));
    expect(find.textContaining('主画面离线'), findsOneWidget);
    expect(robot.events, isEmpty);
    await t.sendKeyEvent(LogicalKeyboardKey.keyL);
    await t.pumpAndSettle();
    expect(robot.events, ['stop', 'camera:hd']);
    await t.sendKeyEvent(LogicalKeyboardKey.keyW);
    expect(robot.motions, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('桌面控制失焦、断流停止，恢复时不接受重复按键，隐藏释放控制', (t) async {
    final robot = await _start(t, enter: true);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyS);
    await t.pump();
    expect(robot.motions.last, [0, -.4, 0, 0]);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(robot.events, ['stop']);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    await t.sendKeyRepeatEvent(LogicalKeyboardKey.keyS);
    await t.pump(const Duration(milliseconds: 420));
    expect(robot.motions, hasLength(1));
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyS);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyQ);
    await t.pump();
    expect(robot.motions.last, [0, 0, -.4, 0]);
    robot.video = false;
    await t.pump(const Duration(milliseconds: 410));
    expect(robot.events, ['stop', 'stop']);
    final length = robot.motions.length;
    robot.video = true;
    await t.pump(const Duration(milliseconds: 410));
    await t.sendKeyRepeatEvent(LogicalKeyboardKey.keyQ);
    await t.pump();
    expect(robot.motions.length, length);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyQ);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyD);
    await t.pump();
    expect(robot.motions.last, [.4, 0, 0, 0]);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await t.pump();
    expect(robot.events, endsWithPair('stop', 'leave'));
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyD);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.byType(ControlPage), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.keyW);
    expect(robot.motions.length, length + 1);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('桌面系统快捷键和文字工具不触发动作，急停优先且锁定', (t) async {
    final robot = await _start(t, enter: true);
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyW);
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyA);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.tap(find.byTooltip('键盘快捷键'));
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.keyS);
    await t.tap(find.byTooltip('收起工具'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('文字喊话'));
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.keyQ);
    await t.tap(find.byTooltip('收起工具'));
    await t.pumpAndSettle();
    expect(robot.motions, isEmpty);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyW);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.altLeft);
    await t.pump();
    expect(robot.events, endsWithPair('stop', 'emergency'));
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyW);
    await t.sendKeyEvent(LogicalKeyboardKey.keyS);
    await t.pump();
    expect(robot.motions, hasLength(1));
    await t.pumpWidget(const SizedBox.shrink());
  });
}

Matcher endsWithPair(String first, String second) => predicate<List<String>>(
  (s) => s.length >= 2 && s[s.length - 2] == first && s.last == second,
  '末两项为 $first 和 $second',
);
