import 'package:d1_partner/main.dart';
import 'package:d1_partner/src/home.dart';
import 'package:d1_partner/src/official/functions_view.dart';
import 'package:d1_partner/src/official/monitor_wall.dart';
import 'package:d1_partner/src/robot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('默认界面从登录、监看到接管，结束后回到监看', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(800, 400);
    addTearDown(t.view.reset);
    await t.pumpWidget(PartnerApp(robot: RobotSdk()));
    await t.tap(find.byKey(const Key('login-submit')));
    await t.pumpAndSettle();
    expect(find.byType(FunctionsView), findsOneWidget);
    expect(find.text('机器人列表'), findsNothing);
    expect(find.byType(MonitorWall), findsOneWidget);
    await t.tap(find.byKey(const Key('monitor-DEMO-D1-01')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('stick-right')), findsNothing);
    await t.tap(find.text('进入控制'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('stick-right')).hitTestable(), findsOneWidget);
    expect(find.text('急停'), findsOneWidget);
    await t.tap(find.byTooltip('结束控制'));
    await t.pumpAndSettle();
    expect(find.byType(MonitorWall), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('精简示例可通过构建选项启用', (t) async {
    await t.pumpWidget(PartnerApp(robot: RobotSdk(), compact: true));
    expect(find.byType(PartnerHome), findsOneWidget);
    expect(find.text('体验演示'), findsOneWidget);
  });
}
