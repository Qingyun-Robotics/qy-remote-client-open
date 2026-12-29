part of 'control.dart';

/// Android controller buttons are independent of both keyboard and touch.
extension _GamepadControls on _ControlPageState {
  void _onPadKey(GamepadKey? key) {
    if (!mounted) return;
    if (key == null || !key.down) {
      if (key == null) {
        _padHeld.clear();
      } else {
        _padHeld.remove(key.button);
      }
      if (_padTalking && (key == null || key.button == GamepadButton.a)) {
        unawaited(_releaseTalk());
      }
      return;
    }
    final button = key.button;
    if (!_padHeld.add(button) ||
        !_foreground ||
        _pane != _Pane.pad ||
        _editing ||
        !(ModalRoute.of(context)?.isCurrent ?? false)) {
      return;
    }
    _modeKey = null;
    if (_overlay != null) {
      // Tools own the pad until closed. Never fall through to body actions.
      if (_overlay == _OverlayPanel.speed) {
        _padSpeedKey(button);
      } else if ((_overlay == _OverlayPanel.lights &&
              button == GamepadButton.y) ||
          (_overlay == _OverlayPanel.speech && button == GamepadButton.x)) {
        _openOverlay(null);
      }
      return;
    }
    switch (button) {
      case GamepadButton.a:
        _holdTalk(--_inputId, fromPad: true);
      case GamepadButton.b:
        _cameraKey(PhysicalKeyboardKey.keyB);
      case GamepadButton.x:
        _openOverlay(_OverlayPanel.speech);
      case GamepadButton.y:
        _openOverlay(_OverlayPanel.lights);
      case GamepadButton.up:
        _padPosture('stand');
      case GamepadButton.down:
        _padPosture('lie');
      case GamepadButton.left:
        _padPosture(_movementMode);
      case GamepadButton.right:
        if (!_hasGears) {
          _padPosture('lowSpeed');
        } else if (_canPreviewGear) {
          _openOverlay(_OverlayPanel.speed);
        }
    }
  }

  void _padPosture(String action) {
    if (!_idle || !_bodyReady || !_allows(action)) return;
    unawaited(_action(_videoEpoch, action, _postures[action]!));
  }
}
