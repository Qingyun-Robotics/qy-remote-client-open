part of 'robot.dart';

// Product labels are independent of the wire model, action list and lease.
// Never use a board SN, alias, cached label or generation as a product ID.
enum BodyProduct {
  d1('智元 D1'),
  zsl1('智身 ZSL-1');

  const BodyProduct(this.label);
  final String label;
}

typedef BodyPreference = ({String key, BodyProduct product});

class BodyIdentity {
  const BodyIdentity(
    this.key,
    this.product, {
    this.confirmed = false,
    this.manual = false,
  });
  final String key;
  final BodyProduct? product;
  final bool confirmed, manual;

  static final _valid = RegExp(r'^[A-Z0-9]{13,16}$');

  static BodyIdentity? identify(
    String driver,
    String model,
    String sn, {
    BodyPreference? preference,
  }) {
    if (driver != 'genisom_sdk' || model != 'XG' || !_valid.hasMatch(sn))
      return null;
    final key = sha256.convert(utf8.encode('body.v1/$sn')).toString();
    if (preference != null && preference.key == key) {
      return BodyIdentity(key, preference.product, manual: true);
    }
    final suggested = sn.length != 15
        ? null
        : switch (sn.substring(0, 6)) {
            '02A015' => BodyProduct.d1,
            '01A015' => BodyProduct.zsl1,
            _ => null,
          };
    return BodyIdentity(key, suggested);
  }
}

/// 上装登记型号与实际底盘相互独立。只有没有上报过底盘字段的旧 D1
/// 才能沿用旧版动作，未知或不完整的底盘信息一律不能解锁运动。
class RobotChassis {
  const RobotChassis._({
    required this.driver,
    required this.model,
    required this.variant,
    required this.state,
    required this.generation,
    required this.actions,
    required this.hardwareSn,
    required this.bodyIdentity,
    required this.needsKey,
    required this.go2SpeedLevels,
    required this.transport,
    required this.readOnly,
    required this.locked,
    required this.occupied,
  });

  final String driver, model, variant, state, generation, hardwareSn;
  final BodyIdentity? bodyIdentity;
  final Set<String> actions;
  final bool needsKey, go2SpeedLevels;
  final String transport;
  final bool readOnly, locked, occupied;

  static const _x1Actions = {
    'stand',
    'lie',
    'move',
    'joystick',
    'stop',
    'emergency',
    'lowSpeed',
  };

  static RobotChassis? read(Map source, {BodyPreference? preference}) {
    if (!source.containsKey('chassis')) return null;
    final raw = source['chassis'];
    final data = raw is Map ? raw : const {};
    String field(String name) => data[name] is String ? data[name].trim() : '';
    final actions = data['actions'];
    final driver = field('driver');
    final model = field('model');
    final hardwareSn = field('hardwareSn');
    final x1 = driver == 'dobot_x1';
    final generation = field('generation');
    // 旧版 Go2 经 SDK 归一化后带空字符串。新板必须带有效的标识。
    final validGeneration =
        generation.isNotEmpty ||
        (driver == 'unitree_go2' && data['generation'] == '');
    return RobotChassis._(
      driver: driver,
      model: model,
      variant: field('variant'),
      state: validGeneration ? field('state') : 'unknown',
      generation: generation,
      actions: Set.unmodifiable(
        actions is! List
            ? const <String>[]
            : x1
            ? actions.whereType<String>().where(_x1Actions.contains)
            : actions.whereType<String>(),
      ),
      hardwareSn: hardwareSn,
      bodyIdentity: BodyIdentity.identify(
        driver,
        model,
        hardwareSn,
        preference: preference,
      ),
      needsKey: data['needsKey'] == true,
      go2SpeedLevels: data['go2SpeedLevels'] == true,
      transport: x1 ? field('transport') : '',
      readOnly:
          data['readOnly'] == true ||
          x1 &&
              (actions is! List ||
                  actions.any((a) => a is! String) ||
                  const [
                    'readOnly',
                    'locked',
                    'occupied',
                    'needsKey',
                  ].any((key) => data.containsKey(key) && data[key] is! bool)),
      locked: x1 && data['locked'] == true,
      occupied: x1 && data['occupied'] == true,
    );
  }

  bool get isGo2 => driver == 'unitree_go2' && model == 'Go2';
  bool get isX1 => driver == 'dobot_x1';
  bool get monitorOnly =>
      readOnly ||
      isX1 &&
          (transport != 'http' ||
              locked ||
              occupied ||
              needsKey ||
              !actions.containsAll(const {'joystick', 'stop', 'emergency'}));
  String? get _label => switch ((driver, model, variant)) {
    ('unitree_go2', 'Go2', _) => '宇树 Go2',
    ('dobot_x1', 'miniQuad', 'legged') => 'X1 点足',
    ('dobot_x1', 'miniQuadW', 'wheeled') => 'X1 轮足',
    ('genisom_sdk', 'XG' || 'XGW' || 'XGWHSPD', _) =>
      bodyIdentity?.product?.label ?? '智元/智身 $model',
    _ => null,
  };

  // Family names on the wall are independent of the SDK action catalogue.
  String? get family => _label == null
      ? null
      : switch (driver) {
          'genisom_sdk' => bodyIdentity?.product?.label ?? '智元/智身',
          'unitree_go2' => '宇树 Go2',
          'dobot_x1' => '越疆 X1',
          _ => null,
        };

  String get label => _label ?? '未识别底盘';
  String get stateLabel => switch (state) {
    'ready' when locked => '已锁机 · 只读',
    'ready' when occupied => '已占用 · 只读',
    'ready' when monitorOnly => '只读',
    'ready' when ready => '已就绪',
    'waiting' when _label != null => needsKey ? '待授权' : '等待连接',
    'offline' => '离线',
    _ => '未识别',
  };
  bool get ready => _label != null && state == 'ready' && !needsKey;
  bool get canRequestControl =>
      !monitorOnly && (ready || (isGo2 && state == 'waiting'));
  bool allows(String name) => ready && !monitorOnly && actions.contains(name);

  bool sameAttachment(RobotChassis? other) =>
      other != null &&
      driver == other.driver &&
      model == other.model &&
      variant == other.variant &&
      transport == other.transport &&
      generation == other.generation &&
      hardwareSn == other.hardwareSn;
}

/// 授权和移除通过 SDK 自带界面完成，Flutter 只接收关联结果。
class Go2Link {
  const Go2Link({required this.linked, required this.hardwareSn});
  final bool linked;
  final String hardwareSn;

  bool matches(RobotChassis chassis) =>
      linked &&
      hardwareSn.isNotEmpty &&
      chassis.isGo2 &&
      (chassis.hardwareSn.isEmpty || hardwareSn == chassis.hardwareSn);
}
