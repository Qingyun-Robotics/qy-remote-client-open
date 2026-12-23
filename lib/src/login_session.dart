import 'dart:async';

import 'package:flutter/material.dart';

import 'robot.dart';

/// 两种首页共用一次启动验证。退出登录后仅返回表单，不再自动恢复。
class LoginSession extends StatefulWidget {
  const LoginSession({
    super.key,
    required this.robot,
    required this.login,
    required this.devices,
  });

  final RobotSdk robot;
  final Widget Function(ValueChanged<String> onSignedIn) login;
  final Widget Function(
    String account,
    VoidCallback onExit,
    VoidCallback onClearFailed,
  )
  devices;

  @override
  State<LoginSession> createState() => _LoginSessionState();
}

enum _Step { waiting, restoring, retry, clearing, clearFailed, restored, ready }

class _LoginSessionState extends State<LoginSession>
    with WidgetsBindingObserver {
  _Step _step = _Step.waiting;
  String? _account;
  bool get _foreground {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.robot.isDesktop || widget.robot.demo) {
      _step = _Step.ready;
    } else if (_foreground) {
      unawaited(_start());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (_step == _Step.waiting) unawaited(_start());
    if (_step == _Step.restored) setState(() => _step = _Step.ready);
  }

  void _show([String? account]) {
    if (!mounted) return;
    setState(() {
      _account = account;
      // 后台完成验证时，等到前台再挂载设备列表及定时刷新。
      _step = account != null && !_foreground ? _Step.restored : _Step.ready;
    });
  }

  void _clearFailed() {
    if (!mounted) return;
    setState(() {
      _account = null;
      _step = _Step.clearFailed;
    });
  }

  Future<void> _start({bool clear = false}) async {
    if (!_foreground) return;
    if (clear) {
      if (_step != _Step.retry && _step != _Step.clearFailed) return;
    } else if (_step != _Step.waiting && _step != _Step.retry) {
      return;
    }
    setState(() => _step = clear ? _Step.clearing : _Step.restoring);
    try {
      if (clear) {
        await widget.robot.logout();
        _show();
      } else {
        _show(await widget.robot.restoreLogin());
      }
    } catch (e) {
      if (!mounted) return;
      if (clear) {
        // 服务端会话已失效也不能证明本机凭据已清除。
        _clearFailed();
      } else if (e is RobotException && e.expired) {
        _show();
      } else {
        setState(() => _step = _Step.retry);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_step == _Step.ready) {
      final account = _account;
      return account == null
          ? widget.login(_show)
          : widget.devices(account, _show, _clearFailed);
    }
    final clearFailed = _step == _Step.clearFailed;
    final failed = _step == _Step.retry || clearFailed;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!failed) ...[
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                ],
                Text(switch (_step) {
                  _Step.retry => '暂时无法恢复登录，请检查网络后重试',
                  _Step.clearing => '正在退出登录',
                  _Step.clearFailed => '未能清除本机登录状态，请重试',
                  _ => '正在恢复登录',
                }, textAlign: TextAlign.center),
                if (failed) ...[
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton(
                        onPressed: () => _start(clear: clearFailed),
                        child: const Text('重试'),
                      ),
                      if (!clearFailed)
                        TextButton(
                          onPressed: () => _start(clear: true),
                          child: const Text('改用账号登录'),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
