import 'dart:async';

import 'package:d1_partner/src/official/functions_view.dart';
import 'package:d1_partner/src/robot.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _DemoRobot extends RobotSdk {
  @override
  bool get demo => true;
}

class _WithApp extends _DemoRobot implements SoftwareUpdater {
  @override
  SoftwareUpdater get appUpdater => this;
  @override
  String get instructions => '测试安装';
  @override
  String get platformLabel => '安卓';
  bool installed = false;
  @override
  Future<SoftwareRelease> current() async =>
      const SoftwareRelease('2.2.0', 102, 0);
  @override
  Future<SoftwareRelease> check({bool refresh = false}) async =>
      const SoftwareRelease('2.2.0', 103, 2048);
  @override
  Future<String> install(
    SoftwareRelease release,
    void Function(double) progress,
    bool Function() canOpen,
  ) async {
    expect(canOpen(), isTrue);
    progress(1);
    installed = true;
    return '等待系统确认';
  }
}

class _DesktopPanel extends _WithApp {
  @override
  bool get isDesktop => true;
}

class _ChangingRobot extends _DemoRobot {
  bool expired = false, revoked = false;
  @override
  Future<List<RobotDevice>> devices() async {
    if (expired) throw const RobotException('登录已过期', expired: true);
    if (revoked) return [];
    return super.devices();
  }
}

class _WheelReadingRobot extends _DemoRobot {
  @override
  Future<List<RobotDevice>> devices() async => [
    const RobotDevice(
      sn: 'DEMO-X1',
      name: 'X1 轮足',
      online: true,
      dog: true,
      capabilities: {
        'chassis': {
          'driver': 'dobot_x1',
          'model': 'miniQuadW',
          'variant': 'wheeled',
          'state': 'ready',
          'generation': 'demo',
          'transport': 'http',
          'readOnly': false,
          'locked': false,
          'occupied': false,
          'actions': ['joystick', 'stop', 'emergency'],
        },
        'cpuTemperature': 41.2,
        'x1Sample': {
          'at': 1798165600000,
          'live': false,
          'power': 0,
          'temperature': 37.5,
        },
      },
    ),
  ];
}

class _TemperatureRobot extends _DemoRobot {
  _TemperatureRobot({
    this.bound = true,
    this.cpu = 56.4,
    this.maintenance = true,
  });
  final bool maintenance;
  final links = <String>[];
  @override
  Future<Go2Link> go2Authorize(String sn) async {
    links.add('edit $sn');
    return const Go2Link(linked: true, hardwareSn: 'mock-local');
  }

  @override
  Future<Go2Link> go2Status(String sn) async {
    links.add('read $sn');
    return const Go2Link(linked: false, hardwareSn: '');
  }

  final bool bound;
  final double? cpu;
  @override
  Future<List<RobotDevice>> devices() async => [
    RobotDevice(
      sn: 'DEMO-THERMAL',
      name: '温度测试',
      online: true,
      capabilities: {
        'maintenance': maintenance,
        'boardTemperature': 61.1,
        'cpuTemperature': cpu,
        'temperature': 43,
        'chassis': {
          'driver': 'unitree_go2',
          'model': 'Go2',
          'state': 'waiting',
          'generation': 'test',
          'actions': <String>[],
          'boardBound': bound,
          'needsKey': !bound,
        },
      },
    ),
  ];
}

class _ReadOnlyRobot extends _DemoRobot {
  @override
  Future<List<RobotDevice>> devices() async => [
    const RobotDevice(
      sn: 'DEMO-RO',
      name: '观察设备',
      model: 'X9',
      online: true,
      capabilities: {'control': false},
    ),
  ];
}

class _ChannelRobot extends RobotSdk {
  @override
  bool get demo => false;
  @override
  bool get deviceAdmin => true;
  @override
  bool get otaAdmin => true;
}

class _HistoryRobot extends _ChannelRobot {
  _HistoryRobot({this.hasUpdates = false, this.pollGate});
  final Completer<void>? pollGate;
  int reads = 0;
  final bool hasUpdates;
  final started = <Map<String, Object>>[];
  int stopped = 0;
  static const sn = 'TESTD1000000001';
  static const notes =
      '智能风扇改为按上装 CPU 大小核的最高温度调节。\n60℃ 开启，50℃ 关闭，中间保持原状态。保留已设置的风扇模式。';

  @override
  Future<List<RobotDevice>> devices() async => [
    const RobotDevice(
      sn: sn,
      name: '测试上装',
      online: false,
      capabilities: {'maintenance': true},
    ),
  ];

  @override
  Future<dynamic> invokePlatform(
    String method,
    Map<String, Object> args,
  ) async {
    if (method == 'deviceOtaStart') started.add(args);
    if (method == 'stopMonitors') stopped++;
    if (method != 'deviceOtaStatus') return null;
    if (++reads == 2 && pollGate != null) await pollGate!.future;
    return {
      'currentVersion': '0.1.18',
      'ready': true,
      'releases': [
        if (hasUpdates) ...[
          {
            'version': '0.1.20',
            'id': '20',
            'size': 2048,
            'notes': '  $notes  ',
          },
          {'version': '0.1.19', 'id': '19', 'size': 1024},
        ],
      ],
      'tasks': [
        {
          'id': 'new',
          'version': '0.1.18',
          'status': pollGate != null && reads < 3 ? 'installing' : 'succeeded',
          'progress': pollGate == null || reads >= 3
              ? 100
              : reads == 1
              ? 47
              : 62,
          'notes': '旧版发布说明',
          'updatedAt': '2026-12-25T16:17:18',
        },
        {
          'id': 'old',
          'version': '0.1.17',
          'status': 'failed',
          'progress': 24,
          'message': 'internal diagnostics',
          'errorCode': 'NO_SPACE',
          'updatedAt': '2026-12-24T15:13:00',
        },
        {
          'id': 'third',
          'version': '0.1.16',
          'status': 'rolled_back',
          'progress': 94,
        },
        {
          'id': 'fourth',
          'version': '0.1.15',
          'status': 'cancelled',
          'progress': 5,
        },
      ],
    };
  }
}

Future<void> _open(
  WidgetTester tester,
  RobotSdk robot, {
  Size size = const Size(390, 780),
  String account = 'demo',
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await robot.login(account, '');
  var signedIn = true;
  await tester.pumpWidget(
    MaterialApp(
      routes: {
        '/control': (context) {
          final d = ModalRoute.of(context)!.settings.arguments! as RobotDevice;
          return Scaffold(body: Text('控制 ${d.displayName} · ${d.name}'));
        },
      },
      home: StatefulBuilder(
        builder: (_, update) => signedIn
            ? FunctionsView(
                robot: robot,
                account: account,
                onExit: () => update(() => signedIn = false),
              )
            : const Scaffold(body: Text('请登录')),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('设备管理沿用监控页接管确认，打开资料不会接管', (t) async {
    await _open(t, _DemoRobot());
    await _tap(t, find.byKey(const Key('monitor-info-DEMO-D1-01')));
    expect(find.text('进入控制'), findsNothing);
    await _tap(t, find.text('申请控制'));
    await _tap(t, find.text('进入控制'));
    expect(find.text('控制 巡检一号 · 巡检一号'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('公开版仅提供授权维护，不显示日志上传', (t) async {
    await _open(t, _DesktopPanel(), size: const Size(1280, 800));
    await _tap(t, find.byKey(const Key('monitor-info-DEMO-D1-01')));
    expect(find.text('OTA 升级'), findsOneWidget);
    expect(find.text('上传日志'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('桌面设备维护首屏提供配网和 OTA，检查连接不写入', (t) async {
    await _open(t, _DesktopPanel(), size: const Size(1280, 800));
    await _tap(t, find.byKey(const Key('monitor-info-DEMO-D1-01')));
    expect(find.text('蓝牙配网能力'), findsNothing);
    expect(find.text('机器人升级'), findsNothing);
    expect(t.getBottomRight(find.text('蓝牙配网')).dy, lessThan(800));
    await _tap(t, find.text('蓝牙配网'));
    await _tap(t, find.text('检查连接'));
    expect(find.text('离线演示 · 已连接 Wi-Fi'), findsOneWidget);
    await _tap(t, find.text('关闭'));
    await _tap(t, find.text('OTA 升级'));
    expect(find.text('上装固件'), findsOneWidget);
    expect(find.text('控制软件'), findsOneWidget);
    expect(find.text('检查更新'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('旧别名只作建议，设备改名后监控和控制页使用同步名称', (t) async {
    final robot = _DemoRobot();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('com.qyrobot.sdk/v1');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'readPreferences' &&
          call.arguments['key'] == 'aliases') {
        return '{"DEMO-D1-01":"老别名"}';
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _open(t, robot);
    expect(find.text('巡检一号'), findsOneWidget);
    expect(find.text('老别名'), findsNothing);
    final before = (await robot.devices()).first;
    await _tap(t, find.byKey(const Key('monitor-info-DEMO-D1-01')));
    await _tap(t, find.byKey(const Key('edit-device-name')));
    await _tap(t, find.text('使用旧别名「老别名」'));
    final field = find.byKey(const Key('device-rename'));
    expect(t.widget<TextField>(field).controller!.text, '老别名');
    await t.enterText(field, ' 西门岗 ');
    await _tap(t, find.text('保存名称'));
    final after = (await robot.devices()).first;
    expect(after.name, '西门岗');
    expect(after.remark, before.remark);
    await _tap(t, find.byTooltip('关闭'));
    await _tap(t, find.byTooltip('刷新设备'));
    expect(find.text('西门岗'), findsOneWidget);
    await _tap(t, find.byKey(const Key('monitor-DEMO-D1-01')));
    await _tap(t, find.text('进入控制'));
    expect(find.text('控制 西门岗 · 西门岗'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final expired in [true, false]) {
    testWidgets('配网过程中撤销设备或登录权限，自动关闭配网弹窗（过期 $expired）', (t) async {
      final robot = _ChangingRobot();
      await _open(t, robot);
      await _tap(t, find.byKey(const Key('monitor-info-DEMO-D1-01')));
      await _tap(t, find.text('蓝牙配网'));
      expect(find.text('模拟配网'), findsOneWidget);
      robot.expired = expired;
      robot.revoked = true;
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(find.text('模拟配网'), findsNothing);
      if (expired) {
        expect(find.text('设备管理'), findsNothing);
        expect(find.text('请登录'), findsOneWidget);
      } else {
        expect(find.text('设备当前不可用'), findsOneWidget);
      }
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('系统文件选择期间退到后台，回来后保留账号和详情并确认上传结果', (t) async {
    final robot = _ChannelRobot();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('com.qyrobot.sdk/v1');
    final picked = Completer<Map<String, Object>>();
    var calls = 0;
    const sn = 'TESTD1000000001';
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'audioUpload') {
        calls++;
        return picked.future;
      }
      if (call.method == 'devices')
        return [
          {
            'sn': sn,
            'name': '上传测试',
            'model': 'D1',
            'enabled': true,
            'online': true,
            'capabilities': {'control': true},
          },
        ];
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _open(t, robot);
    await _tap(t, find.byKey(const Key('monitor-info-$sn')));
    await _tap(t, find.text('上传音频'));
    expect(calls, 0);
    await t.tap(find.text('确认上传'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(calls, 1);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    picked.complete({'id': 'sample', 'name': '测试音频.mp3', 'size': 3000});
    await t.pumpAndSettle();
    expect(find.textContaining('已上传，进入控制后'), findsOneWidget);
    expect(find.text('设备管理'), findsOneWidget);
    expect((await robot.devices()).single.sn, sn);
    await t.pumpWidget(const SizedBox.shrink());
  });

  test('仅明确确认后可写入，离线变更在登出后清除', () async {
    final robot = _DemoRobot();
    const sn = 'DEMO-D1-01';
    await expectLater(robot.otaStatus(sn), throwsA(isA<RobotException>()));
    await robot.login('demo', '');
    await expectLater(
      robot.updateDevice(sn, name: '新名称', confirmed: false),
      throwsA(isA<RobotException>()),
    );
    expect((await robot.devices()).first.name, '巡检一号');
    await robot.updateDevice(sn, name: ' 新名称 ', remark: '', confirmed: true);
    final device = (await robot.devices()).first;
    expect(device.name, '新名称');
    expect(device.remark, '');
    expect(device.capabilities['cameras'], 4);
    await robot.bindDevice(
      'DEMO-NEW',
      activationCode: '',
      remark: '新设备',
      confirmed: true,
    );
    expect((await robot.devices()).first.sn, 'DEMO-NEW');
    await robot.unbindDevice(
      'DEMO-NEW',
      password: '',
      activationCodeAction: ActivationCodeAction.reset,
      confirmed: true,
    );
    expect((await robot.devices()).length, 3);
    await robot.logout();
    await robot.login('other', '');
    expect((await robot.devices()).first.name, '巡检一号');
  });

  test('离线升级拒绝重复发起，取消后有终态，安装阶段不可取消', () async {
    final robot = _DemoRobot();
    const sn = 'DEMO-D1-01';
    await robot.login('demo', '');
    final release = (await robot.otaStatus(sn)).releases.single;
    await robot.startOta(sn, release.id, confirmed: true);
    final active = await robot.otaStatus(sn);
    expect(active.hasActiveTask, isTrue);
    await expectLater(
      robot.startOta(sn, release.id, confirmed: true),
      throwsA(isA<RobotException>()),
    );
    await expectLater(
      robot.cancelOta(sn, 'other', confirmed: true),
      throwsA(isA<RobotException>()),
    );
    await robot.cancelOta(sn, active.tasks.first.id, confirmed: true);
    final done = await robot.otaStatus(sn);
    expect(done.tasks.first.status, 'cancelled');
    expect(release.notes, isNotEmpty);
    expect(done.tasks.first.problem, isNull);
    expect(done.hasActiveTask, isFalse);
    expect(
      const RobotOtaTask(
        id: 'test',
        version: '2',
        status: 'installing',
        progress: 77,
      ).canCancel,
      isFalse,
    );
    expect((await robot.otaStatus('DEMO-D1-03')).ready, isFalse);
  });

  test('通过内存通道核对设备维护参数、可用版本和任务进度', () async {
    final robot = _ChannelRobot();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('com.qyrobot.sdk/v1');
    const sn = 'TESTD1000000001';
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'deviceOtaStatus') {
        return {
          'currentVersion': '1.1',
          'ready': true,
          'releases': [
            {'version': '1.2', 'id': '2', 'size': 16000000},
          ],
          'tasks': [
            {
              'id': 'task',
              'version': '1.2',
              'progress': 41,
              'status': 'downloading',
            },
          ],
        };
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await robot.login('user', 'sample');
    await robot.bindDevice(sn, activationCode: 'abcdefgh', confirmed: true);
    await robot.updateDevice(sn, remark: '备注', confirmed: true);
    final state = await robot.otaStatus(sn);
    expect(state.currentVersion, '1.1');
    expect(state.tasks.single.progress, 41);
    await robot.cancelOta(sn, state.tasks.single.id, confirmed: true);
    await robot.startOta(sn, state.releases.single.id, confirmed: true);
    await robot.unbindDevice(
      sn,
      password: 'sample',
      activationCodeAction: ActivationCodeAction.reuse,
      confirmed: true,
    );
    expect(calls.map((e) => e.method), [
      'login',
      'deviceBind',
      'deviceUpdate',
      'deviceOtaStatus',
      'deviceOtaCancel',
      'deviceOtaStart',
      'deviceUnbind',
    ]);
    expect(calls[1].arguments['activationCode'], 'ABCDEFGH');
    expect(calls[2].arguments, {'sn': sn, 'remark': '备注', 'confirmed': true});
    expect(calls[4].arguments['taskId'], 'task');
    expect(calls[5].arguments['releaseId'], '2');
    expect(calls[6].arguments['activationCodeAction'], 'reuse');
  });

  testWidgets('绑定仅使用模拟设备，取消确认不写入，解绑后返回监控', (t) async {
    final robot = _DemoRobot();
    await _open(t, robot);
    await _tap(t, find.byTooltip('绑定设备'));
    expect(find.byKey(const Key('device-secret')), findsNothing);
    await _tap(t, find.text('绑定'));
    await _tap(t, find.text('取消'));
    expect((await robot.devices()).length, 3);
    await _tap(t, find.text('绑定'));
    await _tap(t, find.text('确认绑定'));
    expect((await robot.devices()).length, 4);
    final first = (await robot.devices()).first;
    await _tap(t, find.byKey(Key('monitor-info-${first.sn}')));
    await _tap(t, find.text('解绑设备'));
    expect(find.byKey(const Key('device-secret')), findsNothing);
    await _tap(t, find.text('解绑'));
    expect(find.textContaining('解绑后保留原激活码'), findsOneWidget);
    await _tap(t, find.text('确认解绑'));
    expect((await robot.devices()).length, 3);
    expect(find.text('设备监控'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final size in [
    const Size(320, 568),
    const Size(920, 412),
    const Size(1440, 860),
  ]) {
    testWidgets('OTA 轮询期间固定卡片和滚动位置，仅刷新任务与上报时间 ($size)', (t) async {
      final gate = Completer<void>();
      final robot = _HistoryRobot(pollGate: gate);
      await _open(t, robot, size: size);
      await _tap(t, find.byKey(const Key('monitor-info-${_HistoryRobot.sn}')));
      await _tap(t, find.text('OTA 升级'));
      final header = find.text('当前版本').last;
      final history = find.text('升级记录');
      await t.ensureVisible(history);
      await t.pumpAndSettle();
      final widget = t.widget(header);
      final pos = t.getTopLeft(history);
      void stable() {
        expect(identical(t.widget(header), widget), isTrue);
        expect(t.getTopLeft(history), pos);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
      }

      expect(find.textContaining('47%'), findsOneWidget);
      await t.pump(const Duration(seconds: 4));
      await t.pump();
      expect(robot.reads, 2);
      stable();
      gate.complete();
      await t.pump();
      await t.pump();
      stable();
      expect(find.textContaining('62%'), findsOneWidget);
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(find.textContaining('更新成功'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await t.pump(const Duration(seconds: 5));
      expect(robot.reads, 3);
      await t.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('升级历史只显示近期状态、时间和简短问题，可展开收起 ($size)', (t) async {
      await _open(t, _HistoryRobot(), size: size);
      await _tap(t, find.byKey(const Key('monitor-info-${_HistoryRobot.sn}')));
      await _tap(t, find.text('OTA 升级'));
      expect(find.text('暂无已批准的新版本'), findsOneWidget);
      expect(find.text('更新说明'), findsNothing);
      expect(find.text('旧版发布说明'), findsNothing);
      expect(find.text('暂无更新说明'), findsNothing);
      expect(find.text('internal diagnostics'), findsNothing);
      expect(find.text('更新上装'), findsNothing);
      expect(find.text('0.1.18 · 更新成功'), findsOneWidget);
      expect(find.text('2026-12-25 16:17:18'), findsOneWidget);
      expect(find.text('上装存储空间不足。'), findsOneWidget);
      expect(find.text('0.1.16 · 已恢复原版本'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('0.1.15'), findsNothing);
      await _tap(t, find.text('查看全部 4 条记录'));
      expect(find.text('0.1.15 · 已取消'), findsOneWidget);
      await _tap(t, find.text('收起记录'));
      expect(find.textContaining('0.1.15'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('上装更新弹窗只显示所选版本的说明，确认前不发任务 ($size)', (t) async {
      final robot = _HistoryRobot(hasUpdates: true);
      await _open(t, robot, size: size);
      await _tap(t, find.byKey(const Key('monitor-info-${_HistoryRobot.sn}')));
      await _tap(t, find.text('OTA 升级'));
      final stops = robot.stopped;
      expect(find.text(_HistoryRobot.notes), findsNothing);
      await _tap(t, find.text('更新上装').last);
      expect(find.text('上装更新至 0.1.19？'), findsOneWidget);
      expect(find.text('暂无更新说明'), findsOneWidget);
      expect(find.text(_HistoryRobot.notes), findsNothing);
      await _tap(t, find.text('取消'));
      await _tap(t, find.text('更新上装').first);
      expect(find.text('上装更新至 0.1.20？'), findsOneWidget);
      expect(find.text('更新说明'), findsOneWidget);
      expect(find.text(_HistoryRobot.notes), findsOneWidget);
      expect(find.textContaining('请停稳禁动'), findsOneWidget);
      expect(robot.started, isEmpty);
      expect(robot.stopped, stops);
      await _tap(t, find.text('确认更新'));
      expect(robot.started, [
        {'sn': _HistoryRobot.sn, 'releaseId': '20', 'confirmed': true},
      ]);
      expect(robot.stopped, stops + 1);
      expect(find.text(_HistoryRobot.notes), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('升级问题反馈只复制选定记录及补充内容，不附带原始诊断或完整序列号', (t) async {
    final robot = _HistoryRobot();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData')
        copied = call.arguments['text'] as String;
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await _open(t, robot, size: const Size(320, 568));
    await _tap(t, find.byKey(const Key('monitor-info-${_HistoryRobot.sn}')));
    await _tap(t, find.text('OTA 升级'));
    await _tap(t, find.byKey(const Key('ota-feedback-old')));
    expect(find.text('升级问题反馈'), findsOneWidget);
    expect(copied, isNull);
    await _tap(t, find.text('取消'));
    expect(copied, isNull);
    await _tap(t, find.byKey(const Key('ota-feedback-old')));
    await t.enterText(find.byType(TextField), '升级时空间不足');
    await _tap(t, find.text('复制反馈'));
    for (final s in [
      '升级时空间不足',
      '任务编号 old',
      '0001',
      '0.1.17',
      '上装存储空间不足',
      '2026-12-24 15:13:00',
    ]) {
      expect(copied, contains(s));
    }
    for (final s in [
      'internal diagnostics',
      _HistoryRobot.sn,
      '旧版发布说明',
      '0.1.18',
    ]) {
      expect(copied, isNot(contains(s)));
    }
    expect(robot.started, isEmpty);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('控制端和上装共用升级入口，软件安装须确认', (t) async {
    final robot = _WithApp();
    await _open(t, robot, size: const Size(320, 568));
    await _tap(t, find.byKey(const Key('monitor-info-DEMO-D1-01')));
    await _tap(t, find.text('OTA 升级'));
    expect(find.text('控制软件'), findsOneWidget);
    expect(find.text('安卓'), findsOneWidget);
    expect(find.text('上装固件'), findsOneWidget);
    expect(find.text('升级记录'), findsOneWidget);
    await _tap(t, find.text('更新控制软件'));
    expect(robot.installed, isFalse);
    await _tap(t, find.text('下载并安装'));
    expect(robot.installed, isTrue);
    expect(find.text('等待系统确认'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
  for (final width in [360.0, 1440.0]) {
    testWidgets('已关联的 Go2 可主动配置，打开信息页不读本机凭据 ($width)', (t) async {
      final robot = _TemperatureRobot();
      await _open(t, robot, size: Size(width, 780));
      await _tap(t, find.byKey(const Key('monitor-info-DEMO-THERMAL')));
      expect(robot.links, isEmpty);
      expect(find.text('已保存在上装'), findsOneWidget);
      await _tap(t, find.byKey(const Key('go2-authorize')));
      expect(robot.links, ['edit DEMO-THERMAL']);
      expect(find.text('已保存在上装'), findsOneWidget);
      expect(find.text('配置'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('只读 Go2 可查看上装关联但不显示配置', (t) async {
    final robot = _TemperatureRobot(maintenance: false);
    await _open(t, robot);
    await _tap(t, find.byKey(const Key('monitor-info-DEMO-THERMAL')));
    expect(find.text('已保存在上装'), findsOneWidget);
    expect(find.byKey(const Key('go2-authorize')), findsNothing);
    expect(robot.links, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('越疆保留上次电量并隐藏时间，忽略旧版机身温度，保留上装温度', (t) async {
    final robot = _WheelReadingRobot();
    final d = (await robot.devices()).single;
    expect(d.batteryPercent, isNull);
    expect(d.x1Reading?.power, 0);
    expect(X1Reading.read(d.chassis, {}), isNull);
    expect(
      X1Reading.read(d.chassis, {
        'at': 12,
        'power': 200,
        'temperature': 255,
        'live': false,
      }),
      isNull,
    );
    await _open(t, robot, size: const Size(920, 412));
    await _tap(t, find.byKey(const Key('monitor-info-DEMO-X1')));
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('41.2°C'), findsOneWidget);
    for (final value in ['0%', '41.2°C']) {
      expect(t.widget<Text>(find.text(value)).style?.color, Colors.white);
    }
    expect(find.text('37.5°C'), findsNothing);
    expect(find.text('机身温度'), findsNothing);
    expect(find.text('上次电量'), findsNothing);
    expect(find.text('机身电量'), findsOneWidget);
    expect(find.textContaining(RegExp(r'上次.*\d{1,2}:\d{2}')), findsNothing);
    expect(d.x1Reading!.at.millisecondsSinceEpoch, 1798165600000);
    expect(
      X1Reading.read(d.chassis, {'at': 12, 'temperature': 37.5, 'live': true}),
      isNull,
    );
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Go2 待接管可见机身温度，上装显示 CPU 最高温度且不重复', (t) async {
    await _open(t, _TemperatureRobot(), size: const Size(1440, 870));
    await _tap(t, find.byKey(const Key('monitor-info-DEMO-THERMAL')));
    expect(find.text('上装 CPU 温度'), findsOneWidget);
    expect(find.text('56.4°C'), findsOneWidget);
    expect(find.text('43.0°C'), findsOneWidget);
    for (final value in ['56.4°C', '43.0°C']) {
      expect(t.widget<Text>(find.text(value)).style?.color, Colors.white);
    }
    expect(find.text('61.1°C'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Go2 未关联不显示过期机身温度，CPU 缺失不拿 SoC 代替', (t) async {
    await _open(
      t,
      _TemperatureRobot(bound: false, cpu: null),
      size: const Size(360, 680),
    );
    await _tap(t, find.byKey(const Key('monitor-info-DEMO-THERMAL')));
    expect(find.text('上装 CPU 温度'), findsOneWidget);
    expect(find.text('43.0°C'), findsNothing);
    expect(find.text('61.1°C'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('小屏保留独立改名、升级确认与取消任务', (t) async {
    final robot = _DemoRobot();
    await _open(t, robot, size: const Size(320, 568));
    await _tap(t, find.byKey(const Key('monitor-info-DEMO-D1-01')));
    expect(find.text('更多信息'), findsNothing);
    expect(find.byType(ExpansionTile), findsNothing);
    expect(find.text('上装 CPU 温度'), findsOneWidget);
    expect(find.text('CPU 最高温度'), findsNothing);
    expect(find.text('45.3°C'), findsOneWidget);
    expect(find.text('4 路'), findsOneWidget);
    expect(find.text('编辑资料'), findsNothing);
    await _tap(t, find.byKey(const Key('edit-device-name')));
    await t.enterText(find.byKey(const Key('device-rename')), '巡检西门');
    await _tap(t, find.text('保存名称'));
    expect((await robot.devices()).first.name, '巡检西门');
    await _tap(t, find.text('OTA 升级'));
    await _tap(t, find.text('更新上装'));
    await _tap(t, find.text('确认更新'));
    await _tap(t, find.text('取消任务'));
    await _tap(t, find.text('确认取消任务'));
    expect(find.textContaining('已取消'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('无控制授权的型号不显示写入入口且不能接管', (t) async {
    await _open(t, _ReadOnlyRobot(), size: const Size(768, 380));
    final card = t.widget<InkWell>(find.byKey(const Key('control-DEMO-RO')));
    expect(card.onTap, isNull);
    await _tap(t, find.byKey(const Key('monitor-info-DEMO-RO')));
    expect(find.text('X9'), findsOneWidget);
    expect(find.text('编辑资料'), findsNothing);
    expect(find.text('解绑设备'), findsNothing);
    expect(find.text('OTA 升级'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
