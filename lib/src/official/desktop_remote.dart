part of '../control.dart';

const _desktopWindow = MethodChannel('cn.qyrobot.remotecontrol/window');

/// Desktop widgets own only presentation. Every input goes through the
/// existing session, motion interlocks, release and acknowledgement paths.
extension _DesktopRemote on _ControlPageState {
  bool get _settingsVisible =>
      _overlay == _OverlayPanel.camera || _overlay == _OverlayPanel.volume;
  bool get _canOpen => _idle && _ready;
  bool get _offerReset =>
      !_upperOnly &&
      _bodyPending == null &&
      (_canRenewForReset || (_boardLatched && _lock == null));

  void _togglePanel(_OverlayPanel panel) =>
      _openOverlay(_overlay == panel ? null : panel);

  void _requestReset() {
    if (!_idle || !_foreground || _confirmReset || !_offerReset) return;
    if (_overlay != null) _openOverlay(null);
    _beginReset();
  }

  Future<void> _fullscreen() async {
    if (!_idle || !_foreground || _windowBusy) return;
    if (widget.robot.isPhoneConsole) {
      _setPhoneFullscreen(!_phoneFullscreen);
      return;
    }
    _windowBusy = true;
    try {
      await _desktopWindow.invokeMethod<void>('toggleFullscreen');
    } catch (_) {
      if (mounted) _message('无法切换全屏');
    } finally {
      _windowBusy = false;
    }
  }

  Future<void> _desktopEscape() async {
    if (_windowBusy) return;
    _windowBusy = true;
    // Stop input before crossing the platform channel, including on Esc
    // while a direction or the talk key is still down.
    if (_holding) unawaited(_release());
    if (widget.robot.isPhoneConsole) {
      _windowBusy = false;
      if (_phoneFullscreen) {
        _setPhoneFullscreen(false);
      } else if (mounted && _foreground && _overlay == null) {
        await _leave();
      }
      return;
    }
    try {
      if (await _desktopWindow.invokeMethod<bool>('restoreWindow') == true)
        return;
    } on MissingPluginException {
      // Hosts without a native fullscreen mode only have the route to close.
    } catch (_) {
      if (mounted) _message('无法退出全屏');
      return;
    } finally {
      _windowBusy = false;
    }
    if (mounted && _foreground && _overlay == null) await _leave();
  }

  Widget _desktopRemote() => Theme(
    data: consoleTheme.copyWith(platform: Theme.of(context).platform),
    child: Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.22,
          child: LayoutBuilder(
            builder: (context, box) {
              final short = box.maxHeight < 720;
              final phone = widget.robot.isPhoneConsole;
              return Column(
                children: [
                  SizedBox(
                    height: phone
                        ? 48
                        : short
                        ? 52
                        : 60,
                    child: _topBar(box.maxWidth),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, bounds) {
                        final size = bounds.biggest;
                        final cams = _status['cameras'] as Map?;
                        final hint = _hint;
                        final warning =
                            _lock != null || _fault != null || _boardLatched;
                        return Stack(
                          fit: StackFit.expand,
                          alignment: Alignment.center,
                          children: [
                            if (_transferred)
                              const Center(
                                child: Icon(
                                  Icons.swap_horiz_rounded,
                                  size: 38,
                                  color: consoleAccent,
                                ),
                              )
                            else
                              RobotVideo(
                                key: ValueKey(_leaseGeneration),
                                robot: widget.robot,
                                sn: widget.device.sn,
                                control: true,
                              ),
                            if (!_transferred &&
                                cams?['grid'] == true &&
                                _canOpen &&
                                _overlay == null)
                              _gridTargets(cams!),
                            if (_upperOnly ||
                                _movable ||
                                _boardLatched ||
                                _allows('joystick')) ...[
                              for (final side in [0, 1]) _dial(side, size),
                            ],
                            if (cams?['pip'] == true &&
                                cams?['inset'] is String)
                              Positioned(
                                top: 26,
                                right: 26,
                                child: IconButton.filled(
                                  key: const Key('swap-inset'),
                                  tooltip: '交换主副画面 · L',
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.black54,
                                    foregroundColor: Colors.white,
                                    disabledBackgroundColor: Colors.black38,
                                    disabledForegroundColor: Colors.white60,
                                  ),
                                  onPressed: _canOpen && _overlay == null
                                      ? () => _selectCamera(
                                          cams!['inset'] as String,
                                        )
                                      : null,
                                  icon: phone
                                      ? const Icon(
                                          Icons.swap_horiz_rounded,
                                          size: 19,
                                        )
                                      : const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.swap_horiz_rounded),
                                            SizedBox(width: 5),
                                            KeyHint(
                                              'L',
                                              backgroundColor: Colors.white12,
                                            ),
                                          ],
                                        ),
                                ),
                              ),
                            if (_phoneFullscreen && _overlay == null)
                              Positioned(
                                bottom: 6,
                                child: IconButton.filled(
                                  tooltip: '退出全屏',
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.black54,
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: _idle ? _fullscreen : null,
                                  icon: const Icon(
                                    Icons.fullscreen_exit_rounded,
                                  ),
                                ),
                              ),
                            if (_overlay == _OverlayPanel.network)
                              _networkDialog(size)
                            else if (_overlay != null)
                              _floatingTools(size),
                            if (hint.isNotEmpty &&
                                !_confirmReset &&
                                _overlay != _OverlayPanel.network)
                              Positioned(
                                top: 12,
                                left: size.width * .2,
                                right: size.width * .2,
                                child: IgnorePointer(
                                  child: Align(
                                    alignment: Alignment.topCenter,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: warning
                                            ? const Color(0xed661f1a)
                                            : Colors.black87,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        hint,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: warning
                                              ? const Color(0xffffc1b6)
                                              : Colors.white,
                                          fontSize: phone ? 13 : 15,
                                          fontWeight: FontWeight.w600,
                                        ),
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
                  if (!_phoneFullscreen)
                    SizedBox(
                      height: phone
                          ? 52
                          : short
                          ? 64
                          : 78,
                      child: _dock(box.maxWidth),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  Widget _instruments(double width, String? network) {
    final live =
        _fresh && _status['ready'] == true && _fault == null && _lock == null;
    final body =
        live && !_upperOnly && _status['dog'] == true && _sameAttachment;
    num? sample(Object? value, num low, num high) =>
        value is num && value.isFinite && value >= low && value <= high
        ? value
        : null;
    final power = sample(body ? _status['power'] : null, 0, 100);
    final cpu = sample(live ? _status['cpuTemperature'] : null, -50, 200);
    final dog = sample(
      body ? _status['temperature'] ?? _status['temp'] : null,
      -50,
      200,
    );
    final rate = sample(
      live && _streamLive ? _status['videoKbps'] : null,
      0,
      double.infinity,
    );
    final rtt = sample(live ? _status['latencyMs'] : null, 0, double.infinity);
    final dbm = sample(
      live && network == 'wifi' ? _status['wifiRssiDbm'] : null,
      -120,
      -1,
    );
    final (icon, link) = switch (network) {
      'wifi' => (
        Icons.wifi_rounded,
        dbm == null ? 'Wi-Fi' : '${dbm.round()} dBm',
      ),
      'ethernet' => (Icons.settings_ethernet, 'ETH'),
      '4g' => (Icons.cell_tower, '4G'),
      '5g' => (Icons.cell_tower, '5G'),
      'cellular' => (Icons.cell_tower, 'Cell'),
      _ => (Icons.signal_wifi_off_rounded, '—'),
    };
    final twoRows = width < 500;
    final small = width < 680;
    final gap = small
        ? 10.0
        : width < 850
        ? 17.0
        : 26.0;
    Widget metric(
      String key,
      String label,
      IconData icon,
      String? text, {
      bool warn = false,
    }) {
      final color = text == null || text == '—'
          ? Colors.white54
          : warn
          ? Colors.orangeAccent
          : consoleAccent;
      return Tooltip(
        message: label,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: small ? 16 : 20, color: color),
            SizedBox(width: small ? 4 : 6),
            Text(
              text ?? '—',
              key: Key('desktop-$key'),
              style: TextStyle(
                fontSize: small ? 13 : 16,
                height: 1.12,
                fontWeight: FontWeight.w600,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
                color: warn
                    ? color
                    : text == null
                    ? Colors.white54
                    : Colors.white,
              ),
            ),
          ],
        ),
      );
    }

    final entries = [
      InkWell(
        key: const Key('network-entry'),
        borderRadius: BorderRadius.circular(8),
        onTap: _canOpen && !_holding && _bodyPending == null && !_confirmReset
            ? () => _togglePanel(_OverlayPanel.network)
            : null,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 4,
            vertical: twoRows ? 3 : 10,
          ),
          child: metric('network', '查看上装 IP 和网络设置', icon, link),
        ),
      ),
      metric(
        'battery',
        '机身电量',
        Icons.battery_std_rounded,
        power == null ? null : '${power.round()}%',
        warn: power != null && power < 20,
      ),
      metric(
        'cpu',
        '上装 CPU 最高温度',
        Icons.memory_rounded,
        cpu == null ? null : '${cpu.toStringAsFixed(1)}°C',
      ),
      metric(
        'body',
        '机身温度',
        Icons.pets_rounded,
        dog == null ? null : '${dog.toStringAsFixed(1)}°C',
      ),
      metric(
        'rate',
        '实时视频下行速率',
        Icons.south_rounded,
        rate == null
            ? null
            : rate >= 1000
            ? '${(rate / 1000).toStringAsFixed(2)} Mbps'
            : '${rate.round()} kbps',
      ),
      metric(
        'latency',
        '控制链路往返延迟',
        Icons.timer_outlined,
        rtt == null ? null : '${rtt.round()} ms',
      ),
    ];
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: gap,
        children: [
          if (twoRows)
            for (final (a, b) in const [(0, 4), (1, 5), (2, 3)])
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [entries[a], entries[b]],
              )
          else
            ...entries,
        ],
      ),
    );
  }

  Widget _topBar(double w) {
    final actualLan = switch (_status['controlRoute']) {
      'lanDirect' => true,
      'cloudGateway' => false,
      _ => _localRoute,
    };
    final reset = _offerReset;
    final option = Theme.of(context).platform == TargetPlatform.macOS
        ? 'Option'
        : 'Alt';
    final network =
        (_localRoute ? _status['network']?.toString() : _desktopNetwork) ??
        (_resetTransition && _bodyPending != null ? _resetNetwork : null);
    final phone = widget.robot.isPhoneConsole;
    final compact = phone || w < 950;
    final tiny = w < 570;
    final name = widget.device.displayName;
    final sn = widget.device.sn;
    final identity = RegExp(r'^[ -~]+$').hasMatch(name) && name != sn
        ? name
        : sn.substring(math.max(0, sn.length - 4));
    return ColoredBox(
      key: const Key('control-status-bar'),
      color: consoleBlack,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 12),
        child: Row(
          children: [
            IconButton(
              tooltip: '结束控制',
              icon: Icon(Icons.arrow_back, size: phone ? 20 : null),
              onPressed: _leaving ? null : _leave,
            ),
            if (!tiny) ...[
              Tooltip(
                message: '$name · $sn',
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: compact ? 60 : 160),
                  child: Text(
                    identity,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: compact ? 14 : 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              Container(
                width: 1,
                height: 22,
                margin: EdgeInsets.symmetric(horizontal: compact ? 9 : 16),
                color: Colors.white24,
              ),
            ],
            if (_upperOnly ||
                _lock != null ||
                _fault != null ||
                widget.robot.demo ||
                _stopRecovering)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Tooltip(
                  message: _fault != null
                      ? '控制已断开'
                      : widget.robot.demo
                      ? '离线演示'
                      : _hint,
                  child: Icon(
                    _upperOnly
                        ? Icons.gamepad_outlined
                        : Icons.warning_amber_rounded,
                    color: _upperOnly ? Colors.white38 : Colors.orangeAccent,
                    size: 18,
                  ),
                ),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (_, bounds) => _instruments(bounds.maxWidth, network),
              ),
            ),
            if (!widget.robot.demo)
              DesktopConnectionMode(
                local: actualLan,
                monitorOnly: _monitorOnlySwitch,
                compact: compact,
                phone: phone,
                symbolsOnly: true,
                enabled: _canChangeMode && actualLan == _localRoute,
                onChanged: (_) => _changeControlMode(),
              ),
            if (!tiny || !phone)
              IconButton(
                tooltip: phone ? '手柄快捷键' : '键盘快捷键',
                icon: Icon(
                  phone
                      ? Icons.sports_esports_outlined
                      : Icons.keyboard_outlined,
                  size: phone ? 21 : null,
                ),
                color: _overlay == _OverlayPanel.keys
                    ? consoleAccent
                    : Colors.white70,
                onPressed: _canOpen
                    ? () => _togglePanel(_OverlayPanel.keys)
                    : null,
              ),
            SizedBox(width: compact ? 4 : 8),
            SizedBox(
              height: 42,
              width: tiny
                  ? 68
                  : compact
                  ? 104
                  : 164,
              child: _ConsoleButton(
                key: Key(reset ? 'inline-reset' : 'official-emergency'),
                text: reset ? 'RESET' : 'STOP',
                tooltip: reset ? '解除急停' : '急停',
                icon: reset
                    ? Icons.lock_open_rounded
                    : Icons.stop_circle_outlined,
                shortcut: reset || compact || _upperOnly ? null : option,
                danger: !_upperOnly,
                onTap: _upperOnly
                    ? null
                    : reset
                    ? _idle &&
                              !_confirmReset &&
                              _foreground &&
                              (_canRenewForReset ||
                                  _bodyReceipts && _bodyConnected)
                          ? _requestReset
                          : null
                    : _closing
                    ? null
                    : _emergency,
              ),
            ),
          ],
        ),
      ),
    );
  }

  double _dialSize(Size size) =>
      math.min(size.width * .15, size.height * .30).clamp(74.0, 206.0);
  double _dialEdge(Size size) =>
      math.max(36.0, size.width * .128 - _dialSize(size) / 2);

  Widget _dial(int side, Size size) {
    final active = _sticksEnabled;
    final d = _dialSize(size);
    final edge = _dialEdge(size);
    return Positioned(
      left: side == 0 ? edge : null,
      right: side == 1 ? edge : null,
      // Keep the S key clear of the tool strip without moving a live dial.
      bottom: widget.robot.isPhoneConsole
          ? 38
          : math.max(size.height < 580 ? 110.0 : 128.0, size.height * .146),
      width: d,
      height: d,
      child: IgnorePointer(
        ignoring: !active,
        child: Opacity(
          opacity: _upperOnly
              ? .32
              : active || _gamepadActive
              ? 1
              : .82,
          child: FloatingJoystick(
            key: ValueKey(side),
            desktop: true,
            pointer: _gamepadActive && _positions[side] != Offset.zero
                ? _motionPointer
                : _hands[side],
            value: _positions[side],
            label: _stickLabel(side),
            horizontalOnly: side == 1,
            shortcuts: _stickShortcuts(side, size),
            onChanged: (id, value, start) =>
                _stickChange(side, id, value, start),
            onEnd: (id, cancelled) => _stickEnd(side, id, cancelled),
          ),
        ),
      ),
    );
  }

  Widget _dock(double width) {
    final phone = widget.robot.isPhoneConsole;
    final cameras = _status['cameras'] as Map?;
    final pip = cameras?['pip'] == true;
    final split = cameras?['split'] == true;
    final active = _idle && _bodyReady && _overlay == null;
    // Keep a stable dock on loss. The cached identity controls labels only.
    bool show(String action) =>
        _upperOnly ||
        _allows(action) ||
        (_liveChassis == null &&
            !_ready &&
            _requestedChassis?.allows(action) == true);
    final enabled = _canOpen && _video;
    final mode = _movementMode;
    final move = mode == 'move';
    Widget posture(
      String action,
      String text,
      IconData icon,
      String shortcut,
    ) => _ConsoleButton(
      key: ValueKey('posture-$action'),
      text: text,
      icon: icon,
      shortcut: shortcut,
      padKey: phone
          ? switch (action) {
              'stand' => '↑',
              'lie' => '↓',
              'lowSpeed' => '→',
              _ => null,
            }
          : null,
      onTap: active
          ? () => _action(_videoEpoch, action, _postures[action]!)
          : null,
    );
    final items = <(int, Widget)>[
      if (cameras?['canPip'] == true ||
          cameras?['canSplit'] == true ||
          cameras?['canGrid'] == true)
        (
          14,
          _ConsoleButton(
            icon: cameras?['grid'] == true
                ? Icons.grid_view_rounded
                : pip
                ? Icons.picture_in_picture_alt_rounded
                : split
                ? Icons.vertical_split_outlined
                : Icons.crop_landscape_rounded,
            text: cameras?['grid'] == true
                ? '四宫格'
                : pip
                ? '画中画'
                : split
                ? '双屏'
                : '单屏',
            shortcut: 'B',
            padKey: phone ? 'B' : null,
            arrow: true,
            active: _overlay == _OverlayPanel.layout,
            tooltip: '画面布局',
            onTap: _canOpen ? () => _togglePanel(_OverlayPanel.layout) : null,
          ),
        ),
      if (show('stand'))
        (
          phone ? 10 : 12,
          posture('stand', '站起', Icons.accessibility_new_rounded, '9'),
        ),
      if (show('lie'))
        (10, posture('lie', '趴下', Icons.airline_seat_flat_outlined, '0')),
      if (show('move') || show('stay'))
        (
          phone ? 10 : 13,
          _ConsoleButton(
            key: const Key('movement-mode'),
            icon: Icons.swap_horiz_rounded,
            text: move
                ? '移动'
                : _liveChassis?.isGo2 == true
                ? '平衡'
                : '原地',
            shortcut: 'Shift',
            padKey: phone ? '←' : null,
            onTap: active && _allows(mode)
                ? () => _action(_videoEpoch, mode, _postures[mode]!)
                : null,
          ),
        ),
      if (_hasGo2Gears)
        (
          11,
          _ConsoleButton(
            key: const Key('go2-speed'),
            text: _go2Speed.label,
            icon: Icons.speed_rounded,
            shortcut: 'Z',
            padKey: phone ? '→' : null,
            arrow: true,
            active: _overlay == _OverlayPanel.speed,
            tooltip: '选择速度档位',
            onTap:
                _canShift &&
                    (_overlay == null || _overlay == _OverlayPanel.speed)
                ? () => _togglePanel(_OverlayPanel.speed)
                : null,
          ),
        )
      else if (show('lowSpeed'))
        (10, posture('lowSpeed', '低速', Icons.speed_outlined, 'Z')),
      ...[
        (
          10,
          _ConsoleButton(
            icon: Icons.lightbulb_outline,
            text: '灯光',
            shortcut: 'F',
            padKey: phone ? 'Y' : null,
            active: _overlay == _OverlayPanel.lights,
            onTap: enabled && _hasTools
                ? () => _togglePanel(_OverlayPanel.lights)
                : null,
          ),
        ),
        (
          14,
          _ConsoleButton(
            icon: Icons.campaign_outlined,
            text: '文字喊话',
            shortcut: 'T',
            padKey: phone ? 'X' : null,
            tooltip: '文字喊话',
            active: _overlay == _OverlayPanel.speech,
            onTap: enabled && _hasTools
                ? () => _togglePanel(_OverlayPanel.speech)
                : null,
          ),
        ),
        (phone ? 14 : 17, _holdToTalk(false)),
      ],
      (
        phone ? 0 : 5,
        _ConsoleButton(
          icon: Icons.fullscreen_rounded,
          tooltip: '切换全屏',
          onTap: _idle ? _fullscreen : null,
        ),
      ),
      (
        phone ? 10 : 9,
        _ConsoleButton(
          key: const Key('desktop-settings'),
          icon: Icons.settings_outlined,
          text: '设置',
          tooltip: phone ? '设置' : '设置 · C',
          active: _settingsVisible,
          onTap: _canOpen
              ? () =>
                    _openOverlay(_settingsVisible ? null : _OverlayPanel.camera)
              : null,
        ),
      ),
    ];
    final gap = phone
        ? (width < 700 ? 4.0 : 6.0)
        : width < 1100
        ? 6.0
        : width < 1350
        ? 10.0
        : 16.0;
    return ColoredBox(
      color: consoleBlack,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: gap),
        child: Row(
          children: [
            for (final (i, item) in items.indexed) ...[
              if (i > 0) SizedBox(width: gap),
              // Fullscreen has no text but still needs a full touch target.
              if (item.$1 == 0)
                SizedBox(width: 48, height: 44, child: item.$2)
              else
                Expanded(
                  flex: item.$1,
                  child: SizedBox(
                    height: width > 1200 ? 50 : 44,
                    child: item.$2,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _go2SpeedPicker({required bool short}) {
    final phone = widget.robot.isPhoneConsole;
    final selected = _padPreview ?? _go2Speed;
    Widget cells(List<String> values, Color color) => Row(
      children: [
        for (final v in values)
          Expanded(
            child: Center(
              child: Text(
                v,
                style: TextStyle(
                  color: color,
                  fontSize: short
                      ? 12
                      : phone
                      ? 13
                      : 16,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        cells(
          phone
              ? const ['档位', '前进 m/s', '后退 m/s', '横移 m/s', '转向 rad/s']
              : const ['档位', '前进', '后退', '横移', '旋转'],
          Colors.white70,
        ),
        SizedBox(height: short ? 2 : 6),
        for (final speed in _Go2Speed.values)
          Padding(
            padding: EdgeInsets.symmetric(vertical: short ? 1 : 3),
            child: Material(
              borderRadius: BorderRadius.circular(12),
              color: speed == selected
                  ? _mint.withValues(alpha: .20)
                  : Colors.white10,
              child: Semantics(
                selected: speed == selected,
                button: true,
                child: InkWell(
                  key: ValueKey('go2-gear-${speed.name}'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: _canShift ? () => _selectGo2Speed(speed) : null,
                  child: SizedBox(
                    height: short
                        ? 34
                        : phone
                        ? 42
                        : 50,
                    child: cells([
                      speed.label,
                      speed.forward,
                      speed.reverse,
                      speed.lateral,
                      speed.yaw,
                    ], speed == selected ? _mint : Colors.white),
                  ),
                ),
              ),
            ),
          ),
        if (!phone) ...[
          const SizedBox(height: 8),
          const Text(
            '满杆指令上限 · 移动 m/s · 旋转 rad/s',
            style: TextStyle(fontSize: 14, color: Colors.white70),
          ),
        ],
      ],
    );
  }

  Widget _floatingTools(Size size) {
    final panel = _overlay!;
    final lights = panel == _OverlayPanel.lights;
    final layout = panel == _OverlayPanel.layout;
    final settings = _settingsVisible;
    final width = math.min(
      size.width - 24,
      lights
          ? 1100.0
          : layout
          ? 550.0
          : settings
          ? math.min(500.0, math.max(420.0, size.width * .47))
          : 560.0,
    );
    final end = settings
        ? math.min(
            (size.width - width) / 2,
            _dialEdge(size) + _dialSize(size) + 46,
          )
        : (size.width - width) / 2;
    final bottom = size.height < 580
        ? 12.0
        : lights || layout
        ? 26.0
        : 48.0;
    final title = switch (panel) {
      _OverlayPanel.camera || _OverlayPanel.volume => '设置',
      _OverlayPanel.speech => '文字喊话',
      _OverlayPanel.status => '解除急停 · ${widget.device.displayName}',
      _OverlayPanel.keys => widget.robot.isPhoneConsole ? '手柄快捷键' : '键盘快捷键',
      _OverlayPanel.speed => 'Go2 速度档位',
      _ => '',
    };
    final maxHeight = math.max(
      120.0,
      size.height - bottom - (widget.robot.isPhoneConsole ? 4 : 64),
    );
    final phone = widget.robot.isPhoneConsole;
    final tabs = settings && _hasTools
        ? Container(
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white10,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white24),
            ),
            child: Row(
              children: [
                for (final (tab, label, icon, key) in const [
                  (_OverlayPanel.camera, '摄像头', Icons.videocam_outlined, 'C'),
                  (_OverlayPanel.volume, '音量', Icons.volume_up_outlined, 'V'),
                ])
                  Expanded(
                    child: _ConsoleButton(
                      key: ValueKey('settings-$key'),
                      text: label,
                      icon: icon,
                      tooltip: phone ? label : '$label · $key',
                      active: tab == panel,
                      flat: true,
                      onTap:
                          _panelBusy ||
                              _working ||
                              tab != panel &&
                                  tab == _OverlayPanel.volume &&
                                  !_video
                          ? null
                          : () {
                              if (panel != tab) _openOverlay(tab);
                            },
                    ),
                  ),
              ],
            ),
          )
        : null;
    final close = IconButton(
      tooltip: '收起工具',
      icon: const Icon(Icons.close_rounded),
      onPressed: _panelBusy || _working ? null : () => _openOverlay(null),
    );
    return Positioned(
      right: layout ? null : end.toDouble(),
      left: layout ? 12 : null,
      bottom: bottom,
      width: width,
      child: ConsoleGlass(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: lights || layout
              ? Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _actions([
                      close,
                      if (!widget.robot.isPhoneConsole) const KeyHint('Esc'),
                      const SizedBox(width: 10),
                      if (lights) ..._desktopLights() else ..._layoutButtons(),
                    ]),
                  ),
                )
              : Padding(
                  padding: size.height < 575
                      ? const EdgeInsets.fromLTRB(18, 6, 18, 8)
                      : const EdgeInsets.fromLTRB(24, 12, 24, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          if (phone && tabs != null) ...[
                            Expanded(child: tabs),
                            const SizedBox(width: 10),
                          ] else
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: phone ? 17 : 23,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          if (phone && panel == _OverlayPanel.speed)
                            const Text(
                              '↑↓ 选择   → 确认   ← 取消',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          close,
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (!phone && tabs != null) ...[
                        tabs,
                        const SizedBox(height: 12),
                      ],
                      Flexible(
                        child: panel == _OverlayPanel.camera
                            ? CameraPanel(
                                localRoute: !_hasTools,
                                robot: widget.robot,
                                cameras: _status['cameras'] as Map?,
                                onSelect: _selectCamera,
                                enabled: _ready && !_working,
                                onError: _panelError,
                                onBusy: _panelStatus,
                              )
                            : SingleChildScrollView(
                                child: switch (panel) {
                                  _OverlayPanel.volume => _volumeSettings(),
                                  _OverlayPanel.speech => AudioPanel(
                                    robot: widget.robot,
                                    sn: widget.device.sn,
                                    enabled: _ready && _video,
                                    onError: _panelError,
                                    onBusy: _panelStatus,
                                  ),
                                  _OverlayPanel.keys => _desktopKeys(),
                                  _OverlayPanel.speed => _go2SpeedPicker(
                                    short: phone && maxHeight < 248,
                                  ),
                                  _OverlayPanel.status => _resetPanel(),
                                  _ => const SizedBox.shrink(),
                                },
                              ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  // Same normalized positions as the SDK video grid, below the drive controls.
  Widget _gridTargets(Map cameras) {
    final choices = cameras['choices'] as List? ?? const [];
    Widget zoom(String mode) => Expanded(
      child: !choices.contains(mode)
          ? const SizedBox.shrink()
          : Semantics(
              label: '放大${CameraSettings.directions[mode]}摄',
              button: true,
              child: GestureDetector(
                key: ValueKey('quad-zoom-$mode'),
                behavior: HitTestBehavior.opaque,
                onTap: () => _selectCamera(mode),
              ),
            ),
    );
    return Column(
      children: [
        for (final row in const [
          ['front', 'rear'],
          ['left', 'right'],
        ])
          Expanded(
            child: Row(
              textDirection: TextDirection.ltr,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final d in row) zoom(d)],
            ),
          ),
      ],
    );
  }

  List<Widget> _layoutButtons() {
    final cameras = _status['cameras'] as Map?;
    final pip = cameras?['pip'] == true, split = cameras?['split'] == true;
    return [
      for (final (mode, title, key, selected) in [
        ('pipOff', '单屏', null, !split && !pip && cameras?['grid'] != true),
        if (cameras?['canPip'] == true) ('pipOn', '画中画', 'P', pip),
        if (cameras?['canSplit'] == true) ('splitOn', '左右双屏', null, split),
        if (cameras?['canGrid'] == true)
          ('gridOn', '四宫格', null, cameras?['grid'] == true),
      ])
        _ConsoleButton(
          text: title,
          shortcut: widget.robot.isPhoneConsole ? null : key,
          flat: true,
          active: selected,
          onTap: _canOpen ? () => _selectCamera(mode) : null,
        ),
    ];
  }

  List<Widget> _desktopLights() => [
    for (final (name, label, key) in _lightKeys.values)
      _ConsoleButton(
        text: label,
        shortcut: widget.robot.isPhoneConsole ? null : key,
        flat: true,
        active: _lightActive(name),
        onTap: _lightEnabled(name) ? () => _activateLight(name) : null,
      ),
  ];

  Future<void> _applyVolume() async {
    final revision = _revision;
    for (final entry in Map.of(_gainDraft).entries) {
      if (!mounted ||
          _revision != revision ||
          _overlay != _OverlayPanel.volume ||
          !_canOpen ||
          !_video ||
          !_hasTools)
        return;
      await _action(
        _videoEpoch,
        entry.key,
        entry.key == 'micGain' ? '麦克风增益' : '扬声器增益',
        entry.value.toStringAsFixed(1),
      );
      if (!mounted ||
          _overlay != _OverlayPanel.volume ||
          _revision != revision ||
          _gains[entry.key] != entry.value)
        return;
      _draftGain(entry.key, null);
    }
  }

  Widget _volumeSettings() {
    final phone = widget.robot.isPhoneConsole;
    final enabled = _canOpen && _video;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (name, label, icon) in const [
          ('micGain', '麦克风', Icons.mic_none_rounded),
          ('speakerGain', '扬声器', Icons.volume_up_outlined),
        ])
          Builder(
            builder: (context) {
              final level = _gainDraft[name] ?? _gains[name] ?? 1.0;
              final slider = Slider(
                key: ValueKey(name),
                padding: EdgeInsets.symmetric(
                  vertical: phone ? 10 : 17,
                  horizontal: phone ? 16 : 2,
                ),
                max: 10,
                divisions: 100,
                value: level,
                activeColor: consoleTeal,
                inactiveColor: Colors.white30,
                thumbColor: Colors.white,
                onChanged: enabled ? (v) => _draftGain(name, v) : null,
              );
              final percent = '${(level * 10).round()}%';
              if (phone) {
                return SizedBox(
                  height: 44,
                  child: Row(
                    children: [
                      Icon(icon, size: 18),
                      const SizedBox(width: 6),
                      Text(label, style: const TextStyle(fontSize: 13)),
                      Expanded(child: slider),
                      SizedBox(
                        width: 48,
                        child: Text(
                          percent,
                          textAlign: TextAlign.end,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                );
              }
              return Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 14,
                  horizontal: 8,
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(icon),
                        const SizedBox(width: 10),
                        Text(label, style: const TextStyle(fontSize: 18)),
                        const Spacer(),
                        Text(percent, style: const TextStyle(fontSize: 18)),
                      ],
                    ),
                    slider,
                  ],
                ),
              );
            },
          ),
        SizedBox(height: phone ? 4 : 28),
        SizedBox(
          width: phone ? 210 : 284,
          height: phone ? 44 : 48,
          child: FilledButton(
            key: const Key('apply-volume'),
            style: phone ? phoneApplyStyle : consoleApplyStyle,
            onPressed: enabled && _gainDraft.isNotEmpty ? _applyVolume : null,
            child: const Text('应用设置'),
          ),
        ),
      ],
    );
  }
}

class _ConsoleButton extends StatelessWidget {
  const _ConsoleButton({
    super.key,
    this.icon,
    this.text,
    this.tooltip,
    this.shortcut,
    this.padKey,
    this.onTap,
    this.active = false,
    this.danger = false,
    this.arrow = false,
    this.flat = false,
    this.displayOnly = false,
  });
  final String? text, tooltip, shortcut, padKey;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool active, danger, arrow, flat, displayOnly;
  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null || displayOnly;
    final small =
        MediaQuery.sizeOf(context).height < 500 &&
        Theme.of(context).platform == TargetPlatform.android;
    final narrow = small && MediaQuery.sizeOf(context).width < 700;
    final fill = danger
        ? const Color(0xffd53e36)
        : active
        ? consoleTeal
        : flat
        ? Colors.transparent
        : consoleSurface;
    final corners = BorderRadius.circular(small ? 10 : 13);
    final contents = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: small
            ? (flat
                  ? 12
                  : narrow
                  ? 3
                  : 5)
            : flat
            ? 15
            : 9,
        vertical: 7,
      ),
      child: Center(
        widthFactor: 1,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (padKey != null)
                KeyHint(padKey!, compact: true, backgroundColor: Colors.white12)
              else if (icon != null)
                Icon(
                  icon,
                  size: small
                      ? (text == null || danger
                            ? 21
                            : narrow
                            ? 15
                            : 17)
                      : (text == null ? 30 : 24),
                  color: Colors.white,
                ),
              if (icon != null && text != null)
                SizedBox(width: small ? (narrow ? 3 : 4) : 7),
              if (text != null)
                Text(
                  text!,
                  maxLines: 1,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: small
                        ? (danger
                              ? 15
                              : narrow
                              ? 12
                              : 12.5)
                        : 18,
                    fontWeight: small && danger
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
              if (shortcut != null && padKey == null && !small) ...[
                const SizedBox(width: 8),
                KeyHint(shortcut!, backgroundColor: Colors.white12),
              ],
              if (arrow)
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: Colors.white,
                  size: small ? 14 : 21,
                ),
            ],
          ),
        ),
      ),
    );
    Widget child = Material(
      color: fill,
      borderRadius: corners,
      child: displayOnly
          ? contents
          : InkWell(borderRadius: corners, onTap: onTap, child: contents),
    );
    if (tooltip != null) child = Tooltip(message: tooltip!, child: child);
    return Semantics(
      button: true,
      hint: padKey == null ? null : '手柄 $padKey',
      selected: active,
      enabled: enabled,
      child: Opacity(opacity: enabled || active ? 1 : .62, child: child),
    );
  }
}
