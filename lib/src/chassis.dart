part of 'robot.dart';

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
    required this.needsKey,
    required this.go2SpeedLevels,
  });

  final String driver, model, variant, state, generation, hardwareSn;
  final Set<String> actions;
  final bool needsKey, go2SpeedLevels;

  static RobotChassis? read(Map source) {
    if (!source.containsKey('chassis')) return null;
    final raw = source['chassis'];
    final data = raw is Map ? raw : const {};
    String field(String name) => data[name] is String ? data[name].trim() : '';
    final actions = data['actions'];
    final driver = field('driver');
    final generation = field('generation');
    // 旧版 Go2 经 SDK 归一化后带空字符串。新板必须带有效的标识。
    final validGeneration =
        generation.isNotEmpty ||
        (driver == 'unitree_go2' && data['generation'] == '');
    return RobotChassis._(
      driver: driver,
      model: field('model'),
      variant: field('variant'),
      state: validGeneration ? field('state') : 'unknown',
      generation: generation,
      actions: Set.unmodifiable(
        actions is List ? actions.whereType<String>() : const <String>[],
      ),
      hardwareSn: field('hardwareSn'),
      needsKey: data['needsKey'] == true,
      go2SpeedLevels: data['go2SpeedLevels'] == true,
    );
  }

  bool get isGo2 => driver == 'unitree_go2' && model == 'Go2';
  String? get _label => switch ((driver, model, variant)) {
    ('unitree_go2', 'Go2', _) => '宇树 Go2',
    ('dobot_x1', 'miniQuad', 'legged') => 'X1 点足',
    ('dobot_x1', 'miniQuadW', 'wheeled') => 'X1 轮足',
    ('genisom_sdk', 'XG' || 'XGW' || 'XGWHSPD', _) => '智身 $model',
    _ => null,
  };

  // Family names on the wall are independent of the SDK action catalogue.
  String? get family => _label == null
      ? null
      : switch (driver) {
          'genisom_sdk' => '智元/智身',
          'unitree_go2' => '宇树 Go2',
          'dobot_x1' => '越疆 X1',
          _ => null,
        };

  String get label => _label ?? '未识别底盘';
  String get stateLabel => switch (state) {
    'ready' when ready => '已就绪',
    'waiting' when _label != null => needsKey ? '待授权' : '等待连接',
    'offline' => '离线',
    _ => '未识别',
  };
  bool get ready => _label != null && state == 'ready' && !needsKey;
  bool get canRequestControl => ready || (isGo2 && state == 'waiting');
  bool allows(String name) => ready && actions.contains(name);

  bool sameAttachment(RobotChassis? other) =>
      other != null &&
      driver == other.driver &&
      model == other.model &&
      variant == other.variant &&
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
