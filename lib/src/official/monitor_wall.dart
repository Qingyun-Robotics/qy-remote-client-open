import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../robot.dart';
import 'desktop_style.dart';

/// 当前账号的监看偏好。保留筛选和页码，不保留视频或凭证。
class MonitorSession {
  String search = '';
  bool onlineOnly = false;
  int? capacity;
  int page = 0;
}

/// 只读监看。由上级页面校验设备和权限后进入控制。
class MonitorWall extends StatefulWidget {
  const MonitorWall({
    super.key,
    required this.robot,
    required this.devices,
    required this.onOpen,
    required this.onSettings,
    this.onBind,
    this.onReorder,
    this.loading = false,
    this.emptyMessage = '当前账号没有设备',
    this.onInfo,
    this.onRefresh,
    this.initiallyPaused = false,
    this.onPaused,
    this.session,
    this.onPreviewChanged,
  });

  final RobotSdk robot;
  final List<RobotDevice> devices;
  final ValueChanged<RobotDevice> onOpen;
  final VoidCallback onSettings;
  final VoidCallback? onBind;
  final void Function(List<RobotDevice>, int, int)? onReorder;
  final bool loading;
  final String emptyMessage;
  final ValueChanged<RobotDevice>? onInfo;
  final VoidCallback? onRefresh;
  final bool initiallyPaused;
  final ValueChanged<bool>? onPaused;
  final MonitorSession? session;
  final ValueChanged<bool>? onPreviewChanged;

  @override
  State<MonitorWall> createState() => _MonitorWallState();
}

class _MonitorWallState extends State<MonitorWall> {
  late PageController _pages;
  bool get _desktop => widget.robot.consoleLayout;
  bool get _phone => widget.robot.isPhoneConsole;
  // The Android AAR admits at most 12 simultaneous preview views.
  List<int> get _capacities =>
      widget.robot.isDesktop ? const [1, 4, 9, 12, 16] : const [1, 4, 9, 12];
  late final _session = widget.session ?? MonitorSession();
  late final TextEditingController _search;
  late bool _searching = _session.search.isNotEmpty || _session.onlineOnly;

  List<RobotDevice> _filtered(List<RobotDevice> devices) {
    final query = _session.search.trim().toLowerCase();
    return devices
        .where(
          (device) =>
              (!_session.onlineOnly || device.boardOnline) &&
              (query.isEmpty ||
                  [
                    device.alias,
                    device.name,
                    device.sn,
                    device.remark,
                    device.dogModel ?? '',
                    device.bodyFamily ?? '',
                    device.boardModelLabel,
                    device.model,
                  ].any((value) => value.toLowerCase().contains(query))),
        )
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _search = TextEditingController(text: _session.search);
    _initialLayout();
    _page = math.min(_session.page, _pageCount - 1);
    _pages = PageController(initialPage: _page, keepPage: false);
  }

  // 首次获取设备后再决定默认格数，空墙不能覆盖已选布局。
  void _initialLayout() {
    if (!_desktop || (widget.devices.isEmpty && _session.capacity == null))
      return;
    _setCapacity(
      _session.capacity ??
          _capacities.firstWhere(
            (count) => count >= widget.devices.length,
            orElse: () => _capacities.last,
          ),
    );
  }

  void _setCapacity(int size) {
    if (!_capacities.contains(size)) size = _capacities.last;
    _columns = size == 12 ? 4 : math.sqrt(size).round();
    _rows = size ~/ _columns;
    _session.capacity = size;
  }

  void _filter(VoidCallback update) {
    final previous = _sources(widget.devices);
    setState(() {
      update();
      if (_page != 0 || !listEquals(previous, _sources(widget.devices))) {
        _repage(0);
      }
    });
  }

  int _page = 0;
  late bool _paused = widget.initiallyPaused;
  bool _switching = false;
  // PageView and GridView can replace their entire subtrees on resize.
  // Reparent only visible streams, never an off-screen subscription.
  final _videoKeys = <String, GlobalKey>{};
  int _columns = 3;
  int _rows = 3;
  int get _pageSize => _columns * _rows;
  int get _pageCount =>
      math.max(1, (_filtered(widget.devices).length / _pageSize).ceil());

  // 单台设备离线时，只释放该设备的画面，其余设备保持订阅。
  List<String> _sources(List<RobotDevice> devices) => _filtered(
    devices,
  ).skip(_page * _pageSize).take(_pageSize).map((d) => d.sn).toList();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_desktop) return;
    final size = MediaQuery.sizeOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
    final columns = size.width < 510 * scale
        ? 1
        : size.width < 740 * scale
        ? 2
        : 3;
    final rows = size.height < 360 * scale
        ? 1
        : size.height < 515 * scale
        ? 2
        : 3;
    if (columns == _columns && rows == _rows) return;
    final anchor = _page * _pageSize;
    _columns = columns;
    _rows = rows;
    if (_pages.hasClients) {
      _repage(anchor);
    } else if (widget.devices.isNotEmpty && _session.page != _page) {
      _repage(_session.page * _pageSize);
    }
  }

  @override
  void didUpdateWidget(covariant MonitorWall oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.devices.isEmpty && widget.devices.isNotEmpty) {
      _initialLayout();
      _repage(_session.page * _pageSize);
    } else if (_page >= _pageCount) {
      _repage(_page * _pageSize);
    } else if (!listEquals(
      _sources(oldWidget.devices),
      _sources(widget.devices),
    )) {
      _switching = true;
    }
  }

  void _repage(int anchor) {
    _page = math.min(anchor ~/ _pageSize, _pageCount - 1);
    _session.page = _page;
    _switching = true;
    // 重排时直接定位新网格，避免翻页动画或旧页面范围覆盖目标页。
    final previous = _pages;
    _pages = PageController(initialPage: _page, keepPage: false);
    WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
  }

  void _changePage(int page) => _pages.animateToPage(
    page,
    duration: const Duration(milliseconds: 250),
    curve: Curves.easeOut,
  );

  @override
  void dispose() {
    _search.dispose();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 保留前后两屏共同可见的桌面视频。其余旧视图卸载后再创建新增视频。
    if (_switching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _switching) setState(() => _switching = false);
      });
    }
    final devices = _filtered(widget.devices);
    if (_desktop) {
      final visible = devices
          .skip(_page * _pageSize)
          .take(_pageSize)
          .where((d) => !_paused && d.boardOnline)
          .map((d) => d.sn)
          .toSet();
      _videoKeys.removeWhere((sn, _) => !visible.contains(sn));
      if (!_switching) {
        for (final sn in visible) {
          _videoKeys.putIfAbsent(
            sn,
            () => GlobalKey(debugLabel: 'monitor-video'),
          );
        }
      }
    }
    final wall = Material(
      color: consoleBlack,
      child: Column(
        children: [
          _header(),
          if (devices.isEmpty)
            Expanded(
              child: Center(
                child: widget.loading
                    ? const CircularProgressIndicator(color: consoleAccent)
                    : Text(
                        widget.devices.isEmpty
                            ? widget.emptyMessage
                            : '没有匹配的设备',
                        style: TextStyle(
                          color: _desktop
                              ? Colors.white70
                              : const Color(0xffb6b6bb),
                        ),
                      ),
              ),
            )
          else ...[
            Expanded(
              child: ScrollConfiguration(
                key: ObjectKey(_pages),
                behavior: const MaterialScrollBehavior().copyWith(
                  dragDevices: {
                    PointerDeviceKind.mouse,
                    PointerDeviceKind.touch,
                    PointerDeviceKind.trackpad,
                  },
                ),
                child: PageView.builder(
                  key: const Key('monitor-pages'),
                  controller: _pages,
                  scrollDirection: Axis.vertical,
                  itemCount: _pageCount,
                  onPageChanged: (value) {
                    if (value == _page) return;
                    setState(() {
                      _page = value;
                      _session.page = value;
                      _switching = true;
                    });
                  },
                  itemBuilder: (context, page) => Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final tileHeight =
                            (constraints.maxHeight - 8 * (_rows - 1)) / _rows;
                        return GridView.builder(
                          primary: false,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: EdgeInsets.zero,
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: _columns,
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 8,
                                mainAxisExtent: math.max(1, tileHeight),
                              ),
                          itemCount: _pageSize,
                          itemBuilder: (context, offset) {
                            final index = page * _pageSize + offset;
                            if (index >= devices.length) {
                              return _EmptyTile(desktop: _desktop);
                            }
                            final device = devices[index];
                            final available = device.boardOnline;
                            final tile = _MonitorTile(
                              key: ValueKey('monitor-${device.sn}'),
                              device: device,
                              desktop: _desktop,
                              phone: _phone,
                              local:
                                  !widget.robot.isDesktop || widget.robot.demo
                                  ? null
                                  : widget.robot.usesLan(device.sn),
                              backup: widget.robot.onBackupCloud(device.sn),
                              paused: _paused,
                              video:
                                  page == _page &&
                                      (_desktop
                                          ? _videoKeys.containsKey(device.sn)
                                          : !_switching) &&
                                      !_paused &&
                                      available
                                  ? RobotVideo(
                                      key: _desktop
                                          ? _videoKeys[device.sn]
                                          : null,
                                      robot: widget.robot,
                                      sn: device.sn,
                                      control: false,
                                      wallPreview: _desktop && _pageSize > 1,
                                    )
                                  : null,
                              onOpen:
                                  (device.canTakeControl ||
                                          (widget.robot.isDesktop &&
                                              device.upperOnly) ||
                                          (widget.robot.isDesktop &&
                                              !widget.robot.demo &&
                                              device.enabled &&
                                              device.model == 'D1')) &&
                                      page == _page
                                  ? () => widget.onOpen(device)
                                  : null,
                              onInfo: widget.onInfo == null
                                  ? null
                                  : () => widget.onInfo!(device),
                            );
                            return _sortable(tile, devices, index);
                          },
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: _desktop
                  ? (MediaQuery.sizeOf(context).height > 740 ? 78 : 54)
                  : 42,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (_desktop) ...[
                      const SizedBox(width: 20),
                      _layouts(),
                      const SizedBox(width: 16),
                      if (widget.onPreviewChanged != null) ...[
                        Tooltip(
                          message: widget.robot.preferRearPreview
                              ? '切回前摄'
                              : '切换到后摄',
                          child: FilledButton(
                            key: const Key('monitor-rear'),
                            style: FilledButton.styleFrom(
                              backgroundColor: widget.robot.preferRearPreview
                                  ? consoleTeal
                                  : consoleSurface,
                              textStyle: consoleTheme.textTheme.labelLarge!
                                  .copyWith(fontSize: _phone ? 12 : 15),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () => widget.onPreviewChanged!(
                              !widget.robot.preferRearPreview,
                            ),
                            child: Text(
                              widget.robot.preferRearPreview ? '后摄' : '前摄',
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                      ],
                    ],
                    if (!_desktop)
                      Flexible(
                        child: Text(
                          _paused ? '已暂停视频订阅' : '默认静音 · 点击画面进入控制',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xffb6b6bb),
                            fontSize: 12,
                          ),
                        ),
                      ),
                    const SizedBox(width: 12),
                    _pageButton(devices, -1),
                    Text(
                      '${_page + 1} / $_pageCount',
                      style: TextStyle(
                        color: _desktop
                            ? Colors.white
                            : const Color(0xfff5f5f6),
                      ),
                    ),
                    _pageButton(devices, 1),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
    return _desktop ? Theme(data: consoleTheme, child: wall) : wall;
  }

  Widget _layouts() {
    return SegmentedButton<int>(
      showSelectedIcon: false,
      selected: {_pageSize},
      style: SegmentedButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: consoleSurface,
        selectedForegroundColor: Colors.white,
        selectedBackgroundColor: consoleTeal,
        side: const BorderSide(color: Colors.white24),
        textStyle: consoleTheme.textTheme.labelLarge!.copyWith(
          fontWeight: FontWeight.w600,
          fontSize: _phone ? 12 : 15,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.symmetric(horizontal: _phone ? 12 : 18),
      ),
      segments: [
        for (final count in _capacities)
          ButtonSegment(value: count, label: Text('$count 格')),
      ],
      onSelectionChanged: (selected) {
        if (selected.single == _pageSize) return;
        final anchor = _page * _pageSize;
        setState(() {
          _setCapacity(selected.single);
          _repage(anchor);
        });
      },
    );
  }

  Widget _pageButton(List<RobotDevice> devices, int step) {
    final target = _page + step;
    final enabled = target >= 0 && target < _pageCount;
    final button = IconButton(
      tooltip: step < 0 ? '上一屏' : '下一屏',
      onPressed: enabled ? () => _changePage(target) : null,
      icon: Icon(
        step < 0 ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
      ),
      color: _desktop ? Colors.white : const Color(0xfff5f5f6),
      disabledColor: _desktop ? Colors.white38 : const Color(0x66ffffff),
    );
    final reorder = widget.onReorder;
    if (!enabled || reorder == null) return button;
    // 拖到翻页箭头时移动到相邻页最近的格子，单格布局也可以排序。
    return DragTarget<String>(
      onAcceptWithDetails: (drag) {
        final from = devices.indexWhere((d) => d.sn == drag.data);
        if (from < 0 || from ~/ _pageSize != _page) return;
        reorder(
          devices,
          from,
          step < 0 ? _page * _pageSize - 1 : target * _pageSize,
        );
        _changePage(target);
      },
      builder: (context, candidates, _) => DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: candidates.isEmpty ? null : consoleTeal,
        ),
        child: button,
      ),
    );
  }

  Widget _sortable(Widget tile, List<RobotDevice> devices, int index) {
    final reorder = widget.onReorder;
    if (reorder == null || devices.length < 2) return tile;
    final device = devices[index];
    return DragTarget<String>(
      key: ValueKey(device.sn),
      onWillAcceptWithDetails: (drag) => drag.data != device.sn,
      onAcceptWithDetails: (drag) {
        final from = devices.indexWhere((d) => d.sn == drag.data);
        if (from >= 0) reorder(devices, from, index);
      },
      builder: (context, candidates, _) => LongPressDraggable<String>(
        data: device.sn,
        maxSimultaneousDrags: 1,
        hapticFeedbackOnStart: false,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        // 拖动时只显示设备名，避免额外创建视频订阅。
        feedback: Material(
          color: consoleTeal,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 240),
            padding: const EdgeInsets.all(12),
            child: Text(
              device.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: candidates.isEmpty
                ? null
                : Border.all(color: consoleAccent, width: 3),
            borderRadius: BorderRadius.circular(14),
          ),
          child: tile,
        ),
      ),
    );
  }

  Widget _filters() => Row(
    children: [
      Expanded(
        child: TextField(
          key: const Key('monitor-search'),
          style: _phone ? const TextStyle(fontSize: 13) : null,
          controller: _search,
          onChanged: (query) => _filter(() => _session.search = query),
          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xff303033),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            isDense: true,
            prefixIcon: const Icon(Icons.search, size: 20),
            hintText: '名称、备注或 SN',
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: '清空搜索',
                    onPressed: () => _filter(() {
                      _search.clear();
                      _session.search = '';
                    }),
                    icon: const Icon(Icons.close, size: 18),
                  ),
          ),
        ),
      ),
      const SizedBox(width: 12),
      FilterChip(
        selected: _session.onlineOnly,
        onSelected: (value) => _filter(() => _session.onlineOnly = value),
        labelStyle: _phone ? const TextStyle(fontSize: 12) : null,
        label: const Text('仅在线'),
      ),
    ],
  );

  Widget _header() {
    final width =
        MediaQuery.sizeOf(context).width /
        math.max(1.0, MediaQuery.textScalerOf(context).scale(14) / 14);
    final compact = width < 650;
    final inlineFilters = _desktop && width >= (_phone ? 650 : 860);
    final collapsible = !_desktop || width < 500;
    final online = widget.devices.where((d) => d.boardOnline).length;
    final accent = _desktop ? Colors.white : const Color(0xff04dec1);
    Widget action(
      String label,
      IconData icon,
      VoidCallback onTap, {
      bool showLabel = false,
    }) {
      if (!showLabel) {
        return IconButton(
          tooltip: label,
          color: accent,
          onPressed: onTap,
          icon: Icon(icon, size: _phone ? 20 : 23),
        );
      }
      return TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          textStyle: _phone ? const TextStyle(fontSize: 12) : null,
        ),
        onPressed: onTap,
        icon: Icon(icon, size: _phone ? 17 : 20),
        label: Text(label),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: consoleHeader,
        border: Border(
          bottom: BorderSide(
            color: _desktop ? Colors.white10 : const Color(0xff414144),
          ),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: _phone
              ? 10
              : compact
              ? 8
              : 24,
          vertical: _phone
              ? 3
              : _desktop && width >= 1280
              ? 14
              : 6,
        ),
        child: Column(
          children: [
            Row(
              children: [
                if (!compact) ...[
                  Icon(
                    Icons.grid_view_rounded,
                    color: accent,
                    size: _phone ? 18 : 23,
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '设备监控',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _desktop
                            ? Colors.white
                            : const Color(0xfff5f5f6),
                        fontWeight: FontWeight.w700,
                        fontSize: _phone
                            ? 16
                            : compact
                            ? 18
                            : _desktop && width > 1250
                            ? 26
                            : 22,
                      ),
                    ),
                  ),
                ),
                if (inlineFilters) ...[
                  if (width >= 1120) ...[
                    const Icon(Icons.circle, color: consoleAccent, size: 12),
                    const SizedBox(width: 8),
                    Text(
                      '上装在线 $online / ${widget.devices.length}',
                      style: TextStyle(
                        color: accent,
                        fontSize: _phone ? 13 : 16,
                      ),
                    ),
                    const SizedBox(width: 18),
                  ],
                  SizedBox(
                    width: math.min(width * .39, 440.0),
                    child: _filters(),
                  ),
                  const SizedBox(width: 12),
                ],
                if (collapsible)
                  action(
                    _searching ? '关闭搜索' : '搜索设备',
                    _searching ? Icons.close : Icons.search,
                    () {
                      _filter(() {
                        _searching = !_searching;
                        if (!_searching) {
                          _search.clear();
                          _session.search = '';
                          _session.onlineOnly = false;
                        }
                      });
                    },
                  ),
                if (widget.onRefresh case final refresh?)
                  action('刷新设备', Icons.refresh, refresh),
                if (widget.devices.isNotEmpty)
                  action(
                    _paused ? '恢复监看' : '暂停监看',
                    _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                    () {
                      setState(() => _paused = !_paused);
                      widget.onPaused?.call(_paused);
                    },
                    showLabel: width >= 500,
                  ),
                if (widget.onBind case final bind?)
                  action(
                    '绑定设备',
                    Icons.add_circle_outline,
                    bind,
                    showLabel: width >= 1120,
                  ),
                action(
                  '设置',
                  Icons.settings_outlined,
                  widget.onSettings,
                  showLabel: width >= 740,
                ),
              ],
            ),
            if (!inlineFilters && (!collapsible || _searching)) _filters(),
          ],
        ),
      ),
    );
  }
}

class _MonitorTile extends StatelessWidget {
  const _MonitorTile({
    super.key,
    required this.device,
    required this.desktop,
    required this.phone,
    required this.video,
    required this.local,
    required this.backup,
    required this.paused,
    required this.onOpen,
    required this.onInfo,
  });

  final RobotDevice device;
  final bool desktop, phone;
  final RobotVideo? video;
  final bool? local;
  final bool backup;
  final bool paused;
  final VoidCallback? onOpen;
  final VoidCallback? onInfo;

  @override
  Widget build(BuildContext context) {
    final route = local == true
        ? '局域网'
        : backup
        ? '自动回云'
        : '云端';
    final online = device.boardOnline;
    final name = device.displayName;
    final status = !device.enabled
        ? device.boardStatus
        : !device.online && local == true
        ? '局域网连接失败'
        : !device.online
        ? null
        : paused
        ? '监看已暂停'
        : '等待连接';
    return Material(
      color: consoleSurface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(desktop ? 15 : 12),
        side: BorderSide(
          color: desktop
              ? online
                    ? consoleAccent
                    : Colors.white24
              : const Color(0xff414144),
          width: desktop && online ? 1.6 : 1,
        ),
      ),
      child: InkWell(
        key: ValueKey('control-${device.sn}'),
        onTap: onOpen,
        child: LayoutBuilder(
          builder: (context, box) {
            final compact = box.maxWidth < 240;
            final inset = compact ? 6.0 : 8.0;
            final preview = Stack(
              fit: StackFit.expand,
              children: [
                if (video != null)
                  IgnorePointer(child: video)
                else
                  Padding(
                    padding: EdgeInsets.only(top: device.enabled ? 28 : 0),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            online
                                ? Icons.videocam_outlined
                                : Icons.videocam_off_outlined,
                            color: desktop
                                ? Colors.white60
                                : const Color(0xffaaaab0),
                            size: desktop && box.maxHeight >= 124 ? 40 : 24,
                          ),
                          if (status != null) ...[
                            const SizedBox(height: 6),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Text(
                                status,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: desktop
                                      ? Colors.white70
                                      : const Color(0xffb6b6bb),
                                  fontSize: phone
                                      ? 13
                                      : desktop
                                      ? 17
                                      : 12,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                if (device.enabled)
                  Positioned(
                    top: inset,
                    left: inset,
                    right: inset,
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xb3000000),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: _BoardAndDog(
                          device: device,
                          demo: video?.robot.demo == true,
                          wide: desktop && box.maxWidth > 460,
                          phone: phone,
                          compact: compact,
                        ),
                      ),
                    ),
                  ),
              ],
            );
            final title = Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: phone
                    ? 13
                    : desktop && box.maxWidth > 450
                    ? 17
                    : null,
                color: desktop ? Colors.white : const Color(0xfff5f5f6),
                fontWeight: FontWeight.w700,
              ),
            );
            final settings = onInfo == null
                ? const SizedBox.shrink()
                : IconButton(
                    key: ValueKey('monitor-info-${device.sn}'),
                    onPressed: onInfo,
                    tooltip: '设备信息',
                    icon: Icon(
                      Icons.more_horiz,
                      size: desktop ? 23 : 19,
                      color: desktop ? Colors.white : const Color(0xffb6b6bb),
                    ),
                  );
            if (desktop) {
              return Column(
                children: [
                  Expanded(child: preview),
                  SizedBox(
                    height: math.min(
                      box.maxWidth > 450 ? 46.0 : 34.0,
                      box.maxHeight * .35,
                    ),
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        color: consoleSurface,
                        border: Border(top: BorderSide(color: Colors.white10)),
                      ),
                      child: Row(
                        children: [
                          const SizedBox(width: 10),
                          Expanded(
                            child: Tooltip(
                              message: [
                                device.displayName,
                                device.sn,
                                if (device.remark.trim().isNotEmpty)
                                  device.remark,
                              ].join(' · '),
                              child: title,
                            ),
                          ),
                          if (box.maxWidth >= 500 && name != device.sn)
                            Text(
                              device.sn,
                              style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 12,
                              ),
                            ),
                          const SizedBox(width: 8),
                          // Live video carries its own measured route. The saved
                          // network preference can differ while P2P is active.
                          if (video != null && backup) ...[
                            const Tooltip(
                              message: '连接方式 · 自动回云',
                              child: Icon(
                                Icons.info_outline,
                                size: 16,
                                color: Colors.white70,
                              ),
                            ),
                            const SizedBox(width: 10),
                          ] else if (video == null && local != null) ...[
                            Tooltip(
                              message: '连接方式 · $route',
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    local == true
                                        ? Icons.lan_outlined
                                        : Icons.cloud_outlined,
                                    key: ValueKey('monitor-route-${device.sn}'),
                                    size: 16,
                                    color: local == true
                                        ? consoleAccent
                                        : Colors.white70,
                                  ),
                                  if (box.maxWidth >= 250) ...[
                                    const SizedBox(width: 5),
                                    Text(
                                      route,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: local == true
                                            ? consoleAccent
                                            : Colors.white70,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          if (box.maxWidth >= 205)
                            const Icon(
                              Icons.volume_off_outlined,
                              size: 19,
                              color: Colors.white70,
                            ),
                          settings,
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }
            if (box.maxWidth >= 340 && box.maxHeight >= 94) {
              return Row(
                children: [
                  Expanded(flex: 6, child: SizedBox.expand(child: preview)),
                  Expanded(
                    flex: 4,
                    child: ColoredBox(
                      color: const Color(0xff212124),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(child: title),
                            Flexible(
                              child: Text(
                                device.sn,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xffb6b6bb),
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            settings,
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }
            return Column(
              children: [
                Expanded(child: preview),
                Container(
                  color: const Color(0xff212124),
                  constraints: BoxConstraints(
                    minHeight: math.min(48.0, box.maxHeight * 0.5),
                    maxHeight: math.max(0, box.maxHeight * 0.5),
                  ),
                  padding: const EdgeInsets.only(left: 10),
                  child: Row(
                    children: [
                      Expanded(child: title),
                      const Icon(
                        Icons.volume_off_outlined,
                        size: 15,
                        color: Color(0xffb6b6bb),
                      ),
                      settings,
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _EmptyTile extends StatelessWidget {
  const _EmptyTile({required this.desktop});
  final bool desktop;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: consoleSurface,
      border: Border.all(
        color: desktop ? Colors.white12 : const Color(0xff414144),
      ),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Center(
      child: Icon(
        Icons.videocam_outlined,
        color: desktop ? Colors.white24 : const Color(0xff525254),
      ),
    ),
  );
}

/// The board owns the video session. Losing the body only changes this label.
class _BoardAndDog extends StatelessWidget {
  const _BoardAndDog({
    required this.device,
    required this.demo,
    required this.wide,
    required this.phone,
    required this.compact,
  });
  final RobotDevice device;
  final bool demo, wide, phone, compact;

  @override
  Widget build(BuildContext context) {
    final chassis = device.chassis;
    final board = demo ? '演示 · ${device.boardStatus}' : device.boardStatus;
    final reading = device.x1Reading;
    final body = switch (device.bodyOnline) {
      false => '设备离线',
      true when device.dogModel == null => '设备在线',
      true => device.dogSummary,
    };
    final shortBody =
        compact && device.bodyOnline && chassis?.monitorOnly != true;
    final percent = reading?.power ?? device.batteryPercent;
    final battery = percent == null ? '—' : '$percent%';
    final bodyColor = device.bodyOnline
        ? consoleAccent
        : device.boardOnline
        ? const Color(0xffffcf82)
        : Colors.white70;
    final waiting =
        device.boardOnline &&
        chassis != null &&
        chassis.isGo2 &&
        chassis.state == 'waiting';
    return Tooltip(
      message: waiting
          ? '$board · 宇树 Go2 · ${chassis.stateLabel}'
          : '$board · $body',
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: compact ? board : '● $board',
                style: TextStyle(
                  color: device.boardOnline ? consoleAccent : Colors.white70,
                ),
              ),
              TextSpan(
                text: '  ${device.boardCpuTemperatureText}',
                style: TextStyle(
                  color: device.boardOnline ? Colors.white : Colors.white70,
                ),
              ),
              TextSpan(
                text: compact ? ' | ' : '   |   ',
                style: const TextStyle(color: Colors.white54),
              ),
              TextSpan(
                text: shortBody ? '设备在线' : body,
                style: TextStyle(color: bodyColor),
              ),
              TextSpan(
                text: '  $battery',
                style: TextStyle(
                  color: percent == null ? bodyColor : Colors.white,
                ),
              ),
            ],
          ),
          key: ValueKey('monitor-status-${device.sn}'),
          style: TextStyle(
            fontSize: compact
                ? 11
                : wide
                ? (phone ? 13 : 14)
                : 12,
            height: 1.3,
            fontWeight: FontWeight.w600,
          ),
          maxLines: 1,
          softWrap: false,
        ),
      ),
    );
  }
}
