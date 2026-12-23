import 'dart:async';

import 'package:d1_partner/src/official/login_view.dart';
import 'package:d1_partner/src/robot.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Mac extends RobotSdk {
  @override
  bool get isDesktop => true;
  @override
  bool get canRememberLogin => true;
  @override
  bool get demo => false;
  String? saved;
  Completer<String?>? pending;
  final attempts = <Map<String, Object>>[];
  String? fail;
  bool saveOk = true;
  String? transport;
  @override
  Future<dynamic> invokePlatform(
    String method,
    Map<String, Object> args,
  ) async {
    if (method == fail)
      throw PlatformException(code: 'TEST', message: 'private-detail');
    switch (method) {
      case 'offlineLogin':
        return true;
      case 'readPreferences':
        expect(args['key'], 'transport');
        return transport;
      case 'rememberedAccount':
        return pending == null ? saved : pending!.future;
      case 'forgetLogin':
        saved = null;
      case 'login':
        attempts.add(args);
        if (fail == 'badPassword') throw const RobotException('账号或密码错误');
        return saveOk;
      default:
        throw StateError('Unexpected operation');
    }
    return null;
  }
}

final account = find.byKey(const Key('login-account'));
final password = find.byKey(const Key('login-password'));
final remember = find.byKey(const Key('remember-login'));
final clear = find.byKey(const Key('clear-login'));
final submit = find.byKey(const Key('login-submit'));

void main() {
  late _Mac mac;
  late List<String> logins;
  setUp(() {
    mac = _Mac();
    logins = [];
  });
  Future<void> show(WidgetTester t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(960, 640);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => logins.isEmpty
              ? LoginView(
                  robot: mac,
                  onSignedIn: (name) => setState(() => logins.add(name)),
                )
              : const Scaffold(body: Text('已登录')),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  String text(WidgetTester t, Finder field) =>
      t.widget<TextField>(field).controller!.text;
  bool checked(WidgetTester t) => t.widget<CheckboxListTile>(remember).value!;
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('云账号登录不会套用旧版本的局域网授权', (t) async {
    mac.transport = 'lan';
    await show(t);
    await t.enterText(account, 'sample');
    await t.enterText(password, 'demo');
    await tap(t, submit);
    expect(logins, ['sample']);
    expect(mac.lanOnly, isFalse);
  });
  testWidgets('桌面登录只提供账号入口，不主动连接离线上装', (t) async {
    await show(t);
    expect(find.byKey(const Key('offline-login')), findsNothing);
    expect(find.text('连接离线上装'), findsNothing);
    expect(submit, findsOneWidget);
    expect(logins, isEmpty);
    expect(mac.attempts, isEmpty);
    expect(mac.lanOnly, isFalse);
  });

  testWidgets('首次登录需勾选，提交保留密码空格并清空输入框', (t) async {
    await show(t);
    expect(checked(t), isFalse);
    expect(clear, findsNothing);
    await t.enterText(account, ' sample ');
    await t.enterText(password, ' demo ');
    await tap(t, remember);
    await tap(t, submit);
    expect(mac.attempts.single['password'], ' demo ');
    expect(mac.attempts.single['remember'], true);
    expect(logins, ['sample']);
    expect(password, findsNothing);
  });

  testWidgets('自动恢复账号但不自动提交，已存密码不会进入文本框或显示明文', (t) async {
    mac.saved = 'sample';
    await show(t);
    expect(checked(t), isTrue);
    expect(text(t, account), 'sample');
    expect(text(t, password), isEmpty);
    expect(find.byTooltip('显示密码'), findsNothing);
    expect(find.text('已保存'), findsOneWidget);
    expect(mac.attempts, isEmpty);
    await tap(t, submit);
    expect(logins, ['sample']);
    expect(mac.attempts.single.containsKey('password'), isFalse);
    expect(mac.attempts.single['remember'], true);
  });

  testWidgets('切换账号时停用旧密码，手动登录不会覆盖旧账号', (t) async {
    mac.saved = 'sample';
    await show(t);
    await t.enterText(account, 'other');
    await t.pump();
    expect(checked(t), isFalse);
    await tap(t, submit);
    expect(mac.attempts, isEmpty);
    await t.enterText(password, 'another');
    await tap(t, submit);
    expect(logins, ['other']);
    expect(mac.attempts.single.containsKey('remember'), isFalse);
    expect(mac.saved, 'sample');
  });

  testWidgets('已存密码失效后需重新输入，验证成功后可以更新', (t) async {
    mac.saved = 'sample';
    mac.fail = 'badPassword';
    await show(t);
    await tap(t, submit);
    expect(find.text('账号或密码错误'), findsOneWidget);
    expect(find.text('已保存'), findsNothing);
    expect(logins, isEmpty);
    mac.fail = null;
    await t.enterText(password, 'replacement');
    await tap(t, submit);
    expect(mac.attempts.last['password'], 'replacement');
    expect(mac.attempts.last['remember'], true);
  });

  for (final uncheck in [true, false]) {
    testWidgets('取消勾选或清除记录立即删除，清除失败不会误报成功 $uncheck', (t) async {
      mac.saved = 'sample';
      mac.fail = 'forgetLogin';
      await show(t);
      await tap(t, uncheck ? remember : clear);
      expect(find.textContaining('未能清除'), findsOneWidget);
      expect(find.textContaining('private-detail'), findsNothing);
      expect(checked(t), isTrue);
      mac.fail = null;
      await tap(t, uncheck ? remember : clear);
      expect(checked(t), isFalse);
      expect(text(t, account), uncheck ? 'sample' : '');
      expect(clear, findsNothing);
      expect(mac.saved, isNull);
      expect(mac.attempts, isEmpty);
    });
  }

  testWidgets('迟到的钥匙串回读不能覆盖已经输入的内容', (t) async {
    mac.pending = Completer<String?>();
    await show(t);
    await t.enterText(account, 'new');
    await t.enterText(password, 'typed');
    mac.pending!.complete('different');
    await t.pumpAndSettle();
    expect(text(t, account), 'new');
    expect(text(t, password), 'typed');
    expect(checked(t), isFalse);
  });

  testWidgets('钥匙串读写失败仍可登录并提示保存失败', (t) async {
    mac.fail = 'rememberedAccount';
    mac.saveOk = false;
    await show(t);
    expect(find.textContaining('无法读取本机钥匙串'), findsOneWidget);
    await t.enterText(account, 'sample');
    await t.enterText(password, 'manual');
    await tap(t, remember);
    await tap(t, submit);
    expect(logins, ['sample']);
    expect(find.textContaining('未能将账号和密码保存'), findsOneWidget);
    expect(find.textContaining('private-detail'), findsNothing);
  });
}
