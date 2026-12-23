import 'dart:async';

import 'package:d1_partner/src/official/desktop_style.dart';
import 'package:d1_partner/src/official/provisioning.dart';
import 'package:d1_partner/src/robot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _device = RobotDevice(
  name: '智身',
  sn: 'DEMO00001234567',
  capabilities: {'ble': true, 'maintenance': true},
);
const _progress = '正在直连已配对的上装…';
const _done = '蓝牙已连接，上装尚未连接 Wi-Fi';

class _Phone extends RobotSdk implements WifiSetup {
  final response = Completer<String>();
  late ValueChanged<WifiSetupStage> stage;

  @override
  bool get demo => false;
  @override
  WifiSetup get wifiSetup => this;

  @override
  Future<dynamic> invokePlatform(
    String method,
    Map<String, Object> args,
  ) async {
    expect(method, 'login');
    return true;
  }

  @override
  Future<String> run(
    String sn, {
    String? ssid,
    String? password,
    required void Function(String) report,
    ValueChanged<WifiSetupStage>? onStage,
  }) {
    expect(sn, _device.sn);
    expect(ssid, isNull);
    expect(password, isNull);
    stage = onStage!;
    stage(WifiSetupStage.connectingBluetooth);
    report(_progress);
    return response.future;
  }

  @override
  void cancel() {}
}

void main() {
  for (final size in [
    const Size(802, 360),
    const Size(640, 320),
    const Size(390, 780),
    const Size(1200, 800),
  ]) {
    testWidgets('配网检查状态完整显示在操作按钮上方 $size', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      final phone = _Phone();
      await phone.login("local", "");
      await t.pumpWidget(
        MaterialApp(
          theme: consoleTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showProvisioning(context, phone, _device),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('打开'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 240));
      expect(find.byType(TextField), findsNWidgets(2));
      final button = find.text('检查连接');
      void checkVisible(String text) {
        final rect = t.getRect(find.text(text));
        final scrollArea = t.getRect(find.byType(SingleChildScrollView).first);
        expect(rect.bottom, lessThanOrEqualTo(scrollArea.bottom + 0.01));
        expect(rect.top, greaterThanOrEqualTo(scrollArea.top - 0.01));
        expect(rect.bottom, lessThan(t.getRect(button).top));
        expect(t.takeException(), isNull);
      }

      checkVisible(_progress);
      checkVisible('蓝牙');
      checkVisible('Wi-Fi');
      checkVisible('连接中');
      checkVisible('待检测');
      phone.stage(WifiSetupStage.readingWifi);
      await t.pump();
      checkVisible('已连接');
      checkVisible('检测中');
      phone.stage(WifiSetupStage.wifiDisconnected);
      phone.response.complete(_done);
      await t.pumpAndSettle();
      checkVisible('已连接');
      checkVisible('未连接');
      expect(
        find.textContaining(RegExp(r'^上次检测 \d\d:\d\d:\d\d$')),
        findsOneWidget,
      );
      expect(find.textContaining('开放网络'), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
      expect(find.textContaining('请先停稳设备'), findsNothing);
      expect(find.textContaining('蓝牙仅在操作时连接'), findsNothing);
      expect(find.text(_done), findsNothing);
      if (size.height == 360) {
        expect(t.getTopLeft(find.text('蓝牙配网')).dy, greaterThan(0));
        final fields = find.byType(TextField);
        expect(t.getTopLeft(fields.first).dy, t.getTopLeft(fields.last).dy);
      }
    });
  }
}
