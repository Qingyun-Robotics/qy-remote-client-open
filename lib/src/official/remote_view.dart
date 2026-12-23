part of '../control.dart';

const _ink = ControlGlass.ink;
const _teal = ControlWorkspace.accent;
const _danger = Color(0xffc43838);

enum _OverlayPanel {
  speed,
  layout,
  camera,
  lights,
  volume,
  speech,
  status,
  network,
  keys,
}

/// 保持同一视频控件挂载，工具栏只展示公开 SDK 支持的操作。
extension _RemoteView on _ControlPageState {
  String? _shortcut(String key) => widget.robot.isDesktop ? key : null;

  Widget _actions(List<Widget> items) =>
      Row(mainAxisSize: MainAxisSize.min, children: items);

  Widget _device(bool compact) {
    final power = _status['power'] ?? widget.device.power;
    final status = _canRenewForReset || (_boardLatched && _lock == null)
        ? '急停中'
        : _lock != null
        ? '已锁定'
        : _videoRecovering
        ? '重连中'
        : _bodyReady
        ? '控制中'
        : '未就绪';
    return ControlGlass(
      child: _actions([
        _Button(
          icon: Icons.chevron_left,
          tooltip: '结束控制',
          shortcut: _overlay == null ? _shortcut('Esc') : null,
          onTap: _leaving ? null : _leave,
        ),
        if (!compact)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 110),
            child: Tooltip(
              message: widget.device.sn,
              child: Text(
                widget.device.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _ink,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        _Button(text: status, selected: _bodyReady),
        if (power is num)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              '${power.toStringAsFixed(0)}%',
              style: const TextStyle(color: _ink, fontWeight: FontWeight.w600),
            ),
          ),
      ]),
    );
  }

  Widget _posture() {
    if (_canRenewForReset || (_boardLatched && _lock == null)) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: ControlGlass(
          child: _Button(
            key: const Key('inline-reset'),
            icon: Icons.lock_open_outlined,
            text: '解除急停',
            shortcut: _canRenewForReset ? _shortcut('I') : null,
            onTap:
                _idle &&
                    _foreground &&
                    _overlay == null &&
                    (_canRenewForReset || (_bodyReceipts && _bodyConnected))
                ? _beginReset
                : null,
          ),
        ),
      );
    }
    final enabled = _idle && _bodyReady && _overlay == null;
    final epoch = _videoEpoch;
    final items = _postures;
    final toggle = items.containsKey('move') && items.containsKey('stay');
    if (items.isEmpty) return const SizedBox.shrink();
    return KeyedSubtree(
      // 重建动作按钮以取消按下未松开的点击，保留视频控件和急停手势。
      key: ValueKey(epoch),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: ControlGlass(
          child: _actions([
            for (final item in items.entries)
              if (toggle && item.key == 'move')
                _Button(
                  key: const Key('movement-mode'),
                  text: _stay ? '原地' : '移动',
                  icon: Icons.sync_alt,
                  onTap: !enabled
                      ? null
                      : () => _stay
                            ? _action(epoch, 'move', '移动模式')
                            : _action(epoch, 'stay', '原地模式'),
                )
              else if (!toggle || item.key != 'stay')
                _Button(
                  key: ValueKey('posture-${item.key}'),
                  text: item.value,
                  icon: switch (item.key) {
                    'stand' => Icons.accessibility_new_outlined,
                    'lie' => Icons.vertical_align_bottom,
                    _ => null,
                  },
                  onTap: enabled
                      ? () => _action(epoch, item.key, item.value)
                      : null,
                ),
          ]),
        ),
      ),
    );
  }

  Widget _telemetry(String message, {bool warning = false}) => IgnorePointer(
    child: ControlGlass(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        child: Text(
          message,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: warning ? _danger : _ink,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );

  bool get _showRoutes => widget.robot.isDesktop && !widget.robot.demo;

  ({String label, IconData icon})? get _controlRoute {
    if (!_showRoutes || !_ready) return null;
    return switch (_status['controlRoute']) {
      'cloudGateway' => (label: '云端连接', icon: Icons.cloud_outlined),
      'lanDirect' => (label: '局域网直连', icon: Icons.lan_outlined),
      'lanPending' => (label: '局域网连接中', icon: Icons.lan_outlined),
      _ => (label: '路径待确认', icon: Icons.link),
    };
  }

  String get _videoRoute {
    if (!_showRoutes || !_ready) return '';
    if (!_streamLive) return '等待视频';
    return switch (_status['videoRoute']) {
      'cloudRelay' => '视频 · 云端转发',
      'lanDirect' => '视频 · 局域网直连',
      _ => '视频路径待确认',
    };
  }

  String get _streamStatus {
    if (!widget.robot.isDesktop || !_fresh) return '';
    if (_showRoutes && (!_ready || !_video)) return _videoRoute;
    final tracks = _status['videoTracks'];
    final kbps = _status['videoKbps'];
    return [
      if (_videoRoute.isNotEmpty) _videoRoute,
      if (tracks is int && tracks >= 0) '订阅 $tracks 路视频',
      if (kbps is int && kbps >= 0) '接收约 $kbps kbps',
    ].join(' · ');
  }

  Widget _header(double width, double height) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final narrow = width < 690 * scale;
    final compact = width < 495 * scale;
    final temp = _status['temp'];
    final chassis = _liveChassis == null ? '' : '${_liveChassis!.label} · ';
    final details = _overlay == _OverlayPanel.status;
    final message = _hint;
    final warning = _lock != null || _fault != null || _boardLatched;
    final path = _controlRoute;
    final status = widget.robot.demo
        ? '离线演示'
        : _ready
        ? path == null
              ? '控制已连接'
              : '控制 · ${path.label}'
        : '等待连接';
    final wide = widget.robot.isDesktop && width >= 920;
    final safety = _actions([
      if (width >= 280)
        ControlGlass(
          child: _Button(
            icon: widget.robot.demo
                ? Icons.offline_bolt_outlined
                : _ready
                ? path?.icon ?? Icons.wifi
                : Icons.wifi_off,
            text: compact ? null : status,
            tooltip: '连接状态',
            shortcut: _overlay == null && !_canRenewForReset
                ? _shortcut('I')
                : null,
            selected: details,
            onTap: details
                ? () => _openOverlay(null)
                : _idle && _overlay == null && _lock == null
                ? () => _openOverlay(_OverlayPanel.status)
                : null,
          ),
        ),
      const SizedBox(width: 5),
      ControlGlass(
        child: _Button(
          key: const Key('official-emergency'),
          icon: Icons.stop_circle_outlined,
          text: '急停',
          shortcut: _shortcut(
            Theme.of(context).platform == TargetPlatform.macOS
                ? 'Option'
                : 'Alt',
          ),
          danger: true,
          onTap: _closing ? null : _emergency,
        ),
      ),
    ]);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: _device(compact),
                ),
              ),
            ),
            const SizedBox(width: 5),
            if (!narrow) ...[
              if (wide)
                Expanded(child: Center(heightFactor: 1, child: _posture()))
              else
                Flexible(flex: 2, child: _posture()),
              const SizedBox(width: 5),
            ],
            if (wide)
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(fit: BoxFit.scaleDown, child: safety),
                ),
              )
            else
              safety,
          ],
        ),
        if (height >= 108 && !_showWorkspace) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              if (narrow &&
                  (!warning || _canRenewForReset || _boardLatched)) ...[
                Flexible(flex: 2, child: _posture()),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: _telemetry(
                    message.isNotEmpty
                        ? message
                        : details
                        ? '$status · ${_video ? '视频就绪' : '等待视频'} · ${_bodyReady ? '机身就绪' : '机身未就绪'}'
                        : '${chassis}温度  ${temp is num && temp.isFinite ? temp.toStringAsFixed(2) : '--'} °C${compact && widget.robot.demo ? '  ·  离线演示' : ''}',
                    warning: warning,
                  ),
                ),
              ),
              if (_streamStatus.isNotEmpty &&
                  (!narrow || _videoRoute.isNotEmpty)) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _telemetry(narrow ? _videoRoute : _streamStatus),
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _holdToTalk(bool compact) => Builder(
    builder: (ctx) {
      final available = _canTalk || _talkPointer != null;
      final label = _speaking
          ? '松开结束'
          : _micOpening
          ? '正在准备'
          : '按住说话';
      void end(PointerEvent event) {
        if (_talkPointer == event.pointer) unawaited(_releaseTalk());
      }

      return Listener(
        key: const Key('official-ptt'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          if (available && event.buttons == kPrimaryButton)
            _holdTalk(event.pointer);
        },
        onPointerMove: (event) {
          final size = ctx.size;
          if (size != null &&
              !(Offset.zero & size).contains(event.localPosition))
            end(event);
        },
        onPointerUp: end,
        onPointerCancel: end,
        child: Opacity(
          opacity: available ? 1 : .52,
          child: Semantics(
            label: '对讲，按住说话，松开结束',
            hint: widget.robot.isPhoneConsole
                ? '按住 A 喊话，松开结束'
                : _shortcut('按住空格喊话，松开结束'),
            enabled: available,
            excludeSemantics: true,
            child: widget.robot.isDesktop
                ? _ConsoleButton(
                    icon: _speaking ? Icons.mic : Icons.mic_none_rounded,
                    text: _speaking || _micOpening ? label : '按住喊话',
                    shortcut: '空格',
                    padKey: widget.robot.isPhoneConsole ? 'A' : null,
                    active: _speaking || _micOpening,
                    displayOnly: true,
                  )
                : _Button(
                    icon: _speaking ? Icons.mic : Icons.mic_none,
                    text: compact ? null : label,
                    tooltip: label,
                    shortcut: _shortcut('空格'),
                    selected: true,
                  ),
          ),
        ),
      );
    },
  );

  List<Widget> _lightControls(bool enabled) => [
    for (final (name, label, key, active) in [
      ('near', '近光灯', '1', _lamp?.near ?? false),
      ('far', '远光灯', '2', _lamp?.far ?? false),
      ('warn', '红蓝警灯', '3', _lamp?.warn ?? false),
    ])
      _Button(
        text: label,
        shortcut: _shortcut(key),
        selected: active,
        onTap: enabled && _lamp != null
            ? () => _changeLights('$name${active ? 'Off' : 'On'}')
            : null,
      ),
    _Button(
      text: '警灯模式',
      shortcut: _shortcut('4'),
      onTap: enabled && _lamp != null ? () => _changeLights('warnMode') : null,
    ),
    _Button(
      text: '全部关闭',
      shortcut: _shortcut('5'),
      onTap: enabled ? () => _changeLights('allOff') : null,
    ),
    _Button(
      text: '刷新灯态',
      shortcut: _shortcut('R'),
      onTap: enabled ? () => _changeLights() : null,
    ),
  ];

  Widget _toolbar(double width) {
    final epoch = _videoEpoch;
    final cameraState = _status['cameras'] as Map?;
    final split = cameraState?['split'] == true;
    final compact =
        width < 510 * MediaQuery.textScalerOf(context).scale(14) / 14;
    final enabled = _ready && _video && _idle;
    final camera = _ready && _idle;
    final controls = <Widget>[];
    switch (_overlay) {
      case _OverlayPanel.lights:
        controls.addAll(_lightControls(enabled));
      case _OverlayPanel.volume:
        final sliderWidth = (width * .33).clamp(
          widget.robot.isDesktop ? 248.0 : 176.0,
          280.0,
        );
        for (final (name, label, decrease, increase) in const [
          ('micGain', '麦克风', '←', '→'),
          ('speakerGain', '扬声器', '↓', '↑'),
        ]) {
          controls.add(
            SizedBox(
              width: sliderWidth,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: RobotGainSlider(
                  key: ValueKey(name),
                  label: label,
                  shortcuts: widget.robot.isDesktop
                      ? _actions([
                          KeyHint(decrease),
                          const SizedBox(width: 3),
                          KeyHint(increase),
                        ])
                      : null,
                  confirmed: _gains[name],
                  onApply: enabled && _overlay == _OverlayPanel.volume
                      ? (v) {
                          if (_overlay == _OverlayPanel.volume) {
                            _action(
                              epoch,
                              name,
                              '$label增益',
                              v.toStringAsFixed(1),
                            );
                          }
                        }
                      : null,
                ),
              ),
            ),
          );
        }
      case _OverlayPanel.speed:
      case _OverlayPanel.layout:
      case _OverlayPanel.keys:
      case _OverlayPanel.camera:
      case _OverlayPanel.speech:
      case _OverlayPanel.status:
      case _OverlayPanel.network:
      case null:
        controls.addAll([
          if (widget.robot.isDesktop)
            _Button(
              icon: Icons.keyboard_outlined,
              tooltip: '键盘快捷键',
              shortcut: '/',
              onTap: enabled ? () => _openOverlay(_OverlayPanel.keys) : null,
            ),
          _Button(
            icon: Icons.videocam_outlined,
            text: compact ? null : '摄像头',
            tooltip: '切换镜头',
            shortcut: _shortcut('C'),
            onTap: camera ? () => _openOverlay(_OverlayPanel.camera) : null,
          ),
          if (widget.robot.isDesktop && cameraState?['canPip'] == true)
            _Button(
              icon: split
                  ? Icons.crop_landscape
                  : Icons.vertical_split_outlined,
              text: compact
                  ? null
                  : split
                  ? '单屏'
                  : '双屏',
              tooltip: split ? '只看主画面' : '左右双屏',
              shortcut: 'B',
              onTap: enabled
                  ? () => _cameraKey(PhysicalKeyboardKey.keyB)
                  : null,
            ),
          if (!_localRoute)
            _Button(
              icon: Icons.lightbulb_outline,
              text: compact ? null : '灯光',
              tooltip: '灯光',
              shortcut: _shortcut('F'),
              onTap: enabled ? () => _openOverlay(_OverlayPanel.lights) : null,
            ),
          if (!_localRoute)
            _Button(
              icon: Icons.volume_up_outlined,
              text: compact ? null : '音量',
              tooltip: '音量',
              shortcut: _shortcut('V'),
              onTap: enabled ? () => _openOverlay(_OverlayPanel.volume) : null,
            ),
          if (!_localRoute)
            _Button(
              icon: Icons.campaign_outlined,
              text: compact ? null : '文字喊话',
              tooltip: '文字喊话',
              shortcut: _shortcut('T'),
              onTap: enabled ? () => _openOverlay(_OverlayPanel.speech) : null,
            ),
        ]);
    }
    return ControlGlass(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_overlay != null)
              _Button(
                icon: Icons.close_rounded,
                tooltip: '收起工具',
                shortcut: _shortcut('Esc'),
                onTap: () => _openOverlay(null),
              ),
            Flexible(
              child: SingleChildScrollView(
                key: ValueKey(_overlay),
                scrollDirection: Axis.horizontal,
                child: _actions(controls),
              ),
            ),
            if (!_localRoute && (_overlay == null || width >= 510))
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: _holdToTalk(compact),
              ),
          ],
        ),
      ),
    );
  }

  String _stickLabel(int side) => side == 0 ? '前进后退、左右平移' : '左右转向';

  List<(Alignment, Widget)> _stickShortcuts(int side, Size size) {
    if (!widget.robot.isDesktop ||
        widget.robot.isPhoneConsole ||
        size.width < 700 ||
        size.height < 460) {
      return const [];
    }
    return side == 0
        ? const [
            (Alignment.topCenter, KeyHint('W')),
            (Alignment.bottomCenter, KeyHint('S')),
            (Alignment.centerLeft, KeyHint('A')),
            (Alignment.centerRight, KeyHint('D')),
          ]
        : const [
            (Alignment.centerLeft, KeyHint('Q')),
            (Alignment.centerRight, KeyHint('E')),
          ];
  }

  Widget _workArea(double margin, Size size) {
    final active = _sticksEnabled;
    final narrow =
        size.width < 690 * MediaQuery.textScalerOf(context).scale(14) / 14;
    final headerHeight = narrow ? 104.0 : 92.0;
    final bottomInset = size.height < 305
        ? 8.0
        : (size.height * .055).clamp(20.0, 44.0);
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final maxHeight = box.maxHeight - headerHeight;
              if (maxHeight < 48 || size.width < 250) {
                return Align(
                  alignment: Alignment.bottomCenter,
                  child: _telemetry('请扩大窗口后操作'),
                );
              }
              return Stack(
                fit: StackFit.expand,
                children: [
                  for (final side in [0, 1])
                    Align(
                      alignment: side == 0
                          ? Alignment.bottomLeft
                          : Alignment.bottomRight,
                      child: SizedBox(
                        width: box.maxWidth * .35,
                        height: math.min(maxHeight, box.maxHeight * .65),
                        child: IgnorePointer(
                          ignoring: !active,
                          child: Opacity(
                            opacity: active ? 1 : .44,
                            child: FloatingJoystick(
                              key: ValueKey(side),
                              pointer: _hands[side],
                              value: _positions[side],
                              label: _stickLabel(side),
                              horizontalOnly: side == 1,
                              shortcuts: _stickShortcuts(side, size),
                              onChanged: (id, value, start) =>
                                  _stickChange(side, id, value, start),
                              onEnd: (id, cancelled) =>
                                  _stickEnd(side, id, cancelled),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        if (size.height >= 190) ...[
          const SizedBox(height: 8),
          Padding(
            key: ValueKey(_videoEpoch),
            padding: EdgeInsets.symmetric(horizontal: margin),
            child: _toolbar(size.width - margin * 2),
          ),
          SizedBox(height: bottomInset),
        ],
      ],
    );
  }

  // 打开桌面工具时缩小同一个视频控件。避免重复接管，也能边看实时画面边核对镜头。
  double get _inspectorWidth {
    if (!widget.robot.isDesktop || !_showWorkspace) return 0;
    final width = MediaQuery.sizeOf(context).width;
    if (width < 840) return 0;
    return (width * .40).clamp(420.0, 620.0);
  }

  Widget _officialView() => Scaffold(
    backgroundColor: Colors.black,
    body: Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          top: _inspectorWidth == 0 ? 0 : 56,
          right: _inspectorWidth,
          child: RobotVideo(
            key: ValueKey(_leaseGeneration),
            robot: widget.robot,
            sn: widget.device.sn,
            control: true,
          ),
        ),
        SafeArea(
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: LayoutBuilder(
              builder: (context, box) {
                final margin = box.maxWidth < 600 ? 6.0 : 14.0;
                return Stack(
                  children: [
                    if (_showWorkspace)
                      Positioned(
                        top: math.min(56, box.maxHeight),
                        left: _inspectorWidth == 0
                            ? 0
                            : math.max(0, box.maxWidth - _inspectorWidth),
                        right: 0,
                        bottom: 0,
                        child: _workspace(),
                      )
                    else
                      Positioned.fill(child: _workArea(margin, box.biggest)),
                    Positioned(
                      top: 6,
                      left: margin,
                      right: margin,
                      child: _header(box.maxWidth, box.maxHeight),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    ),
  );

  bool get _showWorkspace =>
      _overlay == _OverlayPanel.camera ||
      _overlay == _OverlayPanel.speech ||
      _overlay == _OverlayPanel.keys ||
      _overlay == _OverlayPanel.status;

  Widget _resetPanel() {
    final enabled = _bodyConnected && _idle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.robot.isDesktop)
          const Text('请确认设备已停稳，松开控制键。解除后需重新操作。')
        else ...[
          Text(
            '解除急停 · ${widget.device.displayName}',
            style: TextStyle(
              color: widget.robot.isDesktop ? const Color(0xffff8b84) : _danger,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text('设备 ${widget.device.sn}'),
          const SizedBox(height: 10),
          const Text('确认后将在本页更新控制连接。设备不会自动站立或继续行走。'),
        ],
        if (_notice != null)
          Text(_notice!, style: const TextStyle(color: Colors.amber)),
        if (!widget.robot.isDesktop)
          CheckboxListTile(
            key: const Key('site-checked'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('我已在现场确认设备停稳、周围安全，并已松开所有控制键'),
            value: _siteChecked,
            onChanged: enabled
                ? (v) => _setResetConfirmation(true, checked: v == true)
                : null,
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            OutlinedButton(
              onPressed: () => _openOverlay(null),
              child: const Text('取消'),
            ),
            FilledButton(
              key: const Key('confirm-reset'),
              onPressed: enabled && (widget.robot.isDesktop || _siteChecked)
                  ? _resetEmergency
                  : null,
              style: FilledButton.styleFrom(backgroundColor: _danger),
              child: const Text('确认解除急停'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _networkPanel() {
    if (_confirmReset) return _resetPanel();
    final link = _network;
    final latency = _status['latencyMs'];
    final enabled = _ready && _video && _idle;
    final canChange =
        widget.robot.networkAdmin &&
        enabled &&
        link != null &&
        link.ready &&
        (!link.wifi || link.cellular);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${_video ? "视频就绪" : "等待视频"}  ·  ${_bodyReady ? "机身就绪" : "机身未就绪"}',
          style: TextStyle(
            color: widget.robot.isDesktop ? consoleAccent : _teal,
          ),
        ),
        const SizedBox(height: 8),
        if (_controlRoute case final path?) Text('控制链路　${path.label}'),
        if (_streamStatus.isNotEmpty) Text(_streamStatus),
        if (_liveChassis case final chassis?)
          Text('当前底盘　${chassis.label} · ${chassis.stateLabel}'),
        if (_localRoute)
          const Text('认证与安全仲裁　上装板卡')
        else
          Text(
            '控制网关往返　${_ready && latency is num && latency.isFinite && latency >= 0 ? "${latency.round()} ms" : "未知"}',
          ),
        const SizedBox(height: 16),
        if (_localRoute)
          const Text('直连中断后请检查现场，停稳后重新接管。切换云端模式需退出当前连接。')
        else ...[
          Text(
            '${widget.robot.isDesktop ? "上装网络" : "当前网络"}　${link?.label ?? "未知"}',
            style: TextStyle(
              fontSize: 20,
              color: widget.robot.isDesktop ? Colors.white : _ink,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          if (link != null)
            Text(
              'Wi-Fi ${link.wifi ? "已开启" : "已关闭"}　·　蜂窝网络${link.cellular ? "就绪" : "未就绪"}',
            ),
          const SizedBox(height: 12),
          if (_confirmNetwork)
            const Text(
              '切换前将请求停车。视频和控制可能中断，请确认设备已停稳、周围安全，并有人能在现场接管。',
              style: TextStyle(color: Colors.amber),
            ),
          if (!widget.robot.networkAdmin)
            const Text("当前应用仅可查看网络状态。")
          else if (link != null && !canChange)
            const Text('请确认设备支持切换，且控制、视频和备用网络均已就绪。'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              _Button(
                text: _confirmNetwork ? '取消并刷新' : '刷新网络',
                shortcut: _shortcut('R'),
                onTap: enabled ? () => _readNetwork() : null,
              ),
              if (link != null)
                _Button(
                  text: _confirmNetwork
                      ? '确认切换'
                      : link.wifi
                      ? '切换到蜂窝网络'
                      : '切换到 Wi-Fi',
                  selected: _confirmNetwork,
                  onTap: canChange ? _changeNetwork : null,
                ).withEnterHint(widget.robot.isDesktop),
            ],
          ),
          if (widget.robot.isDesktop && canChange) ...[
            const SizedBox(height: 8),
            const Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                KeyHint('Tab'),
                Text('切换焦点'),
                KeyHint('Enter'),
                Text('执行所选操作'),
              ],
            ),
          ],
        ],
      ],
    );
  }

  Widget _workspace() {
    final camera = _overlay == _OverlayPanel.camera;
    final speech = _overlay == _OverlayPanel.speech;
    final keys = _overlay == _OverlayPanel.keys;
    final panel = camera
        ? CameraPanel(
            localRoute: _localRoute,
            robot: widget.robot,
            cameras: _status['cameras'] as Map?,
            onSelect: _selectCamera,
            enabled: _ready && !_working,
            onError: _panelError,
            onBusy: _panelStatus,
          )
        : speech
        ? AudioPanel(
            robot: widget.robot,
            sn: widget.device.sn,
            enabled: _ready && _video,
            onError: _panelError,
            onBusy: _panelStatus,
          )
        : keys
        ? _desktopKeys()
        : _networkPanel();
    return Material(
      color: ControlWorkspace.background,
      child: LayoutBuilder(
        builder: (context, size) => Column(
          children: [
            if (size.maxHeight >= 46)
              SizedBox(
                height: 44,
                child: Row(
                  children: [
                    if (widget.robot.isDesktop)
                      _Button(
                        tooltip: '收起工具',
                        icon: Icons.arrow_back_rounded,
                        shortcut: 'Esc',
                        onTap: _panelBusy || _working
                            ? null
                            : () => _openOverlay(null),
                      )
                    else
                      IconButton(
                        tooltip: '收起工具',
                        icon: const Icon(Icons.arrow_back_rounded),
                        onPressed: _panelBusy || _working
                            ? null
                            : () => _openOverlay(null),
                      ),
                    Flexible(
                      flex: 2,
                      child: Text(
                        camera
                            ? '镜头与画质'
                            : speech
                            ? '文字喊话'
                            : keys
                            ? '键盘快捷键'
                            : '连接状态',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (widget.robot.isDesktop &&
                        (camera || speech) &&
                        _hint.isEmpty &&
                        size.maxWidth >= 390) ...[
                      const Spacer(),
                      const KeyHint('Tab'),
                      const SizedBox(width: 4),
                      const Text('选择', style: TextStyle(fontSize: 12)),
                      const SizedBox(width: 8),
                      const KeyHint('Enter'),
                      const SizedBox(width: 4),
                      const Text('确认', style: TextStyle(fontSize: 12)),
                      const SizedBox(width: 10),
                    ],
                    if (_hint.isNotEmpty)
                      Flexible(
                        flex: 4,
                        child: Text(
                          _hint,
                          style: const TextStyle(color: _teal),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: camera
                  ? panel
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(18, 6, 18, 20),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 880),
                          child: SizedBox(width: double.infinity, child: panel),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Button extends StatelessWidget {
  const _Button({
    super.key,
    this.text,
    this.icon,
    this.tooltip,
    this.shortcut,
    this.onTap,
    this.selected = false,
    this.danger = false,
  });
  final String? text, tooltip, shortcut;

  final IconData? icon;
  final VoidCallback? onTap;
  final bool selected, danger;

  @override
  Widget build(BuildContext context) {
    final background = danger
        ? _danger
        : selected
        ? consoleTeal
        : Colors.transparent;
    final foreground =
        danger || selected || Theme.of(context).brightness == Brightness.dark
        ? Colors.white
        : _ink;
    Widget button = Semantics(
      button: true,
      enabled: onTap != null,
      label: tooltip ?? text,
      hint: shortcut == null ? null : '快捷键 $shortcut',
      selected: selected,
      onTap: onTap,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Material(
          color: background,
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(22),
            focusColor: shortcut == null
                ? null
                : foreground.withValues(alpha: .2),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40, minWidth: 40),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: text == null ? 7 : 10,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) Icon(icon, size: 17, color: foreground),
                    if (text != null && icon != null) const SizedBox(width: 5),
                    if (text != null)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: double.infinity),
                        child: Text(
                          text!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: foreground,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (shortcut != null) ...[
                      const SizedBox(width: 6),
                      KeyHint(
                        shortcut!,
                        color: danger || selected ? background : null,
                        backgroundColor: danger || selected
                            ? const Color(0xfff7fcfa)
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (onTap == null && !selected) {
      button = Opacity(opacity: .52, child: button);
    }
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}
