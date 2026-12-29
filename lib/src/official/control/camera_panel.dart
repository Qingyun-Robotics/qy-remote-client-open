import 'package:flutter/material.dart';

import '../../robot.dart';
import '../desktop_style.dart';
import 'control_workspace.dart';
import 'key_hint.dart';

/// 嵌入遥控页。切镜头通过页面的停车流程，写配置前再次请求停止。
class CameraPanel extends StatefulWidget {
  const CameraPanel({
    super.key,
    required this.robot,
    required this.cameras,
    required this.onSelect,
    required this.onError,
    this.enabled = true,
    this.localRoute = false,
    this.onBusy,
  });
  final RobotSdk robot;
  final Map? cameras;
  final ValueChanged<String> onSelect;
  final ValueChanged<RobotException> onError;
  final bool enabled, localRoute;
  final ValueChanged<bool>? onBusy;

  @override
  State<CameraPanel> createState() => _CameraPanelState();
}

class _CameraPanelState extends State<CameraPanel> {
  CameraSettings? _settings;
  bool _reading = false, _saving = false;
  String? _error, _message;
  List<String> _directions = [];
  int? _editing;
  final _targets = <int, CameraQuality>{};

  bool get _canEdit => widget.enabled && !_reading && !_saving;
  Map get _live => widget.cameras ?? const {};
  String? get _current => _live['current'] as String?;
  String _title(String mode) {
    final direction = (_live['directions'] as Map?)?[mode] ?? mode;
    final label = CameraSettings.directions[direction];
    if (label != null) return '$label视';
    return switch (mode) {
      'hd' => '高清',
      'lowLatency' => '低延迟',
      'single' => '单摄',
      _ => '主画面',
    };
  }

  @override
  void initState() {
    super.initState();
    if (!widget.localRoute) _request(widget.robot.cameraInfo);
  }

  @override
  void didUpdateWidget(covariant CameraPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.enabled &&
        widget.enabled &&
        _settings == null &&
        _error == null) {
      if (!widget.localRoute) _request(widget.robot.cameraInfo);
    }
  }

  Future<void> _request(
    Future<CameraSettings?> Function() load, {
    String? success,
  }) async {
    if (_reading || _saving || !widget.enabled) return;
    setState(() {
      _reading = success == null;
      _saving = !_reading;
      _error = null;
      _message = null;
    });
    final onBusy = _saving ? widget.onBusy : null;
    try {
      if (_saving) {
        onBusy?.call(true);
        await widget.robot.stop();
        if (!mounted || !widget.enabled) return;
      }
      final next = await load();
      if (!mounted) return;
      _settings = next;
      _targets.clear();
      _directions = [
        for (final lens in next?.cameras ?? const <CameraLens>[])
          lens.direction,
      ];
      _editing = null;
      _message = success;
    } catch (e) {
      if (!mounted) return;
      final error = e is RobotException
          ? e
          : const RobotException('无法确认镜头设置，请重新读取');
      _error = error.message;
      if (error.expired) widget.onError(error);
    } finally {
      if (mounted) {
        setState(() {
          _reading = false;
          _saving = false;
        });
        onBusy?.call(false);
      }
    }
  }

  void _assign(int number, String direction) {
    final index = number - 1;
    final occupied = _directions.indexOf(direction);
    setState(() {
      if (occupied >= 0) _directions[occupied] = _directions[index];
      _directions[index] = direction;
      // Do not submit a pending side-only profile as a front/rear edit.
      _targets.removeWhere((n, q) => !q.allowedFor(_directions[n - 1]));
      _message = null;
    });
  }

  Widget _streamButtons() {
    final choices =
        (_live['choices'] as List?)?.whereType<String>().toList() ?? [];
    final pip = _live['pip'] == true;
    final canSelect = widget.enabled && !_saving;
    Widget select(String mode, String title) => ChoiceChip(
      key: ValueKey('camera-$mode'),
      label: Text(title),
      selected: mode == _current,
      selectedColor: ControlWorkspace.surfaceActive,
      onSelected: canSelect ? (_) => widget.onSelect(mode) : null,
    );
    return Wrap(
      spacing: 6,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (choices.length != 1 || _current == null) select('auto', '自动'),
        if (widget.robot.demo && choices.length > 1) select('hd', '高清优先'),
        for (final mode in choices) select(mode, _title(mode)),
        if (pip || _live['canPip'] == true)
          FilterChip(
            key: const Key('camera-pip'),
            selected: pip,
            avatar: const Icon(Icons.picture_in_picture_alt_outlined, size: 17),
            label: Text(
              !pip
                  ? '画中画'
                  : _live['inset'] == null
                  ? '小窗等待中'
                  : '${_title(_live['inset'])}小窗',
            ),
            onSelected: canSelect
                ? (v) => widget.onSelect(v ? 'pipOn' : 'pipOff')
                : null,
          ),
      ],
    );
  }

  Widget _sideSwitch(CameraSettings s, CameraLens lens) {
    final d = lens.direction;
    final active = s.streaming(d);
    final primary = lens.mode == (_live['primarySlot'] ?? _current);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.robot.isDesktop ? '${CameraSettings.directions[d]}摄推流' : '推流',
        ),
        Switch.adaptive(
          key: ValueKey('stream-$d'),
          value: active,
          onChanged:
              !_canEdit ||
                  (primary && active) ||
                  _dirty(s) ||
                  _targets.isNotEmpty
              ? null
              : (v) => _request(
                  () => widget.robot.cameraSides(
                    s,
                    left: d == 'left' ? v : s.sides!.left,
                    right: d == 'right' ? v : s.sides!.right,
                  ),
                  success: '侧摄推流设置已确认',
                ),
        ).withEnterHint(widget.robot.isDesktop),
      ],
    );
  }

  Widget _desktopViews(CameraSettings? s, bool pending) {
    final choices = _live['choices'] as List? ?? const [];
    final grid = _live['grid'] == true;
    final primary = _live['primarySlot'] ?? _current;
    Widget select(String mode, String title, bool selected, bool available) =>
        ChoiceChip(
          key: ValueKey('camera-$mode'),
          label: Text(title),
          selected: selected,
          selectedColor: ControlWorkspace.surfaceActive,
          onSelected: _canEdit && !pending && available
              ? (_) => widget.onSelect(mode)
              : null,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 2,
          children: [
            for (final d in CameraSettings.directions.keys)
              select(d, _title(d), !grid && primary == d, choices.contains(d)),
            if (_live['canGrid'] == true) select('gridOn', '四宫格', grid, true),
          ],
        ),
        if (s != null && s.sides != null) ...[
          Wrap(
            spacing: 18,
            children: [
              for (final lens in s.cameras)
                if (lens.direction == 'left' || lens.direction == 'right')
                  _sideSwitch(s, lens),
            ],
          ),
          if (primary == 'left' || primary == 'right')
            _note('如需关闭当前主画面，请先切换到其他镜头。'),
        ],
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _lens(CameraSettings s, CameraLens lens) {
    final actual = lens.negotiated;
    final active = s.streaming(lens.direction);
    final isSide =
        s.sides != null &&
        (lens.direction == 'left' || lens.direction == 'right');
    return Container(
      key: ValueKey('lens-${lens.number}'),
      margin: const EdgeInsets.only(top: 7),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: widget.robot.isDesktop
            ? Colors.white10
            : ControlWorkspace.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ControlWorkspace.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '摄像头 ${lens.number}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              DropdownButton<String>(
                key: ValueKey('direction-${lens.number}'),
                value: _directions[lens.number - 1],
                isDense: true,
                items: [
                  for (final d in CameraSettings.directions.entries)
                    DropdownMenuItem(value: d.key, child: Text('${d.value}视')),
                ],
                onChanged: _canEdit
                    ? (v) {
                        if (v != null) _assign(lens.number, v);
                      }
                    : null,
              ).withEnterHint(widget.robot.isDesktop),
              if (lens.mode == _current)
                Text(
                  '主画面',
                  style: TextStyle(
                    color: widget.robot.isDesktop
                        ? consoleAccent
                        : ControlWorkspace.accent,
                  ),
                ),
              if (isSide) _sideSwitch(s, lens),
            ],
          ),
          if (isSide && lens.mode == _current) _note('如需关闭此路，请先切换主画面。'),
          if (s.quality) ...[
            _note('目标  ${lens.target ?? "自动"}'),
            _note(
              !active
                  ? '该方向已停止推流'
                  : actual == null
                  ? widget.robot.demo
                        ? '演示不提供协商数据'
                        : '协商中，可稍后重新读取'
                  : '协商  ${actual.width} × ${actual.height} · ${actual.fps.toStringAsFixed(1)} 帧/秒 · ${actual.kbps} kbps',
            ),
            Wrap(
              spacing: 6,
              children: [
                TextButton(
                  key: ValueKey('edit-quality-${lens.number}'),
                  onPressed: !_canEdit || _dirty(s)
                      ? null
                      : () => setState(
                          () => _editing = _editing == lens.number
                              ? null
                              : lens.number,
                        ),
                  child: Text(_editing == lens.number ? '收起画质' : '设置画质'),
                ).withEnterHint(widget.robot.isDesktop),
                if (s.focus && active && (lens.target?.kbps ?? 0) > 1600)
                  TextButton(
                    onPressed: !_canEdit || _dirty(s)
                        ? null
                        : () => _request(
                            () => widget.robot.cameraFocus(s, lens.number),
                            success: '本次控制优先分配码率给摄像头 ${lens.number}',
                          ),
                    child: const Text('码率优先'),
                  ).withEnterHint(widget.robot.isDesktop),
              ],
            ),
            if (_editing == lens.number)
              _QualityEditor(
                key: ValueKey('quality-${lens.number}'),
                desktop: widget.robot.isDesktop,
                offerPreview: widget.robot.isDesktop,
                direction: lens.direction,
                initial: CameraQuality.forLens(lens.direction, lens.target),
                enabled: _canEdit && !_dirty(s),
                onSave: (target) => _request(
                  () => widget.robot.cameraQuality(s, lens.number, target),
                  success: '目标画质已确认，实际值以协商结果为准',
                ),
              ),
          ],
        ],
      ),
    );
  }

  bool _dirty(CameraSettings s) =>
      s.cameras.any((lens) => lens.direction != _directions[lens.number - 1]);
  Widget _note(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        color: widget.robot.isDesktop
            ? Colors.white70
            : ControlWorkspace.textMuted,
      ),
    ),
  );

  // Each write consumes the previous acknowledged snapshot. Never reuse a
  // stale camera number after a partial write or silently retry on reconnect.
  Future<CameraSettings> _commitTable(CameraSettings original) async {
    var next = original;
    final layout = List<String>.of(_directions);
    final edited = Map.of(_targets);
    try {
      if (_dirty(original)) {
        next = await widget.robot.cameraLayout(next, layout);
      }
      for (final change in edited.entries) {
        if (!mounted ||
            !widget.enabled ||
            widget.localRoute ||
            next.cameras.length != layout.length ||
            next.cameras.indexed.any((e) => e.$2.direction != layout[e.$1])) {
          throw const RobotException('镜头已变化，请重新读取');
        }
        next = await widget.robot.cameraQuality(next, change.key, change.value);
      }
      return next;
    } catch (_) {
      if (mounted) {
        _settings = null;
        _targets.clear();
      }
      rethrow;
    }
  }

  bool get _short => MediaQuery.sizeOf(context).height < 720;

  Widget _pick(
    String key,
    int? value,
    List<int> choices,
    String suffix,
    ValueChanged<int> choose, {
    String prefix = '',
  }) {
    return Container(
      height: _short ? 32 : 38,
      padding: const EdgeInsets.only(left: 12, right: 6),
      decoration: BoxDecoration(
        color: Colors.white10,
        border: Border.all(color: Colors.white24),
        borderRadius: BorderRadius.circular(10),
      ),
      child: MenuAnchor(
        menuChildren: [
          for (final choice in choices)
            MenuItemButton(
              onPressed: _canEdit ? () => choose(choice) : null,
              child: Text('$prefix$choice$suffix'),
            ),
        ],
        builder: (context, controller, child) => InkWell(
          key: ValueKey(key),
          onTap: !_canEdit
              ? null
              : () {
                  if (controller.isOpen) {
                    controller.close();
                  } else {
                    controller.open();
                  }
                },
          child: Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value == null ? '自动' : '$prefix$value$suffix',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: widget.robot.isPhoneConsole ? 13 : 16,
                    ),
                  ),
                ),
              ),
              const Icon(Icons.keyboard_arrow_down, size: 21),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pairTable(CameraSettings settings, List<CameraLens> pair) {
    final directions = [for (final lens in pair) _directions[lens.number - 1]];
    Widget row(String name, Widget Function(CameraLens lens) field) =>
        Container(
          padding: EdgeInsets.symmetric(vertical: _short ? 3 : 5),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Colors.white12)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: widget.robot.isPhoneConsole ? 78 : 100,
                child: Text(
                  name,
                  style: TextStyle(
                    fontSize: widget.robot.isPhoneConsole ? 13 : 17,
                  ),
                ),
              ),
              for (final lens in pair)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: field(lens),
                  ),
                ),
            ],
          ),
        );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        row(
          '参数',
          (lens) => Center(
            child: Text(
              '${CameraSettings.directions[_directions[lens.number - 1]]}摄',
              style: TextStyle(
                fontSize: widget.robot.isPhoneConsole ? 14 : 17,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        row(
          '镜头分配',
          (lens) => _pick(
            'lens-slot-${lens.number}',
            lens.number,
            [for (final l in settings.cameras) l.number],
            '',
            (number) => _assign(number, directions[pair.indexOf(lens)]),
            prefix: '摄像头 ',
          ),
        ),
        if (settings.quality)
          for (final (i, label, choices, unit) in [
            (0, '分辨率', CameraQuality.resolutionsFor, 'p'),
            (1, '帧率', CameraQuality.ratesFor, ' fps'),
            (2, '码率', CameraQuality.bitratesFor, ' kbps'),
          ])
            row(label, (lens) {
              final direction = _directions[lens.number - 1];
              final values = choices(direction);
              final q =
                  _targets[lens.number] ??
                  CameraQuality.forLens(direction, lens.target);
              final options = [q.resolution, q.fps, q.kbps];
              return _pick(
                'camera-${lens.number}-$i',
                options[i],
                values,
                unit,
                (value) => setState(() {
                  options[i] = value;
                  _message = null;
                  _targets[lens.number] = CameraQuality(
                    options[0],
                    options[1],
                    options[2],
                  );
                }),
              );
            }),
      ],
    );
  }

  Widget _desktopEditor() {
    final s = _settings;
    final lan = widget.localRoute;
    final legacy =
        !lan &&
        !widget.robot.demo &&
        _current == 'single' &&
        !_reading &&
        (s == null || !s.quality);
    final lenses = <CameraLens>[
      if (s != null)
        for (final side in CameraSettings.directions.keys)
          for (final lens in s.cameras)
            if (_directions[lens.number - 1] == side) lens,
    ];
    final pending = s != null && (_dirty(s) || _targets.isNotEmpty);
    final extendedSides = [
      if (s != null && s.focus)
        for (final lens in lenses)
          if (CameraQuality.isSide(lens.direction) &&
              s.streaming(lens.direction) &&
              (lens.target?.kbps ?? 0) > 1600)
            lens,
    ];
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_reading || _saving) const LinearProgressIndicator(minHeight: 2),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Color(0xffffaaa1))),
          if (_message != null) _note(_message!),
          if (_live['canGrid'] == true ||
              (s?.sides != null && _live['canGrid'] != false))
            _desktopViews(s, pending),
          if (lan) _note('局域网暂不支持修改摄像头参数。'),
          if (!lan && !legacy && lenses.isNotEmpty && s != null) ...[
            for (var i = 0; i < lenses.length; i += 2)
              _pairTable(s, lenses.skip(i).take(2).toList()),
            if (extendedSides.isNotEmpty && !pending) ...[
              _note('超过 1600 kbps 时可指定一路优先，本次控制有效。'),
              Wrap(
                spacing: 12,
                children: [
                  for (final lens in extendedSides)
                    TextButton(
                      key: ValueKey('focus-${lens.direction}'),
                      onPressed: !_canEdit
                          ? null
                          : () => _request(
                              () => widget.robot.cameraFocus(s, lens.number),
                              success:
                                  '已优先分配给${CameraSettings.directions[lens.direction]}摄',
                            ),
                      child: Text(
                        '${CameraSettings.directions[lens.direction]}摄优先',
                      ),
                    ),
                  TextButton(
                    key: const Key('focus-clear'),
                    onPressed: !_canEdit
                        ? null
                        : () => _request(
                            () => widget.robot.cameraFocus(s, 0),
                            success: '已取消码率优先',
                          ),
                    child: const Text('取消优先'),
                  ),
                ],
              ),
            ],
            if (pending) _note('将停车并更新上装，可能短暂中断所有终端的画面。'),
            SizedBox(height: _short ? 8 : 16),
            Center(
              child: SizedBox(
                width: 282,
                height: _short ? 40 : 47,
                child: FilledButton(
                  key: const Key('apply-camera'),
                  style: widget.robot.isPhoneConsole
                      ? phoneApplyStyle
                      : consoleApplyStyle,
                  onPressed: _canEdit && pending
                      ? () =>
                            _request(() => _commitTable(s), success: '上装已确认设置')
                      : null,
                  child: const Text('应用设置'),
                ),
              ),
            ),
          ],
          if (!lan)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (pending)
                  TextButton(
                    onPressed: _canEdit
                        ? () => setState(() {
                            _directions = [
                              for (final lens in s.cameras) lens.direction,
                            ];
                            _targets.clear();
                          })
                        : null,
                    child: const Text('撤销'),
                  ),
                IconButton(
                  tooltip: '重新读取镜头设置',
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                  onPressed: _canEdit
                      ? () => _request(widget.robot.cameraInfo)
                      : null,
                ),
              ],
            ),
          if (legacy)
            _QualityEditor(
              desktop: true,
              legacy: true,
              enabled: _canEdit,
              onSave: (target) => _request(() async {
                await widget.robot.cameraProfile(target!);
                return s;
              }, success: '上装已确认单路画质'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.robot.isDesktop) return _desktopEditor();
    if (widget.localRoute)
      return Material(
        color: ControlWorkspace.background,
        borderRadius: BorderRadius.circular(14),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _streamButtons(),
              _note('局域网模式可切换当前镜头和布局。上装镜头配置请在云端模式调整。'),
            ],
          ),
        ),
      );
    final s = _settings;
    final legacy =
        !widget.robot.demo &&
        _current == 'single' &&
        !_reading &&
        (s == null || !s.quality);
    final dirty = s != null && _dirty(s);
    return Material(
      color: ControlWorkspace.background,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: consoleTheme.copyWith(platform: Theme.of(context).platform),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _streamButtons(),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _saving
                          ? '等待设备确认…'
                          : _reading
                          ? '读取镜头设置…'
                          : '镜头设置',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: '重新读取镜头设置',
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: _canEdit
                        ? () => _request(widget.robot.cameraInfo)
                        : null,
                  ).withEnterHint(widget.robot.isDesktop),
                ],
              ),
              if (_reading || _saving)
                const LinearProgressIndicator(minHeight: 2),
              if (_error != null)
                Text(
                  _error!,
                  style: const TextStyle(color: ControlWorkspace.danger),
                ),
              if (_message != null) _note(_message!),
              if (s != null && s.cameras.isNotEmpty) ...[
                _note('更改配置可能导致画面中断，请保持设备静止。调整已占用方向会交换两个镜头。'),
                for (final lens in s.cameras) _lens(s, lens),
                if (dirty)
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton(
                        key: const Key('apply-directions'),
                        onPressed: _canEdit
                            ? () => _request(
                                () => widget.robot.cameraLayout(s, _directions),
                                success: '设备已确认镜头方向',
                              )
                            : null,
                        child: const Text('保存方向'),
                      ).withEnterHint(widget.robot.isDesktop),
                      TextButton(
                        onPressed: _canEdit
                            ? () => setState(
                                () => _directions = [
                                  for (final lens in s.cameras) lens.direction,
                                ],
                              )
                            : null,
                        child: const Text('撤销调整'),
                      ).withEnterHint(widget.robot.isDesktop),
                    ],
                  ),
                if (s.focus &&
                    s.cameras.any((lens) => (lens.target?.kbps ?? 0) > 1600))
                  TextButton(
                    onPressed: _canEdit && !dirty
                        ? () => _request(
                            () => widget.robot.cameraFocus(s, 0),
                            success: '已取消码率优先',
                          )
                        : null,
                    child: const Text('取消码率优先'),
                  ).withEnterHint(widget.robot.isDesktop),
              ],
              if (legacy) ...[
                _note('兼容旧单路摄像头。应用后可能断流，请保持设备静止。该模式无法回读协商值。'),
                _QualityEditor(
                  desktop: widget.robot.isDesktop,
                  legacy: true,
                  enabled: _canEdit && !dirty,
                  onSave: (target) => _request(() async {
                    await widget.robot.cameraProfile(target!);
                    return s;
                  }, success: '已收到单路画质设置回执'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _QualityEditor extends StatefulWidget {
  const _QualityEditor({
    super.key,
    this.initial,
    this.direction = '',
    required this.desktop,
    this.legacy = false,
    this.offerPreview = false,
    required this.enabled,
    required this.onSave,
  });
  final CameraQuality? initial;
  final String direction;
  final bool desktop, legacy, enabled, offerPreview;
  final ValueChanged<CameraQuality?> onSave;
  @override
  State<_QualityEditor> createState() => _QualityEditorState();
}

class _QualityEditorState extends State<_QualityEditor> {
  late int resolution = widget.initial?.resolution ?? 720;
  late int fps = widget.initial?.fps ?? 30;
  late int kbps = widget.initial?.kbps ?? (widget.legacy ? 0 : 1200);

  Widget _picker(
    String key,
    int value,
    List<int> choices,
    String unit,
    ValueChanged<int> change,
  ) => DropdownButton<int>(
    key: ValueKey(key),
    value: value,
    onChanged: widget.enabled
        ? (v) {
            if (v != null) setState(() => change(v));
          }
        : null,
    items: [
      for (final n in choices)
        DropdownMenuItem(value: n, child: Text(n == 0 ? '自动码率' : '$n$unit')),
    ],
  ).withEnterHint(widget.desktop);

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 10,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      _picker(
        'resolution',
        resolution,
        widget.legacy
            ? CameraQuality.singleResolutions
            : CameraQuality.resolutionsFor(widget.direction),
        'p',
        (v) {
          resolution = v;
          if (widget.legacy && resolution == 1080) fps = 30;
        },
      ),
      _picker(
        'fps',
        fps,
        widget.legacy
            ? (resolution == 1080 ? const [30] : CameraQuality.singleFrameRates)
            : CameraQuality.ratesFor(widget.direction),
        ' 帧/秒',
        (v) => fps = v,
      ),
      _picker(
        'kbps',
        kbps,
        widget.legacy
            ? CameraQuality.singleBitrates
            : CameraQuality.bitratesFor(widget.direction),
        ' kbps',
        (v) => kbps = v,
      ),
      if (widget.offerPreview)
        TextButton.icon(
          key: const Key('preview-quality'),
          onPressed: !widget.enabled
              ? null
              : () => setState(() {
                  resolution = 720;
                  fps = 10;
                  kbps = 400;
                }),
          icon: const Icon(Icons.data_saver_on_outlined, size: 17),
          label: const Text('省流预设'),
        ).withEnterHint(widget.desktop),
      FilledButton(
        key: const Key('save-quality'),
        onPressed: widget.enabled
            ? () => widget.onSave(CameraQuality(resolution, fps, kbps))
            : null,
        child: Text(widget.legacy ? '应用单路画质' : '应用画质'),
      ).withEnterHint(widget.desktop),
      if (!widget.legacy)
        TextButton(
          onPressed: widget.enabled ? () => widget.onSave(null) : null,
          child: const Text('恢复自动'),
        ).withEnterHint(widget.desktop),
      if (widget.offerPreview)
        const Text(
          '省流预设为 720p、10 帧/秒、400 kbps。点击“应用画质”后会更改板端设置，影响所有观看此镜头的终端。',
          style: TextStyle(fontSize: 12, color: ControlWorkspace.textMuted),
        ),
    ],
  );
}
