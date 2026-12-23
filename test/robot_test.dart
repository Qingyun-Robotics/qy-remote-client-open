import 'dart:async';

import 'package:d1_partner/src/robot.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// 走原生接口分支，所有调用均由测试进程拦截，无需 Android 设备或网络。
class _ChannelRobot extends RobotSdk {
  @override
  bool get demo => false;
}

class _NetworkRobot extends _ChannelRobot {
  @override
  bool get networkAdmin => true;
}

class _AdminRobot extends _NetworkRobot {
  @override
  bool get deviceAdmin => true;
  @override
  bool get otaAdmin => true;
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('com.qyrobot.sdk/v1');
  final expired = throwsA(
    isA<RobotException>().having((e) => e.expired, 'expired', isTrue),
  );
  late _ChannelRobot robot;
  late List<MethodCall> calls;
  late Map<String, Object?> replies;
  Iterable<String> methods() => calls.map((call) => call.method);

  setUp(() {
    robot = _ChannelRobot();
    calls = [];
    replies = {'devices': []};
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      final result = replies[call.method];
      if (result is PlatformException) throw result;
      return result;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('恢复登录只传服务地址和当前维护权限，成功后开放账号接口', () async {
    robot = _AdminRobot();
    replies['restoreLogin'] = ' operator ';
    expect(await robot.restoreLogin(), 'operator');
    expect(calls.single.arguments, {
      'endpoint': const String.fromEnvironment('QY_SERVER'),
      'deviceAdmin': true,
      'networkAdmin': true,
      'otaAdmin': true,
    });
    expect(await robot.devices(), isEmpty);
    expect(methods(), ['restoreLogin', 'devices']);
  });

  test('没有保存会话和失效会话均禁止请求设备，临时错误可以重试', () async {
    expect(await robot.restoreLogin(), isNull);
    expect(calls.single.arguments, {
      'endpoint': const String.fromEnvironment('QY_SERVER'),
    });
    await expectLater(robot.devices(), expired);
    replies['restoreLogin'] = PlatformException(code: 'EXPIRED');
    await expectLater(robot.restoreLogin(), expired);
    replies['restoreLogin'] = PlatformException(code: 'FAILED');
    await expectLater(robot.restoreLogin(), throwsA(isA<RobotException>()));
    await expectLater(robot.devices(), expired);
    replies['restoreLogin'] = 'operator';
    expect(await robot.restoreLogin(), 'operator');
    expect(await robot.devices(), isEmpty);
    expect(methods(), [...List.filled(4, 'restoreLogin'), 'devices']);
  });

  test('并发恢复只调用一次，迟到的响应无法恢复已注销的账号', () async {
    final delayed = Completer<String>();
    replies['restoreLogin'] = delayed.future;
    final first = robot.restoreLogin();
    final second = robot.restoreLogin();
    await robot.logout();
    delayed.complete('operator');
    expect(await first, isNull);
    expect(await second, isNull);
    await expectLater(robot.devices(), expired);
    expect(methods(), ['restoreLogin', 'logout']);
  });

  test('恢复时旧请求迟到的失效通知不能覆盖新的手动登录', () async {
    final delayed = Completer<String>();
    replies['restoreLogin'] = delayed.future;
    final first = robot.restoreLogin();
    await robot.login('operator', 'sample');
    delayed.completeError(PlatformException(code: 'EXPIRED'));
    expect(await first, isNull);
    expect(await robot.devices(), isEmpty);
    expect(methods(), ['restoreLogin', 'login', 'devices']);
  });

  test('版本自检无需登录，未安装插件时给出中文提示', () async {
    replies['version'] = 'test-1.0';
    expect(await robot.version(), 'test-1.0');
    expect(methods(), ['version']);
    messenger.setMockMethodCallHandler(channel, null);
    await expectLater(
      robot.version(),
      throwsA(
        isA<RobotException>().having(
          (e) => e.message,
          'message',
          contains('注册机器人 SDK'),
        ),
      ),
    );
  });

  test('登录只去掉账号首尾空格，设备解析兼容整数电量及缺省字段', () async {
    replies['devices'] = [
      {
        'sn': 'TEST-01',
        'name': '一号',
        'remark': '东门',
        'enabled': true,
        'online': true,
        'dog': true,
        'power': 87,
      },
      {'sn': 'TEST-02', 'name': '二号'},
    ];
    await expectLater(robot.devices(), expired);
    expect(calls, isEmpty);
    await robot.login('  user  ', ' sample ');
    final devices = await robot.devices();
    expect(methods(), ['login', 'devices']);
    expect(calls.first.arguments, {
      'endpoint': const String.fromEnvironment('QY_SERVER'),
      'account': 'user',
      'password': ' sample ',
    });
    final first = devices.first;
    expect([first.sn, first.name, first.remark], ['TEST-01', '一号', '东门']);
    expect(first.enabled && first.online && first.dog, isTrue);
    expect(first.power, 87.0);
    expect(devices.last.remark, isEmpty);
    expect(devices.last.power, isNull);
    expect(
      devices.last.enabled || devices.last.online || devices.last.dog,
      isFalse,
    );
  });

  test('普通业务错误允许重试，登录过期后阻止再次请求，直到重新登录', () async {
    await robot.login('user', 'sample');
    replies['devices'] = PlatformException(code: 'FAILED', message: '加载失败');
    await expectLater(
      robot.devices(),
      throwsA(
        isA<RobotException>()
            .having((e) => e.expired, 'expired', isFalse)
            .having((e) => e.toString(), 'message', '加载失败'),
      ),
    );
    replies['devices'] = PlatformException(code: 'EXPIRED', message: '登录过期');
    await expectLater(robot.devices(), expired);
    await expectLater(robot.devices(), expired);
    expect(methods(), ['login', 'devices', 'devices']);
    replies['devices'] = [];
    await robot.login('user', 'sample');
    expect(await robot.devices(), isEmpty);
  });

  test('运动分量包含边界值时按底盘四轴转发', () async {
    const drive = [1.0, -1.0, 0.0, 0.25];
    await robot.move(drive);
    await robot.stop();
    expect(methods(), ['move', 'stop']);
    expect(calls[0].arguments, {'axes': drive, 'videoEpoch': 0});
  });

  test('只用控制页已接收的画面序号发令，读取到迟到状态不会自动改变序号', () async {
    const drive = [0.0, .25, 0.0, 0.0];
    robot.controlVideoEpoch = 8;
    replies['status'] = {'ready': true, 'video': true, 'videoEpoch': 9};
    await robot.status();
    await robot.move(drive);
    await robot.action('stand');
    await robot.mic(true);
    await robot.mic(false);
    await robot.stop();
    await robot.emergency();
    await robot.leave();
    expect(calls[1].arguments, {'axes': drive, 'videoEpoch': 8});
    expect(calls[2].arguments, {'name': 'stand', 'value': '', 'videoEpoch': 8});
    expect(calls[3].arguments, {'enabled': true, 'videoEpoch': 8});
    expect(calls[4].arguments, {'enabled': false});
    expect(calls[5].arguments, isEmpty);
    expect(calls[6].arguments, isEmpty);
    expect(robot.controlVideoEpoch, 0);
  });

  test('无效分量先等待停止完成，再报告异常，禁止转发运动', () async {
    final stopped = Completer<void>();
    replies['stop'] = stopped.future;
    final invalid = throwsA(
      isA<RobotException>().having((e) => e.message, 'message', contains('分量')),
    );
    var finished = false;
    final result = expectLater(
      robot.move([0, 0, 0]),
      invalid,
    ).then((_) => finished = true);
    await Future<void>.delayed(Duration.zero);
    expect(methods(), ['stop']);
    expect(finished, isFalse);
    stopped.complete();
    await result;
    await expectLater(robot.move([double.nan, 0, 0, 0]), invalid);
    await expectLater(robot.move([0, 0, -1.01, 0]), invalid);
    await expectLater(robot.move([0, 0, 0, double.infinity]), invalid);
    await expectLater(robot.move([0, 0, 0, 0, 0]), invalid);
    expect(methods(), List.filled(5, 'stop'));
  });

  test('监看、控制、急停、离开会话与退出账号分别调用对应接口', () async {
    replies['status'] = {'ready': true, 'video': true};
    await robot.login('user', 'sample');
    await robot.stopMonitors();
    expect(await robot.status(), replies['status']);
    await robot.mic(true);
    await robot.action('speak', '测试播报');
    await robot.mic(false);
    await robot.emergency();
    await robot.leave();
    expect(await robot.devices(), isEmpty);
    await robot.logout();
    await expectLater(robot.devices(), expired);
    expect(methods(), [
      'login',
      'stopMonitors',
      'status',
      'mic',
      'action',
      'mic',
      'emergency',
      'leave',
      'devices',
      'logout',
    ]);
    expect(calls[3].arguments, {'enabled': true, 'videoEpoch': 0});
    expect(calls[4].arguments, {
      'name': 'speak',
      'value': '测试播报',
      'videoEpoch': 0,
    });
    expect(calls[5].arguments, {'enabled': false});
  });

  test('普通构建不发送设备维护、升级或网络切换请求', () async {
    await robot.login('user', 'sample');
    const sn = 'D1TEST000000001';
    for (final action in [
      () => robot.updateDevice(sn, name: '巡检', confirmed: true),
      () => robot.startOta(sn, '1', confirmed: true),
      () => robot.switchNetwork(wifi: false, confirmed: true),
      () => robot.provisionWifi(sn, write: true),
    ]) {
      await expectLater(
        action(),
        throwsA(
          isA<RobotException>().having(
            (e) => e.message,
            'message',
            contains('未启用'),
          ),
        ),
      );
    }
    expect(methods(), ['login']);
  });

  test('灯态只采纳完整回读，失效或未知动作不下发', () async {
    await robot.login('user', 'sample');
    replies['lightStatus'] = {'near': true, 'warn': false};
    await expectLater(robot.lightStatus(), throwsA(isA<RobotException>()));
    await expectLater(
      robot.setLight('unknown'),
      throwsA(isA<RobotException>()),
    );
    replies['lightSet'] = {'near': false, 'far': false, 'warn': false};
    final state = await robot.setLight('allOff');
    expect(state.far || state.near || state.warn, isFalse);
    expect(methods(), ['login', 'lightStatus', 'lightSet']);
    expect(calls.last.arguments, {'name': 'allOff'});
  });

  test('仅打开网络维护项，确认后切换，配网不经过 Flutter 传输密码', () async {
    robot = _NetworkRobot();
    await robot.login('user', 'sample');
    expect(calls.single.arguments['networkAdmin'], true);
    expect(calls.single.arguments['deviceAdmin'], isNull);
    replies['networkStatus'] = {
      'network': 'wifi',
      'ready': true,
      'wifi': true,
      'cellular': true,
    };
    expect((await robot.networkStatus()).label, 'Wi-Fi');
    await expectLater(
      robot.switchNetwork(wifi: false, confirmed: false),
      throwsA(isA<RobotException>()),
    );
    replies['networkSwitch'] = {
      'network': 'cellular',
      'wifi': false,
      'cellular': true,
      'ready': true,
    };
    expect(
      (await robot.switchNetwork(wifi: false, confirmed: true)).wifi,
      isFalse,
    );
    replies['wifiCheck'] = PlatformException(code: 'SDK', message: '请允许附近设备权限');
    const sn = 'D1TEST000000001';
    await expectLater(
      robot.provisionWifi(sn, write: false),
      throwsA(
        isA<RobotException>().having(
          (e) => e.message,
          'message',
          contains('权限'),
        ),
      ),
    );
    expect(await robot.provisionWifi(sn, write: true), isNull);
    expect(calls.last.arguments, {'sn': sn});
    await robot.cancelProvisioning();
    expect(methods(), [
      'login',
      'networkStatus',
      'networkSwitch',
      'wifiCheck',
      'wifiProvision',
      'wifiCancel',
    ]);
  });

  test('离线灯光和网络不跨账号，急停后禁止继续操作', () async {
    final sdk = RobotSdk();
    await sdk.login('a', '');
    expect((await sdk.setLight('nearOn')).near, isTrue);
    await sdk.switchNetwork(wifi: false, confirmed: true);
    await sdk.emergency();
    await expectLater(sdk.setLight('nearOff'), throwsA(isA<RobotException>()));
    await sdk.logout();
    await sdk.login('b', '');
    expect((await sdk.lightStatus()).near, isFalse);
    expect((await sdk.networkStatus()).wifi, isTrue);
  });
}
