import 'dart:async';

import 'package:d1_partner/src/official/login_view.dart';
import 'package:d1_partner/src/official/patrol_dog_render.dart';
import 'package:d1_partner/src/robot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _account = find.byKey(const Key('login-account'));
final _password = find.byKey(const Key('login-password'));
final _submit = find.byKey(const Key('login-submit'));

// 使用内存替身，账号表单和演示两种流程都不会调用网络或原生插件。
class _TestRobot extends RobotSdk {
  _TestRobot({this.demo = false});

  @override
  final bool demo;
  int calls = 0;
  Object? failure;
  Completer<void>? delay;

  @override
  Future<void> login(String account, String password) async {
    calls++;
    expect(account, demo ? 'demo' : 'tester');
    expect(password, demo ? '' : ' sample ');
    if (failure != null) throw failure!;
    await delay?.future;
  }
}

Future<void> _show(WidgetTester tester, _TestRobot robot, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  String? account;
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.light(),
      home: StatefulBuilder(
        builder: (_, setState) => account == null
            ? LoginView(
                robot: robot,
                onSignedIn: (name) => setState(() => account = name),
              )
            : Scaffold(body: Text('已登录 $account')),
      ),
    ),
  );
}

void main() {
  for (final (size, layout) in [
    (const Size(390, 844), 'mobile'),
    (const Size(844, 390), 'landscape'),
    (const Size(1280, 800), 'tablet'),
  ]) {
    testWidgets('离线演示保留表单外观且不接受输入 $layout', (tester) async {
      final robot = _TestRobot(demo: true);
      await _show(tester, robot, size);
      expect(find.byKey(Key('login-layout-$layout')), findsOneWidget);
      expect(find.text('具安远控'), findsOneWidget);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        const Color(0xff111113),
      );
      final product = find.byType(PatrolDogRender);
      expect(product, findsOneWidget);
      final renderBox = tester.getRect(product);
      final button = tester.getRect(_submit);
      if (layout == 'mobile') {
        expect(renderBox.bottom, lessThan(button.top));
      } else {
        expect(renderBox.right, lessThan(button.left));
      }
      expect(find.text('离线演示'), findsOneWidget);
      expect(find.text('演示账号'), findsOneWidget);
      expect(find.text('无需密码'), findsOneWidget);
      expect(find.byType(EditableText), findsNothing);
      await tester.tap(find.text('体验演示'));
      await tester.pumpAndSettle();
      expect(find.text('已登录 demo'), findsOneWidget);
      expect(robot.calls, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('手机竖屏键盘弹出时隐藏产品图，保留输入内容', (tester) async {
    await _show(tester, _TestRobot(), const Size(360, 720));
    await tester.enterText(_account, 'tester');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(find.byType(PatrolDogRender), findsNothing);
    expect(tester.widget<TextField>(_account).controller!.text, 'tester');
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.byType(PatrolDogRender), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('平板键盘弹出后保持焦点，回车提交，等待期间禁止重复请求', (tester) async {
    final robot = _TestRobot()..delay = Completer<void>();
    await _show(tester, robot, const Size(1280, 800));
    expect(find.text('账号登录'), findsOneWidget);
    await tester.enterText(_account, ' tester ');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    final editable = find.descendant(
      of: _password,
      matching: find.byType(EditableText),
    );
    final focus = tester.widget<EditableText>(editable).focusNode;
    expect(focus.hasFocus, isTrue);
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('login-layout-tablet')), findsOneWidget);
    expect(tester.widget<EditableText>(editable).focusNode, same(focus));
    expect(focus.hasFocus, isTrue);
    await tester.enterText(_password, ' sample ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(tester.widget<TextField>(_password).controller!.text, isEmpty);
    expect(tester.widget<ElevatedButton>(_submit).onPressed, isNull);
    expect(find.text('正在连接...'), findsOneWidget);
    expect(robot.calls, 1);
    robot.delay!.complete();
    await tester.pumpAndSettle();
    expect(find.text('已登录 tester'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('校验空表单、显示和隐藏密码、登录失败时清空密码且不暴露异常详情', (tester) async {
    final robot = _TestRobot()..failure = const RobotException('账号或密码错误');
    await _show(tester, robot, const Size(390, 844));
    await tester.tap(_submit);
    await tester.pumpAndSettle();
    expect(find.text('请输入账号和密码'), findsOneWidget);
    expect(robot.calls, 0);
    await tester.enterText(_account, 'tester');
    await tester.enterText(_password, ' sample ');
    expect(tester.widget<TextField>(_password).obscureText, isTrue);
    await tester.tap(find.byTooltip('显示密码'));
    await tester.pump();
    expect(tester.widget<TextField>(_password).obscureText, isFalse);
    await tester.tap(_submit);
    await tester.pumpAndSettle();
    expect(find.text('账号或密码错误'), findsOneWidget);
    expect(tester.widget<TextField>(_password).controller!.text, isEmpty);
    expect(tester.widget<TextField>(_password).obscureText, isTrue);
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_account).controller!.text, 'tester');
    robot.failure = const RobotException('内部错误详情');
    await tester.enterText(_password, ' sample ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('登录失败，请重试'), findsOneWidget);
    expect(find.textContaining('内部错误详情'), findsNothing);
    expect(robot.calls, 2);
    expect(tester.takeException(), isNull);
  });
}
