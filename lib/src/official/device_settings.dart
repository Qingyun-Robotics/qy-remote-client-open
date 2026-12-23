part of 'functions_view.dart';

class _AppSettingsPage extends StatefulWidget {
  const _AppSettingsPage({
    required this.account,
    required this.robot,
    required this.onLogout,
  });
  final String account;
  final RobotSdk robot;
  final VoidCallback onLogout;

  @override
  State<_AppSettingsPage> createState() => _AppSettingsPageState();
}

class _AppSettingsPageState extends State<_AppSettingsPage> {
  late final _version = widget.robot.version();

  @override
  Widget build(BuildContext context) {
    return ControlWorkspace(
      title: '设置',
      child: _SettingsSections(
        primary: _SettingsSection(
          title: '账号',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: ControlWorkspace.surfaceActive,
                    foregroundColor: ControlWorkspace.accent,
                    child: Icon(Icons.person_outline),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.account.isEmpty ? '已登录' : widget.account,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 28),
              TextButton.icon(
                onPressed: widget.onLogout,
                style: TextButton.styleFrom(
                  foregroundColor: ControlWorkspace.danger,
                ),
                icon: const Icon(Icons.logout, size: 18),
                label: const Text('退出登录'),
              ),
            ],
          ),
        ),
        secondary: _SettingsSection(
          title: '关于应用',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                appDisplayName,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              FutureBuilder<String>(
                future: _version,
                builder: (_, value) => Text('SDK 版本　${value.data ?? '暂未获取'}'),
              ),
              if (widget.robot.demo) ...[
                const SizedBox(height: 6),
                const Text('离线演示', style: TextStyle(color: _muted)),
              ],
              TextButton(
                onPressed: () => showLicensePage(
                  context: context,
                  applicationName: appDisplayName,
                  applicationVersion: '2.2.0 (126)',
                ),
                child: const Text('第三方许可'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One scroll surface keeps both columns reachable when the keyboard resizes the page.
class _SettingsSections extends StatelessWidget {
  const _SettingsSections({required this.primary, required this.secondary});
  final Widget primary;
  final Widget secondary;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 640 * scale.clamp(1.0, 1.5);
        return ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            wide ? 28 : 16,
            wide ? 24 : 16,
            wide ? 28 : 16,
            24,
          ),
          children: [
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: primary),
                  const SizedBox(width: 18),
                  Expanded(flex: 2, child: secondary),
                ],
              )
            else ...[
              primary,
              const SizedBox(height: 16),
              secondary,
            ],
          ],
        );
      },
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: ControlWorkspace.surface,
        border: Border.all(color: ControlWorkspace.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w700,
                color: ControlWorkspace.text,
              ),
            ),
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

enum _Section { details, rename, edit, bind, unbind, ota }

class _DeviceSettingsPage extends StatefulWidget {
  const _DeviceSettingsPage({
    required this.owner,
    this.device,
    this.binding = false,
    this.onControl,
  });
  final _FunctionsViewState owner;
  final RobotDevice? device;
  final bool binding;
  final ValueChanged<RobotDevice>? onControl;
  @override
  State<_DeviceSettingsPage> createState() => _DeviceSettingsPageState();
}

class _DeviceSettingsPageState extends State<_DeviceSettingsPage>
    with WidgetsBindingObserver {
  final _sn = TextEditingController();
  final _name = TextEditingController();
  final _remark = TextEditingController();
  final _secret = TextEditingController();
  _FunctionsViewState get owner => widget.owner;
  RobotSdk get robot => owner.widget.robot;
  late _Section _section;
  bool _busy = false, _reading = false, _hidden = false;
  bool _submitting = false;
  ActivationCodeAction _codeAction = ActivationCodeAction.reset;
  RobotOtaStatus? _ota;
  SoftwareRelease? _running, _available;
  String? _softwareMessage;
  bool _checking = false;
  double? _progress;
  String? _error;
  Timer? _poll;
  String? _pendingCancellation;
  Go2Link? _link;
  int _linkRequest = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _section = widget.binding ? _Section.bind : _Section.details;
    unawaited(_readGo2());
    if (widget.binding && robot.demo) {
      var index = 4;
      while (owner._devices.any((d) => d.sn == 'DEMO-D1-$index')) {
        index++;
      }
      _sn.text = 'DEMO-D1-$index';
    }
  }

  @override
  void didUpdateWidget(_DeviceSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final device = widget.device;
    final old = oldWidget.device;
    if (device?.canManageGo2 != old?.canManageGo2 ||
        device?.boardBoundGo2 != old?.boardBoundGo2 ||
        (device != null && old != null && !device.sameAttachment(old))) {
      _link = null;
      unawaited(_readGo2());
    }
  }

  Future<void> _readGo2({bool authorize = false}) async {
    final id = ++_linkRequest;
    final device = widget.device;
    if (device == null || !device.canManageGo2) return;
    // An existing board binding makes the automatic vault lookup unnecessary.
    // Explicit configuration still opens the account / chassis selector.
    if (!authorize && device.boardBoundGo2) return;
    if (authorize) {
      if (_busy || _hidden) return;
      setState(() {
        _busy = true;
        _error = null;
      });
    }
    try {
      final link = authorize
          ? await robot.go2Authorize(device.sn)
          : await robot.go2Status(device.sn);
      if (mounted && id == _linkRequest) setState(() => _link = link);
    } catch (error) {
      if (id == _linkRequest) _failure(error);
    } finally {
      if (authorize && mounted) setState(() => _busy = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _hidden = state != AppLifecycleState.resumed;
    if (_hidden) {
      _secret.clear();
    } else if (_section == _Section.ota) {
      _readOta();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _sn.dispose();
    _name.dispose();
    _remark.dispose();
    _secret.clear();
    _secret.dispose();
    super.dispose();
  }

  void _switch(_Section section) {
    if (_busy) return;
    _poll?.cancel();
    _secret.clear();
    if (section == _Section.rename) _name.text = widget.device!.name;
    if (section == _Section.edit) {
      _name.text = widget.device!.name;
      _remark.text = widget.device!.remark;
    }
    setState(() {
      _error = null;
      _section = section;
      _codeAction = ActivationCodeAction.reset;
    });
    if (section == _Section.ota) {
      _ota = null;
      unawaited(_checkApp());
      _readOta();
      _poll = Timer.periodic(const Duration(seconds: 4), (_) {
        if (_ota?.hasActiveTask == true) _readOta();
      });
    }
  }

  bool get _maySubmit => _section == _Section.ota
      ? widget.device?.canUpgradeBoard == true
      : _canMaintain;
  bool get _canMaintain =>
      widget.binding || widget.device?.supportsMaintenance == true;
  void _back() {
    if (_busy) return;
    if (_section == _Section.bind || _section == _Section.details) {
      Navigator.maybePop(context);
    } else {
      _switch(_Section.details);
    }
  }

  void _failure(Object error) {
    if (!mounted) return;
    if (error is RobotException && error.expired) {
      if (owner.mounted) unawaited(owner._leave(expired: true));
      return;
    }
    setState(
      () => _error = error is RobotException ? error.message : '操作未完成，请刷新后检查结果',
    );
  }

  Future<void> _readOta() async {
    final d = widget.device;
    if (d == null ||
        !_maySubmit ||
        _hidden ||
        _reading ||
        _busy ||
        _section != _Section.ota)
      return;
    setState(() => _reading = true);
    try {
      final state = await robot.otaStatus(d.sn);
      if (!mounted || _section != _Section.ota || d.sn != widget.device?.sn)
        return;
      setState(() {
        _ota = state;
        _error = null;
        if (!state.tasks.any(
          (task) => task.id == _pendingCancellation && !task.finished,
        ))
          _pendingCancellation = null;
      });
    } catch (error) {
      if (mounted && _section == _Section.ota) _failure(error);
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Widget _permission() => Text(
    robot.demo ? '离线演示，操作只影响本次模拟设备。' : '维护功能需应用启用且账号获授权。执行结果以服务端为准。',
    style: const TextStyle(color: _muted, height: 1.5),
  );

  Future<void> _submit({
    required String title,
    required String description,
    required String button,
    required Future<String?> Function() run,
    bool danger = false,
    bool refresh = false,
    bool close = false,
  }) async {
    if (_busy || _hidden || !_maySubmit || _reading) return;
    final currentSn = widget.binding
        ? _sn.text.trim().toUpperCase()
        : widget.device!.sn;
    setState(() {
      _busy = true;
      _error = null;
    });
    bool reload = false;
    try {
      final accepted = await owner._showDialog(
        icon: danger ? Icons.warning_amber : Icons.verified_user_outlined,
        title: title,
        content: Text('SN  $currentSn\n\n$description'),
        action: button,
        danger: danger,
      );
      if (!accepted ||
          !mounted ||
          _hidden ||
          !_maySubmit ||
          (!widget.binding && widget.device?.sn != currentSn))
        return;
      if (!widget.binding &&
          !owner._devices.any(
            (d) =>
                d.sn == currentSn &&
                (_section == _Section.ota
                    ? d.canUpgradeBoard
                    : d.supportsMaintenance),
          ))
        return;
      setState(() => _submitting = true);
      final operation = run();
      _secret.clear();
      final message = await operation;
      if (refresh && mounted) await owner._reloadAfterWrite();
      if (!mounted || !owner.mounted || !owner._timer.isActive) return;
      if (message != null) owner._notify(message);
      reload = _section == _Section.ota;
      if (close) {
        Navigator.of(context).pop();
      } else if (_section == _Section.edit) {
        setState(() => _section = _Section.details);
      }
    } catch (error) {
      _failure(error);
    } finally {
      if (mounted) {
        _secret.clear();
        setState(() {
          _busy = false;
          _submitting = false;
        });
        if (reload) _readOta();
      }
    }
  }

  Future<void> _upload(RobotDevice device) => _submit(
    title: '上传音频？',
    description: '所选文件将上传至该设备的音频库。请确认文件可供使用。',
    button: '确认上传',
    run: () async {
      final clip = await robot.uploadAudio(device.sn);
      return clip == null ? null : '${clip.name} 已上传，进入控制后可保存到设备或播放';
    },
  );

  void _save() {
    final sn = _sn.text.trim().toUpperCase();
    final remark = _remark.text.trim();
    final name = _name.text.trim();
    final d = widget.device;
    if (widget.binding) {
      if (!robot.demo &&
          (!RegExp(r'^[A-Z0-9]{13,16}$').hasMatch(sn) ||
              _secret.text.trim().length != 8)) {
        setState(() => _error = '请检查设备序列号和 8 位激活码');
        return;
      }
      _submit(
        title: '绑定设备？',
        description: '将该设备绑定到当前账号。请核对机身序列号。',
        button: '确认绑定',
        refresh: true,
        close: true,
        run: () async {
          await robot.bindDevice(
            sn,
            activationCode: _secret.text,
            remark: remark,
            confirmed: true,
          );
          return '已绑定设备';
        },
      );
    } else if (d != null && _section == _Section.edit) {
      if (name.isEmpty) {
        setState(() => _error = '请填写设备名称');
        return;
      }
      if (name == d.name && remark == d.remark) {
        setState(() => _error = '资料没有变化');
        return;
      }
      _submit(
        title: '保存修改？',
        description:
            '设备名称　$name\n备注　${remark.isEmpty ? '清空' : remark}\n请确认以上资料。',
        button: '确认保存',
        refresh: true,
        run: () async {
          await robot.updateDevice(
            d.sn,
            name: name == d.name ? null : name,
            remark: remark == d.remark ? null : remark,
            confirmed: true,
          );
          return '设备资料已更新';
        },
      );
    } else if (d != null && _section == _Section.unbind) {
      if (!robot.demo && _secret.text.isEmpty) {
        setState(() => _error = '请输入当前账号密码');
        return;
      }
      final reset = _codeAction == ActivationCodeAction.reset;
      _submit(
        title: '确认解绑？',
        description:
            '将解除当前账号与「${_deviceName(d)}」的绑定。\n${reset ? '原激活码将失效，请向管理员获取新码。' : '原激活码仍可用，持有人可重新绑定。'}',
        button: '确认解绑',
        danger: true,
        refresh: true,
        close: true,
        run: () async {
          await robot.unbindDevice(
            d.sn,
            password: _secret.text,
            activationCodeAction: _codeAction,
            confirmed: true,
          );
          return '设备已解绑';
        },
      );
    }
  }

  void _start(RobotDevice device, RobotRelease release) {
    _submit(
      title: '更新至 ${release.version}？',
      description: '升级将中断视频和控制。请确认设备已停止运动、供电和网络稳定，其他操作员已退出监看和控制。离开此页不会取消升级。',
      button: '确认更新',
      danger: true,
      run: () async {
        await robot.stopMonitors();
        if (!mounted ||
            _hidden ||
            !_maySubmit ||
            widget.device?.capabilities['occupied'] == true ||
            widget.device?.sn != device.sn)
          return null;
        await robot.startOta(device.sn, release.id, confirmed: true);
        return '升级任务已提交，请查看设备回报';
      },
    );
  }

  void _cancel(RobotDevice device, RobotOtaTask task) {
    _submit(
      title: '取消升级任务？',
      description: '目标版本 ${task.version}。设备进入安装阶段后不能取消。',
      button: '确认取消任务',
      danger: true,
      run: () async {
        await robot.cancelOta(device.sn, task.id, confirmed: true);
        _pendingCancellation = task.id;
        return '已请求取消，请等待设备确认';
      },
    );
  }

  Future<void> _rename(String value) async {
    final device = widget.device;
    if (_busy || _hidden || device == null || !device.canRename) return;
    final name = value.trim();
    if (name == device.name) {
      setState(() => _error = '设备名称没有变化');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await robot.renameDevice(device.sn, name);
      if (!mounted || !owner.mounted || !owner._timer.isActive) return;
      await owner._reloadAfterWrite();
      if (!mounted || !owner.mounted || !owner._timer.isActive) return;
      setState(() => _section = _Section.details);
      owner._notify(robot.demo ? '演示设备名称已更新' : '已保存设备名称，同一账号的其他端刷新后可见');
    } catch (error) {
      _failure(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _editName(RobotDevice device) {
    final previous = owner._aliases?[device.sn]?.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('SN　${device.sn}'),
        const SizedBox(height: 18),
        TextField(
          key: const Key('device-rename'),
          controller: _name,
          enabled: !_busy,
          maxLength: 100,
          decoration: const InputDecoration(labelText: '设备名称'),
          onSubmitted: _rename,
        ),
        if (previous != null && previous.isNotEmpty && previous != device.name)
          Align(
            alignment: Alignment.centerLeft,
            child: ActionChip(
              label: Text('使用旧别名「$previous」', overflow: TextOverflow.ellipsis),
              onPressed: _busy ? null : () => _name.text = previous,
            ),
          ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : () => _rename(_name.text),
          child: const Text('保存名称'),
        ),
      ],
    );
  }

  Widget _edit() {
    final unbind = _section == _Section.unbind;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.binding)
          TextField(
            key: const Key('bind-sn'),
            controller: _sn,
            enabled: !robot.demo && !_busy,
            textCapitalization: TextCapitalization.characters,
            maxLength: 16,
            autocorrect: false,
            decoration: const InputDecoration(labelText: '设备序列号'),
          )
        else
          Text(
            '${widget.device!.name}  ·  ${widget.device!.sn}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        const SizedBox(height: 16),
        if (_section == _Section.edit)
          TextField(
            key: const Key('device-name'),
            controller: _name,
            enabled: !_busy,
            maxLength: 100,
            decoration: const InputDecoration(labelText: '设备名称'),
          )
        else if (!robot.demo)
          TextField(
            key: const Key('device-secret'),
            controller: _secret,
            enabled: !_busy,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            autofillHints: null,
            maxLength: unbind ? 64 : 8,
            decoration: InputDecoration(
              labelText: unbind ? '当前账号密码' : '8 位设备激活码',
            ),
          ),
        if (unbind) ...[
          DropdownButtonFormField<ActivationCodeAction>(
            initialValue: _codeAction,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '解绑后的激活码'),
            items: const [
              DropdownMenuItem(
                value: ActivationCodeAction.reset,
                child: Text('作废原码并重新生成'),
              ),
              DropdownMenuItem(
                value: ActivationCodeAction.reuse,
                child: Text('保留原码供再次绑定'),
              ),
            ],
            onChanged: _busy
                ? null
                : (mode) {
                    if (mode != null) setState(() => _codeAction = mode);
                  },
          ),
        ] else
          TextField(
            key: const Key('device-remark'),
            controller: _remark,
            enabled: !_busy,
            maxLength: 255,
            decoration: const InputDecoration(labelText: '备注'),
          ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy ? null : _save,
          style: FilledButton.styleFrom(
            backgroundColor: unbind ? const Color(0xffbd3d3e) : consoleTeal,
          ),
          child: Text(
            widget.binding
                ? '绑定'
                : unbind
                ? '解绑'
                : '保存修改',
          ),
        ),
      ],
    );
  }

  String _time(DateTime? value) =>
      value == null ? '暂无回报' : value.toLocal().toString().split('.').first;
  Future<void> _checkApp({bool refresh = false}) async {
    final updater = robot.appUpdater;
    if (_checking || updater == null || _busy) return;
    setState(() {
      _checking = true;
      _softwareMessage = null;
      _available = null;
    });
    try {
      final running = await updater.current();
      if (!mounted) return;
      setState(() => _running = running);
      final release = await updater.check(refresh: refresh);
      if (mounted) setState(() => _available = release);
    } catch (e) {
      if (mounted)
        setState(
          () => _softwareMessage = e is RobotException
              ? e.message
              : '未能检查软件版本，请检查网络后重试',
        );
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _installApp(
    SoftwareUpdater updater,
    SoftwareRelease release,
  ) async {
    bool canOpen() =>
        mounted &&
        !_hidden &&
        _section == _Section.ota &&
        owner.mounted &&
        owner._timer.isActive &&
        ModalRoute.of(context)?.isCurrent == true &&
        _ota?.hasActiveTask != true &&
        identical(release, _available);
    if (!canOpen() || _busy || _reading) return;
    setState(() {
      _busy = true;
      _softwareMessage = null;
    });
    try {
      final accepted = await owner._showDialog(
        icon: Icons.system_update_alt,
        title: '更新控制软件？',
        content: Text(
          '${updater.platformLabel}  ${release.label}\n\n${updater.instructions}\n安装可能中断监看，保留登录信息和设置。',
        ),
        action: '下载并安装',
      );
      if (!accepted || !canOpen()) return;
      setState(() => _progress = 0);
      final result = await updater.install(release, (value) {
        if (mounted) setState(() => _progress = value);
      }, canOpen);
      if (mounted) setState(() => _softwareMessage = result);
    } catch (e) {
      if (mounted)
        setState(
          () => _softwareMessage = e is RobotException
              ? e.message
              : '未能完成更新，请检查网络和存储空间后重试',
        );
    } finally {
      if (mounted)
        setState(() {
          _busy = false;
          _progress = null;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.device;
    final detail = _section == _Section.details;
    final title = switch (_section) {
      _Section.details => '设备管理',
      _Section.rename => '修改设备名称',
      _Section.bind => '绑定设备',
      _Section.edit => '编辑资料',
      _Section.ota => 'OTA 升级',
      _Section.unbind => '解绑设备',
    };
    return PopScope<void>(
      canPop: !_busy && (widget.binding || detail),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_busy) _back();
      },
      child: Theme(
        data: consoleTheme,
        child: Scaffold(
          appBar: AppBar(
            toolbarHeight: 52,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_rounded),
              tooltip: detail || widget.binding ? '关闭' : '返回设备资料',
              onPressed: _busy ? null : _back,
            ),
            title: FittedBox(fit: BoxFit.scaleDown, child: Text(title)),
            actions: [
              if (detail &&
                  current != null &&
                  (current.supportsControl ||
                      robot.isDesktop && current.upperOnly))
                _toolbarAction(
                  current.upperOnly ? '测试上装' : '申请控制',
                  Icons.arrow_forward_rounded,
                  _busy ||
                          !current.canOpenConsole ||
                          current.capabilities['occupied'] == true ||
                          widget.onControl == null
                      ? null
                      : () => widget.onControl!(current),
                  trailing: true,
                ),
              if (_section == _Section.ota)
                _toolbarAction(
                  '检查更新',
                  Icons.refresh_rounded,
                  _busy || _checking || _reading
                      ? null
                      : () {
                          unawaited(_checkApp(refresh: true));
                          unawaited(_readOta());
                        },
                ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: current == null && !widget.binding
                ? const Center(child: Text('设备当前不可用'))
                : detail
                ? _dashboard(context, current!)
                : _section == _Section.ota
                ? _otaDashboard(context, current!)
                : (_section == _Section.rename
                      ? current?.canRename != true
                      : !_canMaintain)
                ? const Center(child: Text('此设备没有维护权限'))
                : SingleChildScrollView(
                    key: ValueKey(_section),
                    padding: const EdgeInsets.all(20),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 610),
                        child: ConsolePanel(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_section == _Section.rename)
                                const Text(
                                  '保存后会同步到同一账号下的其他设备，备注保持不变。',
                                  style: TextStyle(color: _muted),
                                )
                              else
                                _permission(),
                              const SizedBox(height: 20),
                              if (_error != null) _notice(_error!),
                              if (_section == _Section.rename)
                                _editName(current!)
                              else
                                _edit(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
