import 'dart:async';
import 'package:d1_partner/src/official/functions_view.dart';
import 'package:d1_partner/src/robot.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Cloud extends RobotSdk {
  int changes = 0, exits = 0;
  final done = Completer<bool>();
  @override
  bool get demo => false;
  @override
  bool get isDesktop => true;
  @override
  Future<List<RobotDevice>> devices() async => [];
  @override
  Future<dynamic> invokePlatform(
    String method,
    Map<String, Object> args,
  ) async {
    if (method == 'version') return '1.3.0';
    if (method == 'logout') exits++;
    if (method == 'changePassword') {
      changes++;
      if (args['currentPassword'] == 'wrong') {
        throw PlatformException(code: 'INVALID', message: '当前密码不正确');
      }
      expect(args, {
        'currentPassword': 'first',
        'newPassword': '  fixture  ',
        'confirmed': true,
      });
      return done.future;
    }
    return null;
  }
}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  for (final size in [const Size(920, 420), const Size(390, 780)]) {
    testWidgets('account password change with retry and sign-out $size', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({});
      PackageInfo.setMockInitialValues(
        appName: 'test',
        packageName: 'test',
        version: '2.2.0',
        buildNumber: '189',
        buildSignature: '',
      );
      final client = _Cloud();
      await client.login('fixture', 'first');
      var exited = false;
      await t.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, update) => exited
                ? const Scaffold(body: Text('登录页'))
                : FunctionsView(
                    robot: client,
                    account: 'fixture',
                    onExit: () => update(() => exited = true),
                  ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, find.byIcon(Icons.settings_outlined));
      final change = find.byKey(const Key('account-change-password'));
      expect(
        t.getTopLeft(change).dy,
        lessThan(t.getTopLeft(find.text('退出登录')).dy),
      );
      await tap(t, change);
      expect(
        t
            .widgetList<EditableText>(find.byType(EditableText))
            .every((input) => input.obscureText),
        isTrue,
      );
      await tap(t, find.text('取消'));
      expect(client.changes, 0);
      await tap(t, change);
      final submit = find.text('确认修改');
      Future<void> fill(String label, String value) async {
        final field = find.byKey(ValueKey(label));
        await t.ensureVisible(field);
        await t.enterText(field, value);
        await t.pumpAndSettle();
      }

      await fill('当前密码', 'wrong');
      await fill('新密码', 'tiny');
      await fill('确认新密码', 'different');
      await tap(t, submit);
      expect(find.text('两次输入的新密码不一致'), findsOneWidget);
      expect(client.changes, 0);
      await fill('新密码', '  fixture  ');
      await fill('确认新密码', '  fixture  ');
      await tap(t, submit);
      expect(find.text('当前密码不正确'), findsOneWidget);
      expect(client.exits, 0);
      await fill('当前密码', 'first');
      await tap(t, submit);
      expect(client.changes, 2);
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, '正在修改…'))
            .onPressed,
        isNull,
      );
      client.done.complete(true);
      await t.pumpAndSettle();
      expect(client.exits, 1);
      expect(find.text('登录页'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
    });
  }
}
