import 'dart:async';

import 'package:d1_partner/src/official/control/camera_panel.dart';
import 'package:d1_partner/src/robot.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _ChannelRobot extends RobotSdk {
  @override
  bool get demo => false;
}

class _Console extends _ChannelRobot {
  _Console(this.phone);
  final bool phone;
  @override
  bool get isDesktop => true;
  @override
  bool get isPhoneConsole => phone;
}

class _DelayedStop extends RobotSdk {
  final stopped = Completer<void>();
  @override
  Future<void> stop() => stopped.future;
}

void main() {
  test('前后镜头按方向取默认值，旧档位不进入菜单', () {
    expect(CameraQuality.resolutions, [720, 1080]);
    expect(CameraQuality.frameRates, [10, 15, 30]);
    expect(CameraQuality.bitrates, [400, 800, 1200, 1600]);
    for (final saved in [null, const CameraQuality(480, 60, 3200)]) {
      final f = CameraQuality.forLens('front', saved);
      final r = CameraQuality.forLens('rear', saved);
      expect([f.resolution, f.fps, f.kbps], [720, 30, 1600]);
      expect([r.resolution, r.fps, r.kbps], [720, 10, 400]);
    }
  });

  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('com.qyrobot.sdk/v1');
  final error = throwsA(isA<RobotException>());
  late List<MethodCall> calls;
  late Map<String, Object?> inventory;
  late RobotSdk robot;

  setUp(() async {
    calls = [];
    inventory = {
      'stamp': 'simulated',
      'focus': true,
      'quality': true,
      'sides': {'left': true, 'right': false},
      'cameras': [
        for (final (i, d) in CameraSettings.directions.keys.indexed)
          {
            'number': i + 1,
            'mode': d,
            'direction': d,
            if (i == 0) 'target': {'resolution': 720, 'fps': 30, 'kbps': 3200},
            if (i == 0)
              'negotiated': {
                'width': 1280,
                'height': 720,
                'fps': 29.97,
                'kbps': 1600,
              },
          },
      ],
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'login') return null;
      calls.add(call);
      if (call.method == 'cameraProfile') return {'applied': true};
      return inventory;
    });
    robot = _ChannelRobot();
    await robot.login('demo', 'demo');
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('真实接口分支仅按显式选择调用，画质目标与协商结果独立', () async {
    final s = await robot.cameraInfo();
    expect(calls.map((c) => c.method), ['cameraInfo']);
    expect(s.cameras.first.target?.kbps, 3200);
    expect(s.cameras.first.negotiated?.fps, 29.97);
    expect(s.cameras.first.negotiated?.kbps, 1600);
    await robot.cameraQuality(s, 1, const CameraQuality(1080, 10, 1600));
    expect(calls.last.arguments['target'], {
      'resolution': 1080,
      'fps': 10,
      'kbps': 1600,
    });
    await robot.cameraQuality(s, 1, null);
    expect(calls.last.arguments['automatic'], true);
    await robot.cameraLayout(s, ['rear', 'front', 'left', 'right']);
    await robot.cameraSides(s, left: false, right: true);
    await robot.cameraFocus(s, 1);
    await robot.cameraFocus(s, 0);
    expect(calls.map((e) => e.method), [
      'cameraInfo',
      'cameraQuality',
      'cameraQuality',
      'cameraLayout',
      'cameraSides',
      'cameraFocus',
      'cameraFocus',
    ]);
    for (final c in calls.skip(1)) {
      expect(c.arguments['stamp'], 'simulated');
    }
  });

  test('拒绝无效方向、无能力的写入及错误档位', () async {
    final s = await robot.cameraInfo();
    await expectLater(
      robot.cameraLayout(s, ['front', 'front', 'left', 'right']),
      error,
    );
    await expectLater(robot.cameraQuality(s, 0, null), error);
    await expectLater(
      robot.cameraQuality(s, 1, const CameraQuality(1080, 30, 3000)),
      error,
    );
    await expectLater(robot.cameraFocus(s, 4), error);
    inventory.remove('sides');
    inventory['quality'] = false;
    inventory['focus'] = false;
    final old = await robot.cameraInfo();
    await expectLater(robot.cameraSides(old, left: false, right: true), error);
    await expectLater(robot.cameraFocus(old, 0), error);
    await expectLater(robot.cameraQuality(old, 1, null), error);
    inventory.remove('stamp');
    await expectLater(robot.cameraInfo(), error);
    expect(calls.every((e) => e.method == 'cameraInfo'), isTrue);
  });

  test('旧单摄档位检查与自动码率', () async {
    await expectLater(
      robot.cameraProfile(const CameraQuality(1080, 60, 0)),
      error,
    );
    await expectLater(
      robot.cameraProfile(const CameraQuality(480, 30, 1200)),
      error,
    );
    expect(calls, isEmpty);
    await robot.cameraProfile(const CameraQuality(1080, 30, 0));
    expect(calls.single.arguments, {'resolution': 1080, 'fps': 30, 'kbps': 0});
  });

  test('离线切换主副视角，侧摄关闭后不可选择，退出后重置', () async {
    robot = RobotSdk();
    await robot.login('demo', 'demo');
    Future<Map> status() async => (await robot.status())['cameras'] as Map;
    final first = await robot.cameraInfo();
    await robot.camera('pipOn');
    expect((await status())['inset'], 'rear');
    await robot.camera('rear');
    expect((await status())['inset'], 'front');
    final next = await robot.cameraSides(first, left: false, right: true);
    expect((await status())['choices'], isNot(contains('left')));
    await expectLater(robot.camera('left'), error);
    await expectLater(robot.cameraQuality(first, 1, null), error);
    await robot.cameraQuality(next, 1, const CameraQuality(720, 10, 400));
    expect((await robot.cameraInfo()).cameras.first.target?.kbps, 400);
    await robot.leave();
    expect((await status())['pip'], false);
    expect(calls, isEmpty);
  });

  test('左右摄各 120 组，前后摄保留 24 组', () async {
    final info = await robot.cameraInfo();
    for (final side in ['left', 'right']) {
      final number = info.cameras
          .firstWhere((lens) => lens.direction == side)
          .number;
      var count = 0;
      for (final h in [480, 720, 1080]) {
        for (final fps in [10, 15, 30, 60]) {
          for (var rate = 400; rate <= 4000; rate += 400) {
            final q = CameraQuality(h, fps, rate);
            await robot.cameraQuality(info, number, q);
            expect(calls.last.arguments['number'], number);
            expect(calls.last.arguments['target'], {
              'resolution': h,
              'fps': fps,
              'kbps': rate,
            });
            expect(CameraQuality.forLens(side, q).toString(), q.toString());
            count++;
          }
        }
      }
      expect(count, 120);
    }
    for (final n in [1, 2]) {
      for (final q in [
        const CameraQuality(480, 10, 400),
        const CameraQuality(720, 60, 400),
        const CameraQuality(1080, 30, 2000),
      ]) {
        await expectLater(robot.cameraQuality(info, n, q), error);
      }
    }
  });

  testWidgets('掌机在左右镜头推流状态不同时分别修改参数，保存后可优先指定开启的镜头', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(800, 360);
    addTearDown(t.view.reset);
    final r = _Console(true);
    await r.login('demo', 'demo');
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'cameraQuality') {
        final index = (call.arguments['number'] as int) - 1;
        ((inventory['cameras'] as List)[index] as Map)['target'] =
            call.arguments['target'];
      }
      return inventory;
    });
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CameraPanel(
            robot: r,
            cameras: const {
              'current': 'front',
              'choices': ['front', 'rear', 'left'],
              'canGrid': true,
            },
            onSelect: (_) {},
            onError: (e) => fail(e.message),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    Future<void> tapKey(String key) async {
      final button = find.byKey(ValueKey(key));
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
    }

    Future<void> choose(String key, String value) async {
      await tapKey(key);
      final item = find.descendant(
        of: find.byType(MenuItemButton),
        matching: find.text(value),
      );
      await t.ensureVisible(item);
      await t.pumpAndSettle();
      await t.tap(item);
      await t.pumpAndSettle();
    }

    await choose('camera-3-0', '480p');
    await choose('camera-3-1', '10 fps');
    await choose('camera-3-2', '4000 kbps');
    await choose('camera-4-0', '1080p');
    await choose('camera-4-1', '60 fps');
    await choose('camera-4-2', '2800 kbps');
    expect(calls.map((e) => e.method), ['cameraInfo']);
    await tapKey('apply-camera');
    expect(calls.map((e) => e.method), [
      'cameraInfo',
      'stop',
      'cameraQuality',
      'cameraQuality',
    ]);
    expect(calls[2].arguments['target'], {
      'resolution': 480,
      'fps': 10,
      'kbps': 4000,
    });
    expect(calls[3].arguments['target'], {
      'resolution': 1080,
      'fps': 60,
      'kbps': 2800,
    });
    expect(find.byKey(const Key('focus-right')), findsNothing);
    await tapKey('focus-left');
    expect(calls.last.method, 'cameraFocus');
    expect(calls.last.arguments['number'], 3);
    await tapKey('focus-clear');
    expect(calls.last.arguments['number'], 0);
    expect(t.takeException(), isNull);
  });

  for (final phone in [true, false]) {
    testWidgets('four camera editor phone=$phone', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = phone
          ? const Size(800, 360)
          : const Size(1280, 800);
      addTearDown(tester.view.reset);
      final selected = <String>[];
      final r = _Console(phone);
      await r.login('demo', 'demo');
      inventory['sides'] = {'left': true, 'right': true};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CameraPanel(
              robot: r,
              cameras: const {
                'current': 'front',
                'choices': ['front', 'rear', 'left', 'right'],
                'canPip': true,
                'canGrid': true,
              },
              onSelect: selected.add,
              onError: (e) => fail(e.message),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in ['前摄', '后摄', '左摄', '右摄']) {
        expect(find.text(label, skipOffstage: false), findsOneWidget);
      }
      for (final mode in ['left', 'right', 'gridOn']) {
        await tester.tap(find.byKey(ValueKey('camera-$mode')));
      }
      expect(selected, ['left', 'right', 'gridOn']);
      expect(find.byType(Switch), findsNWidgets(2));
      await tester.tap(find.byKey(const Key('stream-right')));
      await tester.pumpAndSettle();
      expect(calls.map((c) => c.method), ['cameraInfo', 'stop', 'cameraSides']);
      expect(calls.last.arguments['left'], true);
      expect(calls.last.arguments['right'], false);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('打开只读取，收起窗口后不再显示演示副画面', (tester) async {
    robot = RobotSdk();
    await robot.login('demo', 'demo');
    await tester.pumpWidget(
      MaterialApp(
        home: RobotVideo(robot: robot, sn: 'DEMO-D1-01', control: true),
      ),
    );
    expect(find.text('模拟前视'), findsOneWidget);
    expect(find.text('模拟后视'), findsNothing);
    await robot.camera('pipOn');
    await tester.pump();
    expect(find.text('模拟后视'), findsOneWidget);
    await robot.camera('pipOff');
    await tester.pump();
    expect(find.text('模拟后视'), findsNothing);
  });

  testWidgets('小屏打开镜头面板只读取，选择主副画面交回遥控页', (tester) async {
    final selected = <String>[];
    for (final size in [const Size(286, 530), const Size(650, 175)]) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: CameraPanel(
            robot: robot,
            cameras: const {
              'current': 'front',
              'choices': ['front', 'rear', 'left'],
              'canPip': true,
            },
            onSelect: selected.add,
            onError: (e) => fail(e.message),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('camera-rear')));
      await tester.tap(find.byKey(const Key('camera-pip')));
      expect(selected.sublist(selected.length - 2), ['rear', 'pipOn']);
    }
    expect(calls.map((e) => e.method), ['cameraInfo']);
  });

  testWidgets('保存前先停车，停车完成前不可切镜头，关闭后不再继续写入', (tester) async {
    final demo = _DelayedStop();
    await demo.login('demo', 'demo');
    final busy = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: CameraPanel(
          robot: demo,
          cameras: (await demo.status())['cameras'],
          onBusy: busy.add,
          onSelect: (_) => fail('unexpected selection'),
          onError: (e) => fail(e.message),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('edit-quality-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-quality')));
    await tester.pump();
    expect(busy, [true]);
    await tester.tap(find.byKey(const Key('camera-rear')));
    await tester.pumpWidget(const SizedBox());
    demo.stopped.complete();
    await tester.pumpAndSettle();
    expect((await demo.cameraInfo()).cameras.first.target, isNull);
  });
}
