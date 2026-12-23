import 'package:d1_partner/main.dart';
import 'package:d1_partner/src/official/monitor_wall.dart';
import 'package:d1_partner/src/robot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Exercise Android layout without native gamepad channels in flutter_tester.
class _NoGamepad extends RobotSdk {
  @override
  bool get isPhoneConsole => true;
}

void main() {
  test('Android 公开版挂接手柄，保留 AAR 传输与授权边界', () {
    final sdk = AndroidConsole();
    expect(sdk.consoleLayout, isTrue);
    expect(sdk.isDesktop, isFalse);
    expect(sdk.usesLan('DEMO-D1-01'), isFalse);
    expect(sdk.appUpdater, isNull);
    expect(sdk.gamepad, isNotNull);
    expect(sdk.gamepadKeys, isNotNull);
  });

  testWidgets('Android AAR 监看上限为 12 路，更多设备分页，不沿用 16 格', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1100, 600);
    addTearDown(t.view.reset);
    final session = MonitorSession()..capacity = 16;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MonitorWall(
            robot: _NoGamepad(),
            devices: List.generate(
              13,
              (i) => RobotDevice(sn: 'DEMO-$i', name: '演示 $i', online: true),
            ),
            onOpen: (_) {},
            onSettings: () {},
            session: session,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(session.capacity, 12);
    expect(find.byType(RobotVideo), findsNWidgets(12));
    expect(find.text('16 格'), findsNothing);
    await t.tap(find.byTooltip('下一屏'));
    await t.pumpAndSettle();
    expect(find.byType(RobotVideo), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('安卓控制台显示电量，查询上装 IP，确认后才切换模拟网络', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(920, 480);
    addTearDown(t.view.reset);
    final robot = _NoGamepad();
    await t.pumpWidget(PartnerApp(robot: robot));
    await t.tap(find.byKey(const Key('login-submit')));
    await t.pumpAndSettle();
    expect(find.byType(MonitorWall), findsOneWidget);
    await t.tap(find.byKey(const Key('monitor-DEMO-D1-01')));
    await t.pumpAndSettle();
    await t.tap(find.text('进入控制'));
    await t.pumpAndSettle();
    expect(find.text('86%'), findsOneWidget);
    await t.tap(find.byTooltip('画面布局'));
    await t.pumpAndSettle();
    expect(find.text('左右双屏'), findsNothing);
    expect(find.text('四宫格'), findsNothing);
    await t.tap(find.text('画中画'));
    await t.pumpAndSettle();
    expect((await robot.status())['cameras']['pip'], isTrue);
    await t.tap(find.byKey(const Key('network-entry')));
    await t.pumpAndSettle();
    expect(find.text('192.0.2.10'), findsOneWidget);
    await t.tap(find.byKey(const Key('network-cellular')));
    await t.pumpAndSettle();
    expect((await robot.networkStatus()).wifi, isTrue);
    await t.tap(find.text('确认切换'));
    await t.pumpAndSettle();
    expect((await robot.networkStatus()).wifi, isFalse);
    expect(find.text('192.0.2.11'), findsOneWidget);
    await t.tap(find.byTooltip('关闭网络设置'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('结束控制'));
    await t.pumpAndSettle();
    expect(find.byType(MonitorWall), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
