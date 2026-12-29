part of 'robot.dart';

// The board currently accepts printable ASCII SSIDs of at most 32 bytes.
bool supportsWifiName(String name) => RegExp(r'^[ -~]{1,32}$').hasMatch(name);

typedef WifiNetworks = ({
  List<String> names,
  String? current,
  Set<String> passwordless,
  bool cached,
});

abstract interface class WifiScanner {
  Future<WifiNetworks> scan();
  void cancelScan();
}

/// Observations from one BLE operation. The host releases the link afterwards.
enum WifiSetupStage {
  connectingBluetooth,
  communicationFailed,
  readingWifi,
  configuringWifi,
  wifiBusy,
  wifiConnected,
  wifiDisconnected,
}

/// The host keeps network credentials separate from control and cloud requests.
abstract interface class WifiSetup {
  Future<String> run(
    String sn, {
    String? ssid,
    String? password,
    required void Function(String) report,
    ValueChanged<WifiSetupStage>? onStage,
  });
  void cancel();
}

/// 仅返回已确认的灯态，调用失败时由界面显示「未知」。
class RobotLights {
  const RobotLights({this.near = false, this.far = false, this.warn = false});
  final bool near, far, warn;
  factory RobotLights._from(Map m) {
    if (m['near'] is! bool || m['far'] is! bool || m['warn'] is! bool) {
      throw const RobotException('灯态未确认');
    }
    return RobotLights(near: m['near'], far: m['far'], warn: m['warn']);
  }
}

class RobotNetwork {
  const RobotNetwork(
    this.network, {
    this.cellularGeneration,
    this.cellularRsrpDbm,
    this.preferredNetwork,
    this.wifiOnline,
    this.cellularOnline,
    this.wifiConnected = false,
    this.activeIpv4,
    required this.wifi,
    required this.cellular,
    required this.ready,
  });
  final String network;
  final String? cellularGeneration;
  final int? cellularRsrpDbm;
  final String? preferredNetwork;
  final bool? wifiOnline, cellularOnline;
  final bool wifiConnected;
  bool get dual => preferredNetwork != null;
  bool get preferWifi => dual ? preferredNetwork == 'wifi' : wifi;
  bool get canChange => dual
      ? (preferWifi ? cellularOnline : wifiOnline) == true
      : (!wifi || cellular);
  String get cellName =>
      cellularGeneration == '5G' || cellularGeneration == '4G'
      ? cellularGeneration!
      : '蜂窝';
  String get preferredName => preferWifi ? 'Wi-Fi' : cellName;
  String linkState(bool wireless) {
    final online = wireless ? wifiOnline : cellularOnline;
    if (online == null) return '检测中';
    if (!online) return wireless && wifiConnected ? '仅局域网' : '未连通';
    return (wireless ? 'wifi' : 'cellular') == network ? '在线 · 主网络' : '在线 · 备用';
  }

  final String? activeIpv4;
  String get displayNetwork => switch (network) {
    'cellular' when cellularGeneration == '5G' => '5g',
    'cellular' when cellularGeneration == '4G' => '4g',
    _ => network,
  };
  final bool wifi, cellular, ready;
  String get label => switch (network) {
    'wifi' => 'Wi-Fi',
    'cellular' => '蜂窝网络',
    _ => '未知',
  };
  factory RobotNetwork._from(Map m) => RobotNetwork(
    m['network'] as String? ?? 'unknown',
    cellularGeneration: m['cellularGeneration'] as String?,
    cellularRsrpDbm: switch (m['cellularRsrpDbm']) {
      final int dbm when dbm >= -156 && dbm <= -31 => dbm,
      _ => null,
    },
    preferredNetwork:
        m['dualNetwork'] == true &&
            const ['wifi', 'cellular'].contains(m['preferredNetwork'])
        ? m['preferredNetwork'] as String
        : null,
    wifiOnline: m['wifiOnline'] as bool?,
    cellularOnline: m['cellularOnline'] as bool?,
    wifiConnected: m['wifiConnected'] == true,
    activeIpv4: m['activeIpv4'] as String?,
    wifi: m['wifi'] == true,
    cellular: m['cellular'] == true,
    ready: m['ready'] == true,
  );
}

typedef BoardAddresses = ({
  String? wifi,
  String? cellular,
  String? generation,
  Map<String, List<String>> wired,
});

extension BoardTools on RobotSdk {
  Future<BoardAddresses> boardAddresses(String sn) async {
    final value = await _feature('deviceNetworkInfo', {'sn': sn});
    if (value is! Map) throw const RobotException('未获取到上装地址');
    return (
      wired: {
        if (value['wiredIpv4'] case final Map ports)
          for (final key in ports.keys.whereType<String>().toList()..sort())
            if (ports[key] case final List ips)
              key: ips.whereType<String>().toList(),
      },
      wifi: value['wifiIpv4'] as String?,
      cellular: value['cellularIpv4'] as String?,
      generation: value['cellularGeneration'] as String?,
    );
  }

  static final _sampleLights = Expando<RobotLights>();
  static final _sampleNetwork = Expando<RobotNetwork>();
  Future<void> cancelProvisioning() async {
    if (wifiSetup case final setup?) {
      setup.cancel();
      return;
    }
    if (demo) return;
    try {
      await _call('wifiCancel');
    } on RobotException {
      /* 会话可能已关闭 */
    }
  }

  void _resetBoardDemo() {
    _demoSpeaker = 1;
    _sampleLights[this] = null;
    _sampleNetwork[this] = null;
  }

  void _checkBoard() {
    if (!_loggedIn) throw const RobotException('请先登录', expired: true);
    if (_locked) throw const RobotException('控制已锁定');
  }

  Future<RobotLights> lightStatus() async {
    _checkBoard();
    if (demo) return _sampleLights[this] ?? const RobotLights();
    return RobotLights._from(await _feature('lightStatus', {}));
  }

  Future<RobotLights> setLight(String name) async {
    _checkBoard();
    if (!const {
      'nearOn',
      'nearOff',
      'farOn',
      'farOff',
      'warnOn',
      'warnOff',
      'warnMode',
      'allOff',
    }.contains(name)) {
      throw const RobotException('不支持的灯光操作');
    }
    if (!demo)
      return RobotLights._from(await _feature('lightSet', {'name': name}));
    final old = await lightStatus();
    await action(name);
    return _sampleLights[this] = switch (name) {
      'allOff' => const RobotLights(),
      'nearOn' => RobotLights(near: true, warn: old.warn),
      'farOn' => RobotLights(far: true, warn: old.warn),
      _ => RobotLights(
        near: old.near && name != 'nearOff',
        far: old.far && name != 'farOff',
        warn: name == 'warnOn' || old.warn && name != 'warnOff',
      ),
    };
  }

  Future<RobotNetwork> networkStatus() async {
    _checkBoard();
    if (demo)
      return _sampleNetwork[this] ??
          const RobotNetwork(
            'wifi',
            wifi: true,
            cellular: true,
            ready: true,
            activeIpv4: '192.0.2.10',
          );
    return RobotNetwork._from(await _feature('networkStatus', {}));
  }

  Future<RobotNetwork> switchNetwork({
    required bool wifi,
    required bool confirmed,
  }) async {
    _checkBoard();
    if (!confirmed) throw const RobotException('需要确认切换网络');
    if (demo)
      return _sampleNetwork[this] = RobotNetwork(
        wifi ? 'wifi' : 'cellular',
        activeIpv4: wifi ? '192.0.2.10' : '192.0.2.11',
        wifi: wifi,
        cellular: true,
        ready: true,
      );
    return RobotNetwork._from(
      await _feature('networkSwitch', {'wifi': wifi, 'confirmed': true}),
    );
  }

  Future<String?> provisionWifi(
    String sn, {
    required bool write,
    String? ssid,
    String? password,
    void Function(String)? report,
    ValueChanged<WifiSetupStage>? onStage,
  }) async {
    if (!_loggedIn) throw const RobotException('请先登录', expired: true);
    if (demo) return write ? '离线演示完成，未写入设备' : '离线演示 · 已连接 Wi-Fi';
    if (wifiSetup case final setup?) {
      if (write && ssid == null) throw const RobotException('请输入 Wi-Fi 名称');
      return setup.run(
        sn,
        ssid: write ? ssid : null,
        password: write ? password : null,
        report: report ?? (_) {},
        onStage: onStage,
      );
    }
    return await _feature(write ? 'wifiProvision' : 'wifiCheck', {'sn': sn})
        as String?;
  }
}
