import 'package:d1_partner/src/official/desktop_style.dart';
import 'package:d1_partner/src/official/provisioning.dart';
import 'package:d1_partner/src/robot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Robot extends RobotSdk implements WifiSetup {
  @override
  bool get demo => false;
  @override
  WifiSetup get wifiSetup => this;
  @override
  WifiScanner? wifiScanner;
  @override
  Future<dynamic> invokePlatform(
    String method,
    Map<String, Object> args,
  ) async {
    expect(method, 'login');
    return true;
  }

  final calls = <(String, String?, String?)>[];
  WifiSetupStage? failAt;
  @override
  void cancel() {}
  @override
  Future<String> run(
    String sn, {
    String? ssid,
    String? password,
    required void Function(String) report,
    ValueChanged<WifiSetupStage>? onStage,
  }) async {
    calls.add((sn, ssid, password));
    onStage?.call(WifiSetupStage.connectingBluetooth);
    if (failAt == WifiSetupStage.connectingBluetooth) {
      throw const RobotException('未找到此上装');
    }
    onStage?.call(WifiSetupStage.readingWifi);
    if (failAt == WifiSetupStage.communicationFailed) {
      onStage?.call(WifiSetupStage.communicationFailed);
      throw const RobotException('蓝牙通信失败');
    }
    if (failAt == WifiSetupStage.readingWifi) {
      throw const RobotException('无法读取上装配网状态');
    }
    onStage?.call(
      ssid == null
          ? WifiSetupStage.wifiDisconnected
          : WifiSetupStage.wifiConnected,
    );
    return '完成';
  }
}

class _Scanner implements WifiScanner {
  int scans = 0;
  bool denied = false;
  @override
  Future<WifiNetworks> scan() async {
    scans++;
    if (denied) throw const RobotException('请允许精确位置');
    return (
      names: ['Office 1', '中文名称', 'Office 2', 'Guest'],
      current: 'Office 1',
      passwordless: {'Guest'},
      cached: scans > 1,
    );
  }

  @override
  void cancelScan() {}
}

const _device = RobotDevice(
  sn: 'DEMO000012345678',
  name: '演示设备',
  capabilities: {'ble': true, 'maintenance': true},
);
void main() {
  testWidgets('手机点选 Wi-Fi 不会写入，切换名称会清除旧密码', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(640, 320);
    addTearDown(t.view.reset);
    final scanner = _Scanner();
    final robot = _Robot()..wifiScanner = scanner;
    await robot.login('test', '');
    await t.pumpWidget(
      MaterialApp(theme: consoleTheme, home: const Scaffold()),
    );
    showProvisioning(t.element(find.byType(Scaffold)), robot, _device);
    await t.pumpAndSettle();
    Future<void> tap(Finder target) async {
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
    }

    final fields = find.byType(TextField);
    expect(scanner.scans, 0);
    await tap(fields.first);
    expect(scanner.scans, 1);
    expect(find.text('手机已连接'), findsOneWidget);
    await tap(find.text('中文名称'));
    expect(find.text('上装不支持此名称'), findsOneWidget);
    await tap(find.text('Office 1'));
    expect(t.widget<TextField>(fields.first).controller!.text, 'Office 1');
    await t.enterText(fields.last, 'old-pass');
    await tap(find.byTooltip('选择附近的 Wi-Fi'));
    await tap(find.text('刷新'));
    expect(scanner.scans, 3);
    expect(find.text('手机上次扫描结果'), findsOneWidget);
    await tap(find.text('Office 2'));
    expect(t.widget<TextField>(fields.last).controller!.text, isEmpty);
    expect(robot.calls, [(_device.sn, null, null)]);
    await t.enterText(fields.last, 'new-pass');
    await tap(find.text('配置 Wi-Fi'));
    expect(robot.calls.last, (_device.sn, 'Office 2', 'new-pass'));
    await tap(fields.first);
    await tap(find.text('Guest'));
    expect(fields, findsOneWidget);
    expect(robot.calls, hasLength(2));
    await tap(find.text('配置 Wi-Fi'));
    expect(robot.calls.last, (_device.sn, 'Guest', ''));
    expect(t.takeException(), isNull);
  });

  testWidgets('手机未授权时可以返回或手动输入隐藏网络', (t) async {
    final robot = _Robot()..wifiScanner = (_Scanner()..denied = true);
    await robot.login('test', '');
    await t.pumpWidget(
      MaterialApp(theme: consoleTheme, home: const Scaffold()),
    );
    showProvisioning(t.element(find.byType(Scaffold)), robot, _device);
    await t.pumpAndSettle();
    final fields = find.byType(TextField);
    await t.tap(fields.first);
    await t.pumpAndSettle();
    expect(find.text('请允许精确位置'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('蓝牙配网'), findsOneWidget);
    await t.tap(fields.first);
    await t.pumpAndSettle();
    await t.tap(find.text('手动输入'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(fields.first).readOnly, isFalse);
    await t.enterText(fields.first, 'Hidden AP');
    await t.enterText(fields.last, 'testPass');
    await t.tap(find.text('配置 Wi-Fi'));
    await t.pumpAndSettle();
    expect(robot.calls.last, (_device.sn, 'Hidden AP', 'testPass'));
  });

  testWidgets('复查失败时清除旧结果，蓝牙连接和 Wi-Fi 读取失败分别显示', (t) async {
    final robot = _Robot();
    await robot.login('test', '');
    await t.pumpWidget(
      MaterialApp(theme: consoleTheme, home: const Scaffold()),
    );
    showProvisioning(t.element(find.byType(Scaffold)), robot, _device);
    await t.pumpAndSettle();
    expect(find.textContaining('上次检测'), findsOneWidget);

    robot.failAt = WifiSetupStage.connectingBluetooth;
    await t.tap(find.text('检查连接'));
    await t.pumpAndSettle();
    expect(find.text('未找到此上装'), findsOneWidget);
    expect(find.text('已连接'), findsNothing);
    expect(find.text('未连接'), findsOneWidget);
    expect(find.text('未确认'), findsOneWidget);
    expect(find.textContaining('上次检测'), findsNothing);

    robot.failAt = WifiSetupStage.readingWifi;
    await t.tap(find.text('检查连接'));
    await t.pumpAndSettle();
    expect(find.text('无法读取上装配网状态'), findsOneWidget);
    expect(find.text('已连接'), findsOneWidget);
    expect(find.text('未确认'), findsOneWidget);
    expect(find.text('未连接'), findsNothing);

    robot.failAt = WifiSetupStage.communicationFailed;
    await t.tap(find.text('检查连接'));
    await t.pumpAndSettle();
    expect(find.text('蓝牙通信失败'), findsOneWidget);
    expect(find.text('未确认'), findsNWidgets(2));
    expect(find.text('已连接'), findsNothing);
  });

  for (final size in [const Size(1280, 800), const Size(800, 360)]) {
    testWidgets('配网窗口只在明确写入时传送凭据，并在结束后清除密码 $size', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      final robot = _Robot();
      await robot.login('test', '');
      await t.pumpWidget(
        MaterialApp(theme: consoleTheme, home: const Scaffold()),
      );
      showProvisioning(t.element(find.byType(Scaffold)), robot, _device);
      await t.pumpAndSettle();
      final fields = find.byType(TextField);
      Future<void> tap(String label) async {
        await t.ensureVisible(find.text(label));
        await t.pumpAndSettle();
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }

      expect(robot.calls, [(_device.sn, null, null)]);
      expect(find.text('已连接'), findsOneWidget);
      expect(find.text('未连接'), findsOneWidget);
      expect(t.widget<TextField>(fields.last).obscureText, isTrue);
      await t.enterText(fields.first, 'Office 1');
      await t.enterText(fields.last, 'testPass');
      await tap('检查连接');
      expect(robot.calls, [(_device.sn, null, null), (_device.sn, null, null)]);
      await tap('配置 Wi-Fi');
      expect(robot.calls.last, (_device.sn, 'Office 1', 'testPass'));
      expect(find.textContaining('配网成功'), findsOneWidget);
      expect(find.text('已连接'), findsNWidgets(2));
      expect(find.text('未连接'), findsNothing);
      expect(t.widget<TextField>(fields.last).controller!.text, isEmpty);
      await tap('配置 Wi-Fi');
      expect(robot.calls, hasLength(3));
      expect(find.text('请输入 Wi-Fi 密码'), findsOneWidget);
      await tap('关闭');
      expect(find.text('蓝牙配网'), findsNothing);
    });
  }
}
