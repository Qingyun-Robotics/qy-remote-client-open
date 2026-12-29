import 'dart:async';

import 'package:d1_partner/src/official/functions_view.dart';
import 'package:d1_partner/src/official/monitor_wall.dart';
import 'package:d1_partner/src/robot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 所有设备和状态变化来自离线演示，接管只进入记录参数的测试路由。
class _Robot extends RobotSdk {
  @override
  bool get demo => true;
  @override
  Future<String> version() async => '1.3.0';
  String? storedProducts;
  @override
  Future<dynamic> invokePlatform(
    String method,
    Map<String, Object> args,
  ) async {
    if (args['key'] == 'bodyProducts') {
      if (method == 'readPreferences') return storedProducts;
      if (method == 'writePreferences') {
        storedProducts = args['value'] as String;
        return null;
      }
    }
    return super.invokePlatform(method, args);
  }

  int requests = 0, stops = 0, exits = 0;
  Completer<List<RobotDevice>>? pending;
  Completer<void>? stopped;

  @override
  Future<List<RobotDevice>> devices() {
    requests++;
    return pending?.future ?? super.devices();
  }

  @override
  Future<void> stopMonitors() async {
    stops++;
    await stopped?.future;
  }

  @override
  Future<void> logout() async {
    exits++;
    await super.logout();
  }
}

Future<_Robot> _show(WidgetTester t, {Size size = const Size(800, 390)}) async {
  final robot = _Robot();
  await robot.login('demo', '');
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  var ended = false;
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData.light(),
      home: StatefulBuilder(
        builder: (context, update) => ended
            ? const Scaffold(body: Text('已退出'))
            : FunctionsView(
                robot: robot,
                account: '测试账号',
                onExit: () => update(() => ended = true),
              ),
      ),
      routes: {
        '/control': (context) {
          final device =
              ModalRoute.of(context)!.settings.arguments! as RobotDevice;
          return Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text('结束 ${device.name}'),
              ),
            ),
          );
        },
      },
    ),
  );
  await _frame(t);
  expect(find.text('设备监控'), findsOneWidget);
  expect(find.text('机器人列表'), findsNothing);
  expect(find.text('巡检一号'), findsOneWidget);
  return robot;
}

Future<void> _frame(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  await t.pump();
}

Future<void> _tap(WidgetTester t, Finder target) async {
  await t.tap(target);
  await _frame(t);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void installedVersion(String version, String build) {
    PackageInfo.setMockInitialValues(
      appName: '具安远控',
      packageName: 'com.example.d1_partner',
      version: version,
      buildNumber: build,
      buildSignature: '',
    );
  }

  testWidgets('182 App 设置记住双摇杆显示选择，重进后可以恢复', (t) async {
    installedVersion('2.2.0', '182');
    for (final initial in [true, false]) {
      await _show(t, size: const Size(960, 540));
      await _tap(t, find.byIcon(Icons.settings_outlined));
      final row = find.byKey(const Key('show-virtual-joysticks'));
      expect(t.widget<SwitchListTile>(row).value, initial);
      await _tap(t, find.text('显示虚拟摇杆'));
      expect(t.widget<SwitchListTile>(row).value, !initial);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('qy.ui.showVirtualJoysticks'), !initial);
      await t.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('关于应用和第三方许可都显示本机版本与构建号', (t) async {
    installedVersion('3.4.5', '982');
    await _show(t, size: const Size(960, 540));
    await _tap(t, find.byIcon(Icons.settings_outlined));
    expect(find.text('应用版本　3.4.5 (982)'), findsOneWidget);
    expect(find.text('SDK 版本　1.3.0'), findsOneWidget);
    await _tap(t, find.text('第三方许可'));
    final licenses = t.widget<LicensePage>(find.byType(LicensePage));
    expect(licenses.applicationVersion, '3.4.5 (982)');
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('无构建号时仅显示版本，缺失版本时不借用 SDK 版本', (t) async {
    for (final version in ['3.1.2', '']) {
      installedVersion(version, '');
      await _show(t);
      await _tap(t, find.byIcon(Icons.settings_outlined));
      final label = version.isEmpty ? '暂未获取' : version;
      expect(find.text('应用版本　$label'), findsOneWidget);
      expect(find.text('SDK 版本　1.3.0'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('163 设备资料按机身记住人工修正，可恢复自动识别', (t) async {
    final robot = await _show(t, size: const Size(1280, 800));
    await _tap(t, find.byKey(const Key('monitor-info-DEMO-D1-01')));
    expect(find.text('智身 ZSL-1'), findsOneWidget);
    await _tap(t, find.byKey(const Key('body-model-choice')));
    await _tap(t, find.text('智元 D1'));
    await _frame(t);
    expect(find.text('智元 D1'), findsOneWidget);
    final saved = await robot.readPreferences('bodyProducts');
    expect(saved, contains('d1'));
    expect(saved, isNot(contains('DEMO')));
    await _tap(t, find.byKey(const Key('body-model-choice')));
    await _tap(t, find.text('自动识别'));
    await _frame(t);
    expect(find.text('智身 ZSL-1'), findsOneWidget);
    expect(await robot.readPreferences('bodyProducts'), '{}');
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final size in [
    const Size(320, 568),
    const Size(568, 270),
    const Size(860, 390),
    const Size(1200, 800),
  ]) {
    testWidgets('设备详情、搜索、刷新和账号退出 $size', (t) async {
      installedVersion('2.2.0', '171');
      final r = await _show(t, size: size);
      expect(find.byType(MonitorWall), findsOneWidget);
      expect(find.byTooltip('返回设备列表'), findsNothing);
      await _tap(t, find.byKey(const Key('monitor-info-DEMO-D1-01')));
      expect(find.text('设备管理'), findsOneWidget);
      final product = find.descendant(
        of: find.byKey(const Key('device-module')),
        matching: find.byType(Image),
      );
      expect(
        (t.widget<Image>(product).image as AssetImage).assetName,
        'assets/img/d1_module.png',
      );
      final frame = t.getSize(find.byKey(const Key('device-module')));
      expect(t.widget<Image>(product).fit, BoxFit.cover);
      expect(
        t.getSize(product).aspectRatio,
        closeTo(frame.aspectRatio.clamp(.95, 1882 / 836), .001),
      );
      if (size.height >= 320) {
        expect(t.getRect(product).bottom, lessThanOrEqualTo(size.height));
      }
      expect(
        t.getRect(product).top,
        greaterThanOrEqualTo(t.getRect(find.byTooltip('复制序列号')).bottom),
      );
      expect(
        t.getRect(product).bottom,
        lessThan(t.getRect(find.text('备注')).top),
      );
      expect(find.text('设备信息'), findsOneWidget);
      expect(find.text('具安1号'), findsOneWidget);
      expect(find.text('D1'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('86%'), findsOneWidget);
      await _tap(t, find.byTooltip('关闭'));
      await t.pumpAndSettle();
      await _tap(t, find.byTooltip('刷新设备'));
      expect(r.requests, 2);
      await _tap(t, find.byTooltip('搜索设备'));
      final text = find.byKey(const Key('monitor-search'));
      t.view.viewInsets = const FakeViewPadding(bottom: 210);
      for (final input in [' 二号 ', '仓储', 'demo-d1-02', 'Go2']) {
        await t.enterText(text, input);
        await t.pump();
        expect(find.text('巡检二号'), findsOneWidget);
        expect(find.text('巡检一号'), findsNothing);
      }
      await t.enterText(text, '具安1号');
      await t.pump();
      expect(find.text('巡检一号'), findsOneWidget);
      expect(find.text('巡检二号'), findsOneWidget);
      await t.enterText(text, '无此设备');
      await t.pump();
      expect(find.text('没有匹配的设备'), findsOneWidget);
      t.view.resetViewInsets();
      await _tap(t, find.byTooltip('关闭搜索'));
      await _tap(t, find.byIcon(Icons.settings_outlined));
      expect(find.text('测试账号'), findsOneWidget);
      await t.ensureVisible(find.text('关于应用', skipOffstage: false));
      await _frame(t);
      expect(find.text('具安远控'), findsOneWidget);
      expect(find.text('应用版本　2.2.0 (171)'), findsOneWidget);
      expect(find.text('SDK 版本　1.3.0'), findsOneWidget);
      await t.ensureVisible(find.text('退出登录', skipOffstage: false));
      await _frame(t);
      await _tap(t, find.text('退出登录'));
      expect(r.exits, 0);
      await _tap(t, find.text('确认退出'));
      await _frame(t);
      expect(r.exits, 1);
      expect(find.text('已退出'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('横向长按排序后刷新保留位置，离线卡片不能控制', (t) async {
    await _show(t);
    final first = find.text('巡检一号'), second = find.text('巡检二号');
    await _tap(t, find.text('巡检三号'));
    expect(find.text('进入设备控制？'), findsNothing);
    final drag = await t.startGesture(t.getCenter(first));
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();
    for (var i = 0; i < 7; i++) {
      await drag.moveBy(const Offset(40, 0));
      await t.pump(const Duration(milliseconds: 40));
    }
    await _frame(t);
    await drag.up();
    await t.pumpAndSettle();
    expect(t.getCenter(first).dx, greaterThan(t.getCenter(second).dx));
    await t.pump(const Duration(seconds: 5));
    await _frame(t);
    expect(t.getCenter(first).dx, greaterThan(t.getCenter(second).dx));
    await _tap(t, first);
    expect(find.text('进入设备控制？'), findsOneWidget);
    await _tap(t, find.text('取消'));
    expect(find.text('结束 巡检一号'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('小屏横竖切换和系统大字体下仍能搜索与查看详情', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await _show(t, size: const Size(320, 568));
    await _tap(t, find.byTooltip('搜索设备'));
    t.view.physicalSize = const Size(520, 235);
    await _frame(t);
    await t.enterText(find.byKey(const Key('monitor-search')), '一号');
    await _frame(t);
    await _tap(t, find.byKey(const Key('monitor-info-DEMO-D1-01')));
    expect(find.text('设备管理'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('从搜索进入完整监看，切后台时卸载视频并保留手动暂停', (t) async {
    await _show(t);
    await _tap(t, find.byTooltip('搜索设备'));
    await t.enterText(find.byKey(const Key('monitor-search')), '一号');
    await _frame(t);
    await _tap(t, find.byTooltip('关闭搜索'));
    expect(find.byType(RobotVideo), findsNWidgets(2));
    await _tap(t, find.text('暂停监看'));
    expect(find.byType(RobotVideo), findsNothing);
    for (final paused in [true, false]) {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await _frame(t);
      expect(find.byType(MonitorWall, skipOffstage: false), findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _frame(t);
      expect(find.byType(RobotVideo), paused ? findsNothing : findsNWidgets(2));
      if (paused) await _tap(t, find.text('恢复监看'));
    }
    await t.binding.handlePopRoute();
    await _frame(t);
    expect(find.byType(RobotVideo), findsNWidgets(2));
    expect(find.byType(TextField), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('先卸载监看并等待 SDK 释放，再进入独占控制', (t) async {
    final r = await _show(t);
    r.stopped = Completer<void>();
    await _tap(t, find.byKey(const Key('monitor-DEMO-D1-01')));
    expect(find.text('进入设备控制？'), findsOneWidget);
    await _tap(t, find.text('进入控制'));
    expect(r.stops, 1);
    expect(find.byType(MonitorWall, skipOffstage: false), findsNothing);
    expect(find.text('结束 巡检一号'), findsNothing);
    r.stopped!.complete();
    await _frame(t);
    await _frame(t);
    await _tap(t, find.text('结束 巡检一号'));
    await _frame(t);
    expect(find.byType(RobotVideo), findsNWidgets(2));
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('确认期间设备离线或应用退到后台，取消接管', (t) async {
    final r = await _show(t);
    await _tap(t, find.text('巡检一号'));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await _frame(t);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _frame(t);
    await _tap(t, find.text('进入控制'));
    expect(r.stops, 0);
    r.pending = Completer<List<RobotDevice>>();
    await _tap(t, find.byTooltip('刷新设备'));
    await _tap(t, find.text('巡检一号'));
    await _tap(t, find.text('进入控制'));
    r.pending!.complete([const RobotDevice(sn: 'DEMO-D1-01', name: '巡检一号')]);
    await _frame(t);
    expect(find.text('设备当前不可用'), findsOneWidget);
    expect(r.stops, 0);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('监看期间列表刷新失败，卸载视频并允许手动刷新', (t) async {
    final r = await _show(t);
    r.pending = Completer<List<RobotDevice>>();
    await t.pump(const Duration(seconds: 5));
    r.pending!.completeError(const RobotException('请求失败'));
    await _frame(t);
    expect(find.byType(RobotVideo, skipOffstage: false), findsNothing);
    expect(find.text('加载失败，请刷新或重新登录'), findsOneWidget);
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    expect(find.byIcon(Icons.add_circle_outline), findsOneWidget);
    r.pending = null;
    await _tap(t, find.byTooltip('刷新设备'));
    expect(find.text('巡检一号'), findsOneWidget);
    expect(find.byType(RobotVideo), findsNWidgets(2));
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('监看页可打开详情并跟踪最新状态，设备移除后清空资料', (t) async {
    final r = await _show(t);
    await _tap(t, find.byTooltip('刷新设备'));
    expect(r.requests, 2);
    await _tap(t, find.byKey(const Key('monitor-info-DEMO-D1-01')));
    expect(find.text('设备管理'), findsOneWidget);
    expect(find.byType(RobotVideo, skipOffstage: false), findsNothing);
    expect(find.text('86%'), findsOneWidget);
    r.pending = Completer<List<RobotDevice>>();
    await t.pump(const Duration(seconds: 5));
    r.pending!.complete([
      const RobotDevice(
        sn: 'DEMO-D1-01',
        name: '巡检一号',
        online: true,
        power: 68,
      ),
    ]);
    await _frame(t);
    expect(find.text('68%'), findsNothing);
    expect(find.text('上装在线'), findsWidgets);
    expect(find.text('机器狗型号'), findsOneWidget);
    expect(find.text('上次识别'), findsOneWidget);
    expect(find.text('智身 ZSL-1'), findsOneWidget);
    expect(find.text('仅查看和监看'), findsOneWidget);
    expect(find.text('未连接'), findsOneWidget);
    r.pending = Completer<List<RobotDevice>>();
    await t.pump(const Duration(seconds: 5));
    r.pending!.complete([]);
    await _frame(t);
    expect(find.text('设备当前不可用'), findsOneWidget);
    expect(find.text('巡检一号'), findsNothing);
    await _tap(t, find.byTooltip('关闭'));
    await t.pumpAndSettle();
    expect(find.text('当前账号没有设备'), findsOneWidget);
    await _tap(t, find.byIcon(Icons.settings_outlined));
    expect(find.text('退出登录'), findsOneWidget);
    await _tap(t, find.byTooltip('关闭'));
    await t.pumpAndSettle();
    await _tap(t, find.byIcon(Icons.add_circle_outline));
    await t.pumpAndSettle();
    expect(find.text('绑定设备'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('账号过期同时关闭设置页和退出确认框', (t) async {
    final r = await _show(t);
    await _tap(t, find.text('设置'));
    await _tap(t, find.text('退出登录'));
    r.pending = Completer<List<RobotDevice>>();
    await t.pump(const Duration(seconds: 5));
    r.pending!.completeError(const RobotException('过期', expired: true));
    await _frame(t);
    await _frame(t);
    expect(find.text('设置'), findsNothing);
    expect(find.text('确认退出'), findsNothing);
    expect(find.text('已退出'), findsOneWidget);
    expect(r.exits, 1);
  });

  for (final confirmed in [false, true]) {
    testWidgets('过期时卸载监看并撤销待处理的接管，已确认 $confirmed', (t) async {
      final r = await _show(t);
      r.pending = Completer<List<RobotDevice>>();
      await t.pump(const Duration(seconds: 5));
      await _tap(t, find.byKey(const Key('monitor-DEMO-D1-01')));
      if (confirmed) await _tap(t, find.text('进入控制'));
      r.pending!.completeError(const RobotException('已过期', expired: true));
      await _frame(t);
      await _frame(t);
      expect(find.text('登录已过期，请重新登录'), findsOneWidget);
      expect(find.byType(MonitorWall, skipOffstage: false), findsNothing);
      expect(find.text('进入控制'), findsNothing);
      expect(find.text('已退出'), findsOneWidget);
      expect(r.exits, 1);
      expect(r.stops, 0);
    });
  }

  testWidgets('设备资料关联 Go2，缺少本机关联时阻止接管', (t) async {
    final r = await _show(t, size: const Size(1000, 800));
    final device = (await r.devices())[1];
    const pending = RobotDevice(
      sn: 'DEMO-D1-02',
      name: '巡检二号',
      online: true,
      capabilities: {
        'chassis': {
          'driver': 'unitree_go2',
          'model': 'Go2',
          'hardwareSn': 'DEMO-GO2',
          'generation': '2',
          'state': 'waiting',
          'needsKey': true,
        },
      },
    );
    expect(device.sameAttachment(pending), isTrue);
    r.pending = Completer<List<RobotDevice>>()..complete([pending]);
    await _tap(t, find.byTooltip('刷新设备'));
    await _tap(t, find.text('巡检二号'));
    await _tap(t, find.text('进入控制'));
    expect(find.textContaining('请先在设备资料中关联'), findsOneWidget);
    expect(r.stops, 0);
    await _tap(t, find.byKey(const Key('monitor-info-DEMO-D1-02')));
    expect(find.text('宇树 Go2'), findsOneWidget);
    expect(find.text('待授权'), findsOneWidget);
    expect(find.text('未关联'), findsOneWidget);
    await _tap(t, find.byKey(const Key('go2-authorize')));
    expect(find.text('已关联'), findsOneWidget);
    await _tap(t, find.byTooltip('关闭'));
    await t.pumpAndSettle();
    await _tap(t, find.text('巡检二号'));
    await _tap(t, find.text('进入控制'));
    await _frame(t);
    expect(find.text('结束 巡检二号'), findsOneWidget);
    expect(r.stops, 1);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('确认期间同一上装更换了机身，旧的确认不再有效', (t) async {
    final r = await _show(t, size: const Size(1000, 800));
    final previous = (await r.devices())[1];
    r.pending = Completer<List<RobotDevice>>();
    await _tap(t, find.byTooltip('刷新设备'));
    await _tap(t, find.text('巡检二号'));
    await _tap(t, find.text('进入控制'));
    r.pending!.complete([
      RobotDevice(
        sn: previous.sn,
        name: previous.name,
        online: true,
        capabilities: {
          'chassis': {
            ...previous.capabilities['chassis'] as Map,
            'generation': '3',
          },
        },
      ),
    ]);
    await _frame(t);
    expect(find.text('设备当前不可用'), findsOneWidget);
    expect(r.stops, 0);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
