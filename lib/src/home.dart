// 可自由修改的界面层。登录、设备、视频和控制统一使用 robot.dart 的公开接口。
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'branding.dart';
import 'login_session.dart';
import 'robot.dart';

const _blue = Color(0xff008d7e);
const _mint = Color(0xff04dec1);
const _subtle = Color(0xffb6b6bb);
const _panel = Color(0xff212124);
const _edge = Color(0xff414144);
const _background = Color(0xff111113);

class PartnerHome extends StatelessWidget {
  const PartnerHome({super.key, required this.robot});
  final RobotSdk robot;

  @override
  Widget build(BuildContext context) => LoginSession(
    key: ObjectKey(robot),
    robot: robot,
    login: (onSignedIn) => _SignIn(robot, onSignedIn),
    devices: (account, onExit, onClearFailed) =>
        _Station(robot, account, onExit, onClearFailed),
  );
}

class _SignIn extends StatefulWidget {
  const _SignIn(this.robot, this.onSignedIn);
  final RobotSdk robot;
  final ValueChanged<String> onSignedIn;

  @override
  State<_SignIn> createState() => _SignInState();
}

class _SignInState extends State<_SignIn> {
  final account = TextEditingController();
  final password = TextEditingController();
  bool busy = false;
  bool hide = true;
  String? error;

  @override
  void dispose() {
    account.dispose();
    password.clear();
    password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (busy) return;
    final demo = widget.robot.demo;
    final name = demo ? 'demo' : account.text.trim();
    if (!demo && (name.isEmpty || password.text.isEmpty)) {
      setState(() => error = '请输入账号和密码');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.robot.login(name, demo ? 'demo' : password.text);
      if (mounted) {
        password.clear();
        widget.onSignedIn(name);
      }
    } catch (e) {
      if (!mounted) return;
      password.clear();
      setState(() {
        busy = false;
        hide = true;
        error = e is RobotException ? e.toString() : '登录失败，请重试';
      });
    }
  }

  Widget _form() {
    final demo = widget.robot.demo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(appDisplayName, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Text(
          demo ? '当前为离线演示，操作仅影响模拟设备。' : '请使用已分配设备权限的账号登录。',
          style: const TextStyle(color: _subtle, height: 1.5, fontSize: 14),
        ),
        const SizedBox(height: 24),
        if (!demo) ...[
          TextField(
            key: const Key('account'),
            controller: account,
            enabled: !busy,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '账号',
              prefixIcon: Icon(Icons.person_outline),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const Key('password'),
            controller: password,
            enabled: !busy,
            obscureText: hide,
            autocorrect: false,
            enableSuggestions: false,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: '密码',
              prefixIcon: const Icon(Icons.lock_outline),
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: hide ? '显示密码' : '隐藏密码',
                onPressed: () => setState(() => hide = !hide),
                icon: Icon(hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              ),
            ),
          ),
          const SizedBox(height: 18),
        ],
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(error!, style: const TextStyle(color: Color(0xffff9d90))),
          ),
        FilledButton(
          key: const Key('sign-in'),
          style: FilledButton.styleFrom(
            backgroundColor: _blue,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(50),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          ),
          onPressed: busy ? null : _submit,
          child: busy
              ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      demo ? '体验演示' : '登录',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 10),
                    const Icon(Icons.arrow_forward_rounded, size: 20),
                  ],
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _background,
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 620;
          final size = math.min(328.0, box.maxHeight * (wide ? .79 : .37));
          final image = Center(
            child: SizedBox.square(
              dimension: size,
              child: CustomPaint(
                painter: const _Beacon(),
                child: Center(
                  child: Text(
                    'QY',
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontSize: size * .24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -size * .009,
                    ),
                  ),
                ),
              ),
            ),
          );
          final form = ConstrainedBox(constraints: const BoxConstraints(maxWidth: 372), child: _form());
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(26),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: wide
                    ? Row(
                        children: [
                          Expanded(child: image),
                          const SizedBox(width: 30),
                          Flexible(child: form),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [image, const SizedBox(height: 32), form],
                      ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

// 无需外部图片的示例标志，可替换为自己的品牌素材。
class _Beacon extends CustomPainter {
  const _Beacon();

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    canvas.translate(size.width / 2, size.height / 2);
    final glow = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0xff104e47), _background],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: r));
    canvas.drawCircle(Offset.zero, r, glow);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = _edge;
    for (final f in [.47, .69, .92]) {
      canvas.drawCircle(Offset.zero, f * r, line);
    }
    for (var i = 0; i < 48; i++) {
      canvas.drawLine(Offset(r * .92, 0), Offset(r * (i % 4 == 0 ? .98 : .94), 0), line);
      canvas.rotate(math.pi / 24);
    }
    line
      ..color = _blue
      ..strokeCap = StrokeCap.round
      ..strokeWidth = r * .019;
    canvas.drawArc(Rect.fromCircle(center: Offset.zero, radius: .69 * r), -2.6, 1.19, false, line);
    line.color = _mint;
    canvas.drawArc(Rect.fromCircle(center: Offset.zero, radius: .69 * r), .22, .60, false, line);
    canvas.drawCircle(Offset(.67 * r, -.16 * r), r * .024, Paint()..color = _mint);
    canvas.drawCircle(Offset(-.54 * r, .74 * r), r * .029, Paint()..color = _blue);
  }

  @override
  bool shouldRepaint(_Beacon oldDelegate) => false;
}

class _Station extends StatefulWidget {
  const _Station(this.robot, this.account, this.onExit, this.onClearFailed);
  final RobotSdk robot;
  final String account;
  final VoidCallback onExit;
  final VoidCallback onClearFailed;
  @override
  State<_Station> createState() => _StationState();
}

class _StationState extends State<_Station> with WidgetsBindingObserver {
  List<RobotDevice> devices = [];
  bool failed = false, watching = false, paused = false;
  bool busy = false, hidden = false, searching = false;
  DialogRoute<bool>? confirmation;
  Future<void>? refresh;
  bool get loading => refresh != null;
  int visibilityEpoch = 0;
  String query = '';
  int page = 0;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
    _refresh();
  }

  @override
  void dispose() {
    _timer.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final next = state != AppLifecycleState.resumed && state != AppLifecycleState.inactive;
    if (hidden == next) return;
    setState(() {
      hidden = next;
      visibilityEpoch++;
    });
    if (!hidden) _refresh();
  }

  void _refresh() {
    if (loading || busy || hidden) return;
    setState(() {
      refresh = _loadDevices();
    });
  }

  Future<void> _loadDevices() async {
    try {
      final next = await widget.robot.devices();
      if (mounted && !busy) {
        setState(() {
          devices = next;
          failed = false;
        });
      }
    } catch (error) {
      // 列表失效时停止订阅，避免把过期的设备状态当成最新状态。
      if (!mounted || busy) return;
      if (error is RobotException && error.expired) {
        await _leave(expired: true);
      } else {
        setState(() {
          devices = [];
          failed = true;
        });
      }
    } finally {
      if (mounted) setState(() => refresh = null);
    }
  }

  Future<void> _leave({required bool expired}) async {
    _timer.cancel();
    setState(() {
      busy = true;
      devices = [];
    });
    final dialog = confirmation;
    if (dialog != null && dialog.isActive) dialog.navigator?.removeRoute(dialog);
    try {
      await widget.robot.logout();
    } catch (_) {
      if (mounted) widget.onClearFailed();
      return;
    }
    if (!mounted) return;
    if (expired) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('登录已过期，请重新登录')),
      );
    }
    widget.onExit();
  }

  Future<void> _linkGo2(RobotDevice device) async {
    if (busy || hidden || confirmation != null || !device.canManageGo2) return;
    setState(() => busy = true);
    try {
      final result = await widget.robot.go2Authorize(device.sn);
      if (!mounted || hidden) return;
      final message = !result.linked
          ? '本机未关联 Go2'
          : result.matches(device.chassis!) ? '本机已关联 Go2' : 'Go2 机身编号不符';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      if (!mounted) return;
      if (error is RobotException && error.expired) {
        await _leave(expired: true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('未能确认 Go2 关联结果')));
      }
    } finally {
      if (mounted && _timer.isActive) {
        setState(() => busy = false);
        _refresh();
      }
    }
  }

  Future<void> _confirm({RobotDevice? device}) async {
    if (busy || confirmation != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final epoch = visibilityEpoch;
    final dialog = DialogRoute<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(device == null ? '退出登录？' : '进入设备控制？'),
        content: Text(
          device == null
              ? '退出后将关闭全部视频。'
              : '${device.name} · ${device.chassisLabel}\nSN  ${device.sn}\n\n进入控制会暂停监看，并可能接管其他终端的控制权。',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(device == null ? '确认退出' : '进入控制'),
          ),
        ],
      ),
    );
    confirmation = dialog;
    final confirmed = await Navigator.of(context).push(dialog);
    // 确认期间可能正在更新在线状态或账号权限，先等本轮结果再决定能否进入。
    if (confirmed == true && loading) await refresh;
    confirmation = null;
    if (!mounted || confirmed != true || busy || hidden || epoch != visibilityEpoch) return;
    final current = device == null
        ? null
        : devices.where((d) => d.sameAttachment(device) && d.canTakeControl).firstOrNull;
    if (device != null && current == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('设备当前不可用')));
      return;
    }
    setState(() => busy = true);
    try {
      if (current != null && !await widget.robot.hasChassisAccess(current)) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先在设备列表中关联对应的宇树 Go2')),
        );
        return;
      }
      if (!mounted || hidden || epoch != visibilityEpoch) return;
      // 先卸载视频控件，再等待 SDK 释放静音监看连接，最后进入独占会话。
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await widget.robot.stopMonitors();
      if (!mounted) return;
      if (current == null) {
        await _leave(expired: false);
      } else if (!hidden && epoch == visibilityEpoch) {
        await Navigator.of(context).pushNamed('/control', arguments: current);
      }
    } catch (error) {
      if (!mounted) return;
      if (error is RobotException && error.expired) {
        await _leave(expired: true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('切换会话失败，请重试')));
      }
    } finally {
      if (mounted && _timer.isActive) {
        setState(() => busy = false);
        if (device != null) _refresh();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final results = devices
        .where((d) => [d.name, d.sn, d.remark, d.boardModelLabel, d.chassisLabel].any((s) => s.toLowerCase().contains(query)))
        .toList();
    final online = devices.where((d) => d.enabled && d.online).length;
    return Scaffold(
      backgroundColor: _background,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Column(
            children: [
              SizedBox(
                height: 60,
                child: Row(
                  children: [
                    const Icon(Icons.center_focus_strong_rounded, color: _blue, size: 28),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.robot.demo ? '$appDisplayName · 演示' : '$appDisplayName · ${widget.account}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      tooltip: searching ? '关闭搜索' : '搜索设备',
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              searching = !searching;
                              query = '';
                              page = 0;
                            }),
                      icon: Icon(searching ? Icons.close : Icons.search),
                    ),
                    IconButton(
                      tooltip: '刷新设备',
                      onPressed: loading || busy ? null : _refresh,
                      icon: const Icon(Icons.refresh),
                    ),
                    IconButton(
                      tooltip: '退出登录',
                      onPressed: busy ? null : () => _confirm(),
                      icon: const Icon(Icons.logout, size: 21),
                    ),
                  ],
                ),
              ),
              if (searching)
                TextField(
                  key: const Key('device-search'),
                  autofocus: true,
                  onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                  onChanged: (text) => setState(() {
                    query = text.trim().toLowerCase();
                    page = 0;
                  }),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: '搜索名称、备注或 SN',
                    border: OutlineInputBorder(),
                  ),
                ),
              SizedBox(
                height: 54,
                child: Row(
                  children: [
                    for (final mode in [false, true])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: TextButton(
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                  watching = mode;
                                  paused = false;
                                }),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 13),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            foregroundColor: watching == mode ? Colors.white : _subtle,
                            backgroundColor: watching == mode ? _blue : _panel,
                          ),
                          child: Text(mode ? '监看' : '设备'),
                        ),
                      ),
                    Expanded(
                      child: Text(
                        '在线 $online / ${devices.length}',
                        style: const TextStyle(color: _mint, fontSize: 13),
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: busy || (loading && devices.isEmpty && !failed)
                    ? const Center(child: CircularProgressIndicator())
                    : results.isEmpty
                    ? Center(
                        child: Text(
                          failed
                              ? '加载失败，请刷新或重新登录'
                              : devices.isEmpty
                              ? '当前账号没有设备'
                              : '没有匹配的设备',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: _subtle),
                        ),
                      )
                    : watching
                    ? _MonitorGrid(
                        robot: widget.robot,
                        devices: results,
                        page: page,
                        onPage: (i) => setState(() => page = i),
                        paused: paused || hidden,
                        onToggle: () => setState(() => paused = !paused),
                        onOpen: (device) => _confirm(device: device),
                      )
                    : ListView.separated(
                        itemCount: results.length,
                        padding: const EdgeInsets.only(top: 6, bottom: 18),
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (_, i) => _DeviceCard(
                          device: results[i],
                          onOpen: () => _confirm(device: results[i]),
                          onLink: () => _linkGo2(results[i]),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({required this.device, required this.onOpen, this.video, this.onLink});
  final VoidCallback? onLink;
  final RobotDevice device;
  final VoidCallback onOpen;
  final Widget? video;

  @override
  Widget build(BuildContext context) {
    final online = device.enabled && device.online;
    final status = device.boardStatus;
    final color = online ? _mint : _subtle;
    final name = Text(
      device.name,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final button = FilledButton(
      key: ValueKey('control-${device.sn}'),
      onPressed: device.canTakeControl ? onOpen : null,
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 36),
        backgroundColor: _blue,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Text(device.canTakeControl ? '控制' : '仅监看'),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _panel,
        border: Border.all(color: _edge),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (video != null)
            Expanded(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                child: SizedBox.expand(child: video),
              ),
            ),
          Padding(
            padding: video == null
                ? const EdgeInsets.all(16)
                : const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.circle, color: color, size: 8),
                          const SizedBox(width: 8),
                          Flexible(child: name),
                          const SizedBox(width: 8),
                          Text(status, style: TextStyle(fontSize: 12, color: color)),
                        ],
                      ),
                      if (video == null) ...[
                        const SizedBox(height: 6),
                        Text(
                          'SN  ${device.sn}',
                          style: const TextStyle(color: _subtle, fontSize: 12),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (device.remark.isNotEmpty)
                          Text(
                            device.remark,
                            style: const TextStyle(color: _subtle, fontSize: 13),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Icon(Icons.memory_outlined, color: _subtle, size: 17),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                device.dogSummary,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: _subtle, fontSize: 13),
                              ),
                            ),
                            if (device.batteryPercent case final int percent) ...[
                              const Icon(Icons.battery_std_rounded, color: _mint, size: 15),
                              Text(
                                '$percent%',
                                style: const TextStyle(color: Colors.white, fontSize: 12),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (device.canManageGo2 && onLink != null)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      button,
                      IconButton(
                        tooltip: '管理宇树 Go2 关联',
                        onPressed: onLink,
                        icon: const Icon(Icons.link_rounded),
                      ),
                    ],
                  )
                else
                  button,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// 按可用空间分页，只挂载当前页在线设备的画面。缩放窗口不应额外开流。
class _MonitorGrid extends StatelessWidget {
  const _MonitorGrid({
    required this.robot,
    required this.devices,
    required this.paused,
    required this.page,
    required this.onPage,
    required this.onToggle,
    required this.onOpen,
  });
  final RobotSdk robot;
  final List<RobotDevice> devices;
  final bool paused;
  final VoidCallback onToggle;
  final ValueChanged<RobotDevice> onOpen;
  final int page;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxHeight < 130)
        return const Center(
          child: Text('请收起搜索框或竖屏监看', style: TextStyle(color: _subtle)),
        );
      final columns = (box.maxWidth / 300).floor().clamp(1, 4);
      final rows = ((box.maxHeight - 54) / 190).floor().clamp(1, 3);
      final capacity = columns * rows;
      final count = (devices.length / capacity).ceil();
      final current = math.min(page, count - 1);
      final visible = devices.skip(current * capacity).take(capacity).toList();
      final height = (box.maxHeight - 54 - (rows - 1) * 10) / rows;
      return Column(
        children: [
          Expanded(
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisExtent: height,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemCount: visible.length,
              itemBuilder: (_, i) {
                final d = visible[i];
                return KeyedSubtree(
                  key: ValueKey(d.sn),
                  child: _DeviceCard(
                    device: d,
                    onOpen: () => onOpen(d),
                    video: paused || !d.enabled || !d.online
                        ? ColoredBox(
                            color: const Color(0xff161618),
                            child: Center(
                              child: Icon(
                                paused ? Icons.pause_circle_outline : Icons.videocam_off_outlined,
                                color: _subtle,
                              ),
                            ),
                          )
                        : RobotVideo(robot: robot, sn: d.sn, control: false),
                  ),
                );
              },
            ),
          ),
          SizedBox(
            height: 54,
            child: Row(
              children: [
                TextButton.icon(
                  onPressed: onToggle,
                  icon: Icon(paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
                  label: Text(paused ? '恢复' : '暂停'),
                ),
                const Spacer(),
                IconButton(
                  tooltip: '上一页',
                  onPressed: current > 0 ? () => onPage(current - 1) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Text('${current + 1} / $count', style: const TextStyle(color: _subtle)),
                IconButton(
                  tooltip: '下一页',
                  onPressed: current + 1 < count ? () => onPage(current + 1) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}
