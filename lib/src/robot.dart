import 'dart:convert';
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'branding.dart';

part 'chassis.dart';
part 'device_tools.dart';
part 'audio_tools.dart';
part 'camera_tools.dart';
part 'board_tools.dart';

class SoftwareRelease {
  const SoftwareRelease(this.version, this.build, this.size);
  final String version;
  final int build, size;
  String get label => '$version ($build)';
}

abstract interface class SoftwareUpdater {
  String get platformLabel;
  String get instructions;
  Future<SoftwareRelease> current();
  Future<SoftwareRelease> check({bool refresh = false});
  Future<String> install(
    SoftwareRelease release,
    void Function(double) progress,
    bool Function() canOpen,
  );
}

/// SDK 的公开 Flutter 接口。页面只使用业务对象，无需保管会话凭证。
class RobotException implements Exception {
  const RobotException(this.message, {this.expired = false});
  final bool expired;
  final String message;
  @override
  String toString() => message;
}

/// X1-W sample time comes from the board. Never replace it with the time
/// a cached status was displayed, and never pass history back into control.
class X1Reading {
  const X1Reading._(this.at, this.live, this.power);
  final DateTime at;
  final bool live;
  final int power;

  static X1Reading? read(RobotChassis? body, Object? source) {
    if (body == null ||
        !body.isX1 ||
        body.model != 'miniQuadW' ||
        !body.ready ||
        source is! Map ||
        source['live'] is! bool)
      return null;
    final stamp = source['at'];
    if (stamp is! int || stamp <= 0 || stamp > 253402300799999) return null;
    final level = source['power'];
    final pct =
        level is num && level >= 0 && level <= 100 && level == level.round()
        ? level.round()
        : null;
    if (pct == null) return null;
    return X1Reading._(
      DateTime.fromMillisecondsSinceEpoch(stamp),
      source['live'] == true,
      pct,
    );
  }

  String get powerText => '$power%';
}

class RobotDevice {
  const RobotDevice({
    required this.sn,
    required this.name,
    this.alias = '',
    this.remark = '',
    this.enabled = true,
    this.online = false,
    this.dog = false,
    this.previousDogModel,
    this.bodyPreference,
    this.power,
    this.model = 'D1',
    this.capabilities = const {},
  });
  final String sn, name, remark, model;

  /// 本机当前账号给该设备设置的显示名，始终与服务端的 name 分开。
  final String alias;
  String get displayName {
    if (alias.trim().isNotEmpty) return alias.trim();
    final original = name.trim();
    return original.isEmpty || original == '未命名' ? sn : original;
  }

  // Display-only history, never propagated to capabilities or approvals.
  final String? previousDogModel;
  final BodyPreference? bodyPreference;
  RobotDevice withAlias(
    String value, {
    String? lastModel,
    Map<String, BodyProduct>? products,
  }) {
    final key = products == null || products.isEmpty
        ? null
        : chassis?.bodyIdentity?.key;
    final selected = products?[key];
    final choice = products == null
        ? bodyPreference
        : key == null || selected == null
        ? null
        : (key: key, product: selected);
    return alias == value &&
            choice == bodyPreference &&
            (lastModel == null || lastModel == previousDogModel)
        ? this
        : RobotDevice(
            sn: sn,
            name: name,
            alias: value,
            previousDogModel: lastModel ?? previousDogModel,
            bodyPreference: choice,
            remark: remark,
            enabled: enabled,
            online: online,
            dog: dog,
            power: power,
            model: model,
            capabilities: capabilities,
          );
  }

  final Map<String, dynamic> capabilities;
  RobotChassis? get chassis =>
      RobotChassis.read(capabilities, preference: bodyPreference);
  String get boardModelLabel => model == 'D1' ? d1DisplayName : model;
  String get chassisLabel => chassis?.label ?? boardModelLabel;
  X1Reading? get x1Reading =>
      bodyOnline ? X1Reading.read(chassis, capabilities['x1Sample']) : null;
  bool get boardOnline => enabled && online;
  String get boardStatus => !enabled
      ? '上装已停用'
      : boardOnline
      ? '上装在线'
      : '上装离线';

  String get boardCpuTemperatureText =>
      _temperatureText('cpuTemperature', boardOnline);
  String get bodyTemperatureText => _temperatureText('temperature', bodyOnline);

  String _temperatureText(String key, bool connected) {
    final value = capabilities[key];
    return connected &&
            value is num &&
            value.isFinite &&
            value >= -50 &&
            value <= 200
        ? '${value.toStringAsFixed(1)}°C'
        : '—';
  }

  bool get dogConnected => boardOnline && dog && (chassis?.ready ?? true);
  bool get _pendingGo2 =>
      boardOnline && chassis?.isGo2 == true && chassis?.state == 'waiting';
  // The upper can retain the authenticated Go2 peer without a controller.
  // This indicator grants no commands and never replaces the fresh lease.
  bool get boardBoundGo2 {
    final body = chassis;
    return boardOnline &&
        body != null &&
        body.isGo2 &&
        !body.needsKey &&
        body.generation.isNotEmpty &&
        (body.state == 'waiting' || body.state == 'ready') &&
        capabilities['chassis']['boardBound'] == true;
  }

  /// A bound Go2 reports live BMS data before a controller takes ownership.
  int? get batteryPercent {
    final value = power;
    if (!(dogConnected || boardBoundGo2) ||
        value == null ||
        !value.isFinite ||
        value < 0 ||
        value > 100) {
      return null;
    }
    return value.round();
  }

  bool get canTakeControl => supportsControl && (dogConnected || _pendingGo2);

  // The console can own upper peripherals without a movement grant.
  // Pin this distinction through confirmation and transport switches.
  bool get upperOnly =>
      boardOnline &&
      _authorized &&
      chassis?.isX1 != true &&
      chassis?.readOnly != true &&
      !dog &&
      !bodyOnline &&
      !_pendingGo2 &&
      capabilities['occupied'] != true &&
      (chassis == null ||
          const {'offline', 'unknown'}.contains(chassis!.state)) &&
      capabilities['upperOnly'] != false;
  bool get canOpenConsole => canTakeControl || upperOnly;
  bool sameConsole(RobotDevice next) =>
      upperOnly == next.upperOnly && sameAttachment(next);

  // A cloud probe can see our still-active LAN peer. This is evidence of
  // reachability only. The new lease must wait for a new Go2 challenge.
  bool get activeGo2Peer =>
      boardOnline &&
      dog &&
      _authorized &&
      capabilities['occupied'] != true &&
      chassis?.isGo2 == true &&
      chassis?.state == 'ready' &&
      chassis!.generation.isNotEmpty;

  String? get dogModel => (bodyOnline || _pendingGo2) ? chassis?._label : null;
  String? get lastDogModel =>
      dogModel == null ? previousDogModel ?? chassis?._label : null;
  String get dogStatus {
    if (!boardOnline) return '状态未知';
    if (boardBoundGo2) return '已连接';
    if (_pendingGo2) return chassis!.stateLabel;
    if (bodyOnline && chassis?.monitorOnly == true)
      return '已连接 · ${chassis!.stateLabel}';
    if (capabilities['occupied'] == true && chassis?._label == null)
      return '状态未知';
    if (bodyOnline) return '已连接';
    if (dog) return '未识别';
    return '未连接';
  }

  // A ready Go2 can be owned by a different session. Its presence is
  // display-only, never a substitute for canTakeControl or authorization.
  bool get bodyOnline {
    if (!boardOnline) return false;
    if (boardBoundGo2) return true;
    final body = chassis;
    if (body == null) return dog; // Older firmware only reports dogOnline.
    return body.state == 'ready' &&
        body.family != null &&
        (dog || capabilities['bodyPresent'] == true);
  }

  String? get bodyFamily => bodyOnline ? chassis?.family : null;
  String get dogSummary {
    if (!bodyOnline) return '离线中';
    final model = dogModel;
    if (model != null && chassis?.monitorOnly == true) return '$model 在线 · 只读';
    return model == null ? '机器狗在线' : '$model 在线';
  }

  bool get _authorized => model == 'D1' && capabilities['control'] != false;
  bool get canProvisionWifi =>
      enabled &&
      model == 'D1' &&
      capabilities['ble'] == true &&
      (supportsMaintenance || capabilities['canProvisionWifi'] == true);
  bool get canUpgradeBoard =>
      supportsMaintenance || model == 'D1' && capabilities['canOta'] == true;
  bool get canUnbind =>
      supportsMaintenance || model == 'D1' && capabilities['canUnbind'] == true;
  bool get canRename =>
      capabilities['canRename'] == true || supportsMaintenance;
  bool get supportsMaintenance =>
      _authorized && capabilities['maintenance'] != false;
  bool get supportsControl =>
      _authorized && (chassis?.canRequestControl ?? true);
  bool get canManageGo2 =>
      enabled &&
      model == 'D1' &&
      chassis?.isGo2 == true &&
      (supportsMaintenance || capabilities['canManageGo2'] == true);
  bool sameAttachment(RobotDevice other) =>
      sn == other.sn &&
      model == other.model &&
      (chassis?.sameAttachment(other.chassis) ?? (other.chassis == null));
  final bool enabled, online, dog;
  final double? power;
  factory RobotDevice._from(Map m) => RobotDevice(
    model: m['model'] as String? ?? 'unknown',
    capabilities: Map<String, dynamic>.unmodifiable(
      Map<String, dynamic>.from(m['capabilities'] as Map? ?? const {}),
    ),
    sn: m['sn'] as String,
    name: m['name'] as String,
    remark: m['remark'] as String? ?? '',
    enabled: m['enabled'] == true,
    online: m['online'] == true,
    dog: m['dog'] == true,
    power: (m['power'] as num?)?.toDouble(),
  );
}

/// 单个 Flutter 引擎使用一个实例。服务地址由项目方提供，空值仅演示界面。
enum DesktopModeStep { ready, login }

/// Signed stick positions. Positive Y points forward. The legacy [turn]
/// field carries right-stick X, which is lateral on X1-W.
typedef GamepadSample = ({Offset left, double turn});

extension StickPosition on GamepadSample {
  static const deadZone = 0.05;
  bool get centered =>
      left.dx.abs() < deadZone &&
      left.dy.abs() < deadZone &&
      turn.abs() < deadZone;
}

enum GamepadButton { up, down, left, right, a, b, x, y }

typedef GamepadKey = ({GamepadButton button, bool down});

class RobotSdk {
  Stream<GamepadKey?>? get gamepadKeys => null;
  Stream<GamepadSample?>? get gamepad => null;
  // A host with a queued native input stream must discard deflections
  // captured before the matching stop receipt, even if delivered later.
  void discardQueuedStickMotion() {}
  SoftwareUpdater? get appUpdater => null;
  WifiSetup? get wifiSetup => null;
  WifiScanner? get wifiScanner => null;
  bool get wifiSetupEnabled => wifiSetup != null || networkAdmin;

  /// The console layout and the session transport are independent.
  bool get consoleLayout => isDesktop || isPhoneConsole;
  bool get isDesktop => false;
  bool get supportsGpsMap => false;
  bool get supportsDeviceLogs => false;
  bool get isPhoneConsole => false;
  // Desktop only. This is a local preview choice, never an encoder setting.
  bool preferRearPreview = false;
  // True only for a session started without a cloud login. Media and
  // controls must consult usesLan(sn), never infer a fleet-wide route.
  bool lanOnly = false;
  bool usesLan(String sn) => lanOnly;

  // Null indicates that this device has no negotiated video-direct option.
  bool? peerVideoAuto(String sn) => null;
  void selectPeerVideo(String sn, bool automatic) {}
  bool onBackupCloud(String sn) => false;
  Listenable? get routeFailures => null;
  bool get cloudExpired => false;
  Future<dynamic> invokePlatform(String method, Map<String, Object> args) =>
      _channel.invokeMethod<dynamic>(method, args);

  Widget platformVideo(String sn, bool control, {bool wallPreview = false}) =>
      AndroidView(
        key: ValueKey((sn, control)),
        viewType: 'com.qyrobot.sdk/video',
        creationParamsCodec: const StandardMessageCodec(),
        creationParams: {'sn': sn, 'control': control},
      );

  static const _channel = MethodChannel('com.qyrobot.sdk/v1');
  static const _server = String.fromEnvironment('QY_SERVER');
  static bool get liveConfigured => _server.isNotEmpty;
  bool get demo => !liveConfigured && !lanOnly;

  /// 构建时限定维护入口。服务端仍须独立校验账号、设备和操作权限。
  bool get deviceAdmin => demo || const bool.fromEnvironment('QY_DEVICE_ADMIN');
  bool get deviceUnbindEnabled => deviceAdmin;
  bool get networkAdmin =>
      demo || const bool.fromEnvironment('QY_NETWORK_ADMIN');
  bool get otaAdmin => demo || const bool.fromEnvironment('QY_OTA_ADMIN');

  bool _loggedIn = false, _locked = false;
  int _loginRevision = 0;
  Future<String?>? _restoring;
  List<RobotDevice> _demoDevices = [..._samples];
  String _demoUser = '';
  String? _demoControlSn;
  final _demoGo2 = <String>{};
  final _fallback = <String, String>{};
  static const _samples = [
    RobotDevice(
      sn: 'DEMO-D1-01',
      name: '巡检一号',
      remark: '厂区东门',
      online: true,
      dog: true,
      power: 86,
      capabilities: {
        'control': true,
        'cameras': 4,
        'temperature': 37.6,
        'cpuTemperature': 45.3,
        'ble': true,
        'chassis': {
          'driver': 'genisom_sdk',
          'model': 'XG',
          'hardwareSn': '01A015DEMO00001',
          'state': 'ready',
          'generation': '1',
          'actions': [
            'joystick',
            'stand',
            'lie',
            'move',
            'stay',
            'lowSpeed',
            'stop',
            'emergency',
          ],
        },
      },
    ),
    RobotDevice(
      sn: 'DEMO-D1-02',
      name: '巡检二号',
      remark: '仓储区',
      online: true,
      dog: true,
      power: 64,
      capabilities: {
        'control': true,
        'cameras': 1,
        'ble': true,
        'chassis': {
          'driver': 'unitree_go2',
          'model': 'Go2',
          'state': 'ready',
          'generation': '2',
          'hardwareSn': 'DEMO-GO2',
          'actions': ['joystick', 'stand', 'stay', 'lie', 'stop', 'emergency'],
        },
      },
    ),
    RobotDevice(
      sn: 'DEMO-D1-03',
      name: '巡检三号',
      remark: '充电区',
      capabilities: {
        'chassis': {
          'driver': 'dobot_x1',
          'model': 'miniQuadW',
          'variant': 'wheeled',
          'state': 'offline',
          'generation': '3',
          'actions': [],
        },
      },
    ),
  ];

  /// 做本地二进制自检，不连接服务器。
  Future<String> version() async => await _call('version') as String;

  Future<dynamic> _call(
    String method, [
    Map<String, Object> args = const {},
  ]) async {
    final revision = _loginRevision;
    try {
      return await invokePlatform(method, args);
    } on PlatformException catch (e) {
      if (e.code == 'EXPIRED' && revision == _loginRevision) _loggedIn = false;
      throw RobotException(e.message ?? '操作未完成', expired: e.code == 'EXPIRED');
    } on MissingPluginException {
      throw const RobotException('请在 Android 工程中安装并注册机器人 SDK');
    }
  }

  Future<dynamic> _feature(String name, Map<String, Object> args) async {
    if (!_loggedIn) throw const RobotException('请先登录', expired: true);
    if (demo) throw const RobotException('演示数据不可用');
    final permitted = switch (name) {
      'deviceBind' || 'deviceUpdate' => deviceAdmin,
      'deviceUnbind' => deviceUnbindEnabled,
      'networkSwitch' || 'wifiProvision' || 'wifiCheck' => networkAdmin,
      'deviceOtaStart' || 'deviceOtaCancel' => otaAdmin,
      _ => true,
    };
    if (!permitted) throw const RobotException('当前应用未启用此维护功能');
    return _call(name, args);
  }

  /// 仅用于界面偏好，按服务和登录账号隔离。请勿写入凭据或个人资料。
  Future<String?> readPreferences(String key) async {
    if (!_loggedIn) return null;
    final args = {'key': key, if (demo) 'demo': _demoUser};
    try {
      return await invokePlatform('readPreferences', args) as String?;
    } on MissingPluginException {
      return _fallback['$_demoUser/$key'];
    } on PlatformException {
      throw const RobotException('读取偏好失败');
    }
  }

  Future<void> writePreferences(String key, String value) async {
    if (!_loggedIn) throw const RobotException('请先登录', expired: true);
    final args = {'key': key, 'value': value, if (demo) 'demo': _demoUser};
    try {
      await invokePlatform('writePreferences', args);
    } on MissingPluginException {
      _fallback['$_demoUser/$key'] = value;
    } on PlatformException {
      throw const RobotException('保存偏好失败');
    }
  }

  Map<String, Object> get _loginOptions => {
    'endpoint': _server,
    if (deviceAdmin) 'deviceAdmin': true,
    if (!deviceAdmin && deviceUnbindEnabled) 'deviceUnbind': true,
    if (networkAdmin) 'networkAdmin': true,
    if (otaAdmin) 'otaAdmin': true,
  };

  /// 原生验证本机会话。只有验证通过的账号名会返回界面。
  Future<String?> restoreLogin() {
    if (isDesktop || demo) return Future.value();
    return _restoring ??= _restore(++_loginRevision);
  }

  Future<String?> _restore(int revision) async {
    try {
      final account = await _call('restoreLogin', _loginOptions);
      if (revision != _loginRevision) return null;
      if (account == null) {
        _loggedIn = false;
        return null;
      }
      if (account is! String || account.trim().isEmpty) {
        throw const RobotException('无法确认登录状态');
      }
      _signedIn(account);
      return account.trim();
    } catch (_) {
      if (revision != _loginRevision) return null;
      rethrow;
    } finally {
      if (revision == _loginRevision) _restoring = null;
    }
  }

  // The UI only receives the saved account. A null password explicitly
  // requests the matching secret from the private desktop adapter.
  bool get canRememberLogin => false;

  Future<String?> rememberedAccount() async =>
      canRememberLogin ? await _call('rememberedAccount') as String? : null;

  /// A false result means the password was changed, but the local saved
  /// login could not be cleared. A rejected change throws RobotException.
  Future<bool> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    if (lanOnly || demo || cloudExpired) {
      throw const RobotException('请先登录云端账号');
    }
    final result = await _feature('changePassword', {
      'currentPassword': currentPassword,
      'newPassword': newPassword,
      'confirmed': true,
    });
    if (result is! bool) throw const RobotException('未能确认修改结果，请检查网络');
    return result;
  }

  Future<void> forgetLogin() async {
    if (canRememberLogin) await _call('forgetLogin');
  }

  Future<bool> loginRemembering(String account, String? password) {
    if (!canRememberLogin || demo) throw const RobotException('无法记住账号');
    return _login(account, password, remember: true);
  }

  Future<void> login(String account, String password) async {
    await _login(account, password, remember: false);
  }

  Future<bool> _login(
    String account,
    String? password, {
    required bool remember,
  }) async {
    final revision = ++_loginRevision;
    _restoring = null;
    var saved = false;
    if (!demo) {
      final result = await _call('login', {
        ..._loginOptions,
        'account': account.trim(),
        if (password != null) 'password': password,
        if (remember) 'remember': true,
      });
      saved = remember && result == true;
    }
    if (revision != _loginRevision) throw const RobotException('登录已取消');
    _signedIn(account);
    return saved;
  }

  void _signedIn(String account) {
    if (demo) {
      _demoControlSn = null;
      _resetDemoCamera();
      _resetBoardDemo();
      _locked = false;
    }
    _demoUser = demo ? account.trim() : '';
    _demoDevices = [..._samples];
    _demoGo2.clear();
    preferRearPreview = false;
    _loggedIn = true;
    lanOnly = false;
  }

  Future<bool> loginOffline() async {
    if (!isDesktop || _loggedIn) throw const RobotException('请先退出当前会话');
    if (await _call('offlineLogin') != true) return false;
    lanOnly = true;
    _loggedIn = true;
    preferRearPreview = false;
    _locked = false;
    return true;
  }

  /// The login stays in the native session. Switching grants no control.
  Future<DesktopModeStep> switchMode(bool local, {required String sn}) async {
    if (!isDesktop || !_loggedIn || demo)
      throw const RobotException('当前无法切换模式');
    final result = await _call('switchMode', {'local': local, 'sn': sn});
    if (result == 'login' && !local) return DesktopModeStep.login;
    if (result != 'ok') throw const RobotException('未能切换模式');
    return DesktopModeStep.ready;
  }

  Future<void> prepareMode(
    bool local,
    RobotDevice previous, {
    bool monitorOnly = false,
  }) async {
    final row = await _call('prepareMode', {
      'sn': previous.sn,
      'local': local,
      if (monitorOnly) 'monitorOnly': true,
    });
    // A first cloud login is handled after the local lease is released.
    if (!local && row == null) return;
    if (row is! Map) throw const RobotException('目标连接不可用');
    final next = RobotDevice._from(row);
    if (monitorOnly) {
      if (next.sn != previous.sn || !next.enabled || !next.boardOnline) {
        throw const RobotException('目标设备不可监看');
      }
      return;
    }
    if (next.capabilities['occupied'] == true)
      throw const RobotException('设备已被接管，保留当前连接');
    final returningGo2 = !local && usesLan(previous.sn) && next.activeGo2Peer;
    if (!next.boardOnline ||
        (!next.canOpenConsole && !returningGo2) ||
        !previous.sameConsole(next)) {
      throw const RobotException('底盘已变化或未就绪，保留当前连接');
    }
  }

  Future<void> logout() async {
    _loginRevision++;
    _restoring = null;
    _loggedIn = false;
    controlVideoEpoch = 0;
    final local = lanOnly;
    lanOnly = false;
    preferRearPreview = false;
    if (demo) {
      _demoControlSn = null;
      _resetDemoCamera();
      _resetBoardDemo();
    }
    _demoUser = '';
    _demoDevices = [..._samples];
    _demoGo2.clear();
    _locked = false;
    if (local || !demo) await _call('logout');
  }

  Future<List<RobotDevice>> devices() async {
    if (!_loggedIn) throw const RobotException('请先登录', expired: true);
    if (demo) return List.unmodifiable(_demoDevices);
    final items = await _call('devices') as List;
    return items
        .map((x) => RobotDevice._from(x as Map))
        .toList(growable: false);
  }

  Future<List<RobotDevice>> refreshRoster() async {
    if (!isDesktop || demo) return devices();
    if (!_loggedIn) throw const RobotException('请先登录', expired: true);
    final rows = await _call('devices', {'refresh': true}) as List;
    return rows
        .map((row) => RobotDevice._from(row as Map))
        .toList(growable: false);
  }

  Future<RobotDevice?> deviceForControl(String sn) async {
    if (!isDesktop || demo)
      return (await devices()).where((d) => d.sn == sn).firstOrNull;
    if (!_loggedIn) throw const RobotException('请先登录', expired: true);
    final rows = await _call('devices', {'sn': sn}) as List;
    return rows
        .map((row) => RobotDevice._from(row as Map))
        .where((d) => d.sn == sn)
        .firstOrNull;
  }

  Future<Go2Link> go2Status(String sn) => _go2Link(sn, false);
  Future<Go2Link> go2Authorize(String sn) => _go2Link(sn, true);

  Future<Go2Link> _go2Link(String sn, bool authorize) async {
    _requireDeviceAccess(sn);
    if (demo) {
      final device = _sampleDevice(sn);
      final chassis = device.chassis;
      if (!device.enabled || chassis == null || !chassis.isGo2) {
        throw const RobotException('此设备未识别到宇树 Go2');
      }
      if (authorize && !_demoGo2.remove(sn)) _demoGo2.add(sn);
      return Go2Link(
        linked: _demoGo2.contains(sn),
        hardwareSn: _demoGo2.contains(sn) ? chassis.hardwareSn : '',
      );
    }
    final status =
        await _feature(authorize ? 'go2Authorize' : 'go2Status', {'sn': sn})
            as Map;
    return Go2Link(
      linked: status['linked'] == true,
      hardwareSn: status['hardwareSn'] as String? ?? '',
    );
  }

  /// 接管前校验需要本机授权的机身，密钥与验证过程只在 SDK 中处理。
  Future<bool> hasChassisAccess(RobotDevice device) async {
    if (isDesktop && device.upperOnly) return true;
    if (!device.enabled || !device.online || !device.supportsControl)
      return false;
    final chassis = device.chassis;
    if (chassis == null || !chassis.needsKey) return true;
    return chassis.isGo2 && (await go2Status(device.sn)).matches(chassis);
  }

  Widget? pendingControlPicture(String sn) => null;
  Widget? prepareControlPicture(String sn) => null;
  void cancelControlPicture() {}

  // Session events only request a fresh status. They never carry permission.
  Listenable? get controlUpdates => null;
  Future<void> stopWallForControl(String sn) => stopMonitors();

  Future<void> stopMonitors() async {
    if (!demo) await _call('stopMonitors');
  }

  Future<Map<String, dynamic>> status() async {
    if (demo) {
      final ready = _loggedIn && !_locked;
      final device = _demoDevices
          .where((d) => d.sn == _demoControlSn)
          .firstOrNull;
      return {
        'ready': ready,
        'dog': ready && (device?.dog ?? true),
        if (device?.chassis != null) 'chassis': device!.capabilities['chassis'],
        'temp': device?.capabilities['temperature'] ?? 37.6,
        if (device?.power != null) 'power': device!.power,
        'cpuTemperature': device?.capabilities['cpuTemperature'],
        'latencyMs': 24,
        'videoKbps': 2350,
        'cameras': _demoCameraStatus,
        'video': ready,
        if (_locked) 'error': '模拟急停，请退出后重新进入',
      };
    }
    return Map<String, dynamic>.from(await _call('status') as Map);
  }

  /// 控制页清除失效输入后才接收新序号。读取 status 本身不能使旧手势生效。
  int controlVideoEpoch = 0;

  /// 摇杆每 20 ms 采样，松开必须立即 stop。实际执行以设备为准。
  Future<void> move(List<double> axes) => _move(axes);

  Future<void> moveGo2(List<double> axes, String level) =>
      _move(axes, level: level);

  Future<void> moveX1(List<double> axes, int ratio) =>
      _move(axes, ratio: ratio);

  Future<void> _move(List<double> axes, {String? level, int? ratio}) async {
    if (ratio != null &&
        (!const {50, 75, 100}.contains(ratio) ||
            level != null ||
            axes.length != 4 ||
            axes.last != 0)) {
      await stop();
      throw const RobotException('X1-W 速度档位或方向无效');
    }
    if (level != null && !const {'low', 'standard', 'high'}.contains(level)) {
      await stop();
      throw const RobotException('Go2 速度档位无效');
    }
    if (axes.length != 4 || axes.any((v) => !v.isFinite || v.abs() > 1)) {
      await stop();
      throw const RobotException('方向分量或数量无效');
    }
    if (!demo) {
      await _call('move', {
        'axes': List<double>.of(axes),
        if (ratio != null) 'x1Speed': ratio,
        if (level != null) 'go2Speed': level,
        'videoEpoch': controlVideoEpoch,
      });
    }
  }

  Future<void> stop() async {
    if (!demo) await _call('stop');
  }

  Future<({bool open, bool? available})> x1Obstacle(
    String sn, {
    bool? open,
  }) async {
    final result = await _call('x1Obstacle', {
      'sn': sn,
      'name': open == null
          ? 'get'
          : open
          ? 'on'
          : 'off',
    });
    if (result is! Map || result['open'] is! bool)
      throw const RobotException('未读到机身避障状态');
    return (
      open: result['open'] as bool,
      available: result['available'] is bool
          ? result['available'] as bool
          : null,
    );
  }

  Future<void> checkedPosture(String sn, String name) async {
    if (await _call('checkedPosture', {'sn': sn, 'name': name}) != true) {
      throw const RobotException('未确认上装回执');
    }
  }

  Future<void> resetEmergency(String sn, {required bool confirmed}) async {
    if (!confirmed ||
        await _call('emergencyReset', {'sn': sn, 'confirmed': true}) != true) {
      throw const RobotException('未确认解除急停');
    }
  }

  Future<void> emergency() async {
    if (demo) {
      _locked = true;
      return;
    }
    await _call('emergency');
  }

  Future<void> releaseForSwitch() async {
    if (!isDesktop || demo) throw const RobotException('当前无法切换模式');
    await _call('leave', {'transfer': true});
    controlVideoEpoch = 0;
    _locked = false;
  }

  Future<void> releaseForReset() => leave();

  Future<void> leave() async {
    controlVideoEpoch = 0;
    if (demo) {
      _demoControlSn = null;
      _resetDemoCamera();
      _resetBoardDemo();
    }
    _locked = false;
    if (!demo) await _call('leave');
  }

  double _demoSpeaker = 1;

  // The deployed cloud and LAN protocols encode 100% as 10.0. Keep that
  // conversion at the transport boundary. UI values are always 0..100.
  Future<double> robotVolumePercent() async =>
      ((await robotVolume()) * 10).roundToDouble();

  Future<void> setRobotVolumePercent(int percent) {
    RangeError.checkValueInInterval(percent, 0, 100, 'percent');
    return action('speakerGain', (percent / 10).toStringAsFixed(1));
  }

  Future<double> robotVolume() async {
    _checkBoard();
    if (demo) return _demoSpeaker;
    final raw = await _feature('audioGains', {});
    final value = raw is Map ? raw['speakerGain'] : null;
    if (value is! num || !value.isFinite || value < 0 || value > 10) {
      throw const RobotException('机器人音量未确认');
    }
    return value.toDouble();
  }

  Future<void> action(String name, [String value = '']) async {
    if (demo && name == 'speakerGain') _demoSpeaker = double.parse(value);
    if (!demo) {
      await _call('action', {
        'name': name,
        'value': value,
        'videoEpoch': controlVideoEpoch,
      });
    }
  }

  Future<void> camera(String mode) async {
    if (demo) {
      _checkBoard();
      _demoSelectCamera(mode);
      return;
    }
    await _call('camera', {'mode': mode});
  }

  Future<void> mic(bool enabled) async {
    if (!demo) {
      await _call('mic', {
        'enabled': enabled,
        if (enabled) 'videoEpoch': controlVideoEpoch,
      });
    }
  }
}

/// 视频控件具有会话生命周期。control=true 仅在用户明确同意接管后使用。
class RobotVideo extends StatelessWidget {
  const RobotVideo({
    super.key,
    required this.robot,
    required this.sn,
    this.control = false,
    this.wallPreview = false,
  });
  final RobotSdk robot;
  final String sn;
  final bool control, wallPreview;
  @override
  Widget build(BuildContext context) {
    if (robot.demo)
      return control ? DemoCameraInset(robot: robot, sn: sn) : _SampleFeed(sn);
    return robot.platformVideo(
      sn,
      control,
      wallPreview: !control && wallPreview,
    );
  }
}

class _SampleFeed extends StatelessWidget {
  const _SampleFeed(this.sn);
  final String sn;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final small = box.maxHeight < 150;
      return ColoredBox(
        color: const Color(0xff0c1b2e),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _Grid(sn.endsWith('1'))),
            Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.videocam_outlined,
                      size: small ? 24 : 38,
                      color: const Color(0xff95bce2),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '模拟画面 · ${sn.split('-').last}',
                      style: TextStyle(
                        color: const Color(0xffc0daf3),
                        fontSize: small ? 11 : 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Grid extends CustomPainter {
  _Grid(this.teal);
  final bool teal;
  @override
  void paint(Canvas c, Size s) {
    final center = s.center(Offset.zero);
    final p = Paint()
      ..shader = RadialGradient(
        colors: [
          teal ? const Color(0xff133e46) : const Color(0xff183a60),
          const Color(0xff0a1420),
        ],
        radius: .78,
      ).createShader(Offset.zero & s);
    c.drawRect(Offset.zero & s, p);
    final lines = Paint()
      ..color = const Color(0x154aa8e6)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    for (double x = center.dx % 26; x < s.width; x += 26) {
      c.drawLine(Offset(x, 0), Offset(x, s.height), lines);
    }
    for (double y = center.dy % 26; y < s.height; y += 26) {
      c.drawLine(Offset(0, y), Offset(s.width, y), lines);
    }
    for (final r in [.31, .43]) {
      c.drawCircle(center, s.shortestSide * r, lines);
    }
  }

  @override
  bool shouldRepaint(_Grid old) => old.teal != teal;
}
