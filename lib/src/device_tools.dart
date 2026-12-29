part of 'robot.dart';

/// 解绑固定使用 reuse。保留 reset 枚举值以兼容旧版 SDK 调用。
enum ActivationCodeAction { reset, reuse }

class RobotRelease {
  const RobotRelease({
    required this.id,
    required this.version,
    required this.size,
    this.notes = '',
  });
  final String id, version, notes;
  final int size;
}

class RobotOtaTask {
  const RobotOtaTask({
    required this.id,
    required this.version,
    required this.status,
    required this.progress,
    this.errorCode = '',
    this.updatedAt,
    this.lastReportedAt,
  });
  final String id, version, status, errorCode;
  final int progress;
  final DateTime? updatedAt, lastReportedAt;

  bool get finished => const {
    'succeeded',
    'failed',
    'rolled_back',
    'rollback_failed',
    'cancelled',
  }.contains(status);
  bool get canCancel => const {
    'queued',
    'waiting_idle',
    'downloading',
    'verifying',
  }.contains(status);

  // Use known outcomes only. The raw device message may contain private logs.
  String? get problem => switch (status) {
    'rollback_failed' => '请保持禁动，联系维护人员检查上装。',
    'rolled_back' => '请核对上装当前版本。',
    'failed' => switch (errorCode) {
      'NO_SPACE' => '上装存储空间不足。',
      'SIGNATURE_INVALID' => '更新包签名验证失败。',
      'CHECKSUM_MISMATCH' ||
      'PACKAGE_SIZE_MISMATCH' ||
      'PACKAGE_METADATA_MISMATCH' => '更新包与发布清单不符。',
      'SEQUENCE_NOT_INCREASING' ||
      'VERSION_ALREADY_INSTALLED' => '目标版本未高于当前版本，请刷新。',
      'ROLLOUT_DENIED' => '此版本未向该上装开放。',
      'OTA_RESULT_UNCONFIRMED' => '缺少完成回执，请核对上装版本。',
      'UPDATE_FAILED' => '请联系维护人员检查安装日志。',
      _ => '请核对上装版本，必要时反馈任务信息。',
    },
    _ => null,
  };

  String get label =>
      const {
        'queued': '等待设备领取',
        'waiting_idle': '等待设备空闲',
        'downloading': '正在下载',
        'verifying': '正在校验',
        'installing': '正在安装',
        'checking': '正在检查新版本',
        'succeeded': '更新成功',
        'failed': '更新失败',
        'rolled_back': '已恢复原版本',
        'rollback_failed': '恢复失败，请联系管理员',
        'cancelled': '已取消',
      }[status] ??
      '等待设备回报';
}

class RobotOtaStatus {
  const RobotOtaStatus({
    required this.currentVersion,
    required this.ready,
    required this.releases,
    required this.tasks,
    this.lastSeenAt,
  });
  final String currentVersion;
  final bool ready;
  final DateTime? lastSeenAt;
  final List<RobotRelease> releases;
  final List<RobotOtaTask> tasks;
  bool get hasActiveTask => tasks.any((task) => !task.finished);

  factory RobotOtaStatus._from(Map data) {
    try {
      return RobotOtaStatus(
        currentVersion: data['currentVersion'] as String,
        ready: data['ready'] == true,
        lastSeenAt: DateTime.tryParse(data['lastSeenAt'] as String? ?? ''),
        releases: [
          for (final item in data['releases'] as List)
            RobotRelease(
              id: item['id'] as String,
              version: item['version'] as String,
              size: item['size'] as int,
              notes: (item['notes'] as String? ?? '').trim(),
            ),
        ],
        tasks: [
          for (final item in data['tasks'] as List)
            RobotOtaTask(
              id: item['id'] as String,
              version: item['version'] as String,
              status: item['status'] as String,
              progress: item['progress'] as int,
              errorCode: item['errorCode'] as String? ?? '',
              updatedAt: DateTime.tryParse(item['updatedAt'] as String? ?? ''),
              lastReportedAt: DateTime.tryParse(
                item['lastReportedAt'] as String? ?? '',
              ),
            ),
        ],
      );
    } catch (_) {
      throw const RobotException('升级状态不可用，请刷新');
    }
  }
}

// 每轮演示的升级历史跟随设备列表生命周期，不写入正式账号或设备。
final _sampleUpdates = Expando<Map<String, _DemoUpdate>>();

class _DemoUpdate {
  static const target = RobotRelease(
    id: 'demo-update',
    version: '0.1.37',
    size: 8388608,
    notes: '演示升级。优化摇杆操作和双摄画面。',
  );
  final history = <RobotOtaTask>[];
  String installed = '0.1.36';
  DateTime? started;

  RobotOtaStatus read(bool online) {
    final now = DateTime.now();
    if (started case final start?) {
      final percent = (now.difference(start).inSeconds * 4).clamp(0, 100);
      final phase = switch (percent) {
        < 12 => 'queued',
        < 60 => 'downloading',
        < 76 => 'verifying',
        < 92 => 'installing',
        < 100 => 'checking',
        _ => 'succeeded',
      };
      final task = RobotOtaTask(
        id: start.microsecondsSinceEpoch.toString(),
        version: target.version,
        status: phase,
        progress: percent,
        updatedAt: now,
        lastReportedAt: now,
      );
      if (history.isNotEmpty && !history.first.finished) history.removeAt(0);
      history.insert(0, task);
      if (task.finished) {
        started = null;
        installed = target.version;
      }
    }
    return RobotOtaStatus(
      currentVersion: installed,
      ready: online,
      lastSeenAt: online ? now : null,
      releases: [if (installed != target.version) target],
      tasks: List.unmodifiable(history),
    );
  }
}

extension DeviceTools on RobotSdk {
  /// 兼容旧版本机别名，只用于用户主动改名时的建议。
  Future<Map<String, String>> readDeviceAliases() async {
    final raw = await readPreferences('aliases');
    if (raw == null || raw.isEmpty) return {};
    try {
      final values = jsonDecode(raw) as Map;
      return Map<String, String>.from(values);
    } catch (_) {
      throw const RobotException('本机别名读取失败，请检查本地数据');
    }
  }

  Future<void> writeDeviceAliases(Map<String, String> values) async {
    final saved = <String, String>{};
    for (final entry in values.entries) {
      final alias = entry.value.trim();
      if (alias.isEmpty) continue;
      if (entry.key.trim().isEmpty ||
          alias.length > 40 ||
          RegExp(r'[\x00-\x1F\x7F]').hasMatch(alias)) {
        throw const RobotException('别名最多 40 个字符，请勿输入换行或控制字符');
      }
      saved[entry.key] = alias;
    }
    await writePreferences('aliases', jsonEncode(saved));
  }

  void _requireDeviceAccess(String sn, {bool? confirmed}) {
    if (!_loggedIn) throw const RobotException('请先登录', expired: true);
    if (confirmed == false) throw const RobotException('请先确认操作');
    if (!demo && !RegExp(r'^[A-Z0-9]{13,16}$').hasMatch(sn))
      throw const RobotException('请检查设备序列号');
  }

  RobotDevice _sampleDevice(String sn) {
    final item = _demoDevices
        .where((d) => d.sn == sn && d.supportsMaintenance)
        .firstOrNull;
    if (item == null) throw const RobotException('此设备没有维护权限');
    return item;
  }

  _DemoUpdate _sampleUpdate(String sn) {
    final states = _sampleUpdates[_demoDevices] ??= <String, _DemoUpdate>{};
    return states.putIfAbsent(sn, _DemoUpdate.new);
  }

  /// 所有写操作都要求宿主在用户核对设备、目标及影响后传入 confirmed。
  Future<void> bindDevice(
    String sn, {
    required String activationCode,
    String remark = '',
    required bool confirmed,
  }) async {
    sn = sn.trim().toUpperCase();
    _requireDeviceAccess(sn, confirmed: confirmed);
    remark = remark.trim();
    if (remark.length > 255) throw const RobotException('备注最多 255 个字符');
    if (demo) {
      if (sn.isEmpty || _demoDevices.any((d) => d.sn == sn))
        throw const RobotException('设备已绑定或序列号无效');
      _demoDevices.insert(
        0,
        RobotDevice(
          sn: sn,
          name: '模拟设备',
          remark: remark,
          online: true,
          dog: true,
          power: 91,
          capabilities: const {'control': true, 'ble': true, 'cameras': 1},
        ),
      );
      return;
    }
    final code = activationCode.trim().toUpperCase();
    if (code.length != 8) throw const RobotException('请输入 8 位激活码');
    await _feature('deviceBind', {
      'sn': sn,
      'activationCode': code,
      'remark': remark,
      'confirmed': confirmed,
    });
  }

  /// Only the device name is writable here. Binding and remark changes
  /// stay on the separate administrative path.
  Future<void> renameDevice(String sn, String value) async {
    _requireDeviceAccess(sn);
    final name = value.trim();
    if (name.isEmpty ||
        name.length > 100 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(name)) {
      throw const RobotException('设备名称应为 1 至 100 个字符，不能包含换行或控制字符');
    }
    if (demo) return updateDevice(sn, name: name, confirmed: true);
    if (await _feature('deviceRename', {
          'sn': sn,
          'name': name,
          'confirmed': true,
        }) !=
        true)
      throw const RobotException('设备名称未确认，请刷新后重试');
  }

  /// 省略某字段会保留原值。空备注用于清除，名称不能为空。
  Future<void> updateDevice(
    String sn, {
    String? name,
    String? remark,
    required bool confirmed,
  }) async {
    _requireDeviceAccess(sn, confirmed: confirmed);
    name = name?.trim();
    remark = remark?.trim();
    if (name == null && remark == null)
      throw const RobotException('请选择需要更新的资料');
    if (name != null && (name.isEmpty || name.length > 100))
      throw const RobotException('设备名称应为 1 至 100 个字符');
    if (remark != null && remark.length > 255)
      throw const RobotException('备注最多 255 个字符');
    if (demo) {
      final d = _sampleDevice(sn);
      _demoDevices[_demoDevices.indexOf(d)] = RobotDevice(
        sn: sn,
        name: name ?? d.name,
        remark: remark ?? d.remark,
        enabled: d.enabled,
        online: d.online,
        dog: d.dog,
        power: d.power,
        model: d.model,
        capabilities: d.capabilities,
      );
      return;
    }
    await _feature('deviceUpdate', {
      'sn': sn,
      if (name != null) 'name': name,
      if (remark != null) 'remark': remark,
      'confirmed': confirmed,
    });
  }

  Future<void> unbindDevice(
    String sn, {
    required String password,
    required ActivationCodeAction activationCodeAction,
    required bool confirmed,
  }) async {
    _requireDeviceAccess(sn, confirmed: confirmed);
    if (demo) {
      _demoDevices.remove(_sampleDevice(sn));
      _sampleUpdates[_demoDevices]?.remove(sn);
      return;
    }
    if (password.isEmpty || password.length > 64)
      throw const RobotException('请检查当前账号密码');
    await _feature('deviceUnbind', {
      'sn': sn,
      'password': password,
      'activationCodeAction': activationCodeAction.name,
      'confirmed': confirmed,
    });
  }

  Future<RobotOtaStatus> otaStatus(String sn) async {
    _requireDeviceAccess(sn);
    if (demo) {
      final d = _sampleDevice(sn);
      return _sampleUpdate(sn).read(d.enabled && d.online);
    }
    final result = await _feature('deviceOtaStatus', {'sn': sn});
    if (result is! Map) throw const RobotException('升级状态不可用，请刷新');
    return RobotOtaStatus._from(result);
  }

  Future<void> startOta(
    String sn,
    String releaseId, {
    required bool confirmed,
  }) async {
    _requireDeviceAccess(sn, confirmed: confirmed);
    if (demo) {
      final current = await otaStatus(sn);
      if (!current.ready ||
          current.hasActiveTask ||
          !current.releases.any((r) => r.id == releaseId))
        throw const RobotException('当前无法发起升级');
      _sampleUpdate(sn).started = DateTime.now();
      return;
    }
    await _feature('deviceOtaStart', {
      'sn': sn,
      'releaseId': releaseId,
      'confirmed': confirmed,
    });
  }

  /// 返回时表示取消申请已提交，最终状态以 otaStatus 的设备回报为准。
  Future<void> cancelOta(
    String sn,
    String taskId, {
    required bool confirmed,
  }) async {
    _requireDeviceAccess(sn, confirmed: confirmed);
    if (demo) {
      final state = _sampleUpdate(sn);
      final task = (await otaStatus(sn)).tasks.firstOrNull;
      if (task == null || task.id != taskId || !task.canCancel)
        throw const RobotException('当前升级阶段不能取消');
      state.started = null;
      state.history[0] = RobotOtaTask(
        id: task.id,
        version: task.version,
        status: 'cancelled',
        progress: task.progress,
        updatedAt: DateTime.now(),
      );
      return;
    }
    await _feature('deviceOtaCancel', {
      'sn': sn,
      'taskId': taskId,
      'confirmed': confirmed,
    });
  }
}
