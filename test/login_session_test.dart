import 'dart:async';

import 'package:d1_partner/main.dart';
import 'package:d1_partner/src/control.dart';
import 'package:d1_partner/src/robot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// 登录与设备监控均使用内存替身，测试不读取本机凭据。
class _Robot extends RobotSdk {
  _Robot({this.demo = false});
  @override
  final bool demo;
  Completer<String?> restore = Completer<String?>();
  Completer<void>? clear;
  RobotException? clearFailure;
  final events = <String>[];

  @override
  Future<String?> restoreLogin() {
    events.add('restore');
    return restore.future;
  }

  @override
  Future<void> logout() async {
    events.add('logout');
    await clear?.future;
    if (clearFailure != null) throw clearFailure!;
  }

  @override
  Future<void> login(String account, String password) async {
    events.add('login');
  }

  @override
  Future<List<RobotDevice>> devices() async {
    events.add('devices');
    return const [
      RobotDevice(sn: 'TEST-01', name: '已分配设备', online: true, dog: true),
    ];
  }

  @override
  Future<String?> readPreferences(String key) async => null;

  @override
  Future<String> version() async => '1.3.0';

  @override
  Future<void> stopMonitors() async {
    events.add('stopMonitors');
  }
}

void _pause(WidgetTester t) {
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
}

void _resume(WidgetTester t) {
  if (t.binding.lifecycleState != AppLifecycleState.paused) return;
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
}

void main() {
  for (final compact in [false, true]) {
    group(compact ? '精简版' : '默认版', () {
      final account = find.byKey(Key(compact ? 'account' : 'login-account'));
      final password = find.byKey(Key(compact ? 'password' : 'login-password'));
      final submit = find.byKey(Key(compact ? 'sign-in' : 'login-submit'));
      Future<void> open(WidgetTester t, _Robot robot) =>
          t.pumpWidget(PartnerApp(robot: robot, compact: compact));

      testWidgets('前台只恢复一次，默认进入只读监控且不接管', (t) async {
        final robot = _Robot();
        await open(t, robot);
        expect(find.text('正在恢复登录'), findsOneWidget);
        expect(submit, findsNothing);
        await open(t, robot);
        expect(robot.events, ['restore']);
        robot.restore.complete('operator');
        await t.pumpAndSettle();
        expect(find.text('已分配设备'), findsOneWidget);
        expect(
          find.byType(RobotVideo),
          compact ? findsNothing : findsOneWidget,
        );
        if (!compact) {
          expect(find.text('设备监控'), findsOneWidget);
          expect(
            t.widget<RobotVideo>(find.byType(RobotVideo)).control,
            isFalse,
          );
        }
        expect(find.byType(ControlPage), findsNothing);
        expect(robot.events, ['restore', 'devices']);
        await t.pumpWidget(const SizedBox.shrink());
      });

      for (final expired in [false, true]) {
        testWidgets('${expired ? '登录失效' : '本机没有会话'}时显示原登录页', (t) async {
          final robot = _Robot();
          await open(t, robot);
          expect(robot.events, ['restore']);
          if (expired) {
            robot.restore.completeError(
              const RobotException('失效', expired: true),
            );
          } else {
            robot.restore.complete(null);
          }
          await t.pumpAndSettle();
          expect(account, findsOneWidget);
          expect(password, findsOneWidget);
          expect(robot.events, ['restore']);
          await t.pumpWidget(const SizedBox.shrink());
        });
      }

      testWidgets('网络故障不注销、不泄露原始异常，重复点击仅重试一次', (t) async {
        final robot = _Robot();
        await open(t, robot);
        expect(robot.events, ['restore']);
        robot.restore.completeError(const RobotException('内部错误详情'));
        await t.pumpAndSettle();
        expect(find.textContaining('内部错误详情'), findsNothing);
        expect(find.text('改用账号登录'), findsOneWidget);
        expect(submit, findsNothing);
        expect(robot.events, ['restore']);
        robot.restore = Completer<String?>();
        await t.tap(find.text('重试'));
        await t.tap(find.text('重试'));
        await t.pump();
        expect(robot.events, ['restore', 'restore']);
        expect(submit, findsNothing);
        robot.restore.complete('operator');
        await t.pumpAndSettle();
        expect(robot.events, ['restore', 'restore', 'devices']);
        await t.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('仅主动切换时注销，完成后才允许运行原手动登录流程', (t) async {
        final robot = _Robot()..clear = Completer<void>();
        await open(t, robot);
        expect(robot.events, ['restore']);
        robot.restore.completeError(TimeoutException('网络超时'));
        await t.pumpAndSettle();
        await t.tap(find.text('改用账号登录'));
        await t.tap(find.text('重试'));
        await t.pump();
        expect(robot.events, ['restore', 'logout']);
        expect(account, findsNothing);
        robot.clear!.complete();
        await t.pumpAndSettle();
        await t.enterText(account, 'operator');
        await t.enterText(password, 'sample');
        await t.ensureVisible(submit);
        await t.tap(submit);
        await t.pumpAndSettle();
        expect(robot.events, ['restore', 'logout', 'login', 'devices']);
        await t.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('后台不发起恢复，后台收到结果不加载设备，回到前台不重复恢复', (t) async {
        final robot = _Robot();
        addTearDown(() => _resume(t));
        _pause(t);
        await open(t, robot);
        expect(robot.events, isEmpty);
        _resume(t);
        await t.pump();
        expect(robot.events, ['restore']);
        _pause(t);
        robot.restore.complete('operator');
        await t.pump();
        await t.pump();
        expect(robot.events, ['restore']);
        _resume(t);
        await t.pumpAndSettle();
        expect(robot.events, ['restore', 'devices']);
        await t.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('注销失败时重试清理，不能还原旧会话或提前展示登录表单', (t) async {
        final robot = _Robot()..clear = Completer<void>();
        await open(t, robot);
        robot.restore.completeError(TimeoutException('网络超时'));
        await t.pumpAndSettle();
        await t.tap(find.text('改用账号登录'));
        robot.clear!.completeError(const RobotException('清理失败'));
        await t.pumpAndSettle();
        expect(account, findsNothing);
        expect(find.text('改用账号登录'), findsNothing);
        robot.clear = null;
        await t.tap(find.text('重试'));
        await t.pumpAndSettle();
        expect(robot.events, ['restore', 'logout', 'logout']);
        expect(account, findsOneWidget);
        await t.pumpWidget(const SizedBox.shrink());
      });

      Future<void> exitFromDevices(WidgetTester t, _Robot robot) async {
        await open(t, robot);
        robot.restore.complete('operator');
        await t.pumpAndSettle();
        if (compact) {
          await t.tap(find.byTooltip('退出登录'));
        } else {
          await t.tap(find.text('设置'));
          await t.pumpAndSettle();
          expect(find.textContaining('operator'), findsWidgets);
          await t.ensureVisible(find.text('退出登录', skipOffstage: false));
          await t.pumpAndSettle();
          await t.tap(find.text('退出登录'));
        }
        await t.pumpAndSettle();
        await t.tap(find.text('确认退出'));
        await t.pumpAndSettle();
      }

      testWidgets('恢复后主动退出，返回前台仍显示登录表单', (t) async {
        final robot = _Robot();
        await exitFromDevices(t, robot);
        _pause(t);
        _resume(t);
        await t.pumpAndSettle();
        expect(robot.events, ['restore', 'devices', 'stopMonitors', 'logout']);
        expect(account, findsOneWidget);
        await t.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('主动退出清除本机登录失败，只有重试清除成功才显示登录表单', (t) async {
        final robot = _Robot()..clearFailure = const RobotException('清除失败');
        await exitFromDevices(t, robot);
        expect(find.textContaining('本机已退出'), findsNothing);
        expect(find.text('未能清除本机登录状态，请重试'), findsOneWidget);
        expect(find.text('已分配设备'), findsNothing);
        expect(account, findsNothing);
        _pause(t);
        _resume(t);
        await t.pumpAndSettle();
        robot.clearFailure = const RobotException('已过期', expired: true);
        await t.tap(find.text('重试'));
        await t.pumpAndSettle();
        expect(find.text('未能清除本机登录状态，请重试'), findsOneWidget);
        expect(account, findsNothing);
        robot.clearFailure = null;
        await t.tap(find.text('重试'));
        await t.pumpAndSettle();
        expect(account, findsOneWidget);
        expect(robot.events, [
          'restore',
          'devices',
          'stopMonitors',
          'logout',
          'logout',
          'logout',
        ]);
        await t.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('离线演示不尝试恢复登录', (t) async {
        final robot = _Robot(demo: true);
        await open(t, robot);
        expect(submit, findsOneWidget);
        expect(robot.events, isEmpty);
        await t.pumpWidget(const SizedBox.shrink());
      });
    });
  }
}
