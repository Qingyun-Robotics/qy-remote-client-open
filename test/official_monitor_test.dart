import 'package:d1_partner/src/official/desktop_style.dart';
import 'package:d1_partner/src/official/monitor_wall.dart';
import 'package:d1_partner/src/robot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _DemoRobot extends RobotSdk {
  @override
  bool get demo => true;
}

class _HandheldRobot extends _DemoRobot {
  @override
  bool get isDesktop => true;
  @override
  bool get isPhoneConsole => true;
}

List<RobotDevice> _devices(int count) => List.generate(
  count,
  (i) => RobotDevice(sn: 'DEMO-$i', name: '巡检设备 $i', online: true, dog: true),
);

final _feeds = find.byType(RobotVideo, skipOffstage: false);

List<String> _visible(WidgetTester tester) {
  final feeds = tester.widgetList<RobotVideo>(_feeds).toList();
  expect(feeds.length, lessThanOrEqualTo(9));
  expect(feeds.every((feed) => !feed.control), isTrue);
  return feeds.map((feed) => feed.sn).toList();
}

Widget _wall(
  RobotSdk robot,
  List<RobotDevice> devices, {
  ValueChanged<RobotDevice>? onOpen,
  VoidCallback? onSettings,
  ValueChanged<RobotDevice>? onInfo,
  VoidCallback? onRefresh,
  bool initiallyPaused = false,
  ValueChanged<bool>? onPaused,
}) => MaterialApp(
  home: Scaffold(
    body: SafeArea(
      child: MonitorWall(
        robot: robot,
        devices: devices,
        onOpen: onOpen ?? (_) {},
        onSettings: onSettings ?? () {},
        onInfo: onInfo ?? (_) {},
        onRefresh: onRefresh ?? () {},
        initiallyPaused: initiallyPaused,
        onPaused: onPaused,
      ),
    ),
  ),
);

void main() {
  testWidgets('163 同一上装更换机身时监控页更新名称与电量', (t) async {
    final robot = _DemoRobot();
    for (final (prefix, label) in [
      ('02A015', '智元 D1'),
      ('01A015', '智身 ZSL-1'),
      ('03A015', '智元/智身 XG'),
    ]) {
      final device = RobotDevice(
        sn: 'same',
        name: '上装',
        online: true,
        dog: true,
        power: 59,
        capabilities: {
          'chassis': {
            'driver': 'genisom_sdk',
            'model': 'XG',
            'state': 'ready',
            'generation': prefix,
            'hardwareSn': '${prefix}DEMO00001',
          },
        },
      );
      await t.pumpWidget(_wall(robot, [device]));
      await t.pumpAndSettle();
      expect(find.textContaining('$label 在线  59%'), findsOneWidget);
      expect(t.takeException(), isNull);
    }
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('同窗单行分别显示上装 CPU 温度和机身电量，掉线与异常值不沿用', (t) async {
    final robot = _DemoRobot();
    Future<void> check(
      Object? cpu,
      String expected, {
      bool board = true,
      bool body = true,
    }) async {
      final device = RobotDevice(
        sn: 'WALL-CPU',
        name: '设备',
        online: board,
        dog: body,
        power: 0,
        capabilities: {
          'cpuTemperature': cpu,
          'temperature': 71,
          'boardTemperature': 39,
        },
      );
      await t.pumpWidget(_wall(robot, [device]));
      await t.pumpAndSettle();
      final status = t.widget<Text>(
        find.byKey(const Key('monitor-status-WALL-CPU')),
      );
      expect(status.textSpan!.toPlainText(), endsWith(expected));
      final spans = (status.textSpan! as TextSpan).children!;
      for (final span in spans.where(
        (s) => s.toPlainText().endsWith('%') || s.toPlainText().endsWith('°C'),
      )) {
        expect(span.style?.color, Colors.white);
      }
      if (board) expect(spans.first.style?.color, consoleAccent);
      expect(status.maxLines, 1);
      expect(status.softWrap, isFalse);
    }

    await check(48.26, '上装在线  48.3°C   |   设备在线  0%');
    final video = t.element(_feeds);
    await check(43, '上装在线  43.0°C   |   设备离线  —', body: false);
    for (final value in [null, '48', double.nan, double.infinity, -51, 201]) {
      await check(value, '上装在线  —   |   设备在线  0%');
    }
    expect(t.element(_feeds), same(video));
    await check(48, '上装离线  —   |   设备离线  —', board: false);
    expect(_feeds, findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('掌机分屏每个状态行都在各自画面内，越疆缓存和实时电量都直接显示百分比', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(960, 540);
    addTearDown(t.view.reset);
    final robot = _HandheldRobot();
    for (final count in [1, 4, 9, 12, 16]) {
      final devices = List.generate(
        count,
        (i) => RobotDevice(
          sn: 'X1-$i',
          name: '越疆 $i',
          online: true,
          dog: true,
          power: 99,
          capabilities: {
            'cpuTemperature': 40 + i,
            'chassis': const {
              'driver': 'dobot_x1',
              'model': 'miniQuadW',
              'variant': 'wheeled',
              'state': 'ready',
              'generation': '1',
            },
            'x1Sample': {'at': 1788791982000, 'power': 20 + i, 'live': i.isOdd},
          },
        ),
      );
      await t.pumpWidget(_wall(robot, devices));
      await t.pumpAndSettle();
      for (var i = 0; i < count; i++) {
        final line = find.byKey(ValueKey('monitor-status-X1-$i'));
        final tile = find.byKey(ValueKey('monitor-X1-$i'));
        final status = t.widget<Text>(line);
        final label = status.textSpan!.toPlainText();
        expect(label, contains('上装在线  ${40 + i}.0°C'));
        expect(label, endsWith('  ${20 + i}%'));
        final spans = (status.textSpan! as TextSpan).children!;
        expect(spans.last.style?.color, Colors.white);
        expect(
          spans.firstWhere((s) => s.toPlainText().endsWith('°C')).style?.color,
          Colors.white,
        );
        expect(label, isNot(contains('上次')));
        expect(label, isNot(contains('\n')));
        expect(label, isNot(contains('99%')));
        expect(status.maxLines, 1);
        final box = t.renderObject<RenderBox>(line);
        final bounds = t.getRect(tile);
        expect(bounds.contains(box.localToGlobal(Offset.zero)), isTrue);
        expect(
          bounds.contains(box.localToGlobal(box.size.bottomRight(Offset.zero))),
          isTrue,
        );
      }
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('智身和越疆的电量紧跟在线型号，包含低电量在内均用白字', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(960, 860);
    addTearDown(t.view.reset);
    final robot = _DemoRobot();
    for (final (driver, model, variant, label, power) in [
      ('genisom_sdk', 'XG', '', '智元/智身 XG', 63.7),
      ('genisom_sdk', 'XGW', '', '智元/智身 XGW', 19.0),
      ('genisom_sdk', 'XGWHSPD', '', '智元/智身 XGWHSPD', 0.0),
      ('dobot_x1', 'miniQuad', 'legged', 'X1 点足', 20.0),
      ('dobot_x1', 'miniQuadW', 'wheeled', 'X1 轮足', 100.0),
    ]) {
      final device = RobotDevice(
        sn: 'DEMO-$model',
        name: model,
        online: true,
        dog: true,
        power: power,
        capabilities: {
          'chassis': {
            'driver': driver,
            'model': model,
            'variant': variant,
            'generation': 'gen1',
            'state': 'ready',
          },
        },
      );
      await t.pumpWidget(_wall(robot, [device]));
      await t.pumpAndSettle();
      final suffix = driver == 'dobot_x1' ? ' · 只读' : '';
      final badge = find.textContaining('$label 在线$suffix  ${power.round()}%');
      expect(badge, findsOneWidget);
      final spans = (t.widget<Text>(badge).textSpan! as TextSpan).children!;
      expect(spans.last.style!.color, Colors.white);
      expect(spans[spans.length - 2].style!.color, consoleAccent);
    }
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('已关联 Go2 无需接管就显示实时电量，缺失后清除', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(780, 360);
    addTearDown(t.view.reset);
    final robot = _DemoRobot();
    for (final percent in <double?>[47, 0, null, -1, 101]) {
      final device = RobotDevice(
        sn: 'DEMO-GO2',
        name: 'Go2',
        online: true,
        power: percent,
        capabilities: const {
          'chassis': {
            'driver': 'unitree_go2',
            'model': 'Go2',
            'state': 'waiting',
            'generation': 'boot1',
            'boardBound': true,
            'needsKey': false,
            'actions': <String>[],
          },
        },
      );
      expect(device.dogConnected, isFalse);
      expect(device.chassis!.allows('joystick'), isFalse);
      await t.pumpWidget(_wall(robot, [device]));
      await t.pumpAndSettle();
      expect(find.textContaining('宇树 Go2 在线'), findsOneWidget);
      if (percent == 47 || percent == 0) {
        expect(find.textContaining('${percent!.round()}%'), findsOneWidget);
      } else {
        expect(find.textContaining('%'), findsNothing);
      }
    }
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('三组机型按本次反馈独立显示，Go2 待授权不显示在线', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1050, 768);
    addTearDown(t.view.reset);
    RobotDevice device(
      String driver,
      String model, {
      String variant = '',
      bool waiting = false,
    }) => RobotDevice(
      sn: 'DEMO-$model-$waiting',
      name: model,
      online: true,
      dog: !waiting,
      capabilities: {
        'chassis': {
          'driver': driver,
          'model': model,
          'variant': variant,
          'state': waiting ? 'waiting' : 'ready',
          'generation': 'gen1',
          'needsKey': waiting,
        },
      },
    );
    await t.pumpWidget(
      _wall(_DemoRobot(), [
        device('genisom_sdk', 'XG'),
        device('unitree_go2', 'Go2'),
        device('dobot_x1', 'miniQuadW', variant: 'wheeled'),
        device('unitree_go2', 'Go2', waiting: true),
      ]),
    );
    await t.pumpAndSettle();
    for (final label in ['智元/智身 XG 在线', '宇树 Go2 在线', 'X1 轮足 在线', '设备离线']) {
      final match = find.textContaining(label);
      expect(match, findsOneWidget);
      final title = t.widget<Text>(match).textSpan! as TextSpan;
      expect(title.children!.first.style!.color, consoleAccent);
      expect(
        title.children!
            .firstWhere((s) => s.toPlainText().contains(label))
            .style!
            .color,
        label == '设备离线' ? isNot(consoleAccent) : equals(consoleAccent),
      );
    }
    expect(find.byTooltip('演示 · 上装在线 · 宇树 Go2 · 待授权'), findsOneWidget);
    expect(find.textContaining('型号未知'), findsNothing);
    expect(_visible(t), hasLength(4));
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('未接机器狗时订阅上装视频，机身重连不重建视频，仅上装离线时撤销', (t) async {
    final robot = _DemoRobot();
    final opened = <RobotDevice>[];
    const bare = RobotDevice(sn: 'DEMO-1', name: '上装一号', online: true);
    const connected = RobotDevice(
      sn: 'DEMO-1',
      name: '上装一号',
      online: true,
      dog: true,
      power: 57,
      capabilities: {
        'chassis': {
          'driver': 'genisom_sdk',
          'model': 'XGW',
          'generation': '1',
          'state': 'ready',
        },
      },
    );
    const lost = RobotDevice(
      sn: 'DEMO-1',
      name: '上装一号',
      online: true,
      power: 57,
      previousDogModel: '智元/智身 XGW',
    );
    const down = RobotDevice(
      sn: 'DEMO-1',
      name: '上装一号',
      previousDogModel: '智元/智身 XGW',
    );
    Future<void> show(RobotDevice device) async {
      await t.pumpWidget(_wall(robot, [device], onOpen: opened.add));
      await t.pumpAndSettle();
    }

    await show(bare);
    expect(_visible(t), ['DEMO-1']);
    expect(find.textContaining('设备离线'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('monitor-DEMO-1')));
    expect(opened, isEmpty);
    final video = t.element(_feeds);
    await show(connected);
    expect(find.textContaining('智元/智身 XGW 在线  57%'), findsOneWidget);
    expect(t.element(_feeds), same(video));
    await show(lost);
    expect(t.element(_feeds), same(video));
    expect(find.textContaining('设备离线'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
    await show(down);
    expect(_visible(t), isEmpty);
    expect(find.textContaining('上装离线'), findsOneWidget);
    expect(find.textContaining('设备离线'), findsOneWidget);
    expect(find.textContaining('上次'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final (size, columns, rows) in const [
    (Size(320, 568), 1, 3),
    (Size(568, 320), 2, 1),
    (Size(740, 360), 3, 2),
    (Size(1200, 800), 3, 3),
  ]) {
    testWidgets('监看墙只显示当前屏的只读画面，可暂停、翻屏和恢复 $size', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final capacity = columns * rows;
      final devices = _devices(capacity * 2 + 1);
      await tester.pumpWidget(_wall(_DemoRobot(), devices));
      expect(find.text('设备监控'), findsOneWidget);
      expect(find.text('默认静音 · 点击画面进入控制'), findsOneWidget);
      expect(find.text('1 / 3'), findsOneWidget);
      final grid = tester.widget<GridView>(find.byType(GridView));
      final layout =
          grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(layout.crossAxisCount, columns);
      expect(layout.mainAxisSpacing, 8);
      expect(layout.crossAxisSpacing, 8);
      expect(_visible(tester), devices.take(capacity).map((d) => d.sn));
      expect(
        find.text('DEMO-0'),
        size.width >= 1100 ? findsOneWidget : findsNothing,
      );
      expect(
        find.byIcon(Icons.volume_off_outlined),
        size.width >= 1100 ? findsNothing : findsNWidgets(capacity),
      );
      final previous = tester.elementList(_feeds).toList();
      await tester.tap(find.byTooltip('下一屏'));
      // 翻页动画的每一帧都只允许一屏，包含屏外预构建的页面。
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        final current = _visible(tester);
        if (current.contains('DEMO-$capacity')) {
          expect(previous.every((element) => !element.mounted), isTrue);
        }
      }
      expect(find.text('2 / 3'), findsOneWidget);
      expect(
        _visible(tester),
        devices.skip(capacity).take(capacity).map((d) => d.sn),
      );

      await tester.tap(
        size.width < 500 ? find.byTooltip('暂停监看') : find.text('暂停监看'),
      );
      await tester.pumpAndSettle();
      expect(_feeds, findsNothing);
      expect(find.text('监看已暂停'), findsNWidgets(capacity));
      await tester.tap(find.byTooltip('下一屏'));
      await tester.pumpAndSettle();
      expect(find.text('3 / 3'), findsOneWidget);
      expect(_feeds, findsNothing);
      await tester.tap(
        size.width < 500 ? find.byTooltip('恢复监看') : find.text('恢复监看'),
      );
      await tester.pumpAndSettle();
      expect(_visible(tester), [devices.last.sn]);

      await tester.tap(find.byTooltip('上一屏'));
      await tester.pumpAndSettle();
      expect(
        _visible(tester),
        devices.skip(capacity).take(capacity).map((d) => d.sn),
      );
      final mounted = tester.elementList(_feeds).toList();
      await tester.pumpWidget(const SizedBox.shrink());
      expect(mounted.every((element) => !element.mounted), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('恢复已手动暂停的监看页时，需要点击恢复才会挂载视频', (tester) async {
    final robot = _DemoRobot();
    final changes = <bool>[];
    final devices = _devices(2);
    await tester.pumpWidget(_wall(robot, devices, onPaused: changes.add));
    await tester.tap(find.text('暂停监看'));
    await tester.pumpAndSettle();
    expect(changes, [true]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      _wall(
        robot,
        devices,
        initiallyPaused: changes.last,
        onPaused: changes.add,
      ),
    );
    expect(_feeds, findsNothing);
    await tester.tap(find.text('恢复监看'));
    await tester.pumpAndSettle();
    expect(changes, [true, false]);
    expect(_visible(tester), ['DEMO-0', 'DEMO-1']);
    final first = tester.elementList(_feeds).first;
    await tester.pumpWidget(
      _wall(robot, [
        devices.first,
        const RobotDevice(sn: 'DEMO-1', name: '设备二'),
      ]),
    );
    expect(_visible(tester), ['DEMO-0']);
    expect(tester.element(_feeds), first);
  });

  testWidgets('离线与停用设备不订阅，点击在线卡片仅通知上级', (tester) async {
    final devices = [
      ..._devices(1),
      const RobotDevice(sn: 'DEMO-1', name: '离线设备'),
      const RobotDevice(
        sn: 'DEMO-2',
        name: '停用设备',
        online: true,
        enabled: false,
      ),
    ];
    final selected = <RobotDevice>[];
    final info = <RobotDevice>[];
    var settings = 0, refreshes = 0;
    await tester.pumpWidget(
      _wall(
        _DemoRobot(),
        devices,
        onOpen: selected.add,
        onSettings: () => settings++,
        onInfo: info.add,
        onRefresh: () => refreshes++,
      ),
    );
    await tester.tap(find.byTooltip('刷新设备'));
    expect(refreshes, 1);
    await tester.tap(find.byKey(const ValueKey('monitor-info-DEMO-0')));
    await tester.pumpAndSettle();
    expect(info, [devices.first]);
    expect(selected, isEmpty);
    expect(_visible(tester), ['DEMO-0']);
    expect(find.textContaining('● 演示 · 上装在线'), findsOneWidget);
    expect(find.textContaining('上装离线'), findsOneWidget);
    expect(find.text('上装已停用'), findsOneWidget);
    for (final device in devices.reversed) {
      await tester.tap(find.byKey(ValueKey('monitor-${device.sn}')));
      await tester.pumpAndSettle();
    }
    expect(selected, [devices.first]);
    expect(_visible(tester), ['DEMO-0']);
    expect(find.byTooltip('返回设备列表'), findsNothing);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    expect(settings, 1);
  });

  testWidgets('纵向翻页、旋转和调大字号时保留原屏首台设备，支持设备数减少', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.reset);
    final robot = _DemoRobot();
    final devices = _devices(15);
    await tester.pumpWidget(_wall(robot, devices));
    await tester.drag(
      find.byKey(const Key('monitor-pages')),
      const Offset(0, -460),
    );
    await tester.pumpAndSettle();
    expect(_visible(tester), ['DEMO-3', 'DEMO-4', 'DEMO-5']);
    expect(find.text('2 / 5'), findsOneWidget);

    tester.view.physicalSize = const Size(720, 360);
    await tester.pumpAndSettle();
    expect(find.text('1 / 4'), findsOneWidget);
    expect(_visible(tester), devices.take(4).map((d) => d.sn));
    await tester.tap(find.byTooltip('下一屏'));
    await tester.pumpAndSettle();

    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(find.text('5 / 15'), findsOneWidget);
    expect(_visible(tester), ['DEMO-4']);
    final previous = tester.elementList(_feeds).toList();
    await tester.pumpWidget(_wall(robot, _devices(15)));
    await tester.pumpAndSettle();
    expect(tester.elementList(_feeds), previous);
    await tester.pumpWidget(_wall(robot, _devices(2)));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(_visible(tester), ['DEMO-1']);
    await tester.pumpWidget(_wall(robot, []));
    await tester.pumpAndSettle();
    expect(_feeds, findsNothing);
    expect(find.text('当前账号没有设备'), findsOneWidget);
    expect(find.byTooltip('返回设备列表'), findsNothing);
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
