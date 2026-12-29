import 'dart:async';

import 'package:d1_partner/src/home.dart';
import 'package:d1_partner/src/robot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _frame(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _demo(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final robot = RobotSdk();
  expect(robot.demo, isTrue, reason: '这些界面测试只允许使用离线演示');
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: PartnerHome(robot: robot),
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
  expect(find.byType(TextField), findsNothing);
  await tester.tap(find.text('体验演示'));
  await _frame(tester);
  expect(find.text('巡检一号'), findsOneWidget);
  expect(find.text('智身 ZSL-1 在线'), findsOneWidget);
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('简版 Go2 卡片提供独立关联入口，不触发接管', (tester) async {
    await _demo(tester, const Size(360, 720));
    expect(find.text('宇树 Go2 在线'), findsOneWidget);
    await tester.tap(find.byTooltip('管理宇树 Go2 关联'));
    await _frame(tester);
    expect(find.text('本机已关联 Go2'), findsOneWidget);
    expect(find.text('进入设备控制？'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('账号登录输入、错误提示与密码清除均不访问网络', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.reset);
    final robot = _FormRobot();
    await tester.pumpWidget(MaterialApp(home: PartnerHome(robot: robot)));
    await _frame(tester);
    final password = find.byKey(const Key('password'));
    final account = find.byKey(const Key('account'));
    expect(find.text('体验演示'), findsNothing);
    await tester.enterText(account, ' 测试账号 ');
    await tester.enterText(password, 'sample');
    expect(tester.widget<TextField>(password).obscureText, isTrue);
    tester.view.viewInsets = const FakeViewPadding(bottom: 270);
    await _frame(tester);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _frame(tester);
    expect(find.text('账号或密码错误'), findsOneWidget);
    expect(tester.widget<TextField>(password).controller!.text, isEmpty);
    expect(robot.lastName, '测试账号');
    tester.view.physicalSize = const Size(720, 360);
    tester.view.resetViewInsets();
    await _frame(tester);
    await tester.enterText(password, 'sample');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _frame(tester);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('当前账号没有设备'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('等待停止监看后才打开控制页', (tester) async {
    final robot = _SlowRobot();
    await tester.pumpWidget(
      MaterialApp(
        home: PartnerHome(robot: robot),
        routes: {'/control': (_) => const Scaffold(body: Text('控制已打开'))},
      ),
    );
    await tester.tap(find.text('体验演示'));
    await _frame(tester);
    await tester.tap(find.text('监看'));
    await _frame(tester);
    await tester.tap(find.text('控制').first);
    await _frame(tester);
    await tester.tap(find.text('进入控制'));
    await _frame(tester);
    expect(find.byType(RobotVideo, skipOffstage: false), findsNothing);
    expect(find.text('控制已打开'), findsNothing);
    robot.closed.complete();
    await _frame(tester);
    await _frame(tester);
    expect(find.text('控制已打开'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  for (final confirmed in [false, true]) {
    testWidgets('刷新时登录过期，清空设备并取消控制（已确认 $confirmed）', (tester) async {
      final robot = _ExpiringRobot();
      await tester.pumpWidget(MaterialApp(home: PartnerHome(robot: robot)));
      await tester.tap(find.text('体验演示'));
      await _frame(tester);
      await tester.tap(find.text('监看'));
      await _frame(tester);
      expect(find.byType(RobotVideo), findsWidgets);
      await tester.tap(find.byTooltip('刷新设备'));
      await _frame(tester);
      await tester.tap(find.text('控制').first);
      await _frame(tester);
      if (confirmed) {
        await tester.tap(find.text('进入控制'));
        await _frame(tester);
      }
      robot.refresh.completeError(const RobotException('过期', expired: true));
      await _frame(tester);
      await _frame(tester);
      expect(find.text('进入设备控制？'), findsNothing);
      expect(find.byType(RobotVideo, skipOffstage: false), findsNothing);
      expect(find.text('巡检一号'), findsNothing);
      expect(find.text('登录已过期，请重新登录'), findsOneWidget);
      expect(find.text('体验演示'), findsOneWidget);
      expect(robot.logouts, 1);
      await tester.tap(find.text('体验演示'));
      await _frame(tester);
      await tester.pump(const Duration(seconds: 6));
      await _frame(tester);
      expect(find.text('巡检一号'), findsOneWidget);
      expect(robot.logouts, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [
    const Size(360, 720),
    const Size(740, 360),
    const Size(1200, 800),
  ]) {
    testWidgets('设备列表、搜索、退出 $size', (tester) async {
      await _demo(tester, size);
      await tester.tap(find.byTooltip('搜索设备'));
      await _frame(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 258);
      final query = find.byKey(const Key('device-search'));
      await tester.enterText(query, ' 不匹配 ');
      await _frame(tester);
      expect(find.text('没有匹配的设备'), findsOneWidget);
      await tester.enterText(query, ' 二号 ');
      await _frame(tester);
      expect(find.text('巡检二号'), findsOneWidget);
      expect(find.text('巡检一号'), findsNothing);
      tester.view.resetViewInsets();
      await tester.tap(find.byTooltip('关闭搜索'));
      await _frame(tester);
      expect(find.text('巡检一号'), findsOneWidget);
      await tester.tap(find.byTooltip('退出登录'));
      await _frame(tester);
      await tester.tap(find.text('确认退出'));
      await _frame(tester);
      await _frame(tester);
      expect(find.text('体验演示'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('只挂载在线设备，暂停或后台释放监看，确认后才进入控制', (tester) async {
    await _demo(tester, const Size(1200, 800));
    await tester.tap(find.text('监看'));
    await _frame(tester);
    expect(find.byType(RobotVideo), findsNWidgets(2));
    await tester.tap(find.text('暂停'));
    await _frame(tester);
    expect(find.byType(RobotVideo), findsNothing);
    await tester.tap(find.text('恢复'));
    await _frame(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await _frame(tester);
    expect(find.byType(RobotVideo), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _frame(tester);
    expect(find.byType(RobotVideo), findsNWidgets(2));

    await tester.tap(find.byKey(const Key('control-DEMO-D1-03')));
    await _frame(tester);
    expect(find.text('进入设备控制？'), findsNothing);
    await tester.tap(find.text('控制').first);
    await _frame(tester);
    await tester.tap(find.text('取消'));
    await _frame(tester);
    expect(find.byType(RobotVideo), findsNWidgets(2));

    await tester.tap(find.text('控制').first);
    await _frame(tester);
    await tester.tap(find.text('进入控制'));
    await _frame(tester);
    await _frame(tester);
    expect(find.byType(RobotVideo, skipOffstage: false), findsNothing);
    await tester.tap(find.text('结束 巡检一号'));
    await _frame(tester);
    await _frame(tester);
    expect(find.byType(RobotVideo), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('小屏监看分页和横竖切换', (tester) async {
    await _demo(tester, const Size(360, 640));
    await tester.tap(find.text('监看'));
    await _frame(tester);
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.byTooltip('下一页'));
    await _frame(tester);
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.byType(RobotVideo), findsNothing);
    await tester.tap(find.byTooltip('上一页'));
    await _frame(tester);
    tester.view.physicalSize = const Size(640, 360);
    await _frame(tester);
    expect(find.byType(RobotVideo), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
}

// 使用纯内存测试替身验证真实登录表单，不需要账号、设备或网络。
class _FormRobot extends RobotSdk {
  @override
  bool get demo => false;
  @override
  Future<String?> restoreLogin() async => null;
  String? lastName;
  @override
  Future<void> login(String account, String password) async {
    if (lastName == null) {
      lastName = account;
      throw const RobotException('账号或密码错误');
    }
  }

  @override
  Future<List<RobotDevice>> devices() async => [];
}

class _SlowRobot extends RobotSdk {
  @override
  bool get demo => true;
  final closed = Completer<void>();
  @override
  Future<void> stopMonitors() => closed.future;
}

class _ExpiringRobot extends RobotSdk {
  @override
  bool get demo => true;
  final refresh = Completer<List<RobotDevice>>();
  int requests = 0, logouts = 0;
  @override
  Future<List<RobotDevice>> devices() =>
      ++requests == 2 ? refresh.future : super.devices();

  @override
  Future<void> logout() {
    logouts++;
    return super.logout();
  }
}
