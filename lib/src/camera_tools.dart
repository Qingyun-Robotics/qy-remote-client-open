part of 'robot.dart';

/// 目标画质。旧单路设备专用的自动码率用 0 表示。
class CameraQuality {
  const CameraQuality(this.resolution, this.fps, this.kbps);

  final int resolution, fps, kbps;
  static const resolutions = [720, 1080];
  static const frameRates = [10, 15, 30];
  static const singleFrameRates = [15, 30, 60];
  static const bitrates = [400, 800, 1200, 1600];

  static const sideResolutions = [480, 720, 1080];
  static const sideFrameRates = [10, 15, 30, 60];
  static const sideBitrates = [
    400,
    800,
    1200,
    1600,
    2000,
    2400,
    2800,
    3200,
    3600,
    4000,
  ];

  static bool isSide(String direction) =>
      direction == 'left' || direction == 'right';

  static List<int> resolutionsFor(String direction) =>
      isSide(direction) ? sideResolutions : resolutions;
  static List<int> ratesFor(String direction) =>
      isSide(direction) ? sideFrameRates : frameRates;
  static List<int> bitratesFor(String direction) =>
      isSide(direction) ? sideBitrates : bitrates;

  bool allowedFor(String direction) =>
      resolutionsFor(direction).contains(resolution) &&
      ratesFor(direction).contains(fps) &&
      bitratesFor(direction).contains(kbps);

  static CameraQuality forLens(String direction, CameraQuality? saved) {
    final fallback = switch (direction) {
      'front' => const CameraQuality(720, 30, 1600),
      'rear' => const CameraQuality(720, 10, 400),
      _ => const CameraQuality(720, 15, 1200),
    };
    if (saved == null) return fallback;
    // The previous generation allowed 480p, 60 fps and extended bitrates.
    // Keep the original readback, but never feed an invalid item to a picker.
    return CameraQuality(
      resolutionsFor(direction).contains(saved.resolution)
          ? saved.resolution
          : fallback.resolution,
      ratesFor(direction).contains(saved.fps) ? saved.fps : fallback.fps,
      bitratesFor(direction).contains(saved.kbps) ? saved.kbps : fallback.kbps,
    );
  }

  static const singleResolutions = [360, 480, 720, 1080];
  static const singleBitrates = [0, 500, 1000, 2000, 3000];

  Map<String, Object> _arguments({String? direction, bool legacy = false}) {
    final valid = legacy
        ? singleResolutions.contains(resolution) &&
              singleFrameRates.contains(fps) &&
              (resolution != 1080 || fps == 30) &&
              singleBitrates.contains(kbps)
        : direction != null && allowedFor(direction);
    if (!valid) {
      throw const RobotException('不支持该画质组合');
    }
    return {'resolution': resolution, 'fps': fps, 'kbps': kbps};
  }

  @override
  String toString() =>
      '${resolution}p · $fps 帧/秒 · ${kbps == 0 ? "自动码率" : "$kbps kbps"}';
}

class CameraLens {
  const CameraLens._(
    this.number,
    this.mode,
    this.direction,
    this.target,
    this.negotiated,
  );
  final int number;
  final String mode, direction;
  final CameraQuality? target;
  final ({int width, int height, double fps, int kbps})? negotiated;

  factory CameraLens._from(Map value) {
    final target = value['target'] as Map?;
    final actual = value['negotiated'] as Map?;
    return CameraLens._(
      value['number'] as int,
      value['mode'] as String,
      value['direction'] as String,
      target == null
          ? null
          : CameraQuality(
              target['resolution'] as int,
              target['fps'] as int,
              target['kbps'] as int,
            ),
      actual == null
          ? null
          : (
              width: actual['width'] as int,
              height: actual['height'] as int,
              fps: (actual['fps'] as num).toDouble(),
              kbps: actual['kbps'] as int,
            ),
    );
  }
}

/// 每次修改都传入最近一次读取或保存后收到的快照，避免编辑错镜头。
class CameraSettings {
  const CameraSettings._(
    this._stamp,
    this.cameras,
    this.quality,
    this.focus,
    this.sides,
  );
  final String _stamp;
  final List<CameraLens> cameras;
  final bool quality, focus;
  final ({bool left, bool right})? sides;
  static const directions = {
    'front': '前',
    'rear': '后',
    'left': '左',
    'right': '右',
  };

  factory CameraSettings._from(dynamic raw) {
    try {
      final value = raw as Map;
      final lenses = (value['cameras'] as List)
          .map((e) => CameraLens._from(e as Map))
          .toList();
      final sides = value['sides'] as Map?;
      final stamp = value['stamp'] as String;
      if (stamp.isEmpty ||
          lenses.length > 4 ||
          lenses.indexed.any(
            (e) =>
                e.$2.number != e.$1 + 1 ||
                !directions.containsKey(e.$2.direction),
          ) ||
          lenses.map((e) => e.direction).toSet().length != lenses.length) {
        throw const FormatException();
      }
      return CameraSettings._(
        stamp,
        List.unmodifiable(lenses),
        value['quality'] == true,
        value['focus'] == true,
        sides == null
            ? null
            : (left: sides['left'] as bool, right: sides['right'] as bool),
      );
    } catch (_) {
      throw const RobotException('无法识别镜头设置，请重新读取');
    }
  }

  bool streaming(String direction) => switch (direction) {
    'left' => sides?.left ?? true,
    'right' => sides?.right ?? true,
    _ => true,
  };
}

extension CameraTools on RobotSdk {
  static final _simulations = Expando<_DemoCamera>();

  _DemoCamera get _demoCamera => _simulations[this] ??= _DemoCamera();
  Map<String, Object?> get _demoCameraStatus => _demoCamera.status;
  void _resetDemoCamera() => _simulations[this] = null;
  void _demoSelectCamera(String mode) => _demoCamera.select(mode);

  Future<CameraSettings> _settings(String op, Map<String, Object> args) async {
    if (!demo) return CameraSettings._from(await _feature(op, args));
    if (!_loggedIn) throw const RobotException('请先登录', expired: true);
    if (_locked) throw const RobotException('已锁定控制');
    return _demoCamera.update(op, args);
  }

  Future<CameraSettings> cameraInfo() => _settings('cameraInfo', {});

  /// 按摄像头编号排列，方向不可重复。
  Future<CameraSettings> cameraLayout(
    CameraSettings current,
    List<String> directions,
  ) async {
    if (directions.isEmpty ||
        directions.length != current.cameras.length ||
        directions.toSet().length != directions.length ||
        !directions.every(CameraSettings.directions.containsKey)) {
      throw const RobotException('镜头方向无效或存在重复方向');
    }
    return _settings('cameraLayout', {
      'stamp': current._stamp,
      'directions': List<String>.of(directions),
    });
  }

  /// null 表示交由设备自动选择画质。
  Future<CameraSettings> cameraQuality(
    CameraSettings current,
    int number,
    CameraQuality? target,
  ) async {
    if (!current.quality || number < 1 || number > current.cameras.length) {
      throw const RobotException('该摄像头不支持独立画质设置');
    }
    return _settings('cameraQuality', {
      'stamp': current._stamp,
      'number': number,
      if (target == null)
        'automatic': true
      else
        'target': target._arguments(
          direction: current.cameras[number - 1].direction,
        ),
    });
  }

  Future<CameraSettings> cameraSides(
    CameraSettings current, {
    required bool left,
    required bool right,
  }) async {
    if (current.sides == null) throw const RobotException('不支持单独开关侧摄');
    return _settings('cameraSides', {
      'stamp': current._stamp,
      'left': left,
      'right': right,
    });
  }

  /// 指定高码率优先镜头，编号 0 取消，退出控制后失效。
  Future<CameraSettings> cameraFocus(CameraSettings current, int number) async {
    if (!current.focus ||
        number < 0 ||
        number > current.cameras.length ||
        number > 0 &&
            !current.streaming(current.cameras[number - 1].direction)) {
      throw const RobotException('该镜头暂不可设为优先');
    }
    return _settings('cameraFocus', {
      'stamp': current._stamp,
      'number': number,
    });
  }

  /// 仅供旧单路设备。成功表示已收到设置回执，无法读取协商参数。
  Future<void> cameraProfile(CameraQuality target) async {
    final args = target._arguments(legacy: true);
    if (demo) throw const RobotException('演示设备使用独立画质设置');
    final result = await _feature('cameraProfile', args);
    if (result is! Map || result['applied'] != true)
      throw const RobotException('单路画质设置未确认');
  }
}

enum _DemoLayout { single, split, pip, grid }

class _DemoCamera extends ChangeNotifier {
  var directions = CameraSettings.directions.keys.toList();
  final targets = <int, CameraQuality>{};
  var current = 'front', left = true, right = true, version = 0;
  bool desktopControl = false;
  _DemoLayout? layout;
  bool get single => directions.length == 1;
  bool enabled(String d) =>
      single ||
      (d == 'left'
          ? left
          : d == 'right'
          ? right
          : true);
  String? get alternate {
    if (desktopControl && (current == 'left' || current == 'right')) {
      final side = current == 'left' ? 'right' : 'left';
      return directions.contains(side) && enabled(side) ? side : null;
    }
    final other = current == 'front' ? 'rear' : 'front';
    return !single && directions.contains(other) ? other : null;
  }

  bool get canGrid => desktopControl && directions.length >= 3;
  bool get grid => canGrid && layout == _DemoLayout.grid;
  bool get split =>
      desktopControl &&
      (layout ?? _DemoLayout.split) == _DemoLayout.split &&
      alternate != null;
  bool get pip => layout == _DemoLayout.pip && alternate != null;
  String? get inset => split || pip ? alternate : null;

  Map<String, Object?> get status => {
    'choices': single ? ['single'] : directions.where(enabled).toList(),
    'current': current,
    'pip': pip,
    if (desktopControl) ...{
      'split': split,
      'canSplit': alternate != null,
      'canGrid': canGrid,
      'grid': grid,
      'primarySlot': current,
    },
    'inset': inset,
    'canPip': alternate != null,
    'directions': {for (final d in directions) single ? 'single' : d: d},
  };

  void select(String mode) {
    if (canGrid && const {'gridOn', 'splitOn', 'pipOn'}.contains(mode)) {
      final nextLeft = mode == 'gridOn' && directions.contains('left');
      final nextRight = mode == 'gridOn' && directions.contains('right');
      if (left != nextLeft || right != nextRight) version++;
      left = nextLeft;
      right = nextRight;
      if (!enabled(current)) current = 'front';
    }
    if (mode == 'gridOn' && canGrid) {
      layout = _DemoLayout.grid;
    } else if (mode == 'pipOff') {
      layout = _DemoLayout.single;
    } else if (mode == 'splitOn' && desktopControl && alternate != null) {
      layout = _DemoLayout.split;
    } else if (mode == 'pipOn' && alternate != null) {
      layout = _DemoLayout.pip;
    } else if (mode == 'auto') {
      current = single ? 'single' : 'front';
    } else if (mode == 'hd' || mode == 'lowLatency') {
      // 保持简版页面的两项镜头偏好可用。
      current = single
          ? 'single'
          : mode == 'hd'
          ? 'rear'
          : 'front';
    } else if ((single && mode == 'single') ||
        (!single && directions.contains(mode) && enabled(mode))) {
      if (grid) layout = _DemoLayout.single;
      current = mode;
    } else {
      throw const RobotException('该镜头暂无画面');
    }
    notifyListeners();
  }

  CameraSettings update(String op, Map<String, Object> args) {
    if (op != 'cameraInfo') {
      if (args['stamp'] != '$version')
        throw const RobotException('摄像头配置已变化，请重新读取');
      switch (op) {
        case 'cameraLayout':
          directions = List.of(args['directions'] as List<String>);
        case 'cameraSides':
          left = args['left'] as bool;
          right = args['right'] as bool;
          if (!enabled(current)) current = 'front';
        case 'cameraQuality':
          final number = args['number'] as int;
          final target = args['target'] as Map?;
          if (target == null) {
            targets.remove(number);
          } else {
            targets[number] = CameraQuality(
              target['resolution'],
              target['fps'],
              target['kbps'],
            );
          }
      }
      version++;
      notifyListeners();
    }
    return CameraSettings._(
      '$version',
      List.unmodifiable([
        for (final (i, d) in directions.indexed)
          CameraLens._(i + 1, single ? 'single' : d, d, targets[i + 1], null),
      ]),
      true,
      false,
      single ? null : (left: left, right: right),
    );
  }
}

/// 离线演示使用图示区分前后画面和小窗，不采集摄像头。
class DemoCameraInset extends StatefulWidget {
  const DemoCameraInset({super.key, required this.robot, this.sn});
  final RobotSdk robot;
  final String? sn;
  @override
  State<DemoCameraInset> createState() => _DemoCameraInsetState();
}

class _DemoCameraInsetState extends State<DemoCameraInset> {
  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(DemoCameraInset oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sn != widget.sn || oldWidget.robot != widget.robot) _bind();
  }

  void _bind() {
    if (widget.robot._demoControlSn != null &&
        widget.robot._demoControlSn != widget.sn) {
      widget.robot._resetDemoCamera();
    }
    widget.robot._demoControlSn = widget.sn;
    final camera = widget.robot._demoCamera;
    camera.desktopControl = widget.robot.isDesktop && widget.sn != null;
    if (widget.sn != null &&
        widget.robot._demoDevices.any(
          (d) => d.sn == widget.sn && d.capabilities['cameras'] == 1,
        )) {
      camera
        ..directions = ['front']
        ..current = 'single'
        ..layout = _DemoLayout.single;
    }
  }

  Widget _desktopPreview(_DemoCamera camera) {
    final inset = camera.inset;
    Widget feed(String direction, {bool small = false}) {
      if (!camera.enabled(direction) ||
          !camera.directions.contains(direction)) {
        return Center(
          child: Text('${CameraSettings.directions[direction]}摄 · 推流已关闭'),
        );
      }
      final primary = direction == camera.current;
      final title = '${CameraSettings.directions[direction]}摄';
      final front = direction == 'front' || direction == 'left';
      return Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(painter: _Grid(front)),
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.videocam_outlined,
                    size: small ? 22 : 40,
                    color: front
                        ? const Color(0xff8cdcce)
                        : const Color(0xff95bce2),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '模拟$title',
                    style: TextStyle(
                      color: const Color(0xffd3e9fa),
                      fontSize: small ? 12 : 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: small ? 10 : 22,
            top: small ? 10 : 20,
            child: _label(
              title,
              primary,
              !widget.robot.isPhoneConsole &&
                  primary &&
                  camera.split &&
                  inset != null,
            ),
          ),
        ],
      );
    }

    if (camera.grid) {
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
                children: [
                  for (final d in row) Expanded(child: feed(d, small: true)),
                ],
              ),
            ),
        ],
      );
    }
    // L only changes the primary. Both viewpoints stay in their physical order.
    if (camera.split) {
      return Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: feed(
              camera.current == 'left' || camera.current == 'right'
                  ? 'left'
                  : 'front',
            ),
          ),
          const ColoredBox(color: Color(0xff60747b), child: SizedBox(width: 2)),
          Expanded(
            child: feed(
              camera.current == 'left' || camera.current == 'right'
                  ? 'right'
                  : 'rear',
            ),
          ),
        ],
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        feed(camera.current),
        if (inset != null)
          LayoutBuilder(
            builder: (context, box) {
              // Match the desktop SDK's inset frame and swap affordance.
              final width = (box.maxWidth * .27)
                  .clamp(0.0, box.maxHeight * .58)
                  .clamp(0.0, 480.0);
              return Align(
                alignment: Alignment.topRight,
                child: Container(
                  margin: const EdgeInsets.all(16),
                  width: width,
                  height: width * 9 / 16,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white70, width: 1.5),
                  ),
                  child: feed(inset, small: true),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _label(String title, bool primary, bool shortcut) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: primary ? const Color(0xe515625e) : const Color(0xce12232c),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (shortcut) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white70),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                'L',
                style: TextStyle(color: Colors.white, fontSize: 11),
              ),
            ),
          ],
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final camera = widget.robot._demoCamera;
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: camera,
        builder: (context, _) {
          if (camera.desktopControl && !camera.single) {
            return _desktopPreview(camera);
          }
          final inset = camera.inset;
          final title =
              CameraSettings.directions[camera.current] ??
              CameraSettings.directions[camera.directions.first];
          return Stack(
            fit: StackFit.expand,
            children: [
              if (widget.sn != null) _SampleFeed(widget.sn!),
              if (widget.sn != null)
                Align(
                  alignment: const Alignment(0, .38),
                  child: Text(
                    '模拟$title视',
                    style: const TextStyle(
                      color: Color(0xffa8d3ea),
                      fontSize: 13,
                    ),
                  ),
                ),
              if (camera.pip && inset != null)
                Align(
                  alignment: const Alignment(.94, -.42),
                  child: FractionallySizedBox(
                    widthFactor: .29,
                    heightFactor: .24,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xff173c45),
                        border: Border.all(color: Colors.white),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '模拟${CameraSettings.directions[inset]}视',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                            ),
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
    );
  }
}
