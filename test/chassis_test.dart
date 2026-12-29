import 'package:d1_partner/src/robot.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _sn = 'DEMODEVICE001';
const _go2 = {
  'driver': 'unitree_go2',
  'model': 'Go2',
  'state': 'ready',
  'hardwareSn': 'G02',
  'generation': 'A',
  'actions': ['joystick', 'lie', 'stand', 'stay'],
};

RobotDevice _device(
  Object? chassis, {
  String model = 'D1',
  bool control = true,
}) => RobotDevice(
  sn: _sn,
  name: '巡检',
  online: true,
  model: model,
  capabilities: {'control': control, 'chassis': chassis},
);

class _ChannelRobot extends RobotSdk {
  @override
  bool get demo => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('163 产品跟随机身 SN，板号、别名、缺失编号与协议不是品牌依据', () {
    RobotDevice connected(String host, String serial, {String model = 'XG'}) =>
        RobotDevice(
          sn: host,
          name: '智身',
          online: true,
          dog: true,
          capabilities: {
            'control': true,
            'chassis': {
              'driver': 'genisom_sdk',
              'generation': 'current',
              'hardwareSn': serial,
              'model': model,
              'state': 'ready',
              'actions': ['joystick', 'stop', 'stand'],
            },
          },
        );
    final agi = connected('01A015DEMO00001', '02A015DEMO00001');
    final zs = connected(agi.sn, '01A015DEMO00002');
    expect(agi.chassisLabel, '智元 D1');
    expect(agi.dogSummary, '智元 D1 在线');
    expect(zs.chassisLabel, '智身 ZSL-1');
    expect(agi.sameAttachment(zs), isFalse);
    expect(connected('other', agi.chassis!.hardwareSn).dogModel, agi.dogModel);
    for (final sn in [
      '',
      '02A015',
      '02A0151234567890',
      '02A015invalid!!',
      '03A015DEMO00001',
    ]) {
      final d = connected(agi.sn, sn);
      expect(d.dogModel, '智元/智身 XG');
      expect(d.canTakeControl, isTrue);
      expect(d.chassis!.allows('stand'), isTrue);
      expect(d.chassis!.allows('lie'), isFalse);
    }
    for (final model in ['XGW', 'XGWHSPD']) {
      expect(
        connected('b', agi.chassis!.hardwareSn, model: model).dogModel,
        '智元/智身 $model',
      );
    }
    final unknown = connected('a', '03A015DEMO00001');
    final key = unknown.chassis!.bodyIdentity!.key;
    final products = {key: BodyProduct.d1};
    final named = unknown.withAlias('a', products: products);
    expect(named.dogModel, '智元 D1');
    expect(named.sameConsole(unknown), isTrue);
    expect(named.capabilities, same(unknown.capabilities));
    expect(named.chassis!.model, 'XG');
    expect(named.withAlias('b', products: {}).dogModel, '智元/智身 XG');
    expect(zs.withAlias('a', products: products).dogModel, '智身 ZSL-1');
    expect(
      RobotChassis.read(
        zs.capabilities,
        preference: named.bodyPreference,
      )!.label,
      '智身 ZSL-1',
    );
    expect(
      connected('a', agi.chassis!.hardwareSn, model: 'invalid').canTakeControl,
      isFalse,
    );
  });
  test('Go2 待接管时沿用上装关联，机身在线不代表拥有控制权', () async {
    final standby = _device({
      ..._go2,
      'state': 'waiting',
      'boardBound': true,
      'needsKey': false,
      'actions': <String>[],
    });
    expect(standby.dogSummary, '宇树 Go2 在线');
    expect(standby.dogStatus, '已连接');
    expect(standby.dogConnected, isFalse);
    expect(standby.chassis!.allows('joystick'), isFalse);
    expect(await _ChannelRobot().hasChassisAccess(standby), isTrue);
    for (final change in [
      {'needsKey': true},
      {'generation': ''},
      {'state': 'offline'},
      {'boardBound': false},
    ]) {
      final raw = standby.capabilities['chassis'] as Map;
      expect(_device({...raw, ...change}).boardBoundGo2, isFalse);
    }
  });
  test('上装在线和狗连接独立，登记型号及上次机型均不能授权运动', () {
    const bare = RobotDevice(sn: _sn, name: '上装', online: true);
    expect(bare.boardOnline, isTrue);
    expect(bare.dogModel, isNull);
    expect(bare.dogSummary, '离线中');
    expect(bare.canTakeControl, isFalse);
    final previous = bare.withAlias('巡检', lastModel: '宇树 Go2');
    expect(previous.dogSummary, '离线中');
    expect(previous.canTakeControl, isFalse);
    expect(previous.chassis, isNull);
    expect(previous.canManageGo2, isFalse);
    const down = RobotDevice(
      sn: _sn,
      name: '上装',
      dog: true,
      capabilities: {'chassis': _go2},
    );
    expect(down.boardStatus, '上装离线');
    expect(down.dogStatus, '状态未知');
    expect(down.dogModel, isNull);
    expect(down.canTakeControl, isFalse);
    final stale = _device(_go2);
    expect(stale.dogConnected, isFalse);
    expect(stale.canTakeControl, isFalse);
    final waiting = _device({..._go2, 'state': 'waiting', 'needsKey': true});
    expect(waiting.dogSummary, '离线中');
    expect(waiting.canTakeControl, isTrue);
    expect(waiting.dogConnected, isFalse);
    expect(waiting.chassis!.allows('joystick'), isFalse);
  });

  test('监看与设备资料共用具体型号，离线、旧机型和注册信息不能替代当前反馈', () {
    for (final (driver, model, variant, name) in [
      ('genisom_sdk', 'XG', '', '智元/智身 XG 在线'),
      ('genisom_sdk', 'XGW', '', '智元/智身 XGW 在线'),
      ('genisom_sdk', 'XGWHSPD', '', '智元/智身 XGWHSPD 在线'),
      ('unitree_go2', 'Go2', '', '宇树 Go2 在线'),
      ('dobot_x1', 'miniQuad', 'legged', 'X1 点足 在线 · 只读'),
      ('dobot_x1', 'miniQuadW', 'wheeled', 'X1 轮足 在线 · 只读'),
    ]) {
      RobotDevice sample({
        bool online = true,
        bool dog = true,
        String state = 'ready',
      }) => RobotDevice(
        sn: _sn,
        name: 'D1',
        online: online,
        dog: dog,
        previousDogModel: '旧机身',
        capabilities: {
          'chassis': {
            'driver': driver,
            'model': model,
            'variant': variant,
            'generation': '1',
            'state': state,
          },
        },
      );
      expect(sample().dogSummary, name);
      expect(sample(online: false).dogSummary, '离线中');
      expect(sample(dog: false).dogSummary, '离线中');
      expect(sample(state: 'offline').dogSummary, '离线中');
      expect(sample(state: 'unknown').dogSummary, '离线中');
    }
    const legacy = RobotDevice(
      sn: _sn,
      name: '宇树 Go2',
      online: true,
      dog: true,
    );
    expect(legacy.dogSummary, '机器狗在线');
    const busy = RobotDevice(
      sn: _sn,
      name: '',
      online: true,
      capabilities: {'chassis': _go2, 'control': false, 'bodyPresent': true},
    );
    expect(busy.dogSummary, '宇树 Go2 在线');
    expect(busy.canTakeControl, isFalse);
    const linked = RobotDevice(
      sn: _sn,
      name: '',
      online: true,
      dog: true,
      capabilities: {
        'chassis': {..._go2, 'needsKey': true},
      },
    );
    expect(linked.dogSummary, '宇树 Go2 在线');
    expect(linked.canTakeControl, isFalse);
    expect(linked.activeGo2Peer, isTrue);
    expect(_device({..._go2, 'state': 'waiting'}).activeGo2Peer, isFalse);
    expect(busy.activeGo2Peer, isFalse);
    expect(legacy.activeGo2Peer, isFalse);
  });

  test('登记型号与底盘独立，兼容旧 D1 和归一化后的旧 Go2', () {
    const legacy = RobotDevice(sn: _sn, name: '旧版上装');
    expect(legacy.supportsControl, isTrue);
    expect(legacy.chassis, isNull);
    expect(legacy.chassisLabel, '具安1号');
    expect(legacy.model, 'D1');
    final other = _device(null, model: 'M1');
    expect(other.boardModelLabel, 'M1');
    expect(other.supportsControl, isFalse);
    final older = _device({..._go2, 'generation': ''});
    expect(older.supportsControl, isTrue);
    expect(older.sameAttachment(legacy), isFalse);
    expect(legacy.sameAttachment(older), isFalse);
    for (final (driver, model, variant, label) in [
      ('genisom_sdk', 'XG', '', '智元/智身 XG'),
      ('genisom_sdk', 'XGW', '', '智元/智身 XGW'),
      ('genisom_sdk', 'XGWHSPD', '', '智元/智身 XGWHSPD'),
      ('dobot_x1', 'miniQuad', 'legged', 'X1 点足'),
      ('dobot_x1', 'miniQuadW', 'wheeled', 'X1 轮足'),
      ('unitree_go2', 'Go2', '', '宇树 Go2'),
    ]) {
      final d = _device({
        'driver': driver,
        'model': model,
        'variant': variant,
        'generation': '1',
        'state': 'ready',
        if (driver == 'dobot_x1') 'transport': 'http',
        'actions': ['joystick', 'lie', 'stop', 'emergency'],
      }).withAlias('别名');
      expect(d.model, 'D1');
      expect(d.boardModelLabel, '具安1号');
      expect(d.chassisLabel, label);
      expect(d.supportsControl, isTrue);
      expect(d.chassis!.allows('joystick'), isTrue);
      expect(d.chassis!.allows('stand'), isFalse);
    }
  });

  test('X1 在线与动作授权独立，只读、空能力、缺少停车、非法协议和锁机均不可接管', () {
    for (final (model, variant) in [
      ('miniQuad', 'legged'),
      ('miniQuadW', 'wheeled'),
    ]) {
      final base = {
        'driver': 'dobot_x1',
        'model': model,
        'variant': variant,
        'generation': 'x1',
        'transport': 'http',
        'state': 'ready',
        'readOnly': false,
        'actions': [
          'joystick',
          'stop',
          'emergency',
          'stand',
          'lie',
          'move',
          'lowSpeed',
          'stay',
          'dance',
        ],
      };
      RobotDevice device(Map overrides) => RobotDevice(
        sn: _sn,
        name: model,
        online: true,
        dog: true,
        capabilities: {
          'control': true,
          'chassis': {...base, ...overrides},
        },
      );
      final valid = device({});
      expect(valid.canTakeControl, isTrue);
      expect(valid.chassis!.actions, {
        'joystick',
        'stop',
        'emergency',
        'stand',
        'lie',
        'move',
        'lowSpeed',
      });
      for (final change in [
        {'readOnly': true},
        {'locked': true},
        {'occupied': true},
        {'actions': []},
        {'transport': 'grpc'},
        {'readOnly': 'false'},
        {
          'actions': ['stand'],
        },
        {
          'actions': ['joystick', 'emergency'],
        },
        {
          'actions': ['joystick', 'stop'],
        },
      ]) {
        final d = device(change);
        expect(d.canOpenConsole, isFalse, reason: '$change');
        expect(d.bodyOnline, isTrue);
        expect(d.dogSummary, contains('只读'));
        expect(d.chassis!.allows('stand'), isFalse);
        expect(d.supportsMaintenance, isTrue);
      }
    }
  });

  test('未知、缺失代际、离线和矛盾的数据均不得回退旧机型，维护权限保持独立', () {
    for (final malformed in [
      null,
      false,
      <String, dynamic>{},
      {..._go2, 'driver': 'unknown'},
      {..._go2, 'model': 'XG'},
      {..._go2, 'generation': null},
      {..._go2, 'state': 'offline'},
      {..._go2, 'state': 'unknown'},
      {
        ..._go2,
        'driver': 'dobot_x1',
        'model': 'miniQuadW',
        'variant': 'legged',
      },
      {..._go2, 'driver': 'genisom_sdk', 'model': 'XG', 'generation': ''},
    ]) {
      final d = _device(malformed);
      expect(d.supportsControl, isFalse, reason: '$malformed');
      expect(d.supportsMaintenance, isTrue);
      expect(d.chassis!.allows('lie'), isFalse);
    }
    for (final d in [
      _device(_go2, model: 'Go2'),
      _device(_go2, control: false),
    ]) {
      expect(d.supportsControl, isFalse);
      expect(d.supportsMaintenance, isFalse);
      expect(d.canManageGo2, isFalse);
    }
    expect(
      _device(_go2).sameAttachment(_device({..._go2, 'hardwareSn': 'G03'})),
      isFalse,
    );
  });

  test('Go2 原生关联只传上装编号，需要授权时必须匹配机身，未就绪禁用动作', () async {
    const channel = MethodChannel('com.qyrobot.sdk/v1');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    String linkedSn = '';
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'login') return null;
      calls.add(call.method);
      expect(call.arguments, {'sn': _sn});
      return {'linked': linkedSn.isNotEmpty, 'hardwareSn': linkedSn};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final robot = _ChannelRobot();
    await expectLater(robot.go2Authorize(_sn), throwsA(isA<RobotException>()));
    await robot.login('demo', '');
    final pending = _device({..._go2, 'state': 'waiting', 'needsKey': true});
    expect(pending.supportsControl, isTrue);
    expect(pending.chassis!.allows('joystick'), isFalse);
    expect(await robot.hasChassisAccess(pending), isFalse);
    linkedSn = 'G03';
    expect(await robot.hasChassisAccess(pending), isFalse);
    linkedSn = 'G02';
    expect((await robot.go2Authorize(_sn)).matches(pending.chassis!), isTrue);
    expect(await robot.hasChassisAccess(pending), isTrue);
    expect(await robot.hasChassisAccess(_device(_go2)), isTrue);
    expect(calls, ['go2Status', 'go2Status', 'go2Authorize', 'go2Status']);
  });
}
