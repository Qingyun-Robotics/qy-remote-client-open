// 可替换的控制界面。只通过公开 SDK 发起操作，画面与控制由同一会话管理。
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'robot.dart';
import 'official/control/audio_panel.dart';
import 'official/desktop_style.dart';
import 'official/control/camera_panel.dart';
import 'official/control/control_glass.dart';
import 'official/control/control_workspace.dart';
import 'official/control/floating_joystick.dart';
import 'official/control/key_hint.dart';
import 'official/control/robot_gain_slider.dart';

part 'official/remote_view.dart';
part 'desktop_controls.dart';
part 'gamepad_controls.dart';
part 'official/desktop_remote.dart';
part 'official/network_dialog.dart';

enum _Speed {
  low('低速', 40, '0.6', '0.4', '0.3', '0.6'),
  standard('标准', 70, '1.5', '0.8', '0.6', '1.5'),
  high('高速', 100, '3.8', '1.5', '1.0', '3.0');

  const _Speed(
    this.label,
    this.x1Percent,
    this.forward,
    this.reverse,
    this.lateral,
    this.yaw,
  );
  final String label, forward, reverse, lateral, yaw;
  final int x1Percent;

  int get stickPercent => switch (this) {
    low => 50,
    standard => 75,
    high => 100,
  };

  // Genisom sends scaled axes. Only the wheeled X1 sends its ratio separately.
  List<double> scaledAxes(List<double> axes, {required bool genisom}) {
    final percent = genisom ? stickPercent : x1Percent;
    return [
      for (final v in axes)
        if (!genisom && v.abs() * percent / 100 < 0.05)
          0
        else
          v * percent / 100,
    ];
  }
}

const _blue = Color(0xff008d7e);
const _mint = Color(0xff04dec1);
const _muted = Color(0xffb6b6bb);
const _panel = Color(0xff212124);
const _background = Color(0xff111113);
const _red = Color(0xffe13446);

// 方向按钮滑出即释放，虚拟摇杆则持续跟踪原触点。失焦或画面中断会清空输入。
typedef _Direction = (String, IconData, List<double>);

const _directions = <_Direction>[
  ('左转', Icons.rotate_left_rounded, [0, 0, -.4, 0]),
  ('前进', Icons.arrow_upward_rounded, [0, .4, 0, 0]),
  ('右转', Icons.rotate_right_rounded, [0, 0, .4, 0]),
  ('左移', Icons.arrow_back_rounded, [-.4, 0, 0, 0]),
  ('右移', Icons.arrow_forward_rounded, [.4, 0, 0, 0]),
  ('后退', Icons.arrow_downward_rounded, [0, -.4, 0, 0]),
];

enum _Pane { pad, tools, broadcast }

class ControlPage extends StatefulWidget {
  const ControlPage({
    super.key,
    required this.robot,
    required this.device,
    this.compact = false,
    this.onTransfer,
    this.onMonitor,
    this.openNetwork = false,
  });
  final bool openNetwork;
  final Future<bool> Function(bool, {required bool showNetwork})? onTransfer;
  final Future<void> Function(bool)? onMonitor;
  final bool compact;
  final RobotSdk robot;
  final RobotDevice device;

  @override
  State<ControlPage> createState() => _ControlPageState();
}

class _ControlPageState extends State<ControlPage>
    with WidgetsBindingObserver, VirtualJoystickPreference<ControlPage> {
  final _text = TextEditingController();
  final _statusAge = Stopwatch();
  final _inputAge = Stopwatch();
  late final Timer _watch;
  Listenable? _controlUpdates;
  bool _pollQueued = false;

  void _controlChanged() {
    if (_polling) {
      _pollQueued = true;
    } else {
      unawaited(_poll());
    }
  }

  Timer? _repeat;
  _Pane _pane = _Pane.pad;
  Map<String, dynamic> _status = {};
  // 运动和按住喊话分别持有输入，只有会话中断才一起清除。
  int? _motionPointer, _talkPointer;
  bool get _holding => _motionPointer != null || _talkPointer != null;
  _Direction? _motion;
  // 全屏界面允许每侧一个触点。两侧共用一次运动会话和一个续发计时器。
  final _hands = <int, int>{};
  final _heldKeys = <PhysicalKeyboardKey>{};
  StreamSubscription<GamepadSample?>? _gamepadSubscription;
  StreamSubscription<GamepadKey?>? _padKeySubscription;
  final _padHeld = <GamepadButton>{};
  bool _padTalking = false;
  _Speed? _padPreview;
  Timer? _gamepadTimeout;
  Timer? _centerReminder, _centerSampleTimeout;
  bool _showCenterReminder = false;
  bool _gamepadActive = false, _gamepadArmed = false;
  // Only a real neutral from a moving physical pad opens this window. Never
  // retain a direction or dispatch motion from a receipt callback.
  int? _padReleaseEpoch;
  bool _gearNeedsCenter = false;
  // 每次按下分配独立的会话标识。迟到的回执不能中断下一次按键。
  int _inputId = -1;
  PhysicalKeyboardKey? _modeKey;
  bool _windowBusy = false;
  bool _phoneFullscreen = false;
  void _setPhoneFullscreen(bool value) =>
      setState(() => _phoneFullscreen = value);
  final _positions = [Offset.zero, Offset.zero];
  Future<void> Function()? _sampleNow;
  _OverlayPanel? _overlay;
  bool _pickerMonitorOnly = false;
  int _obstacleRequest = 0;
  bool _obstacleBusy = false;
  bool? _obstacleOpen, _obstacleAvailable;
  String? _obstacleNote;
  bool get _showObstacle => _wheel && !_localRoute && !_upperOnly;

  bool _stay = false, _panelBusy = false, _confirmNetwork = false;
  RobotNetwork? _network;
  String? _desktopNetwork;
  String? _networkNote;
  late bool _openNetworkWhenReady = widget.openNetwork;
  Timer? _networkCooldown;
  int _networkEpoch = 0;
  bool _dualUplink = false, _toolbarSwitch = false;
  // The dialog can close at any time. Keep its last confirmed toolbar
  // sample separate from the editable selection, and expire it on a failed read.
  RobotNetwork? _uplinks;
  String? _routeTarget;
  int _routeChecks = 0;
  bool _networkPending = false, _networkStale = false;
  RobotLights? _lamp;
  double? _speakerGain, _gainDraft;
  Timer? _gainCooldown;
  Future<void>? _gainRead;
  int _gainView = 0;
  bool _gainUnavailable = false;
  String? _gainMessage;
  bool _motionStarted = false;
  int _revision = 0;
  bool _active = true, _focused = true, _visible = true;
  bool _leaving = false, _closing = false, _working = false, _polling = false;
  bool _speaking = false, _micOpening = false, _micUnavailable = false;
  Future<void>? _stopping, _micClosing;
  bool _checkingStop = false;
  String? _notice, _lock;

  bool get _foreground => _active && _focused && _visible && !_leaving;
  bool get _fresh =>
      _statusAge.isRunning && _statusAge.elapsedMilliseconds < 950;
  String? get _fault {
    final message = _status['error'];
    return message is String && message.isNotEmpty ? message : null;
  }

  bool get _ready =>
      _foreground &&
      _fresh &&
      _lock == null &&
      _fault == null &&
      _status['ready'] == true;
  int get _videoEpoch => widget.robot.controlVideoEpoch;
  bool get _videoRecovering =>
      _status['videoRecovering'] == true &&
      _status['ready'] == true &&
      _fault == null &&
      _sameAttachment;
  bool get _video => !_videoRecovering && _status['video'] == true;

  static const _deviceLabelLimit = 4;

  String get _controlDeviceLabel {
    final name = widget.device.name.trim();
    final sn = widget.device.sn.trim();
    // Cloud and LAN discovery can supply the SN as the default device name.
    if (name.isEmpty || name == '未命名' || name == sn) {
      return sn.characters.takeLast(_deviceLabelLimit).toString();
    }
    return name;
  }

  Widget _controlDeviceText({
    required double fontSize,
    required Color color,
    FontWeight weight = FontWeight.w700,
  }) {
    final label = _controlDeviceLabel;
    return Tooltip(
      message: label,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: _deviceLabelLimit * fontSize),
        child: FittedBox(
          alignment: Alignment.centerLeft,
          fit: BoxFit.scaleDown,
          child: Text(
            label.characters.take(_deviceLabelLimit).toString(),
            key: const Key('control-device-label'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: fontSize,
              fontWeight: weight,
            ),
          ),
        ),
      ),
    );
  }

  late final _localRoute = widget.robot.usesLan(widget.device.sn);
  late final _upperOnly = widget.robot.isDesktop && widget.device.upperOnly;
  late final _requestedChassis = widget.device.chassis;
  RobotChassis? _liveChassis;
  _Speed _speed = _Speed.low;
  String get _movementMode =>
      _allows('move') && (!_allows('stay') || _stay) ? 'move' : 'stay';

  bool get _x1Gears => _liveChassis?.isX1 == true && _allows('joystick');
  bool get _x1Wheel =>
      _liveChassis?.isX1 == true &&
      _liveChassis?.model == 'miniQuadW' &&
      _liveChassis?.variant == 'wheeled';
  bool get _wheel =>
      _bodyReceipts && _x1Wheel && (_allows('stand') || _allows('move'));
  String get _wheelKeys =>
      _allows('stand') ? (_allows('move') ? '↑ 站起或 ← 移动' : '↑ 站起') : '← 移动';
  // Taking control never changes posture. Only an explicit body command
  // can require a new posture confirmation in the current control page.
  bool _wheelPostureBlocked = false, _wheelCentering = false;
  bool get _wheelReady => _wheel && !_wheelPostureBlocked;
  int _wheelRevision = 0;
  String? _wheelPending, _resetRejection;

  void _dropWheel() {
    _padReleaseEpoch = null;
    if (_wheelPending != null) _notice = null;
    _wheelRevision++;
    _wheelCentering = false;
    _wheelPending = null;
  }

  // One neutral frame per accepted posture. Neither the initial deflection
  // nor a stick held during this receipt may start movement.
  Future<void> _confirmWheelCenter() async {
    final label = _wheelPending;
    if (label == null ||
        _wheelCentering ||
        !_foreground ||
        !_bodyReady ||
        (_gamepadSubscription != null && !_gamepadArmed))
      return;
    final revision = _wheelRevision;
    setState(() {
      _wheelCentering = true;
      _notice = '$label已受理';
    });
    try {
      await widget.robot.stop().timeout(const Duration(seconds: 3));
      if (!mounted || revision != _wheelRevision) return;
      if (!_bodyReady || !_foreground) {
        _dropWheel();
        return;
      }
      setState(() {
        _wheelPostureBlocked = false;
        _notice = null;
      });
    } catch (e) {
      if (!_exitIfExpired(e) && mounted && revision == _wheelRevision) {
        _message('回中未确认，请核实后重新按 $_wheelKeys');
      }
    } finally {
      if (mounted && revision == _wheelRevision) {
        setState(() {
          _wheelCentering = false;
          _wheelPending = null;
        });
      }
    }
  }

  bool get _genisomGears =>
      widget.robot.isPhoneConsole &&
      _liveChassis?.driver == 'genisom_sdk' &&
      _allows('joystick');
  bool get _fullStickRange => _x1Wheel || _genisomGears;
  bool get _percentGears => _x1Gears || _genisomGears;
  String get _gearKey => _genisomGears
      ? 'genisom'
      : _x1Gears
      ? 'x1'
      : 'go2';
  bool get _hasGears =>
      _percentGears ||
      (_liveChassis?.isGo2 == true && _liveChassis!.go2SpeedLevels);
  // Only the current physical gesture may continue during preview. A
  // new push cannot begin through the picker, even after a valid stop.
  bool get _canPreviewGear =>
      _inputAvailable &&
      _movable &&
      _hasGears &&
      (_motionIdle || (widget.robot.isPhoneConsole && _gamepadActive)) &&
      _heldKeys.isEmpty &&
      _hands.isEmpty;
  bool get _canShift => _canPreviewGear && _motionIdle && !_gearNeedsCenter;

  void _pickSpeed(_Speed speed) {
    if (_canShift) {
      _selectSpeed(speed);
    } else if (_canPreviewGear) {
      setState(() => _padPreview = speed);
    }
  }

  void _selectSpeed(_Speed speed) {
    if (!_canShift || _overlay != _OverlayPanel.speed) return;
    setState(() => _speed = speed);
    _openOverlay(null);
  }

  // Preview a gear without applying it until the next explicit confirmation.
  void _padSpeedKey(GamepadButton button) {
    if (button == GamepadButton.left) {
      _openOverlay(null);
      return;
    }
    if (!_canPreviewGear) return;
    final current = _padPreview ?? _speed;
    if (button == GamepadButton.right) {
      _selectSpeed(current);
    } else if (button == GamepadButton.up || button == GamepadButton.down) {
      final next = current.index + (button == GamepadButton.up ? -1 : 1);
      if (next >= 0 && next < _Speed.values.length) {
        setState(() => _padPreview = _Speed.values[next]);
      }
    }
  }

  bool _sessionStarted = false, _transferred = false, _handedOff = false;
  bool get _hasTools => !_localRoute || _status['localTools'] == true;
  bool _mountingLease = false;
  bool get _sameAttachment =>
      _requestedChassis?.sameAttachment(_liveChassis) ?? (_liveChassis == null);
  bool get _stopRecovering =>
      _status['stopRecovering'] == true &&
      _status['ready'] == true &&
      _status['dog'] == false &&
      _fault == null &&
      _sameAttachment;
  bool _confirmReset = false, _siteChecked = false;
  int _leaseGeneration = 0, _emergencyRequest = 0;
  bool _needsReset = false, _openResetWhenReady = false;
  bool _canRenewForReset = false;
  // Retain only presentation data, never a ready flag or video epoch.
  String? _resetNetwork;
  bool _resetTransition = false, _resetUnconfirmed = false;
  // A pending body receipt must never suspend the viewer or telemetry.
  String? _bodyPending;
  bool _sawPrimary = false;
  bool get _streamLive =>
      _status['streamLive'] == true ||
      (!_status.containsKey('streamLive') && _video);
  bool get _inputInterrupted => _status['inputInterrupted'] == true;
  bool get _resetInPlace => _bodyReceipts && _status['resetInPlace'] == true;
  bool get _bodyReceipts =>
      widget.robot.isDesktop && _status['bodyReceipts'] == true;
  bool get _boardLatched =>
      !_upperOnly &&
      (_needsReset || (_bodyReceipts && _status['emergencyLatched'] == true));
  bool get _bodyReady =>
      !_boardLatched && _bodyPending == null && _bodyConnected;
  bool get _bodyConnected =>
      !_upperOnly &&
      _ready &&
      _video &&
      !_inputInterrupted &&
      widget.device.enabled &&
      widget.device.supportsControl &&
      _status['dog'] == true &&
      _sameAttachment &&
      (_liveChassis?.ready ?? true) &&
      _liveChassis?.monitorOnly != true;
  bool _allows(String name) =>
      _liveChassis?.allows(name) ??
      (_requestedChassis == null &&
          const {'stand', 'move', 'stay', 'joystick'}.contains(name));
  bool get _movable => _bodyReady && _allows('joystick');

  // 使用接管后的实时能力，不能用登记型号推断当前支持的动作。
  Map<String, String> get _postures => {
    if (_allows('stand')) 'stand': widget.compact ? '站起' : '站立',
    if (_allows('lie')) 'lie': '趴下',
    if (_allows('move')) 'move': '移动模式',
    if (_allows('stay')) 'stay': _liveChassis?.isGo2 == true ? '平衡站立' : '原地模式',
    if (_allows('lowSpeed')) 'lowSpeed': '低速',
  };
  bool get _inputAvailable =>
      !_stopRecovering &&
      !_videoRecovering &&
      !_panelBusy &&
      !_working &&
      !_wheelCentering;
  bool get _motionIdle => _motionPointer == null && _stopping == null;
  bool get _talkIdle =>
      _talkPointer == null && !_micOpening && _micClosing == null;
  bool get _idle => _inputAvailable && _motionIdle && _talkIdle;
  bool get _canMove =>
      _inputAvailable &&
      (!_wheel || _wheelReady) &&
      _motionIdle &&
      _movable &&
      _overlay == null &&
      _pane == _Pane.pad;
  bool get _canTalk =>
      _inputAvailable &&
      _talkIdle &&
      _ready &&
      _video &&
      _overlay == null &&
      _pane == _Pane.pad;
  bool get _sticksEnabled =>
      _canMove || (_hands.isNotEmpty && _movable && _overlay == null);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.robot.consoleLayout) {
      FocusManager.instance.addEarlyKeyEventHandler(_onDesktopKey);
      FocusManager.instance.addListener(_onDesktopFocus);
      final state = WidgetsBinding.instance.lifecycleState;
      _active = state == null || state == AppLifecycleState.resumed;
      if (widget.robot.isPhoneConsole) {
        _padKeySubscription = widget.robot.gamepadKeys?.listen(
          _onPadKey,
          onError: (Object _) => _onPadKey(null),
          onDone: () => _onPadKey(null),
        );
      }
      _gamepadSubscription = widget.robot.gamepad?.listen(
        _onGamepad,
        onError: (Object _) => _onGamepad(null),
        onDone: () => _onGamepad(null),
      );
    }
    _controlUpdates = widget.robot.controlUpdates;
    _controlUpdates?.addListener(_controlChanged);
    _watch = Timer.periodic(const Duration(milliseconds: 400), (_) => _poll());
    WidgetsBinding.instance.addPostFrameCallback((_) => _poll());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = ModalRoute.isCurrentOf(context) ?? true;
    if (!_visible) _interrupt();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (!_active) _interrupt();
    if ((widget.robot.isDesktop && state == AppLifecycleState.hidden) ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_leave());
    }
    if (_active) unawaited(_poll());
  }

  @override
  Future<ui.AppExitResponse> didRequestAppExit() async {
    if (widget.robot.isDesktop && mounted) {
      _interrupt();
      await _leave();
      if (mounted && !_closing) return ui.AppExitResponse.cancel;
    }
    return ui.AppExitResponse.exit;
  }

  @override
  void didChangeViewFocus(ui.ViewFocusEvent event) {
    if (event.viewId != View.of(context).viewId) return;
    _focused = event.state == ui.ViewFocusState.focused;
    if (!_focused) _interrupt();
    if (_focused) unawaited(_poll());
  }

  @override
  void didChangeMetrics() {
    // 旋转屏幕时旧触点不能在新布局继续发出动作。
    _padReleaseEpoch = null;
    if (_holding) unawaited(_release());
  }

  void _interrupt() {
    _dropWheel();
    _padPreview = null;
    _openResetWhenReady = false;
    _confirmReset = _siteChecked = false;
    _modeKey = null;
    _revision++;
    _openNetworkWhenReady = false;
    if (widget.robot.consoleLayout &&
        (_overlay == _OverlayPanel.status ||
            _overlay == _OverlayPanel.connection ||
            _overlay == _OverlayPanel.network)) {
      _overlay = null;
      _confirmNetwork = false;
    }
    _invalidateNetworkRead();
    _resetGains();
    _statusAge.stop();
    if (_holding) unawaited(_release());
  }

  Future<void> _poll() async {
    if (!mounted ||
        !_foreground ||
        _polling ||
        _mountingLease ||
        _checkingStop ||
        _lock != null)
      return;
    _polling = true;
    final revision = _revision;
    Map<String, dynamic> next;
    try {
      next = await widget.robot.status().timeout(
        const Duration(milliseconds: 800),
      );
    } catch (e) {
      if (_exitIfExpired(e)) return;
      next = {'error': _error(e)};
    } finally {
      _polling = false;
      if (_pollQueued) {
        _pollQueued = false;
        scheduleMicrotask(_controlChanged);
      }
    }
    if (!mounted || !_foreground || revision != _revision || _lock != null)
      return;
    _acceptStatus(next);
  }

  void _acceptStatus(Map<String, dynamic> next) {
    // 短暂断画可能完全落在两次轮询之间。即使已重新出画也要作废旧触点。
    final epoch = next['videoEpoch'];
    final changed = _sessionStarted && epoch is int && epoch != _videoEpoch;
    final wasRecovering = _videoRecovering;
    _statusAge
      ..reset()
      ..start();
    setState(() {
      _status = next;
      if (_streamLive) _sawPrimary = true;
      if (_fault != null || (_ready && _bodyPending == null)) {
        _resetTransition = false;
        _resetNetwork = null;
      }
      _liveChassis = RobotChassis.read(
        next,
        preference: widget.device.bodyPreference,
      );
      if (_wheel && _boardLatched) _wheelPostureBlocked = true;
      // A normal status poll on another driver must not revoke its
      // pending pad release. Invalidated sessions still clear all input.
      if (!_bodyReady ||
          changed ||
          _stopRecovering ||
          _videoRecovering ||
          (_padReleaseEpoch != null && !_padResumeReady)) {
        _dropWheel();
      }
      if (!_hasGears ||
          !_sameAttachment ||
          next['ready'] != true ||
          _boardLatched) {
        _speed = _Speed.low;
        if (_overlay == _OverlayPanel.speed) _overlay = null;
      }
      // 原生视频控件挂载前可能仍返回上一会话的退出原因。
      // 本次接管就绪后，明确报告的会话故障不能由迟到帧解除。
      if (next['ready'] == true) _sessionStarted = true;
      if (_sessionStarted && next.containsKey('ready') && _fault != null) {
        _lock ??= _fault;
      } else if (_sessionStarted &&
          _liveChassis?.isX1 == true &&
          _liveChassis?.monitorOnly == true) {
        _lock ??= 'X1 已切换为只读，请退出控制';
      } else if ((next['ready'] == true || next.containsKey('chassis')) &&
          !_sameAttachment) {
        _lock ??= '底盘已更换或重新连接，请确认设备后重新接管';
      } else if (next['stopRecovering'] == true && !_stopRecovering) {
        _lock ??= '停止未确认，请现场检查并退出';
      }
      if (_stopRecovering) _notice = null;
      if (changed || _videoRecovering || wasRecovering) {
        _notice = widget.robot.isDesktop ? null : '画面已恢复，请松手后重新操作';
        _confirmNetwork = false;
      }
      // A monitor-only choice must not turn into a control transfer on recovery.
      if (_lock != null ||
          (_overlay == _OverlayPanel.connection &&
              (_pickerMonitorOnly != _monitorOnlySwitch ||
                  _actualLan != _localRoute))) {
        _overlay = null;
      }
      if (!_video) _modeKey = null;
      if (_overlay == _OverlayPanel.volume && (changed || !_ready || !_video)) {
        _resetGains();
      }
      if (!_bodyConnected || !_bodyReceipts || !_boardLatched) {
        if (widget.robot.isDesktop && _overlay == _OverlayPanel.status) {
          _overlay = null;
        }
        _confirmReset = _siteChecked = false;
      } else if (_openResetWhenReady && _idle && _overlay == null) {
        _openResetWhenReady = false;
        _overlay = _OverlayPanel.status;
        _confirmReset = true;
        _siteChecked = false;
      }
    });
    if (_lock != null) {
      unawaited(_release(brake: next['ready'] == true && !_sameAttachment));
      return;
    }
    if (next['talkInterrupted'] == true && _talkPointer != null) {
      unawaited(_releaseTalk());
      _message('对讲已中断，请重新按住喊话');
    }
    if (_holding &&
        (changed ||
            _inputInterrupted ||
            !_ready ||
            !_video ||
            (_motion != null && !_movable))) {
      unawaited(_release());
    }
    // _release 在返回 Future 前同步取消续发并清除两侧摇杆。
    if (_ready && epoch is int) widget.robot.controlVideoEpoch = epoch;
    _sampleGains();
    if (_openNetworkWhenReady && !_localRoute && _ready && _video && _idle) {
      _openNetworkWhenReady = false;
      // Carry only the request to view the dialog, never a network change.
      if (_overlay == null && !_boardLatched)
        _openOverlay(_OverlayPanel.network);
    }
    // Android's SDK accepts a network query only at rest. Do not poll while
    // the operator is holding a direction or interacting with another tool.
    if (widget.robot.consoleLayout &&
        (!widget.robot.demo || widget.robot.isPhoneConsole) &&
        !_localRoute) {
      if (!_ready && _status['motionRenewing'] != true) {
        _desktopNetwork = null;
        _invalidateNetworkRead();
      } else if (_ready &&
          (widget.robot.isDesktop || (_idle && _overlay == null)) &&
          _overlay != _OverlayPanel.network &&
          !_networkPending &&
          !_working &&
          (!_confirmNetwork || _dualUplink) &&
          _status['motionRenewing'] != true &&
          _networkCooldown == null) {
        unawaited(_sampleDesktopNetwork(_revision));
      }
    }
  }

  void _invalidateNetworkRead() {
    _networkEpoch++;
    _uplinks = null;
    _networkCooldown?.cancel();
    _networkCooldown = null;
    _routeTarget = null;
    _routeChecks = 0;
  }

  int? _signalDbm(RobotNetwork? data, bool wifi) {
    if (!_ready || data == null) return null;
    if (!wifi) {
      return data.cellularOnline == true && data.cellularGeneration != null
          ? data.cellularRsrpDbm
          : null;
    }
    final rssi = _status['wifiRssiDbm'];
    return data.wifiConnected &&
            data.wifiOnline == true &&
            rssi is num &&
            rssi >= -120 &&
            rssi <= -1
        ? rssi.round()
        : null;
  }

  // Display bands only. RSSI and RSRP are different measurements.
  Color _signalColor(int? dbm, bool wifi) {
    if (dbm == null) return const Color(0xffa1a6ad);
    if (dbm >= (wifi ? -62 : -90)) return const Color(0xff60ec9a);
    if (dbm <= (wifi ? -72 : -110)) return const Color(0xffff8585);
    return const Color(0xffffb45f);
  }

  // A preference ACK may precede the route change. Keep tracking the actual
  // uplink across panel changes, without guessing it from the selected card.
  void _recordUplink(RobotNetwork? sample, {bool? requestedWifi}) {
    if (sample != null) _dualUplink = sample.dual;
    _uplinks = _dualUplink ? sample : null;
    if (requestedWifi != null && _dualUplink) {
      _routeTarget = requestedWifi ? 'wifi' : 'cellular';
      _routeChecks = 5;
    } else if (_routeChecks > 0) {
      _routeChecks--;
    }
    if (_routeChecks == 0 ||
        sample != null &&
            (!sample.dual ||
                sample.network == _routeTarget ||
                sample.preferredNetwork != _routeTarget ||
                (sample.preferWifi
                        ? sample.wifiOnline
                        : sample.cellularOnline) ==
                    false)) {
      _routeTarget = null;
      _routeChecks = 0;
    }
    _desktopNetwork = sample == null && _dualUplink
        ? 'confirming'
        : _routeTarget != null
        ? 'switching'
        : sample?.displayNetwork;
    // The existing 400 ms status loop starts at most one passive request.
    // Count from completion so a slow tunnel cannot create a request queue.
    final delay = switch (sample) {
      _ when _routeTarget != null => const Duration(milliseconds: 800),
      _ when _dualUplink => const Duration(seconds: 2),
      null => const Duration(seconds: 3),
      _ when _overlay == _OverlayPanel.network => const Duration(seconds: 6),
      _ => const Duration(seconds: 15),
    };
    _networkCooldown?.cancel();
    _networkCooldown = Timer(delay, () => _networkCooldown = null);
  }

  // A read-only sample never opens a tool or brakes the robot. Do not let a
  // slow management request block the independent control / stop heartbeat.
  Future<void> _sampleDesktopNetwork(int revision) async {
    _networkPending = true;
    final epoch = _networkEpoch;
    RobotNetwork? sample;
    try {
      sample = await widget.robot.networkStatus();
    } catch (e) {
      // A missing sample cannot confirm a route or invalidate control.
      if (mounted && revision == _revision && _foreground && _exitIfExpired(e))
        return;
    } finally {
      _networkPending = false;
    }
    if (mounted && revision != _revision) _invalidateNetworkRead();
    if (mounted &&
        revision == _revision &&
        _ready &&
        !_localRoute &&
        _networkEpoch == epoch) {
      setState(() {
        _recordUplink(sample);
        if (_overlay == _OverlayPanel.network) {
          _networkStale = sample == null;
          if (sample != null) {
            if (_network?.preferredNetwork != sample.preferredNetwork)
              _confirmNetwork = false;
            _network = sample;
            _networkNote = _routeTarget != null ? '正在确认当前出口' : null;
          } else {
            _confirmNetwork = false;
            _networkNote = _network == null ? '正在重连上装，稍后自动刷新' : '正在重连，显示上次网络状态';
          }
        }
      });
    }
  }

  // SDK 标记登录失效后，先释放当前会话。上级页面刷新设备时会返回登录页。
  bool _exitIfExpired(Object error) {
    if (error is! RobotException || !error.expired) return false;
    if (mounted && !_leaving) unawaited(_leave());
    return true;
  }

  String _error(Object error) =>
      error is RobotException ? error.toString() : '请求未完成，请检查连接';

  void _message(String message, {int? epoch}) {
    if (!mounted || _leaving || _lock != null) return;
    if (epoch != null &&
        (epoch != _videoEpoch || _videoRecovering || _stopRecovering)) {
      return;
    }
    setState(() => _notice = message);
  }

  static const _stickDeadZone = StickPosition.deadZone;
  // 越疆 30 ms，其余 20 ms。实体杆的续报只用于判断输入是否仍有效。
  Duration get _stickPeriod => Duration(milliseconds: _x1Wheel ? 30 : 20);

  _Direction get _combined {
    final fullRange = _fullStickRange;
    double axis(double v) => v.abs() < _stickDeadZone
        ? 0
        : fullRange
        ? v
        : v * 0.4;
    return (
      '摇杆控制中',
      Icons.gamepad_outlined,
      [
        // 左杆横移和前后，右杆转向。SDK 轴序为右移、前进、右转、保留。
        axis(_positions[0].dx),
        axis(_positions[0].dy),
        axis(_positions[1].dx),
        0,
      ],
    );
  }

  // Missing input is not evidence of a deflected stick. Only remind on
  // continuous, fresh deflection that cannot resume the previous gesture.
  // These timers never activate input, acknowledge a stop, or send a command.
  void _clearCenterReminder() {
    _centerSampleTimeout?.cancel();
    _centerReminder?.cancel();
    _centerReminder = null;
    if (mounted && _showCenterReminder) {
      setState(() => _showCenterReminder = false);
    }
  }

  void _onGamepad(GamepadSample? sample) {
    if (!mounted) return;
    _consumeGamepad(sample);
    if (sample == null ||
        _padReleaseEpoch != null ||
        _gamepadArmed ||
        _gamepadActive ||
        !_foreground ||
        !_hasGears ||
        _boardLatched ||
        _lock != null ||
        _leaving) {
      _clearCenterReminder();
      return;
    }
    _centerSampleTimeout?.cancel();
    _centerSampleTimeout = Timer(
      const Duration(milliseconds: 250),
      _clearCenterReminder,
    );
    _centerReminder ??= Timer(const Duration(milliseconds: 500), () {
      if (mounted && _foreground && !_gamepadArmed && !_gamepadActive) {
        setState(() => _showCenterReminder = true);
      }
    });
  }

  bool get _padResumeReady =>
      widget.robot.isPhoneConsole &&
      _foreground &&
      _bodyReceipts &&
      (_wheelReady ||
          (_status['padStopResume'] == true &&
              _liveChassis?.generation.isNotEmpty == true &&
              (_genisomGears ||
                  (_liveChassis?.isGo2 == true &&
                      _liveChassis!.go2SpeedLevels)) &&
              _allows('stop') &&
              _allows('emergency'))) &&
      _wheelPending == null &&
      _movable &&
      _inputAvailable &&
      !_editing &&
      _overlay == null &&
      _pane == _Pane.pad &&
      (ModalRoute.of(context)?.isCurrent ?? false);

  void _watchGamepad() {
    _gamepadTimeout?.cancel();
    _gamepadTimeout = Timer(
      const Duration(milliseconds: 250),
      () => _onGamepad(null),
    );
  }

  void _consumeGamepad(GamepadSample? sample) {
    final centered = sample != null && sample.centered;
    // No sample yet is an idle controller, not an interrupted gesture.
    final gearWasBlocked = _gearNeedsCenter;
    if (sample != null) _gearNeedsCenter = !centered;
    if (sample == null || centered) {
      _gamepadTimeout?.cancel();
      if (sample == null || _stopping == null) _padReleaseEpoch = null;
      final refresh =
          _hasGears &&
          !_gamepadActive &&
          (_gamepadArmed != centered || gearWasBlocked != _gearNeedsCenter);
      _gamepadArmed = centered;
      if (refresh) setState(() {});
      if (_gamepadActive) {
        unawaited(_releaseMotion(padNeutral: centered && _padResumeReady));
      }
      if (centered && _wheelPending != null) unawaited(_confirmWheelCenter());
      return;
    }

    // A fresh push during a normal release can continue across its own
    // receipt. The axes are read only from a subsequent live sample.
    final start = !_gamepadActive;
    final afterRelease = _padReleaseEpoch == _videoEpoch && _padResumeReady;
    final armed = _gamepadArmed || afterRelease;
    _gamepadArmed = false;
    if (afterRelease && _stopping != null) {
      _watchGamepad();
      return;
    }
    _padReleaseEpoch = null;
    if (_overlay == _OverlayPanel.speed && !gearWasBlocked) setState(() {});
    if (!(_foreground && _movable && _inputAvailable) ||
        _editing ||
        (_overlay != null && !(_overlay == _OverlayPanel.speed && !start)) ||
        _pane != _Pane.pad ||
        !(ModalRoute.of(context)?.isCurrent ?? false)) {
      if (_gamepadActive) unawaited(_releaseMotion());
      return;
    }
    if (start && (!armed || !_canMove)) {
      // Other blocked inputs still need a new neutral edge.
      if (_hasGears && armed) setState(() {});
      if (_wheel &&
          _idle &&
          _bodyReady &&
          _wheelPending == null &&
          armed &&
          !_wheelReady) {
        _message('请先按 $_wheelKeys，再推摇杆');
      }
      return;
    }
    _watchGamepad();
    final left = _fullStickRange
        ? sample.left
        : sample.left / math.max(1.0, sample.left.distance);
    final right = Offset(sample.turn, 0);
    if (!start && _positions[0] == left && _positions[1] == right) return;
    _positions[0] = left;
    _positions[1] = right;
    if (start) {
      _gamepadActive = true;
      _holdMotion(--_inputId, _combined, period: _stickPeriod);
    } else {
      // Reuse the touch sampler and its speed level. No second command loop.
      setState(() => _motion = _combined);
    }
  }

  void _keyboardMotion() {
    if (_heldKeys.isEmpty) {
      unawaited(_releaseMotion());
      return;
    }
    final axes = List<double>.filled(4, 0);
    final labels = <String>[];
    for (final key in _heldKeys) {
      final direction = _directions[_directionsByKey[key]!];
      labels.add(direction.$1);
      for (var i = 0; i < axes.length; i++) {
        axes[i] += _fullStickRange ? direction.$3[i].sign : direction.$3[i];
      }
    }
    final motion = (
      axes.every((v) => v == 0) ? '方向抵消' : labels.join(' · '),
      Icons.keyboard_outlined,
      axes,
    );
    if (_motionPointer == null) {
      _holdMotion(--_inputId, motion);
      if (_motionPointer == null) _heldKeys.clear();
    } else {
      setState(() => _motion = motion);
      unawaited(_sampleNow?.call());
    }
  }

  void _stickChange(int side, int id, Offset value, bool start) {
    if (!_movable || _overlay != null || _pane != _Pane.pad) return;
    if (start) {
      if (_hands.containsKey(side) || (_hands.isEmpty && !_canMove)) return;
      _hands[side] = id;
    } else if (_hands[side] != id) {
      // 不承接失焦、断流或急停之前的旧手指。
      return;
    }
    _positions[side] = side == 0 ? value : Offset(value.dx, 0);
    if (start && _hands.length == 1) {
      _holdMotion(id, _combined, period: _stickPeriod);
      if (_motionPointer == null) {
        _hands.clear();
        _positions[side] = Offset.zero;
      }
    } else {
      final wasZero = _motion!.$3.every((v) => v == 0);
      setState(() => _motion = _combined);
      if (start || wasZero != _motion!.$3.every((v) => v == 0)) {
        unawaited(_sampleNow?.call());
      }
    }
  }

  void _stickEnd(int side, int id, bool cancelled) {
    if (_hands[side] != id) return;
    if (cancelled || _hands.length == 1) {
      unawaited(_releaseMotion());
      return;
    }
    _hands.remove(side);
    _positions[side] = Offset.zero;
    setState(() => _motion = _combined);
    unawaited(_sampleNow?.call());
  }

  // 每次取最新轴值。调用未返回时不排队，不在停顿后补发旧动作。
  void _holdMotion(
    int pointer,
    _Direction motion, {
    Duration period = const Duration(milliseconds: 100),
  }) {
    if (!_canMove) return;
    _padReleaseEpoch = null;
    final epoch = _videoEpoch;
    setState(() {
      _notice = null;
      _motionPointer = pointer;
      _motion = motion;
    });
    final gear = _hasGears ? _speed : null;
    final wheel = _x1Wheel;
    final genisom = _genisomGears;
    final scaleLocally = genisom || (_x1Gears && !wheel);
    _inputAge
      ..reset()
      ..start();
    var sending = false;
    var zero = true;
    var braking = false;
    Future<void> sample() async {
      if (_motionPointer != pointer || epoch != _videoEpoch) return;
      if (_pane != _Pane.pad ||
          !_movable ||
          _inputAge.elapsedMilliseconds > 250) {
        await _release();
        return;
      }
      final raw = _motion!.$3;
      final axes = scaleLocally ? gear!.scaledAxes(raw, genisom: genisom) : raw;
      final idle = axes.every((x) => x == 0);
      // 回中或松开最后一个偏移的摇杆时，停止请求不能被尚未返回的运动请求挡住。
      if (braking || (sending && !idle)) return;
      _inputAge.reset();
      if (idle && zero) return;
      zero = idle;
      if (idle) {
        braking = true;
      } else {
        sending = true;
      }
      try {
        if (idle) {
          await _stopMotion();
        } else {
          _motionStarted = true;
          if (wheel) {
            await widget.robot.moveX1(axes, gear!.stickPercent);
          } else if (gear != null && !scaleLocally) {
            await widget.robot.moveGo2(axes, gear.name);
          } else {
            await widget.robot.move(axes);
          }
        }
      } catch (e) {
        if (_exitIfExpired(e)) return;
        if (_motionPointer == pointer && epoch == _videoEpoch) {
          final message = _error(e);
          await _release();
          // Interrupted input is already disarmed. A stale notice must not
          // outlive the release or cover a new direction or a real failure.
          if (widget.robot.isDesktop &&
              const {
                '云端运动指令已过期，请松开后重新操作',
                '方向输入已超时，请松开后重按',
                '操作已过期，请松开后重按',
                '正在确认停车，请松开后重按',
                '运动输入已过期',
              }.contains(message))
            return;
          _message(message, epoch: epoch);
        }
      } finally {
        if (idle) {
          braking = false;
        } else {
          sending = false;
        }
      }
    }

    _sampleNow = sample;
    _repeat = Timer.periodic(period, (_) => sample());
    unawaited(sample());
  }

  void _holdTalk(int pointer, {bool fromPad = false}) {
    if (!_canTalk) return;
    if (_micUnavailable) {
      _message('对讲暂不可用，请检查麦克风');
      return;
    }
    if (!_hasTools) {
      _message('请先更新上装以使用局域网对讲');
      return;
    }
    setState(() {
      _notice = null;
      _padTalking = fromPad;
      _talkPointer = pointer;
      _micOpening = true;
    });
    unawaited(_talk(pointer, _videoEpoch));
  }

  Future<void> _talk(int pointer, int epoch) async {
    try {
      await widget.robot.mic(true);
      if (!mounted || _leaving) return;
      if (_talkPointer != pointer ||
          epoch != _videoEpoch ||
          !_ready ||
          !_video) {
        // 开麦回执可能晚于松手。收尾完成前不允许下一次开麦。
        if (_talkPointer == pointer) {
          await _releaseTalk();
        } else {
          await _closeMic();
        }
      } else {
        setState(() => _speaking = true);
      }
    } catch (e) {
      if (_exitIfExpired(e)) return;
      if (_talkPointer == pointer) {
        await _releaseTalk();
        _message(_error(e), epoch: epoch);
      }
    } finally {
      _micOpening = false;
      if (mounted) setState(() {});
    }
  }

  // 两路都要在第一个 await 前停止。关麦和停车回执不能互相阻塞。
  Future<void> _release({bool brake = false}) async {
    await Future.wait([_releaseMotion(brake: brake), _releaseTalk()]);
  }

  Future<void> _releaseTalk() {
    if (_talkPointer == null) return _micClosing ?? Future.value();
    _padTalking = false;
    _talkPointer = null;
    _speaking = false;
    if (mounted) setState(() {});
    return _closeMic();
  }

  Future<void> _closeMic() => _micClosing ??= _stopVoice().whenComplete(() {
    _micClosing = null;
    if (mounted) setState(() {});
  });

  Future<void> _stopVoice() async {
    try {
      await widget.robot.mic(false).timeout(const Duration(seconds: 3));
    } catch (e) {
      if (_exitIfExpired(e) || !mounted || _leaving) return;
      if (widget.robot.isDesktop) {
        _micUnavailable = true;
        _message('对讲关闭异常，请检查麦克风');
      } else {
        _lock ??= '对讲关闭未确认，请检查麦克风并退出';
        unawaited(_releaseMotion());
      }
    }
  }

  Future<void> _releaseMotion({bool brake = false, bool padNeutral = false}) {
    _padReleaseEpoch = null;
    _gamepadTimeout?.cancel();
    _gamepadActive = false;
    final moving = _motionStarted;
    final held = _motionPointer != null;
    _motionStarted = false;
    _repeat?.cancel();
    _motionPointer = null;
    _motion = null;
    _sampleNow = null;
    _hands.clear();
    _heldKeys.clear();
    _positions[0] = _positions[1] = Offset.zero;
    if (mounted && held) setState(() {});
    if (_stopping != null) return _stopping!;
    // SDK 正在等待零帧确认时，只清触点和续发计时器，不再叠加停车请求。
    if (!brake && (!moving || _stopRecovering || _videoRecovering)) {
      return Future.value();
    }
    if (padNeutral && moving && !brake) _padReleaseEpoch = _videoEpoch;
    return _stopMotion(brake: brake);
  }

  Future<void> _stopMotion({bool brake = false}) =>
      _stopping ??= _sendStop(brake).whenComplete(() {
        _stopping = null;
        if (mounted) setState(() {});
      });

  Future<void> _sendStop(bool brake) async {
    if (_upperOnly) return;
    try {
      await widget.robot.stop().timeout(const Duration(seconds: 3));
      if (_padReleaseEpoch != null) {
        if (mounted && _padReleaseEpoch == _videoEpoch && _padResumeReady) {
          widget.robot.discardQueuedStickMotion();
          if (!_gearNeedsCenter) _padReleaseEpoch = null;
        } else {
          _padReleaseEpoch = null;
        }
      }
      if (brake) _message('已发送停止请求');
    } catch (e) {
      _padReleaseEpoch = null;
      if (_exitIfExpired(e) || !mounted || _lock != null) return;
      if (_holding) unawaited(_release());
      if (await _checkStopRecovery()) return;
      _lock ??= '停止未确认，请现场检查并退出';
    }
  }

  Future<bool> _checkStopRecovery() async {
    // Dart 超时与 SDK 返回错误都要核实当前会话，废弃发出停止前的状态读取。
    _checkingStop = true;
    final revision = ++_revision;
    try {
      final next = await widget.robot.status().timeout(
        const Duration(milliseconds: 800),
      );
      if (!mounted || _lock != null || _leaving) return true;
      if (revision != _revision ||
          (next['stopRecovering'] != true && next['videoRecovering'] != true)) {
        return false;
      }
      _acceptStatus(next);
      return _stopRecovering || _videoRecovering;
    } catch (e) {
      return _exitIfExpired(e);
    } finally {
      _checkingStop = false;
    }
  }

  Future<void> _emergency() async {
    if (_upperOnly) return;
    // 等待停车回执期间仍可急停。中断退出，保留当前会话供用户核对结果。
    if (_closing) return;
    _dropWheel();
    _resetRejection = null;
    _revision++;
    _resetNetwork = _localRoute
        ? _status['network'] as String?
        : _desktopNetwork;
    _resetTransition = widget.robot.isDesktop;
    _invalidateNetworkRead();
    final request = ++_emergencyRequest;
    final inPlace =
        _lock == null &&
        (_resetInPlace ||
            (_localRoute &&
                _bodyReceipts &&
                _status['bodyStopInPlace'] == true));
    final mayReset = _bodyReceipts || _needsReset;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _leaving = false;
      _overlay = null;
      _panelBusy = false;
      _confirmReset = _siteChecked = _openResetWhenReady = false;
      _canRenewForReset = false;
      _needsReset = mayReset;
      _resetUnconfirmed = false;
      _modeKey = null;
      _bodyPending = inPlace ? '正在请求急停' : null;
      _lock ??= inPlace ? null : '正在请求急停';
    });
    unawaited(_release());
    try {
      await widget.robot.emergency().timeout(const Duration(seconds: 10));
      if (inPlace &&
          mayReset &&
          mounted &&
          request == _emergencyRequest &&
          !_leaving) {
        final next = await widget.robot.status().timeout(
          const Duration(seconds: 2),
        );
        if (!mounted || request != _emergencyRequest || _leaving) return;
        if (next['emergencyLatched'] != true ||
            next['ready'] != true ||
            !(next['resetInPlace'] == true ||
                (_localRoute && next['bodyStopInPlace'] == true)))
          throw const RobotException('未确认上装急停锁定');
        _bodyPending = null;
        _revision++;
        _acceptStatus(next);
        return;
      }
      if (mounted && !_leaving && request == _emergencyRequest) {
        setState(() {
          _canRenewForReset = mayReset;
          _lock = mayReset ? '已请求急停，请核实现场' : '已请求急停，请确认现场并退出';
        });
      }
    } catch (e) {
      if (_exitIfExpired(e)) return;
      if (mounted && !_leaving && request == _emergencyRequest) {
        setState(() {
          _resetTransition = false;
          _bodyPending = null;
          if (!inPlace || _lock == null) _lock = '急停未确认，请现场停机';
        });
      }
    }
  }

  void _beginReset() {
    if (!_foreground || !_idle || _overlay != null) return;
    if (_canRenewForReset) {
      unawaited(_renewControl(forReset: true));
    } else if (_bodyConnected && _bodyReceipts && _boardLatched) {
      _openOverlay(_OverlayPanel.status);
      _setResetConfirmation(true);
    }
  }

  // 仅供不支持原会话解除的旧版 SDK 使用。
  Future<void> _renewControl({required bool forReset}) async {
    final revision = ++_revision;
    const waiting = '正在核对设备并更新控制连接';
    bool current() =>
        mounted &&
        _foreground &&
        revision == _revision &&
        _lock == waiting &&
        (ModalRoute.of(context)?.isCurrent ?? false);
    setState(() {
      _canRenewForReset = _openResetWhenReady = false;
      _confirmReset = _siteChecked = false;
      _modeKey = null;
      _overlay = null;
      _lock = waiting;
    });
    try {
      await _release();
      if (!current()) return;
      // Reset and renewed control must stay on the confirmed transport.
      final device = await widget.robot.deviceForControl(widget.device.sn);
      if (!current()) return;
      if (device == null ||
          !device.sameAttachment(widget.device) ||
          !device.canTakeControl) {
        throw const RobotException('设备离线、底盘已更换或无控制权限');
      }
      if (widget.robot.usesLan(device.sn) != _localRoute) {
        throw const RobotException('设备连接方式已改变');
      }
      await widget.robot.releaseForReset().timeout(const Duration(seconds: 10));
      if (!current()) return;
      if (!await widget.robot.hasChassisAccess(device)) {
        throw const RobotException('请重新核对底盘授权');
      }
      if (!current()) return;
      setState(() {
        _leaseGeneration++;
        _mountingLease = true;
        _sessionStarted = false;
        _statusAge.stop();
        _status = {
          if (_status['cameras'] != null) 'cameras': _status['cameras'],
          if (_status['power'] != null) 'power': _status['power'],
        };
        _liveChassis = null;
        _speed = _Speed.low;
        _stay = false;
        _network = null;
        _confirmNetwork = false;
        _needsReset = _openResetWhenReady = forReset;
        _notice = forReset ? null : '上装已确认解除急停，请重新按键操作';
        _lock = null;
      });
      // A timer can fire after the old lease is released but before
      // Flutter has mounted the new video and bound its attachment.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _mountingLease = false;
        unawaited(_poll());
      });
    } catch (e) {
      if (_exitIfExpired(e)) return;
      if (current())
        setState(() {
          _resetTransition = false;
          _lock = '${_error(e)}，请核实后重新接管';
        });
    } finally {
      if (mounted && !_leaving && _lock == waiting && revision != _revision) {
        setState(() => _lock = '连接更新已取消，请核实后重新接管');
      }
    }
  }

  // Decide before the first await. Even if video returns during preflight,
  // a recovery click can only change the device's monitoring route.
  bool get _monitorOnlySwitch => !_video || !_ready || _inputInterrupted;
  bool get _canChangeMode =>
      widget.robot.isDesktop &&
      !widget.robot.demo &&
      _foreground &&
      _overlay == null &&
      !_closing &&
      _bodyPending == null &&
      !_panelBusy &&
      !_working &&
      _talkIdle &&
      _motionIdle &&
      !_stopRecovering &&
      (_monitorOnlySwitch
          ? widget.onMonitor != null && (_sessionStarted || _fault != null)
          : _canTransfer);

  bool get _canTransfer =>
      widget.robot.isDesktop &&
      !widget.robot.demo &&
      !_boardLatched &&
      !_offerReset &&
      _overlay == null &&
      !_leaving &&
      _video &&
      _idle &&
      _ready;

  Future<void> _changeControlMode({
    bool showNetwork = false,
    bool? peerAuto,
  }) async {
    if (!_canChangeMode) return;
    final local = !_localRoute;
    final monitor = _monitorOnlySwitch;
    final revision = _revision;
    setState(() => _working = true);
    try {
      bool current() =>
          mounted &&
          _foreground &&
          !_stopRecovering &&
          _bodyPending == null &&
          revision == _revision &&
          _overlay == null &&
          (monitor ||
              (_ready && _video && !_inputInterrupted && !_boardLatched));
      final brake = _ready;
      await _release(brake: brake);
      if (!current() || (brake && _lock != null)) return;
      _message(local ? '正在连接局域网…' : '正在连接云端…');
      await widget.robot.prepareMode(
        local,
        widget.device,
        monitorOnly: monitor,
      );
      if (!current()) return;
      if (!local && peerAuto != null) {
        widget.robot.selectPeerVideo(widget.device.sn, peerAuto);
      }
      await _leave(
        nextMode: local,
        monitorOnly: monitor,
        showNetwork: showNetwork,
      );
    } catch (e) {
      if (mounted && revision == _revision) {
        if (_lock != null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(_error(e))));
        } else {
          _message(_error(e));
        }
      }
    } finally {
      if (mounted)
        setState(() {
          _working = false;
          if (_lock != null) _overlay = null;
        });
    }
  }

  Future<void> _leave({
    bool? nextMode,
    bool monitorOnly = false,
    bool showNetwork = false,
  }) async {
    final revision = _revision;
    if (_leaving) return;
    setState(() => _leaving = true);
    await _release();
    if (!mounted || !_leaving || _closing) return;
    setState(() => _closing = true);
    try {
      final release = nextMode == null || monitorOnly
          ? widget.robot.leave()
          : widget.robot.releaseForSwitch();
      await release.timeout(const Duration(seconds: 10));
    } catch (_) {
      if (mounted) {
        setState(() {
          _closing = false;
          _lock = '控制释放未确认，请重试退出';
          _leaving = false;
        });
      }
      return;
    }
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route?.isCurrent == true) {
      if (nextMode != null) setState(() => _transferred = true);
      if (monitorOnly) {
        try {
          if (revision == _revision &&
              _active &&
              _focused &&
              _visible &&
              nextMode != null) {
            await widget.onMonitor!(nextMode);
          }
        } catch (e) {
          if (mounted)
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(_error(e))));
        }
        if (mounted && route!.isCurrent) Navigator.of(context).pop();
        return;
      }
      if (nextMode != null &&
          revision == _revision &&
          widget.onTransfer != null) {
        try {
          if (await widget.onTransfer!(nextMode, showNetwork: showNetwork)) {
            _handedOff = true;
            return;
          }
        } catch (e) {
          if (mounted && !_exitIfExpired(e)) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(_error(e))));
          }
        }
        if (mounted && route!.isCurrent) Navigator.of(context).pop();
        return;
      }
      Navigator.of(context).pop(revision == _revision ? nextMode : null);
    } else if (route?.isActive == true) {
      Navigator.of(context).removeRoute(route!);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.robot.consoleLayout) {
      FocusManager.instance.removeEarlyKeyEventHandler(_onDesktopKey);
      FocusManager.instance.removeListener(_onDesktopFocus);
      if (!_handedOff &&
          (defaultTargetPlatform == TargetPlatform.windows ||
              defaultTargetPlatform == TargetPlatform.macOS)) {
        // Restore the original frame even when a disconnect closed the route.
        unawaited(
          _desktopWindow
              .invokeMethod<bool>('restoreWindow')
              .then<void>((_) {}, onError: (Object _) {}),
        );
      }
    }
    _controlUpdates?.removeListener(_controlChanged);
    _watch.cancel();
    _gainCooldown?.cancel();
    _networkCooldown?.cancel();
    _repeat?.cancel();
    _gamepadTimeout?.cancel();
    _centerReminder?.cancel();
    _centerSampleTimeout?.cancel();
    unawaited(_padKeySubscription?.cancel());
    unawaited(_gamepadSubscription?.cancel());
    _motionPointer = _talkPointer = null;
    if (!_leaving) unawaited(widget.robot.leave().catchError((Object _) {}));
    _text.dispose();
    super.dispose();
  }

  void _openOverlay(_OverlayPanel? next) {
    if (!_hasTools &&
        const {
          _OverlayPanel.lights,
          _OverlayPanel.volume,
          _OverlayPanel.speech,
        }.contains(next)) {
      _message('请先更新上装以使用局域网工具');
      return;
    }
    if (_panelBusy || _working) return;
    if (next == _OverlayPanel.connection) {
      // The existing monitor-only recovery path also works with no live video.
      if (!_canChangeMode || _actualLan != _localRoute) return;
      _pickerMonitorOnly = _monitorOnlySwitch;
    } else if (next != null) {
      final allowed = next == _OverlayPanel.speed ? _canPreviewGear : _idle;
      if (!allowed || !_foreground || _lock != null) return;
      if (next != _OverlayPanel.status && !_ready) return;
      if (next != _OverlayPanel.status &&
          next != _OverlayPanel.network &&
          next != _OverlayPanel.layout &&
          next != _OverlayPanel.camera &&
          next != _OverlayPanel.joysticks &&
          next != _OverlayPanel.keys &&
          !_video)
        return;
    }
    _modeKey = null;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _padReleaseEpoch = null;
      _notice = null;
      _confirmReset = _siteChecked = false;
      _padPreview = null;
      _overlay = next;
      _obstacleRequest++;
      _obstacleBusy = false;
      _obstacleOpen = _obstacleAvailable = null;
      _obstacleNote = null;
      _resetGains();
      _confirmNetwork = false;
      _lamp = null;
      _network = null;
      _networkNote = null;
      _networkStale = false;
    });
    if (next == _OverlayPanel.network && !_localRoute) _refreshNetworkDialog();
    if (next == _OverlayPanel.lights) unawaited(_changeLights());
    if (next == _OverlayPanel.volume) _sampleGains();
    if (next == _OverlayPanel.obstacle) unawaited(_changeObstacle());
    if (!widget.robot.consoleLayout &&
        next == _OverlayPanel.status &&
        !_boardLatched &&
        !_localRoute)
      unawaited(_readNetwork());
  }

  // Poll only while this panel is visible. A status read must never take
  // the interaction lock, write a setting or interrupt movement.
  bool get _gainPanelLive =>
      mounted &&
      _overlay == _OverlayPanel.volume &&
      _ready &&
      _video &&
      _hasTools;

  void _resetGains() {
    _gainView++;
    _gainCooldown?.cancel();
    _gainCooldown = null;
    _gainRead = null;
    _speakerGain = _gainDraft = null;
    _gainMessage = null;
    _gainUnavailable = false;
  }

  bool get _gainLoading => _speakerGain == null && !_gainUnavailable;

  void _sampleGains({double? expected, bool failed = false}) {
    if (!_gainPanelLive || !_idle || _gainRead != null || _gainCooldown != null)
      return;
    final view = _gainView;
    _gainRead = _readGains(view, expected, failed).whenComplete(() {
      if (mounted && view == _gainView) _gainRead = null;
    });
  }

  Future<void> _readGains(int view, double? expected, bool failed) async {
    bool current() => view == _gainView && _gainPanelLive;
    try {
      final observed = await widget.robot.robotVolumePercent();
      if (!current()) return;
      setState(() {
        _gainUnavailable = false;
        final mismatch = expected != null && observed != expected;
        _gainMessage = failed
            ? '设置未完成'
            : mismatch
            ? '以当前读数为准'
            : null;
        _speakerGain = observed;
        if (_gainDraft == observed) _gainDraft = null;
      });
    } catch (e) {
      if (!current() || _exitIfExpired(e)) return;
      setState(() {
        _gainUnavailable = true;
        _gainMessage = expected == null ? null : '上装未确认';
        _speakerGain = null;
      });
    } finally {
      if (current()) {
        _gainCooldown = Timer(
          _gainUnavailable
              ? const Duration(seconds: 3)
              : const Duration(milliseconds: 850),
          () => _gainCooldown = null,
        );
      }
    }
  }

  void _draftGain(double value) {
    if (!_gainPanelLive || !_idle || _gainLoading) return;
    setState(() {
      _gainMessage = null;
      _gainDraft = value == _speakerGain ? null : value;
    });
  }

  Future<void> _applyGain(double gain) async {
    if (!_gainPanelLive || !_idle || _speakerGain == null) return;
    final view = ++_gainView;
    final pending = _gainRead;
    _gainRead = null;
    _gainCooldown?.cancel();
    _gainCooldown = null;
    bool current() => view == _gainView && _gainPanelLive;
    setState(() {
      _working = true;
      _gainMessage = '正在应用';
    });
    var sent = false;
    final percent = gain.round();
    try {
      // LAN tools share a single auxiliary socket slot. A cloud read can
      // finish independently, but its pre-write result is now obsolete.
      if (_localRoute && pending != null) await pending;
      if (!current()) return;
      await widget.robot.setRobotVolumePercent(percent);
      sent = true;
    } catch (e) {
      if (current() && !_exitIfExpired(e)) _message(_error(e));
    } finally {
      if (mounted) setState(() => _working = false);
      if (current()) {
        setState(() {
          if (sent) _gainDraft = null;
          _gainMessage = '正在核对';
          _gainUnavailable = false;
          _speakerGain = null;
        });
        _sampleGains(expected: percent.toDouble(), failed: !sent);
      }
    }
  }

  void _panelStatus(bool busy) {
    if (mounted && _lock == null) setState(() => _panelBusy = busy);
  }

  void _panelError(RobotException e) {
    if (!_exitIfExpired(e)) _message(e.message);
  }

  Future<void> _changeObstacle([bool? target]) async {
    if (!_showObstacle ||
        !_idle ||
        !_bodyReady ||
        _obstacleBusy ||
        _overlay != _OverlayPanel.obstacle ||
        (target != null && (_obstacleOpen == null || _obstacleOpen == target)))
      return;
    final request = ++_obstacleRequest;
    final epoch = _videoEpoch;
    bool current() =>
        mounted &&
        _foreground &&
        request == _obstacleRequest &&
        epoch == _videoEpoch &&
        _bodyReady &&
        _showObstacle &&
        _overlay == _OverlayPanel.obstacle;
    setState(() {
      _obstacleBusy = true;
      _obstacleOpen = _obstacleAvailable = null;
      _obstacleNote = null;
    });
    try {
      final state = await widget.robot.x1Obstacle(
        widget.device.sn,
        open: target,
      );
      if (!current()) return;
      _obstacleOpen = state.open;
      _obstacleAvailable = state.available;
      if (target != null && state.open != target)
        _obstacleNote = '设置未生效，已显示机身回读结果';
    } catch (e) {
      if (current() && !_exitIfExpired(e)) _obstacleNote = '未读到机身开关，请检查避障服务后刷新';
    } finally {
      if (mounted && request == _obstacleRequest)
        setState(() => _obstacleBusy = false);
    }
  }

  Future<void> _changeLights([String? name]) async {
    if (!_ready || !_idle || !_video || _overlay != _OverlayPanel.lights)
      return;
    setState(() {
      _working = true;
      _notice = '正在核对灯态';
      _lamp = null;
    });
    try {
      final state = name == null
          ? await widget.robot.lightStatus()
          : await widget.robot.setLight(name);
      if (!mounted || !_foreground || _lock != null) return;
      _lamp = state;
      _notice = widget.robot.isDesktop ? null : '已读取灯态';
    } catch (e) {
      if (!_exitIfExpired(e)) _message(_error(e));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _chooseUplink(bool wifi) {
    final current = _uplinks;
    if (current == null ||
        !current.dual ||
        _localRoute ||
        !widget.robot.networkAdmin ||
        _overlay != null ||
        _holding ||
        _bodyPending != null ||
        _boardLatched ||
        _inputInterrupted ||
        !_ready ||
        !_idle ||
        !_video ||
        (wifi ? current.wifiOnline : current.cellularOnline) != true ||
        current.preferWifi == wifi)
      return;
    unawaited(_readNetwork(wifi: wifi, toolbar: true));
  }

  void _selectNetwork(bool wifi) {
    if (_overlay != _OverlayPanel.network || _network == null || _working)
      return;
    setState(() {
      _confirmNetwork = wifi != _network!.preferWifi;
      _networkNote = null;
    });
  }

  void _changeNetwork() {
    if (!_ready || !_idle || !_video || !_networkPanelVisible || _localRoute)
      return;
    if (!widget.robot.networkAdmin ||
        _networkPending ||
        _bodyPending != null ||
        _boardLatched ||
        _inputInterrupted)
      return;
    final status = _network;
    if (status == null || _networkStale || !status.ready || !status.canChange)
      return;
    if (!_confirmNetwork) {
      setState(() => _confirmNetwork = true);
      return;
    }
    unawaited(_readNetwork(wifi: !status.preferWifi));
  }

  bool get _networkPanelVisible => widget.robot.consoleLayout
      ? _overlay == _OverlayPanel.network
      : _overlay == _OverlayPanel.status;

  void _refreshNetworkDialog() {
    if (_networkPending ||
        _working ||
        !_ready ||
        _localRoute ||
        !_networkPanelVisible)
      return;
    setState(() {
      if (_network?.dual != true) _network = null;
      _networkNote = null;
      _confirmNetwork = false;
    });
    unawaited(_sampleDesktopNetwork(_revision));
  }

  Future<void> _readNetwork({bool? wifi, bool toolbar = false}) async {
    if (_localRoute) return;
    bool currentView() => toolbar ? _overlay == null : _networkPanelVisible;
    final revision = _revision;
    if (!_ready || !_idle || !_video || _confirmReset || !currentView()) return;
    setState(() {
      _working = true;
      _toolbarSwitch = toolbar;
      if (toolbar) {
        // An earlier passive read must not overwrite the switch ACK.
        _networkEpoch++;
        _networkCooldown?.cancel();
        _networkCooldown = null;
      }
      _confirmNetwork = false;
      _notice = wifi == null ? '正在获取网络状态' : '正在停车并切换网络';
      if (_network?.dual != true) _network = null;
    });
    try {
      if (wifi != null) {
        final epoch = _videoEpoch;
        await _release(brake: true);
        if (!_canSwitchAfterStop(epoch) ||
            !_ready ||
            !_video ||
            revision != _revision ||
            !currentView() ||
            _boardLatched ||
            _inputInterrupted ||
            _bodyPending != null)
          return;
      }
      final state = wifi == null
          ? await widget.robot.networkStatus()
          : await widget.robot.switchNetwork(wifi: wifi, confirmed: true);
      if (!mounted ||
          !_foreground ||
          _lock != null ||
          revision != _revision ||
          !currentView())
        return;
      if (!toolbar) _network = state;
      _networkStale = false;
      if (widget.robot.consoleLayout) {
        _recordUplink(state, requestedWifi: wifi);
        _networkNote = state.dual
            ? (_routeTarget == null ? '首选网络已保存' : '首选网络已保存，正在确认当前出口')
            : wifi == true
            ? '已恢复 Wi-Fi 优先'
            : '已切换到蜂窝网络';
        _notice = null;
      } else {
        _notice = wifi == null ? null : '已切换到${state.label}';
      }
    } catch (e) {
      if (!_exitIfExpired(e) &&
          mounted &&
          revision == _revision &&
          currentView()) {
        if (widget.robot.consoleLayout) {
          _networkStale = _network?.dual == true;
          _networkNote = _networkStale ? '切换待确认，显示上次状态并自动刷新' : _error(e);
          _recordUplink(null, requestedWifi: wifi);
          _notice = toolbar ? _error(e) : null;
        } else {
          _message(_error(e));
        }
      }
    } finally {
      if (mounted)
        setState(() {
          if (_lock != null) _overlay = null;
          _working = false;
          _toolbarSwitch = false;
        });
    }
  }

  void _setResetConfirmation(bool open, {bool checked = false}) {
    if (open && (!_bodyConnected || !_idle || _overlay != _OverlayPanel.status))
      return;
    setState(() {
      _confirmReset = open;
      _siteChecked = open && checked;
      _notice = null;
    });
  }

  Future<void> _resetEmergency() async {
    if (_bodyPending != null ||
        !_bodyReceipts ||
        !_boardLatched ||
        !_bodyConnected ||
        !_idle ||
        _overlay != _OverlayPanel.status ||
        !_confirmReset ||
        (!widget.robot.isDesktop && !_siteChecked) ||
        _heldKeys.isNotEmpty ||
        _hands.isNotEmpty ||
        !(ModalRoute.of(context)?.isCurrent ?? false))
      return;
    final pressed = HardwareKeyboard.instance.physicalKeysPressed;
    if (_padHeld.isNotEmpty ||
        pressed.any(
          (k) =>
              _directionsByKey.containsKey(k) ||
              k == PhysicalKeyboardKey.space ||
              k == PhysicalKeyboardKey.keyX ||
              k == PhysicalKeyboardKey.keyZ ||
              k == PhysicalKeyboardKey.digit1 ||
              k == PhysicalKeyboardKey.shiftLeft ||
              k == PhysicalKeyboardKey.shiftRight,
        )) {
      setState(() {
        _siteChecked = false;
        _notice = '请松开所有控制键后再确认';
      });
      return;
    }
    const waiting = '正在等待上装确认解除急停';
    final inPlace = _resetInPlace;
    final request = ++_emergencyRequest;
    final revision = ++_revision;
    bool current() => mounted && !_leaving && request == _emergencyRequest;
    setState(() {
      _confirmReset = _siteChecked = false;
      _modeKey = null;
      _overlay = null;
      _resetTransition = true;
      _needsReset = true;
      _resetNetwork ??= _localRoute
          ? _status['network'] as String?
          : _desktopNetwork;
      if (inPlace) {
        _bodyPending = waiting;
      } else {
        _lock = waiting;
      }
    });
    // Focus changes invalidate input, not the receipt for this request.
    // Only the same SDK lease with an explicit reset + neutral ACK may rearm.
    var acknowledged = false;
    _resetRejection = null;
    try {
      await widget.robot
          .resetEmergency(widget.device.sn, confirmed: true)
          .timeout(const Duration(seconds: 55));
      if (!current()) return;
      if (!inPlace && _localRoute && _status['bodyStopInPlace'] == true) {
        // A legacy/Go2 lease has expired. Keep watching without auto-claim.
        setState(() {
          _needsReset = _canRenewForReset = _resetTransition = false;
          _lock = '上装已确认解除，当前仅监看，请重新授权机身';
        });
        return;
      }
      if (!inPlace &&
          _foreground &&
          revision == _revision &&
          _lock == waiting) {
        await _renewControl(forReset: false);
        return;
      }
      acknowledged = inPlace;
    } catch (e) {
      if (_exitIfExpired(e)) return;
      if (current() &&
          e is RobotException &&
          e.message.startsWith('上装拒绝解除急停')) {
        _resetRejection = e.message;
      }
    }
    if (!current()) return;
    Map<String, dynamic>? next;
    if (inPlace) {
      try {
        next = await widget.robot.status().timeout(const Duration(seconds: 2));
      } catch (e) {
        if (_exitIfExpired(e)) return;
      }
    }
    if (!current()) return;
    _revision++;
    _bodyPending = null;
    _resetTransition = false;
    if (inPlace &&
        _lock == null &&
        next != null &&
        next['ready'] == true &&
        next['resetInPlace'] == true &&
        next['motionRenewing'] != true &&
        next['motionUnavailable'] != true &&
        next['error'] == null) {
      if (acknowledged &&
          next['emergencyLatched'] == false &&
          next['dog'] == true &&
          next['video'] == true) {
        _needsReset = _canRenewForReset = _resetUnconfirmed = false;
        _notice = _wheel ? '上装已确认解除急停，请按 $_wheelKeys' : '上装已确认解除急停，请重新按键操作';
        _acceptStatus(next);
        return;
      }
      if (next['emergencyLatched'] == true) {
        _needsReset = _resetUnconfirmed = true;
        _canRenewForReset = false;
        _acceptStatus(next);
        return;
      }
    }
    setState(() {
      if (next != null && next['ready'] == false) _status = next;
      _needsReset = true;
      _canRenewForReset = !inPlace && !_localRoute;
      if (_lock == null || _lock == waiting || _lock == _fault) {
        _lock = _canRenewForReset
            ? '解除急停未确认，请核实现场后重试'
            : '解除急停未确认，运动已禁用，请核实后重新接管';
      }
    });
  }

  void _show(_Pane pane) {
    // 同一帧内可能有第二个手指触发按钮，不能在按住方向键时移除它。
    if (!_idle || !_foreground || _lock != null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _pane = pane;
      _notice = null;
    });
  }

  // 点击在抬手时触发。状态已更新但按钮还没重绘时，旧回调也必须失效。
  Future<void> _action(
    int epoch,
    String name,
    String label, [
    String value = '',
  ]) async {
    if (epoch != _videoEpoch || !_ready || !_idle || !_video) return;
    final posture = const {
      'stand',
      'move',
      'stay',
      'lie',
      'lowSpeed',
    }.contains(name);
    final checked = posture && _bodyReceipts;
    if (posture && (!_bodyReady || !_allows(name))) return;
    final wheelPosture =
        _wheel && const {'stand', 'move', 'lie'}.contains(name);
    if (wheelPosture) {
      _wheelPostureBlocked = true;
      _dropWheel();
    }
    final revision = _wheelRevision;
    FocusScope.of(context).unfocus();
    setState(() {
      _working = true;
      _notice = '正在请求$label';
    });
    try {
      if (checked) {
        await widget.robot.checkedPosture(widget.device.sn, name);
      } else {
        await widget.robot.action(name, value);
      }
      if (!mounted || epoch != _videoEpoch || !_video) return;
      if (_lock != null || _leaving) return;
      if (name == 'speak' && _text.text.trim() == value) _text.clear();
      if (name == 'stay' || name == 'move') _stay = name == 'stay';
      _pane = _Pane.pad;
      if (wheelPosture) {
        if (revision != _wheelRevision || !_bodyReady || !_foreground) return;
        if (name == 'lie') {
          _message('趴下已受理');
        } else {
          _wheelPending = label;
          _message('$label已受理');
          await _confirmWheelCenter();
        }
        return;
      }
      _message(checked ? '上装已提交$label指令，请核实姿态' : '已发送$label请求');
    } catch (e) {
      if (!_exitIfExpired(e)) {
        _message(
          wheelPosture ? '$label · ${_error(e)}' : _error(e),
          epoch: epoch,
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  bool _canSwitchAfterStop(int epoch) =>
      mounted &&
      _foreground &&
      _lock == null &&
      !_stopRecovering &&
      !_videoRecovering &&
      epoch == _videoEpoch;

  Future<void> _selectCamera(String camera) async {
    if (!_ready || !_idle || _bodyPending != null) return;
    final epoch = _videoEpoch;
    setState(() {
      _working = true;
      _notice = '正在切换画面';
    });
    _revision++;
    try {
      // New desktop SDKs serialize one brake with the selection itself.
      await _release(
        brake: !widget.robot.isDesktop || _status['cameraStops'] != true,
      );
      if (!_canSwitchAfterStop(epoch)) return;
      await widget.robot.camera(camera);
      if (!mounted || _lock != null || _leaving) return;
      _overlay = null;
      _pane = _Pane.pad;
      _notice = null;
    } catch (e) {
      if (!_exitIfExpired(e)) _message(_error(e));
    } finally {
      _revision++;
      _statusAge.stop();
      if (mounted) {
        setState(() {
          if (_lock != null) _overlay = null;
          _working = false;
        });
        unawaited(_poll());
      }
    }
  }

  String get _motionHint {
    final motion = _motion!;
    if (!_fullStickRange) return motion.$1;
    // The cloud socket confirms stops, not physical execution of a move.
    final axes = motion.$3;
    return [
      _gamepadActive ? '手柄输入' : '方向输入',
      '${_speed.stickPercent}%',
      if (axes[1] != 0) axes[1] > 0 ? '前进' : '后退',
      if (axes[0] != 0) axes[0] > 0 ? '右移' : '左移',
      if (axes[2] != 0) axes[2] > 0 ? '右转' : '左转',
    ].join(' · ');
  }

  String get _hint {
    if (_leaving) return '正在释放控制权';
    if (_lock != null) return _lock!;
    if (_fault != null) return _fault!;
    if (_bodyPending != null) return _bodyPending!;
    if (_resetTransition && !_ready) return '正在核对控制权限';
    if (!_ready) return '正在等待控制连接';
    if (_videoRecovering)
      return widget.robot.isDesktop ? '画面中断，正在重连' : '画面中断，正在重连，请松手';
    if (_stopRecovering && _status['brakedAwaitNeutral'] == true) {
      return '停车指令已受理，等待摇杆回中确认';
    }
    if (_stopRecovering)
      return widget.robot.isDesktop ? '正在恢复停车确认' : '正在恢复停车确认，请松手，恢复后重新按下';
    if (widget.robot.isDesktop && !_streamLive) {
      return _sawPrimary ? '主画面离线，运动已暂停' : '等待主画面';
    }
    if (!_video || _inputInterrupted)
      return widget.robot.isDesktop ? '正在恢复控制' : '等待实时画面，运动已禁用';
    if (_holding) {
      return [
        if (_motion != null) _motionHint,
        if (_talkPointer != null) _speaking ? '对讲中，松开结束' : '正在开启麦克风',
      ].join(' · ');
    }
    if (_upperOnly) return _notice ?? '仅上装 · 运动已禁用';
    if (_liveChassis case final chassis?
        when !chassis.ready || chassis.monitorOnly) {
      return '${chassis.label} · ${chassis.stateLabel}，运动已禁用';
    }
    if (_boardLatched && _resetUnconfirmed) {
      return _resetRejection == null
          ? '解除未确认，运动已禁用，请核实后重试'
          : '$_resetRejection，运动已禁用';
    }
    if (_boardLatched)
      return _status['emergencyLatched'] == true ? '设备已急停' : '急停锁定，待现场确认';
    if (_status['controlRoute'] == 'lanPending') return '正在确认局域网运动直连';
    if (!_bodyReady) return '运动通道未就绪';
    if (!_movable) return '当前机身不支持摇杆';
    if (_showCenterReminder &&
        _hasGears &&
        (_wheelReady || !_wheel || _wheelPending != null) &&
        !_gamepadActive &&
        _gamepadSubscription != null &&
        !_gamepadArmed &&
        !_working &&
        _overlay == null) {
      return _stopping != null ? '正在确认停车，请松开摇杆' : '请将摇杆回中后再推';
    }
    if (_notice != null) return _notice!;
    if (_wheel) return '';
    return widget.compact ? '按住方向键操作，松开停止' : '';
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) return;
      if (_overlay != null) {
        _openOverlay(null);
      } else if (_phoneFullscreen) {
        if (_holding) unawaited(_release());
        _setPhoneFullscreen(false);
      } else {
        unawaited(_leave());
      }
    },
    child: widget.robot.consoleLayout && !widget.compact
        ? _desktopRemote()
        : !widget.compact
        ? _officialView()
        : Scaffold(
            backgroundColor: _background,
            body: SafeArea(
              child: Column(
                children: [
                  _header(),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final wide =
                            box.maxWidth >= 480 && box.maxWidth > box.maxHeight;
                        return Flex(
                          direction: wide ? Axis.horizontal : Axis.vertical,
                          children: [
                            Expanded(
                              flex: wide ? 6 : 4,
                              child: ColoredBox(
                                color: Colors.black,
                                child: RobotVideo(
                                  robot: widget.robot,
                                  sn: widget.device.sn,
                                  control: true,
                                ),
                              ),
                            ),
                            Expanded(flex: wide ? 5 : 6, child: _panelBody()),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
  );

  Widget _header() => SizedBox(
    height: 58,
    child: Row(
      children: [
        IconButton(
          tooltip: '退出控制',
          onPressed: _leaving ? null : _leave,
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _controlDeviceText(fontSize: 16, color: Colors.white),
              if (MediaQuery.textScalerOf(context).scale(16) <= 22)
                Text(
                  widget.robot.demo ? '离线演示' : '独占控制',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _muted, fontSize: 11),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(
          key: const Key('emergency'),
          onPressed: _closing ? null : _emergency,
          icon: const Icon(Icons.stop_circle_outlined, size: 22),
          label: const Text(
            '急停',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          style: FilledButton.styleFrom(
            backgroundColor: _red,
            foregroundColor: Colors.white,
            minimumSize: const Size(88, 42),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        const SizedBox(width: 12),
      ],
    ),
  );

  Widget _panelBody() {
    final onPad = _pane == _Pane.pad;
    final color = _lock != null
        ? const Color(0xffff858c)
        : _movable
        ? _mint
        : const Color(0xffffc266);
    return LayoutBuilder(
      builder: (_, box) {
        if (box.maxHeight < 96 && _pane == _Pane.broadcast) {
          return _broadcast(_videoEpoch);
        }
        if (box.maxHeight < 96)
          return Center(
            child: Text(_hint, style: TextStyle(color: color)),
          );
        final compact = box.maxHeight < 235;
        return Padding(
          padding: compact
              ? const EdgeInsets.fromLTRB(6, 0, 6, 2)
              : const EdgeInsets.fromLTRB(12, 4, 12, 10),
          child: Column(
            children: [
              SizedBox(
                height: compact ? 38 : 40,
                child: Row(
                  children: [
                    Icon(Icons.circle, color: color, size: 7),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        compact
                            ? _hint
                            : switch (_pane) {
                                _Pane.pad => _liveChassis?.label ?? '机器狗',
                                _Pane.tools => '快捷操作',
                                _Pane.broadcast => '文字播报',
                              },
                        style: TextStyle(
                          fontSize: compact ? 11 : 16,
                          color: compact ? color : Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: compact ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (!compact && _status['power'] is num) ...[
                      const Icon(
                        Icons.battery_std_rounded,
                        size: 15,
                        color: _mint,
                      ),
                      Text(
                        '${(_status['power'] as num).round()}%',
                        style: const TextStyle(color: _muted, fontSize: 12),
                      ),
                    ],
                    TextButton.icon(
                      key: const Key('tools'),
                      onPressed: !_idle || _leaving || _lock != null
                          ? null
                          : () => _show(onPad ? _Pane.tools : _Pane.pad),
                      icon: Icon(
                        onPad ? Icons.tune_rounded : Icons.close_rounded,
                        size: 17,
                      ),
                      label: Text(onPad ? '操作' : '返回'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: switch (_pane) {
                  _Pane.pad => _pad(),
                  _Pane.tools => _tools(),
                  _Pane.broadcast => _broadcast(_videoEpoch),
                },
              ),
              if (!compact)
                SizedBox(
                  height: 28,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _hint,
                        style: TextStyle(color: color, fontSize: 13),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _pad() {
    const d = _directions;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 336),
        child: LayoutBuilder(
          builder: (_, box) {
            if (box.maxHeight < 135)
              return const Center(child: Text('请扩大控制区域'));
            final keys = <Widget>[
              for (final item in d.take(4)) _holdKey(item),
              _button(
                '停止',
                Icons.stop_rounded,
                () => _release(brake: true),
                accent: true,
              ),
              _holdKey(d[4]),
              _holdKey(null),
              _holdKey(d[5]),
              _button(
                '播报',
                Icons.campaign_outlined,
                _idle && _ready && _video ? () => _show(_Pane.broadcast) : null,
              ),
            ];
            return Column(
              children: [
                for (int i = 0; i < 3; i++)
                  Expanded(
                    child: Row(
                      children: [
                        for (int j = 0; j < 3; j++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: keys[3 * i + j],
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _button(
    String name,
    IconData icon,
    VoidCallback? action, {
    bool accent = false,
  }) {
    return FilledButton(
      onPressed: action,
      style: FilledButton.styleFrom(
        padding: EdgeInsets.zero,
        backgroundColor: accent ? _blue : _panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        foregroundColor: Colors.white,
        disabledBackgroundColor: _panel,
        disabledForegroundColor: _muted.withValues(alpha: .45),
      ),
      child: _face(icon, name),
    );
  }

  Widget _holdKey(_Direction? motion) {
    final name = motion?.$1 ?? '按住说话';
    final held = motion == null ? _talkPointer != null : _motion == motion;
    final enabled = motion == null ? _canTalk : _canMove;
    void end(PointerEvent e) {
      if (motion == null) {
        if (e.pointer == _talkPointer) unawaited(_releaseTalk());
      } else if (e.pointer == _motionPointer) {
        unawaited(_releaseMotion());
      }
    }

    final color = held
        ? Colors.white
        : enabled
        ? const Color(0xffd7ecea)
        : const Color(0xff52657c);
    return LayoutBuilder(
      builder: (_, size) => Semantics(
        label: name,
        button: true,
        enabled: held || enabled,
        child: Listener(
          key: ValueKey('hold-$name'),
          onPointerDown: (e) {
            if (!enabled || e.buttons != kPrimaryButton) return;
            if (motion == null) {
              _holdTalk(e.pointer);
            } else {
              _holdMotion(e.pointer, motion);
            }
          },
          onPointerMove: (e) {
            if (!(Offset.zero & size.biggest).contains(e.localPosition)) end(e);
          },
          onPointerUp: end,
          onPointerCancel: end,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: held ? _blue : _panel,
              border: Border.all(
                color: held ? Colors.white54 : const Color(0xff414144),
              ),
            ),
            child: DefaultTextStyle(
              style: TextStyle(color: color),
              child: IconTheme(
                data: IconThemeData(
                  color: motion == null && enabled ? _mint : color,
                ),
                child: _face(motion?.$2 ?? Icons.mic_none_rounded, name),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _face(IconData icon, String text) => LayoutBuilder(
    builder: (_, box) => Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Flex(
          direction: box.maxHeight >= 62 ? Axis.vertical : Axis.horizontal,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 24),
            const SizedBox(width: 4, height: 3),
            Text(
              text,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _tools() {
    final choose = _ready && _idle;
    final epoch = _videoEpoch;
    return SingleChildScrollView(
      key: ValueKey(epoch),
      child: Wrap(
        spacing: 8,
        runSpacing: 5,
        alignment: WrapAlignment.center,
        children: [
          for (final item in {'auto': '机身 · 自动', 'hd': '机身 · 高清'}.entries)
            OutlinedButton(
              onPressed: choose ? () => _selectCamera(item.key) : null,
              child: Text(item.value),
            ),
          for (final item in _postures.entries)
            FilledButton.tonal(
              onPressed: _idle && _bodyReady
                  ? () => _action(epoch, item.key, item.value)
                  : null,
              child: Text(item.value),
            ),
          for (final item in {'nearOn': '开启近光灯', 'nearOff': '关闭近光灯'}.entries)
            FilledButton.tonal(
              onPressed: choose && _video
                  ? () => _action(epoch, item.key, item.value)
                  : null,
              child: Text(item.value),
            ),
        ],
      ),
    );
  }

  Widget _broadcast(int epoch) => SingleChildScrollView(
    child: Column(
      children: [
        TextField(
          controller: _text,
          maxLength: 100,
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: '输入要由机器人播报的文字',
          ),
        ),
        FilledButton.icon(
          key: ValueKey(epoch),
          onPressed: !_idle || !_ready || !_video
              ? null
              : () {
                  final value = _text.text.trim().replaceAll(
                    RegExp(r'[\r\n\t]+'),
                    ' ',
                  );
                  if (value.isEmpty) {
                    _message('请填写播报内容');
                    return;
                  }
                  if (value.length > 100) {
                    _message('播报内容过长，请缩短后重试');
                    return;
                  }
                  unawaited(_action(epoch, 'speak', '播报', value));
                },
          icon: const Icon(Icons.send_rounded),
          label: const Text('发送播报'),
        ),
      ],
    ),
  );
}
