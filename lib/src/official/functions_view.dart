import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../branding.dart';
import '../robot.dart';
import '../control.dart';
import 'control/control_workspace.dart';
import 'monitor_wall.dart';
import 'login_view.dart';
import 'patrol_dog_render.dart';
import 'desktop_style.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'provisioning.dart';

part 'device_settings.dart';
part 'device_dashboard.dart';

const _paper = consoleBlack;
const _ink = consoleText;
const _muted = consoleMuted;
const _accent = consoleAccent;

/// 设备监控。长按调整卡片顺序，按登录账号保存。
class FunctionsView extends StatefulWidget {
  const FunctionsView({
    super.key,
    required this.robot,
    required this.account,
    required this.onExit,
    this.onClearFailed,
  });

  final RobotSdk robot;
  final String account;
  final VoidCallback onExit;
  final VoidCallback? onClearFailed;

  @override
  State<FunctionsView> createState() => _FunctionsViewState();
}

class _FunctionsViewState extends State<FunctionsView>
    with WidgetsBindingObserver {
  late final Timer _timer;
  String? _cloudUser;
  // Only model labels from this signed-in view survive a disconnect.
  // Never retain a chassis object, serial number, motion grant or telemetry.
  final _lastModels = <String, String>{};
  final _latest = ValueNotifier<List<RobotDevice>>([]);
  List<RobotDevice> get _devices => _latest.value;
  set _devices(List<RobotDevice> next) => _latest.value = next;

  MaterialPageRoute<void>? _page;
  List<String> _order = [];
  Map<String, String>? _aliases;
  late final Future<void> _initialAliases;
  DialogRoute<void>? _provisioning;
  String? _provisioningSn;
  Future<void> _orderWrite = Future.value();
  Future<void>? _refreshing, _suspending;
  DialogRoute<bool>? _dialog;
  bool _failed = false;
  final _wallSession = MonitorSession();

  bool _notVisible(AppLifecycleState? state) =>
      state != null &&
      state != AppLifecycleState.resumed &&
      !(widget.robot.isDesktop && state == AppLifecycleState.inactive);
  bool _busy = false, _hidden = false, _paused = false;
  int _visibilityEpoch = 0;

  @override
  void initState() {
    super.initState();
    widget.robot.routeFailures?.addListener(_videoLost);
    _cloudUser = widget.robot.lanOnly ? null : widget.account;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadOrder());
    _initialAliases = _loadAliases();
    final updater = widget.robot.appUpdater;
    if (updater != null) unawaited(_checkSoftware(updater));
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
    final state = WidgetsBinding.instance.lifecycleState;
    _hidden = _notVisible(state);
    _refresh();
  }

  Future<void> _checkSoftware(SoftwareUpdater updater) async {
    try {
      final current = await updater.current();
      final latest = await updater.check();
      if (latest.build > current.build &&
          mounted &&
          !_hidden &&
          !_paused &&
          _timer.isActive &&
          ModalRoute.of(context)?.isCurrent == true) {
        _notify('控制软件 ${latest.label} 可用，请前往设备管理 → OTA 升级');
      }
    } catch (_) {
      // A failed background check must never interrupt monitoring or sign-in.
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    widget.robot.routeFailures?.removeListener(_videoLost);
    WidgetsBinding.instance.removeObserver(this);
    _latest.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 监看墙可并排值守，普通失焦保留订阅。窗口真正隐藏时销毁所有视频。
    final hidden = _notVisible(state);
    if (_hidden == hidden) return;
    setState(() {
      _hidden = hidden;
      _visibilityEpoch++;
      // 恢复前台后，用本次刷新确认的设备列表重新挂载监看。
      if (_hidden && _page == null) _devices = [];
    });
    // hidden 可能立即暂停绘制。不能依赖重绘或控件 dispose 释放订阅。
    if (_hidden && widget.robot.isDesktop && !_busy && _page == null) {
      _suspending ??= _suspendMonitors();
    }
    if (!_hidden) _refresh();
  }

  Future<void> _suspendMonitors() async {
    try {
      await widget.robot.stopMonitors();
    } catch (_) {
      if (mounted) {
        setState(() {
          _failed = true;
        });
      }
    } finally {
      _suspending = null;
    }
  }

  Future<void> _loadOrder() async {
    try {
      final raw = await widget.robot.readPreferences('order');
      if (raw == null || !mounted || _order.isNotEmpty) return;
      final values = jsonDecode(raw);
      if (values is List) {
        setState(() {
          _order = values.whereType<String>().toSet().toList();
          _devices = _ordered(_devices);
        });
      }
    } catch (_) {
      // 本地偏好不可用时，按服务返回的顺序展示。
    }
  }

  Future<void> _loadAliases() async {
    try {
      final aliases = await widget.robot.readDeviceAliases();
      if (!mounted || !_timer.isActive) return;
      setState(() {
        _aliases = aliases;
      });
    } catch (_) {
      // 仅为旧版用户提供改名建议，不让本地值覆盖云端。
    }
  }

  List<RobotDevice> _ordered(List<RobotDevice> devices) {
    final bySn = {
      for (final item in devices)
        item.sn: item.withAlias('', lastModel: _lastModels[item.sn]),
    };
    return [
      for (final sn in _order)
        if (bySn.remove(sn) case final device?) device,
      ...bySn.values,
    ];
  }

  Future<void> _provision(BuildContext pageContext, RobotDevice device) async {
    if (_provisioning != null || _hidden || _busy) return;
    _provisioningSn = device.sn;
    try {
      await showProvisioning(
        pageContext,
        widget.robot,
        device,
        onRoute: (route) => _provisioning = route,
      );
    } finally {
      _provisioning = null;
      _provisioningSn = null;
    }
  }

  void _dismissProvisioning() {
    final route = _provisioning;
    if (route != null && route.isActive) {
      unawaited(widget.robot.cancelProvisioning());
      route.navigator?.removeRoute(route);
    }
  }

  void _videoLost() {
    // Several tiles can lose the same Wi-Fi network together. Their
    // failures share the same in-flight roster check or the next poll.
    if (mounted && _timer.isActive && !_paused) _refresh();
  }

  void _refresh({bool manual = false}) {
    if (_refreshing != null || _busy || _hidden) return;
    setState(() {
      _refreshing = _loadDevices(_visibilityEpoch, manual);
    });
  }

  Future<void> _loadDevices(int epoch, bool manual) async {
    try {
      if (_suspending != null) {
        await _suspending;
        if (!mounted || _busy || epoch != _visibilityEpoch) return;
      }
      final next = manual
          ? await widget.robot.refreshRoster()
          : await widget.robot.devices();
      if (!mounted || _busy || epoch != _visibilityEpoch) return;
      if (_provisioning != null &&
          !next.any(
            (d) =>
                d.sn == _provisioningSn &&
                d.canProvisionWifi &&
                d.capabilities['occupied'] != true,
          )) {
        _dismissProvisioning();
      }
      setState(() {
        final present = next.map((d) => d.sn).toSet();
        _lastModels.removeWhere((sn, _) => !present.contains(sn));
        for (final device in next) {
          if (device.dogModel case final model?) _lastModels[device.sn] = model;
        }
        _devices = _ordered(next);
        _failed = false;
      });
    } catch (error) {
      if (!mounted || _busy || epoch != _visibilityEpoch) return;
      if (error is RobotException && error.expired) {
        await _leave(expired: true);
      } else {
        // 失效时卸载监看，禁止沿用旧的在线状态进入控制。
        _dismissProvisioning();
        setState(() {
          _devices = [];
          _failed = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _refreshing = null);
        if (epoch != _visibilityEpoch) _refresh();
      }
    }
  }

  void _reorder(List<RobotDevice> visible, int from, int to) {
    if (from == to || _busy) return;
    // 搜索结果中的排序只交换可见项。用最新对象，避免覆盖刚刷新的状态。
    final bySn = {for (final d in _devices) d.sn: d};
    final ids = visible.map((d) => d.sn).toList();
    if (!ids.every(bySn.containsKey)) return;
    ids.insert(to, ids.removeAt(from));
    final slots = ids.toSet();
    var i = 0;
    setState(() {
      _devices = [
        for (final d in _devices)
          if (slots.contains(d.sn)) bySn[ids[i++]]! else d,
      ];
      _order = _devices.map((d) => d.sn).toList();
    });
    final saved = jsonEncode(_order);
    _orderWrite = _orderWrite.then((_) async {
      if (!mounted || !_timer.isActive) return;
      try {
        await widget.robot.writePreferences('order', saved);
      } catch (_) {
        if (mounted && _timer.isActive) _notify('本机未能保存排序');
      }
    });
  }

  Future<void> _leave({required bool expired}) async {
    if (!_timer.isActive) return;
    _timer.cancel();
    _dismissProvisioning();
    setState(() {
      _busy = true;
      _devices = [];
    });
    final dialog = _dialog;
    if (dialog != null && dialog.isActive)
      dialog.navigator?.removeRoute(dialog);
    final page = _page;
    if (page != null && page.isActive) page.navigator?.removeRoute(page);
    await _logout(expired: expired);
  }

  Future<void> _logout({required bool expired}) async {
    try {
      await widget.robot.logout();
    } catch (_) {
      if (!mounted) return;
      if (widget.onClearFailed case final failed?) {
        failed();
      } else {
        // 单独嵌入设备监控的调用方也能再次尝试清理。
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('未能清除本机登录状态，请重试'),
            action: SnackBarAction(
              label: '重试',
              onPressed: () => _logout(expired: expired),
            ),
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    if (expired) _notify('登录已过期，请重新登录');
    widget.onExit();
  }

  void _notify(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _showDialog({
    required IconData icon,
    required String title,
    required Widget content,
    required String action,
    bool danger = false,
    bool duringTransfer = false,
  }) async {
    if (_busy != duringTransfer || _hidden || _dialog != null) return false;
    FocusManager.instance.primaryFocus?.unfocus();
    final epoch = _visibilityEpoch;
    final dialog = DialogRoute<bool>(
      context: context,
      builder: (context) => Theme(
        data: consoleTheme,
        child: AlertDialog(
          scrollable: true,
          backgroundColor: widget.robot.consoleLayout
              ? consoleSurface
              : ControlWorkspace.surface,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 12,
          ),
          constraints: const BoxConstraints(maxWidth: 480),
          title: Row(
            children: [
              Icon(
                icon,
                color: widget.robot.consoleLayout ? consoleAccent : _accent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.pop(context, false),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          content: SizedBox(width: 420, child: content),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: danger
                    ? ControlWorkspace.danger
                    : widget.robot.consoleLayout
                    ? consoleTeal
                    : _accent,
              ),
              child: Text(action),
            ),
          ],
        ),
      ),
    );
    _dialog = dialog;
    final accepted = await Navigator.of(context).push(dialog);
    // 用户确认期间，刷新可能撤销权限或更新设备状态。
    if (accepted == true) await _refreshing;
    _dialog = null;
    return mounted &&
        accepted == true &&
        _busy == duringTransfer &&
        !_hidden &&
        epoch == _visibilityEpoch;
  }

  Future<void> _openPage(WidgetBuilder builder) async {
    if (_busy || _hidden || _dialog != null || _page != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final route = MaterialPageRoute<void>(builder: builder);
    setState(() => _page = route);
    try {
      await Navigator.of(context).push(route);
    } finally {
      if (mounted) setState(() => _page = null);
    }
  }

  void _openSettings() {
    _openPage(
      (context) => _AppSettingsPage(
        account: _cloudUser ?? widget.account,
        robot: widget.robot,
        onLogout: () => _confirm(),
      ),
    );
  }

  void _bind() {
    _openPage((context) => _DeviceSettingsPage(owner: this, binding: true));
  }

  Future<void> _reloadAfterWrite() async {
    await _refreshing;
    if (!mounted || !_timer.isActive) return;
    _refresh(manual: true);
    await _refreshing;
  }

  void _showDeviceDialog(RobotDevice device) {
    _openDevicePage(device);
  }

  Future<void> _openDevicePage(RobotDevice device) async {
    RobotDevice? requested;
    await _openPage(
      (context) => ValueListenableBuilder<List<RobotDevice>>(
        valueListenable: _latest,
        builder: (context, items, _) => _DeviceSettingsPage(
          owner: this,
          device: items.where((item) => item.sn == device.sn).firstOrNull,
          onControl: (target) {
            requested = target;
            Navigator.of(context).pop();
          },
        ),
      ),
    );
    if (mounted && requested != null) await _confirm(device: requested);
  }

  Future<void> _confirm({RobotDevice? device}) async {
    bool canOpen(RobotDevice d) =>
        widget.robot.isDesktop ? d.canOpenConsole : d.canTakeControl;
    if (device != null && !canOpen(device)) {
      if (_canSelectRoute(device)) {
        await _connectionOnly(device);
      } else {
        _notify('此设备仅支持查看和监看');
      }
      return;
    }
    if (_busy ||
        _hidden ||
        (_page != null && device != null) ||
        _dialog != null)
      return;
    final lan = device != null && widget.robot.usesLan(device.sn);
    final desktopEntry = device != null && widget.robot.isDesktop;
    if (desktopEntry) {
      // The tile click is the user's request. Pin it to the visible route,
      // even if a concurrent roster refresh falls back to a cloud preview.
      final epoch = _visibilityEpoch;
      await _refreshing;
      if (!_visibleAt(epoch) || _busy || _page != null || _dialog != null)
        return;
      if (lan != widget.robot.usesLan(device.sn)) {
        _notify('连接方式已变化，请重新点击设备');
        return;
      }
    } else {
      final confirmed = await _showDialog(
        icon: device == null ? Icons.logout_rounded : Icons.gamepad_outlined,
        title: device == null ? '退出登录？' : '进入设备控制？',
        content: Text(
          device == null
              ? '退出后将关闭全部视频。'
              : '${_deviceName(device)} · ${device.chassisLabel}\nSN  ${device.sn}\n\n进入控制会暂停监看，并可能接管其他终端的控制权。',
        ),
        action: device == null ? '确认退出' : '进入控制',
        danger: device == null,
      );
      if (!mounted || !confirmed) return;
    }
    final current = device == null
        ? null
        : _devices
              .where((d) => d.sameConsole(device) && canOpen(d))
              .firstOrNull;
    if (device != null && current == null) {
      _notify('设备当前不可用');
      return;
    }
    if (desktopEntry && current?.capabilities['occupied'] == true) {
      _notify('设备已被接管');
      return;
    }
    final epoch = _visibilityEpoch;
    setState(() => _busy = true);
    try {
      if (current != null && !await widget.robot.hasChassisAccess(current)) {
        if (mounted) _notify(lan ? '未确认本地底盘授权，请重新核对' : '请先在设备资料中关联对应的宇树 Go2');
        return;
      }
      if (!mounted || _hidden || epoch != _visibilityEpoch) return;
      // 等待监看控件卸载，再由 SDK 确认释放，最后打开独占控制页。
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await widget.robot.stopMonitors();
      if (!mounted) return;
      if (current == null) {
        await _leave(expired: false);
      } else if (!_hidden && epoch == _visibilityEpoch) {
        if (desktopEntry && lan != widget.robot.usesLan(current.sn)) {
          _notify('连接方式已变化，请重新点击设备');
          return;
        }
        await _control(current, epoch);
      }
    } catch (error) {
      if (!mounted) return;
      if (error is RobotException && error.expired) {
        await _leave(expired: true);
      } else {
        _notify(error is RobotException ? error.message : '切换会话失败，请重试');
      }
    } finally {
      if (mounted && _timer.isActive) {
        setState(() {
          _busy = false;
          _devices = [];
        });
        _refresh();
      }
    }
  }

  bool _visibleAt(int epoch) =>
      mounted && !_hidden && _timer.isActive && epoch == _visibilityEpoch;

  // Keep the same full-screen route. Replace only the released lease, so
  // keyboard state, joysticks and an open microphone cannot cross transports.
  Future<void> _control(RobotDevice device, int epoch) async {
    if (!widget.robot.isDesktop) {
      await Navigator.of(
        context,
      ).pushNamed<Object?>('/control', arguments: device);
      return;
    }
    var current = device;
    var openNetwork = false;
    var generation = 0;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: '/control', arguments: device),
        builder: (_) => StatefulBuilder(
          builder: (view, update) => ControlPage(
            key: ValueKey(generation),
            robot: widget.robot,
            device: current,
            openNetwork: openNetwork,
            onMonitor: (local) async {
              if (!view.mounted ||
                  !_visibleAt(epoch) ||
                  ModalRoute.of(view)?.isCurrent != true)
                return;
              // Pop to the wall after changing the route. Never construct a
              // new control page or request a chassis lease on this path.
              await _activateMode(local, epoch, sn: current.sn);
            },
            onTransfer: (local, {required showNetwork}) async {
              bool active() =>
                  view.mounted &&
                  _visibleAt(epoch) &&
                  ModalRoute.of(view)?.isCurrent == true;
              if (!active() || local == widget.robot.usesLan(current.sn))
                return false;
              if (!await _activateMode(local, epoch, sn: current.sn) ||
                  !active())
                return false;
              final fresh = await _verifiedDevice(current, active);
              if (!active() || fresh == null) return false;
              if (fresh.capabilities['occupied'] == true ||
                  !fresh.boardOnline) {
                _notify('设备已被占用或离线，未接管');
                return false;
              }
              if (!await widget.robot.hasChassisAccess(fresh)) {
                if (mounted) _notify('未确认底盘授权，未接管');
                return false;
              }
              if (!active() || local != widget.robot.usesLan(fresh.sn))
                return false;
              update(() {
                current = fresh;
                openNetwork = !local && showNetwork;
                generation++;
              });
              return true;
            },
          ),
        ),
      ),
    );
  }

  Future<RobotDevice?> _verifiedDevice(
    RobotDevice previous,
    bool Function() active,
  ) async {
    var next = await widget.robot.deviceForControl(previous.sn);
    // On LAN -> cloud the roster can still show the peer just released.
    // Never transfer its authorization to the new transport.
    for (
      var i = 0;
      active() &&
          !widget.robot.usesLan(previous.sn) &&
          next != null &&
          next.activeGo2Peer &&
          previous.sameAttachment(next);
      i++
    ) {
      if (i >= 12) {
        _notify('Go2 尚未释放，未接管');
        return null;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!active()) return null;
      next = await widget.robot.deviceForControl(previous.sn);
    }
    if (!active()) return null;
    if (next == null || !next.canOpenConsole) {
      _notify('原设备不可用，请核对板卡模式后重新接管');
    } else if (!previous.sameConsole(next)) {
      _notify('底盘信息已变化，请重新核对设备');
    } else {
      return next;
    }
    return null;
  }

  Future<bool> _activateMode(
    bool local,
    int epoch, {
    required String sn,
  }) async {
    // Stop every subscription before enabling another transport, including
    // a preview still waiting for its first frame.
    await WidgetsBinding.instance.endOfFrame;
    await _refreshing;
    await _suspending;
    if (!_visibleAt(epoch)) return false;
    await widget.robot.stopMonitors();
    if (!_visibleAt(epoch)) return false;
    final step = await widget.robot.switchMode(local, sn: sn);
    if (!mounted) return false;
    setState(() {
      _devices = [];
      _failed = false;
    });
    if (!_visibleAt(epoch)) return false;
    if (step == DesktopModeStep.login) {
      await _orderWrite;
      await _initialAliases;
      if (!_visibleAt(epoch)) return false;
      final name = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (context) => LoginView(
          robot: widget.robot,
          cloudVerification: true,
          fixedAccount: _cloudUser,
          onSignedIn: (name) => Navigator.of(context).pop(name),
        ),
      );
      if (!mounted || name == null) return false;
      if (_cloudUser == null) {
        _cloudUser = name;
        _lastModels.clear();
        _order = [];
        _aliases = null;
        await Future.wait([_loadOrder(), _loadAliases()]);
      }
      if (!_visibleAt(epoch)) return false;
      // Authentication must never move any other dog off its chosen route.
      return await widget.robot.switchMode(false, sn: sn) ==
          DesktopModeStep.ready;
    }
    return true;
  }

  bool _canSelectRoute(RobotDevice d) =>
      widget.robot.isDesktop &&
      !widget.robot.demo &&
      d.enabled &&
      d.model == 'D1';

  // An offline dog cannot acquire a lease. Let its control page offer
  // a manual route change without opening video or sending input.
  Future<void> _connectionOnly(RobotDevice device) async {
    if (_busy || _hidden || _dialog != null || _page != null) return;
    final epoch = _visibilityEpoch;
    setState(() => _busy = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      await _refreshing;
      if (!_visibleAt(epoch)) return;
      await widget.robot.stopMonitors();
      if (!_visibleAt(epoch)) return;
      final local = widget.robot.usesLan(device.sn);
      final choice = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          settings: RouteSettings(
            name: '/control/connection',
            arguments: device,
          ),
          builder: (_) => _DisconnectedControl(
            device: device,
            local: local,
            verifyCloud: !local && widget.robot.cloudExpired,
          ),
        ),
      );
      if (!_visibleAt(epoch) || choice == null) return;
      await _activateMode(choice, epoch, sn: device.sn);
    } catch (e) {
      if (mounted) _notify(e is RobotException ? e.message : '请检查设备连接');
    } finally {
      if (mounted && _timer.isActive) {
        setState(() {
          _busy = false;
          _devices = [];
        });
        _refresh();
      }
    }
  }

  Future<void> _switchPreview(bool preferRear) async {
    if (!widget.robot.isDesktop ||
        _busy ||
        _hidden ||
        _dialog != null ||
        _page != null)
      return;
    final epoch = _visibilityEpoch;
    if (preferRear) {
      final confirmed = await _showDialog(
        icon: Icons.switch_video_outlined,
        title: '切换到后摄？',
        content: const Text(
          '有后摄的设备会优先显示后摄，请核对画面方向。'
          '\n\n单摄设备保持原视角。'
          '此设置只影响本机本次登录的监看，不更改板端画质。',
        ),
        action: '确认切换',
      );
      if (!confirmed || !mounted || _page != null) return;
    }
    // 先卸载旧画面，再等待媒体释放，最后按新偏好重建可见页。
    setState(() => _busy = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await widget.robot.stopMonitors();
      if (!mounted || _hidden || epoch != _visibilityEpoch) return;
      widget.robot.preferRearPreview = preferRear;
    } catch (e) {
      if (!mounted) return;
      if (e is RobotException && e.expired) {
        await _leave(expired: true);
      } else {
        _notify('未能切换监看镜头，保留原设置');
      }
    } finally {
      if (mounted && _timer.isActive) {
        setState(() => _busy = false);
        _refresh();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final lanOnly = widget.robot.lanOnly;
    return PopScope<void>(
      canPop: !_busy,
      child: Scaffold(
        backgroundColor: widget.robot.consoleLayout ? consoleBlack : _paper,
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          child:
              _hidden ||
                  _page != null ||
                  (_busy && ModalRoute.isCurrentOf(context) == false)
              ? const SizedBox.shrink()
              : _busy
              ? Center(
                  child: CircularProgressIndicator(
                    color: widget.robot.consoleLayout ? consoleAccent : _accent,
                  ),
                )
              : MonitorWall(
                  key: ValueKey(_visibilityEpoch),
                  robot: widget.robot,
                  devices: _devices,
                  loading: _devices.isEmpty && !_failed && _refreshing != null,
                  emptyMessage: _failed
                      ? lanOnly
                            ? '局域网连接失败，请检查板卡和网络'
                            : '加载失败，请刷新或重新登录'
                      : lanOnly
                      ? '未找到可用的离线上装'
                      : '当前账号没有设备',
                  initiallyPaused: _paused,
                  session: _wallSession,
                  onPreviewChanged: _switchPreview,
                  onPaused: (value) => _paused = value,
                  onOpen: (d) => _confirm(device: d),
                  onSettings: _openSettings,
                  onBind: widget.robot.deviceAdmin ? _bind : null,
                  onReorder: _reorder,
                  onInfo: _showDeviceDialog,
                  onRefresh: () => _refresh(manual: true),
                ),
        ),
      ),
    );
  }
}

String _deviceName(RobotDevice device) => device.displayName;

class _Presence extends StatelessWidget {
  const _Presence({required this.device});
  final RobotDevice device;

  @override
  Widget build(BuildContext context) {
    final label = device.boardStatus;
    final color = device.boardOnline ? _accent : _muted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 7, color: color),
        const SizedBox(width: 6),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, style: TextStyle(color: _ink, fontSize: 15)),
          ),
        ),
      ],
    );
  }
}

/// A disconnected control page has no input handlers and never starts a lease.
class _DisconnectedControl extends StatelessWidget {
  const _DisconnectedControl({
    required this.device,
    required this.local,
    required this.verifyCloud,
  });
  final RobotDevice device;
  final bool local, verifyCloud;

  @override
  Widget build(BuildContext context) {
    final message = verifyCloud
        ? '云端登录已过期'
        : device.online
        ? '${device.boardStatus} · ${device.dogSummary}'
        : local
        ? '局域网连接失败，云端暂不可用'
        : device.boardStatus;
    return Theme(
      data: consoleTheme,
      child: Scaffold(
        backgroundColor: consoleBlack,
        appBar: AppBar(
          backgroundColor: consoleBlack,
          title: Text(device.displayName, overflow: TextOverflow.ellipsis),
          actions: [
            DesktopConnectionMode(
              local: local,
              compact: MediaQuery.sizeOf(context).width < 800,
              onChanged: (value) => Navigator.pop(context, value),
            ),
            const SizedBox(width: 16),
          ],
        ),
        body: Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  device.boardOnline
                      ? Icons.videocam_outlined
                      : local
                      ? Icons.lan_outlined
                      : Icons.cloud_off_outlined,
                  size: 42,
                  color: Colors.white54,
                ),
                const SizedBox(height: 16),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: consoleTheme.textTheme.titleLarge,
                ),
                if (device.boardOnline)
                  const Text(
                    '仅可监看，运动控制不可用',
                    style: TextStyle(color: Colors.white70),
                  )
                else
                  Text(
                    device.dogSummary,
                    style: const TextStyle(color: Colors.white70),
                  ),
                const SizedBox(height: 8),
                Text(device.sn, style: const TextStyle(color: Colors.white60)),
                const SizedBox(height: 22),
                if (verifyCloud)
                  FilledButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('验证云端账号'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
