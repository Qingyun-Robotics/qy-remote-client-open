import 'dart:async';
import 'package:flutter/material.dart';
import '../robot.dart';
import 'desktop_style.dart';
import 'wifi_picker.dart';

Future<void> showProvisioning(
  BuildContext context,
  RobotSdk robot,
  RobotDevice device, {
  void Function(DialogRoute<void>)? onRoute,
}) async {
  if (!robot.wifiSetupEnabled ||
      !device.canProvisionWifi ||
      device.capabilities['occupied'] == true) {
    return;
  }
  final route = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _Provisioning(robot: robot, device: device),
  );
  onRoute?.call(route);
  await Navigator.of(context).push(route);
}

class _Provisioning extends StatefulWidget {
  const _Provisioning({required this.robot, required this.device});
  final RobotSdk robot;
  final RobotDevice device;
  @override
  State<_Provisioning> createState() => _ProvisioningState();
}

class _ProvisioningState extends State<_Provisioning> {
  bool _busy = false;
  bool _writing = false;
  final _name = TextEditingController();
  final _nameFocus = FocusNode();
  final _password = TextEditingController();
  bool _choosing = false;
  bool _manual = false;
  bool get _useFields => widget.robot.wifiSetup != null && !widget.robot.demo;
  bool _openNetwork = false;
  String? _message;
  WifiSetupStage? _stage;
  String? _summary;
  final _feedback = GlobalKey();

  @override
  void initState() {
    super.initState();
    // Only the shared console supports in-dialog, read-only status checks.
    if (_useFields) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.isCurrentOf(context) == true) {
          unawaited(_start(false));
        }
      });
    }
  }

  void _report(String? value) {
    if (!mounted) return;
    setState(() => _message = value);
    // Do not scroll away from a field while typing during a read-only check.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _feedback.currentContext;
      if (target != null && MediaQuery.viewInsetsOf(target).bottom == 0) {
        Scrollable.ensureVisible(
          target,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        );
      }
    });
  }

  @override
  void dispose() {
    if (_busy) unawaited(widget.robot.cancelProvisioning());
    _password.clear();
    _password.dispose();
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  Future<void> _start(bool write) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    if (write && _useFields && _name.text.isEmpty) {
      _report(
        widget.robot.wifiScanner == null ? '请输入 Wi-Fi 名称' : '请选择或输入 Wi-Fi 名称',
      );
      return;
    }
    if (write && _useFields && !_openNetwork && _password.text.isEmpty) {
      _report('请输入 Wi-Fi 密码');
      return;
    }
    setState(() {
      _busy = true;
      _writing = write;
      _message = write ? '等待输入并核对设备…' : '检查蓝牙连接…';
    });
    try {
      final result = await widget.robot.provisionWifi(
        widget.device.sn,
        write: write,
        ssid: write && _useFields ? _name.text : null,
        password: write && _useFields ? _password.text : null,
        report: _report,
        onStage: (stage) {
          if (mounted) setState(() => _stage = stage);
        },
      );
      if (_stage == WifiSetupStage.wifiConnected ||
          _stage == WifiSetupStage.wifiDisconnected) {
        final time = DateTime.now().toString().substring(11, 19);
        _summary = '${write ? '配网成功' : '上次检测'} $time';
        _report(null);
      } else {
        _report(result ?? '已取消');
      }
    } on RobotException catch (e) {
      _report(e.message);
    } finally {
      if (mounted) {
        if (write) _password.clear();
        setState(() {
          _busy = false;
          _writing = false;
        });
      }
    }
  }

  void _pickNetwork() {
    if (_writing) return;
    FocusScope.of(context).unfocus();
    setState(() => _choosing = true);
  }

  void _useNetwork(String? name, bool passwordless) {
    setState(() {
      _choosing = false;
      _manual = name == null;
      if (name != _name.text || passwordless != _openNetwork) {
        _password.clear();
      }
      _openNetwork = passwordless;
      if (name != null) _name.text = name;
    });
    if (_manual) _nameFocus.requestFocus();
  }

  Widget _fields(bool compact) {
    final canScan = widget.robot.wifiScanner != null;
    final pickOnTap = canScan && !_manual;
    final name = TextField(
      controller: _name,
      focusNode: _nameFocus,
      enabled: !_writing,
      readOnly: pickOnTap,
      onTap: pickOnTap ? _pickNetwork : null,
      enableInteractiveSelection: !pickOnTap,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: pickOnTap && _name.text.isEmpty ? '选择 Wi-Fi' : 'Wi-Fi 名称',
        prefixIcon: const Icon(Icons.wifi),
        suffixIcon: canScan
            ? IconButton(
                tooltip: '选择附近的 Wi-Fi',
                onPressed: _writing ? null : _pickNetwork,
                icon: const Icon(Icons.expand_more, color: consoleAccent),
              )
            : null,
      ),
    );
    if (_openNetwork) return name;
    final password = TextField(
      controller: _password,
      enabled: !_writing,
      obscureText: true,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      decoration: const InputDecoration(
        labelText: 'Wi-Fi 密码',
        prefixIcon: Icon(Icons.lock_outline),
      ),
    );
    return compact
        ? Row(
            children: [
              Expanded(child: name),
              const SizedBox(width: 12),
              Expanded(child: password),
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [name, const SizedBox(height: 14), password],
          );
  }

  Widget _status(bool compact) {
    final (bluetooth, wifi) = switch (_stage) {
      null => (_Link.pending, _Link.pending),
      WifiSetupStage.connectingBluetooth =>
        _busy
            ? (_Link.connecting, _Link.pending)
            : (_Link.disconnected, _Link.unknown),
      WifiSetupStage.communicationFailed => (_Link.unknown, _Link.unknown),
      WifiSetupStage.readingWifi => (
        _Link.connected,
        _busy ? _Link.checking : _Link.unknown,
      ),
      WifiSetupStage.configuringWifi => (
        _Link.connected,
        _busy ? _Link.connecting : _Link.unknown,
      ),
      WifiSetupStage.wifiBusy => (_Link.connected, _Link.configuring),
      WifiSetupStage.wifiConnected => (_Link.connected, _Link.connected),
      WifiSetupStage.wifiDisconnected => (_Link.connected, _Link.disconnected),
    };
    return Semantics(
      key: _feedback,
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.symmetric(vertical: compact ? 9 : 14),
            decoration: BoxDecoration(
              color: consoleBlack,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                _indicator(Icons.bluetooth_rounded, '蓝牙', bluetooth),
                Container(height: 24, width: 1, color: consoleBorder),
                _indicator(Icons.wifi_rounded, 'Wi-Fi', wifi),
              ],
            ),
          ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          if (_message != null || _summary != null)
            Padding(
              padding: EdgeInsets.only(top: compact ? 5 : 8),
              child: Text(
                _message ?? _summary!,
                style: TextStyle(
                  fontSize: 13,
                  color: _message == null ? consoleMuted : consoleText,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _indicator(IconData icon, String label, _Link state) => Expanded(
    child: Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: state.color, size: 20),
            const SizedBox(width: 5),
            Text(label, style: const TextStyle(fontSize: 15)),
          ],
        ),
        Text(
          state.label,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: state.color,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final compact = size.height <= 500 && size.width >= 540;
    final scanner = widget.robot.wifiScanner;
    if (_choosing && scanner != null) {
      return WifiPicker(
        scanner: scanner,
        selected: _name.text,
        onSelect: _useNetwork,
        onBack: () => setState(() => _choosing = false),
      );
    }
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        scrollable: true,
        insetPadding: compact
            ? const EdgeInsets.symmetric(horizontal: 16, vertical: 10)
            : size.width < 480
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 24)
            : null,
        titlePadding: compact ? const EdgeInsets.fromLTRB(20, 14, 20, 0) : null,
        title: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            Text(
              '蓝牙配网',
              style: TextStyle(
                fontSize: compact ? 19 : 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              '${widget.device.name} · ${widget.device.sn}',
              style: const TextStyle(fontSize: 14, color: consoleMuted),
            ),
          ],
        ),
        constraints: BoxConstraints.tightFor(width: compact ? 600 : 480),
        contentPadding: compact
            ? const EdgeInsets.fromLTRB(20, 8, 20, 12)
            : const EdgeInsets.fromLTRB(24, 16, 24, 16),
        actionsPadding: compact
            ? const EdgeInsets.fromLTRB(16, 4, 16, 10)
            : null,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_useFields) ...[
              _status(compact),
              SizedBox(height: compact ? 10 : 18),
              _fields(compact),
            ] else ...[
              if (widget.robot.demo)
                const Text(
                  '离线演示只模拟流程，不扫描附近设备，也不收集 Wi-Fi 密码。',
                  style: TextStyle(fontSize: 13, color: consoleMuted),
                ),
              if (_busy) const LinearProgressIndicator(),
              if (_message != null)
                Padding(
                  key: _feedback,
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(liveRegion: true, child: Text(_message!)),
                ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              if (_busy) unawaited(widget.robot.cancelProvisioning());
              Navigator.of(context).pop();
            },
            child: Text(_busy ? '停止等待' : '关闭'),
          ),
          OutlinedButton(
            onPressed: _busy ? null : () => _start(false),
            child: const Text('检查连接'),
          ),
          FilledButton(
            onPressed: _busy ? null : () => _start(true),
            child: Text(widget.robot.demo ? '模拟配网' : '配置 Wi-Fi'),
          ),
        ],
      ),
    );
  }
}

enum _Link {
  pending('待检测', consoleMuted),
  checking('检测中', consoleText),
  connecting('连接中', consoleText),
  configuring('配网中', consoleText),
  connected('已连接', consoleAccent),
  disconnected('未连接', Color(0xffffb65c)),
  unknown('未确认', consoleMuted);

  const _Link(this.label, this.color);
  final String label;
  final Color color;
}
