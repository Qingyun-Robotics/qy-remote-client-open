part of 'control.dart';

final _directionsByKey = <PhysicalKeyboardKey, int>{
  PhysicalKeyboardKey.keyQ: 0,
  PhysicalKeyboardKey.keyW: 1,
  PhysicalKeyboardKey.keyE: 2,
  PhysicalKeyboardKey.keyA: 3,
  PhysicalKeyboardKey.keyD: 4,
  PhysicalKeyboardKey.keyS: 5,
};

// Use the same actions and labels for keyboard input and the light strip.
final _lightKeys = {
  PhysicalKeyboardKey.digit1: ('near', '近光灯', '1'),
  PhysicalKeyboardKey.digit2: ('far', '远光灯', '2'),
  PhysicalKeyboardKey.digit3: ('warn', '红蓝警灯', '3'),
  PhysicalKeyboardKey.digit4: ('warnMode', '警灯模式', '4'),
  PhysicalKeyboardKey.digit5: ('allOff', '全部关闭', '5'),
  PhysicalKeyboardKey.keyR: ('', '刷新灯态', 'R'),
};

/// 键盘和鼠标复用触屏的能力、视频时效、采样与停车逻辑，不创建第二个控制通道。
extension _DesktopControls on _ControlPageState {
  bool get _editing {
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus == null || !focus.mounted) return false;
    return focus.widget is EditableText ||
        focus.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _onDesktopFocus() {
    if (mounted && _editing && _holding) unawaited(_release());
  }

  KeyEventResult _onDesktopKey(KeyEvent event) {
    const handled = KeyEventResult.handled;
    const ignored = KeyEventResult.ignored;
    final key = event.physicalKey;
    final isTalk = key == PhysicalKeyboardKey.space;
    final direction = _directionsByKey.containsKey(key);
    final shift =
        key == PhysicalKeyboardKey.shiftLeft ||
        key == PhysicalKeyboardKey.shiftRight;
    if (event is KeyDownEvent && !shift) _modeKey = null;

    // 处理真实及系统合成的抬键。只接受本页收到的真实新按键来启动动作。
    if (event is KeyUpEvent) {
      if (shift && _modeKey == key) {
        _modeKey = null;
        if (!event.synthesized &&
            mounted &&
            _foreground &&
            !_editing &&
            _overlay == null &&
            _idle &&
            _bodyReady &&
            (ModalRoute.of(context)?.isCurrent ?? false)) {
          final move = _allows('move');
          final stay = _allows('stay');
          if (move || stay) {
            unawaited(
              move && (!stay || _stay)
                  ? _action(_videoEpoch, 'move', '移动模式')
                  : _action(_videoEpoch, 'stay', '原地模式'),
            );
          }
        }
        return handled;
      }
      if (isTalk && !_padTalking && (_talkPointer ?? 0) < 0) {
        unawaited(_releaseTalk());
        return handled;
      }
      if (_heldKeys.remove(key)) {
        if (event.synthesized || !_movable || _editing) {
          unawaited(_release());
        } else {
          _keyboardMotion();
        }
        return handled;
      }
      return ignored;
    }
    if (event.synthesized ||
        !_foreground ||
        !mounted ||
        !(ModalRoute.of(context)?.isCurrent ?? false)) {
      return ignored;
    }
    if (_editing) {
      if (key == PhysicalKeyboardKey.escape && _overlay != null) {
        if (event is KeyDownEvent) _openOverlay(null);
        return handled;
      }
      return ignored;
    }
    if (key == PhysicalKeyboardKey.altLeft ||
        key == PhysicalKeyboardKey.altRight) {
      if (event is KeyDownEvent) unawaited(_emergency());
      return handled;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isMetaPressed ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed) {
      if (_holding) unawaited(_release());
      return ignored;
    }
    if (key == PhysicalKeyboardKey.escape) {
      if (event is KeyDownEvent) {
        if (_overlay != null) {
          _openOverlay(null);
        } else {
          unawaited(_desktopEscape());
        }
      }
      return handled;
    }
    if (_pane != _Pane.pad) return ignored;
    if (_overlay != null) {
      if (event is KeyDownEvent && _panelKey(key)) return handled;
      // Space belongs to hold-to-talk, never activate a focused action button.
      return isTalk ? handled : ignored;
    }
    if (event is! KeyDownEvent) {
      return direction || isTalk ? handled : ignored;
    }
    if (direction) {
      if ((_canMove || (_movable && _heldKeys.isNotEmpty)) &&
          _heldKeys.add(key)) {
        _keyboardMotion();
      }
      return handled;
    }
    if (isTalk) {
      _holdTalk(--_inputId);
      return handled;
    }
    if (shift) {
      // Shift-Tab traverses controls. Only an isolated Shift changes mode.
      if (_idle &&
          _bodyReady &&
          !keyboard.isMetaPressed &&
          keyboard.physicalKeysPressed.length == 1)
        _modeKey = key;
      return handled;
    }
    if (keyboard.isShiftPressed) return ignored;
    final panel = _panels[key];
    if (panel != null) {
      _openOverlay(panel);
      return handled;
    }
    if (key == PhysicalKeyboardKey.keyZ && _hasGears) {
      if (_canShift) _openOverlay(_OverlayPanel.speed);
      return handled;
    }
    final action = switch (key) {
      PhysicalKeyboardKey.digit9 => 'stand',
      PhysicalKeyboardKey.digit0 => 'lie',
      PhysicalKeyboardKey.keyZ => 'lowSpeed',
      _ => null,
    };
    if (action != null) {
      if (_idle && _bodyReady && _allows(action)) {
        unawaited(_action(_videoEpoch, action, _postures[action]!));
      }
      return handled;
    }
    if (_cameraKey(key)) return handled;
    return ignored;
  }

  static final _panels = {
    PhysicalKeyboardKey.slash: _OverlayPanel.keys,
    PhysicalKeyboardKey.keyC: _OverlayPanel.camera,
    PhysicalKeyboardKey.keyF: _OverlayPanel.lights,
    PhysicalKeyboardKey.keyV: _OverlayPanel.volume,
    PhysicalKeyboardKey.keyT: _OverlayPanel.speech,
  };

  bool _cameraKey(PhysicalKeyboardKey key) {
    final cameras = _status['cameras'] as Map?;
    final choices = cameras?['choices'] as List? ?? const [];
    final current = cameras?['current'];
    final dual = choices.contains('hd') && choices.contains('lowLatency');
    final canPair = dual || cameras?['canPip'] == true;
    final next = switch (key) {
      PhysicalKeyboardKey.keyB when canPair || cameras?['canSplit'] == true =>
        cameras?['split'] == true
            ? 'pipOff'
            : canPair && cameras?['pip'] != true
            ? 'pipOn'
            : 'splitOn',
      PhysicalKeyboardKey.keyP when canPair =>
        cameras?['pip'] == true ? 'pipOff' : 'pipOn',
      PhysicalKeyboardKey.keyL when cameras?['inset'] is String =>
        cameras!['inset'] as String,
      PhysicalKeyboardKey.keyL when dual =>
        current == 'hd' ? 'lowLatency' : 'hd',
      PhysicalKeyboardKey.keyL
          when choices.contains('front') && choices.contains('rear') =>
        current == 'front' ? 'rear' : 'front',
      _ => null,
    };
    if (next != null) {
      final layoutOnly =
          next == 'splitOn' ||
          next == 'pipOn' ||
          next == 'pipOff' ||
          choices.contains(next);
      if (_idle && _ready && (_video || layoutOnly))
        unawaited(_selectCamera(next));
      return true;
    }
    if (key == PhysicalKeyboardKey.keyL && _overlay == null) {
      _openOverlay(_OverlayPanel.camera);
      return true;
    }
    return false;
  }

  bool _panelKey(PhysicalKeyboardKey key) {
    if (HardwareKeyboard.instance.isShiftPressed) return false;
    if (_overlay == _OverlayPanel.speed) {
      if (key == PhysicalKeyboardKey.keyZ) _openOverlay(null);
      return key == PhysicalKeyboardKey.keyZ;
    }
    if (_settingsVisible &&
        _panels[key] != _overlay &&
        (_panels[key] == _OverlayPanel.camera ||
            _panels[key] == _OverlayPanel.volume)) {
      _openOverlay(_panels[key]);
      return true;
    }
    if (_panels[key] == _overlay) {
      _openOverlay(null);
      return true;
    }
    if (_overlay == _OverlayPanel.camera || _overlay == _OverlayPanel.layout)
      return _cameraKey(key);
    if (_overlay == _OverlayPanel.lights) {
      final light = _lightKeys[key];
      if (light != null) {
        _activateLight(light.$1);
        return true;
      }
    }
    if (_overlay == _OverlayPanel.volume) {
      final step = switch (key) {
        PhysicalKeyboardKey.arrowLeft || PhysicalKeyboardKey.arrowDown => -5.0,
        PhysicalKeyboardKey.arrowRight || PhysicalKeyboardKey.arrowUp => 5.0,
        _ => null,
      };
      if (step == null) return false;
      final previous = _gainDraft ?? _speakerGain;
      if (previous == null || _gainLoading || !_idle || !_ready || !_video)
        return true;
      final next = (previous + step).clamp(0.0, 100.0);
      if (previous != next) _draftGain(next);
      return true;
    }
    return false;
  }

  bool _lightActive(String name) => switch (name) {
    'near' => _lamp?.near ?? false,
    'far' => _lamp?.far ?? false,
    'warn' => _lamp?.warn ?? false,
    _ => false,
  };

  bool _lightEnabled(String name) =>
      _canOpen && _video && (_lamp != null || name.isEmpty || name == 'allOff');

  void _activateLight(String name) {
    if (!_lightEnabled(name)) return;
    unawaited(
      _changeLights(switch (name) {
        '' => null,
        'warnMode' || 'allOff' => name,
        _ => _lightActive(name) ? '${name}Off' : '${name}On',
      }),
    );
  }

  Widget _desktopKeys() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (key, description)
          in widget.robot.isPhoneConsole
              ? [
                  ('左摇杆', '前进、后退、左右平移'),
                  ('右摇杆', '左右转向'),
                  if (_allows('stand')) ('↑', '站起'),
                  if (_allows('lie')) ('↓', '趴下'),
                  if (_allows('move') || _allows('stay'))
                    (
                      '←',
                      _liveChassis?.isGo2 == true
                          ? '平衡站立'
                          : _liveChassis?.isX1 == true
                          ? '移动模式'
                          : '切换原地与移动模式',
                    ),
                  if (_hasGears)
                    ('→', '速度档位 · ↑ ↓ 选择，→ 确认，← 取消')
                  else if (_allows('lowSpeed'))
                    ('→', '低速'),
                  ('B', '轮换单屏、画中画、左右双屏'),
                  if (_hasTools) ...[
                    ('Y', '灯光'),
                    ('X', '文字喊话'),
                    ('A', '按住喊话，松开结束，可同时移动'),
                  ],
                ]
              : [
                  ('W / S', '前进 / 后退'),
                  ('A / D', '左移 / 右移'),
                  ('Q / E', '左转 / 右转'),
                  if (_allows('move') || _allows('stay'))
                    (
                      'Shift',
                      _liveChassis?.isX1 == true ? '移动模式' : '切换原地与移动模式',
                    ),
                  if (_allows('stand')) ('9', '站起'),
                  if (_allows('lie')) ('0', '趴下'),
                  if (_hasGears)
                    ('Z', '选择速度档位')
                  else if (_allows('lowSpeed'))
                    ('Z', '低速'),
                  if (_hasTools) ('空格', '按住喊话，可同时移动'),
                  ('C', '摄像头设置'),
                  ('B', '轮换单屏、画中画、左右双屏'),
                  ('P / L', '开关画中画 / 交换主副画面'),
                  if (_hasTools) ('F', '灯光 · 1 近光、2 远光、3 警灯、4 模式、5 全关、R 刷新'),
                  if (_hasTools) ('V', '机器人音量 · 方向键调节，应用后生效'),
                  if (_hasTools) ('T', '文字喊话 · ⌘ / Ctrl + 回车发送'),
                  ('/', '快捷键帮助'),
                  ('Tab / 回车', '选择工具中的控件 / 确认'),
                  ('Esc', '依次收起工具、退出全屏、退出控制'),
                  ('Alt / Option', '请求急停并锁定控制'),
                ])
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            children: [
              SizedBox(
                width: 114,
                child: Text(
                  key,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Expanded(child: Text(description)),
            ],
          ),
        ),
      const SizedBox(height: 12),
      if (widget.robot.isPhoneConsole)
        const Text('十字键控制姿态和档位。操作前请将摇杆回中并收起工具。')
      else
        const Text(
          '按住方向键移动，松开全部方向键时请求停车。动作以当前底盘能力为准。请先收起工具再移动。输入文字时请使用屏幕急停按钮。',
        ),
    ],
  );
}
