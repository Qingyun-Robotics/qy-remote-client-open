part of 'functions_view.dart';

const _caption = TextStyle(color: _muted, fontSize: 16);
const _heading = TextStyle(
  fontWeight: FontWeight.w600,
  fontSize: 25,
  color: _ink,
);

Widget _toolbarAction(
  String label,
  IconData icon,
  VoidCallback? action, {
  bool trailing = false,
}) => Padding(
  padding: const EdgeInsets.only(right: 14),
  child: FilledButton.icon(
    style: FilledButton.styleFrom(
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      textStyle: consoleTheme.textTheme.labelLarge!.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
    ),
    iconAlignment: trailing ? IconAlignment.end : IconAlignment.start,
    onPressed: action,
    icon: Icon(icon, size: 20),
    label: Text(label),
  ),
);

Widget _notice(String message, {bool success = false}) {
  final color = success ? _accent : const Color(0xffffac36);
  return Container(
    margin: const EdgeInsets.only(top: 14),
    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withValues(alpha: .45)),
      color: color.withValues(alpha: .11),
    ),
    child: Row(
      children: [
        Icon(
          success ? Icons.check_circle_outline : Icons.warning_amber_rounded,
          color: color,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(color: _ink, fontSize: 15),
          ),
        ),
      ],
    ),
  );
}

Widget _badge(String label) => Container(
  decoration: BoxDecoration(
    color: const Color(0xff303033),
    border: Border.all(color: const Color(0xff515154)),
    borderRadius: BorderRadius.circular(10),
  ),
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
  child: Text(
    label,
    style: const TextStyle(fontSize: 14, color: _ink),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  ),
);
Widget _sectionHeader(
  String title,
  IconData icon, {
  String? badge,
  Widget? trailing,
}) => Row(
  children: [
    Icon(icon, color: _accent, size: 34),
    const SizedBox(width: 12),
    Expanded(
      child: Wrap(
        spacing: 12,
        runSpacing: 5,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(title, style: _heading),
          if (badge != null) _badge(badge),
        ],
      ),
    ),
    ?trailing,
  ],
);

Widget _info(
  String name,
  String value, {
  bool dot = false,
  bool alignEnd = false,
  Widget? action,
  bool divider = true,
  double verticalPadding = 13,
}) => Column(
  mainAxisSize: MainAxisSize.min,
  children: [
    Padding(
      padding: EdgeInsets.symmetric(vertical: verticalPadding),
      child: Row(
        children: [
          Expanded(
            flex: alignEnd ? 4 : 46,
            child: Text(name, style: _caption),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: alignEnd ? 7 : 54,
            child: Row(
              mainAxisAlignment: alignEnd
                  ? MainAxisAlignment.end
                  : MainAxisAlignment.start,
              children: [
                if (dot) ...[
                  const Icon(Icons.circle, color: _accent, size: 10),
                  const SizedBox(width: 9),
                ],
                Flexible(
                  fit: action == null ? FlexFit.loose : FlexFit.tight,
                  child: Text(
                    value,
                    textAlign: alignEnd ? TextAlign.end : TextAlign.start,
                    style: const TextStyle(fontSize: 16, color: _ink),
                  ),
                ),
                if (action != null) ...[const SizedBox(width: 4), action],
              ],
            ),
          ),
        ],
      ),
    ),
    if (divider) const Divider(height: 1),
  ],
);

Widget _twoColumns(
  Widget left,
  Widget right, {
  required bool split,
  int leftFlex = 1,
  int rightFlex = 1,
}) => split
    ? IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: leftFlex, child: left),
            const SizedBox(width: 16),
            Expanded(flex: rightFlex, child: right),
          ],
        ),
      )
    : Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [left, const SizedBox(height: 14), right],
      );

Widget _content(
  BuildContext context,
  String key,
  Widget Function(double width, bool split, bool compact) builder,
) => LayoutBuilder(
  builder: (context, box) {
    final compact = box.maxWidth < 1000 || box.maxHeight < 550;
    final inset = compact
        ? 14.0
        : box.maxWidth < 1180
        ? 26.0
        : 40.0;
    final width = (box.maxWidth - 2 * inset).clamp(0.0, 1350.0).toDouble();
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return SingleChildScrollView(
      key: ValueKey(key),
      padding: EdgeInsets.symmetric(
        horizontal: inset,
        vertical: compact ? 14 : 30,
      ),
      child: Center(
        child: SizedBox(
          width: width,
          child: builder(width, width >= 760 * scale.clamp(1, 1.55), compact),
        ),
      ),
    );
  },
);

extension _Dashboard on _DeviceSettingsPageState {
  Widget? _bodyModelAction(RobotDevice d) {
    final id = d.chassis?.bodyIdentity;
    if (id == null ||
        id.confirmed ||
        !d.bodyOnline ||
        !owner._bodyProductsReady)
      return null;
    return PopupMenuButton<String>(
      key: const Key('body-model-choice'),
      tooltip: '指定机身型号',
      enabled: !_busy,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 180),
      icon: const Icon(Icons.expand_more_rounded, size: 22),
      initialValue: id.manual ? id.product?.name : 'auto',
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'auto', child: Text('自动识别')),
        for (final product in BodyProduct.values)
          PopupMenuItem(value: product.name, child: Text(product.label)),
      ],
      onSelected: (value) async {
        // A different dog can be attached while the menu is open.
        final current = widget.device;
        if (!mounted ||
            _hidden ||
            current == null ||
            !current.bodyOnline ||
            current.chassis?.bodyIdentity?.key != id.key)
          return;
        final product = BodyProduct.values
            .where((p) => p.name == value)
            .firstOrNull;
        try {
          await owner._saveProduct(id.key, product);
          if (mounted)
            owner._notify(product == null ? '已恢复自动识别' : '本机已记住该机身型号');
        } catch (e) {
          _failure(e);
        }
      },
    );
  }

  Widget _dashboard(
    BuildContext context,
    RobotDevice d,
  ) => _content(context, 'device', (width, split, compact) {
    final padding = EdgeInsets.all(compact ? 16 : 24);
    final viewport = MediaQuery.sizeOf(context);
    final short = viewport.height < 550 && viewport.width > viewport.height;
    final height = split
        ? (width * .464).clamp(346.0, 568.0).toDouble()
        : (width * .9).clamp(302.0, 462.0).toDouble();
    final serialStyle = width < 400
        ? _caption.copyWith(fontSize: 13)
        : _caption;
    final serial = Row(
      children: [
        Text('SN  ', style: serialStyle),
        Flexible(child: SelectableText(d.sn, style: serialStyle)),
        IconButton(
          tooltip: '复制序列号',
          icon: const Icon(Icons.copy_rounded, size: 18, color: _muted),
          onPressed: () async {
            try {
              await Clipboard.setData(ClipboardData(text: d.sn));
              if (mounted) owner._notify('已复制序列号');
            } catch (_) {
              if (mounted) owner._notify('复制失败，请手动选中序列号');
            }
          },
        ),
      ],
    );
    const photo = ClipRRect(
      borderRadius: BorderRadius.all(Radius.circular(10)),
      child: ProductPhoto.module(key: Key('device-module')),
    );
    final identity = ConsolePanel(
      padding: padding,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: short ? 0 : height),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          _deviceName(d),
                          style: TextStyle(
                            fontSize: compact ? 25 : 38,
                            height: 1.18,
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        key: const Key('edit-device-name'),
                        tooltip: '修改设备名称',
                        onPressed:
                            _busy ||
                                !d.canRename ||
                                robot.lanOnly ||
                                robot.cloudExpired
                            ? null
                            : () => _switch(_Section.rename),
                        icon: const Icon(Icons.edit_outlined, size: 20),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                _Presence(device: d),
              ],
            ),
            serial,
            if (short)
              // Leave the app bar, name and serial above the entire photo.
              SizedBox(
                height: (viewport.height - 188).clamp(120.0, 320.0),
                child: photo,
              )
            else
              // Keep the intrinsic height of the two-column row independent
              // of the original image resolution.
              const Expanded(
                child: Stack(children: [Positioned.fill(child: photo)]),
              ),
            SizedBox(height: compact ? 12 : 18),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('备注', style: _caption),
                const SizedBox(width: 20),
                Expanded(
                  child: Text(
                    d.remark.trim().isEmpty ? '暂无' : d.remark.trim(),
                    style: const TextStyle(fontSize: 16),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    final chassis = d.chassis;
    final showAddresses = _showAddresses(d);
    final noIp = _loadingAddresses ? '读取中…' : '—';
    final extras = <String, String>{
      if (showAddresses) ...{
        'Wi-Fi IP': _addresses?.wifi ?? noIp,
        _addresses?.generation == '4G' ? '4G IP' : '5G IP':
            _addresses?.cellular ?? noIp,
        if (_addresses?.wired.isNotEmpty == true)
          for (final e in _addresses!.wired.entries)
            '有线 IP · ${e.key}': e.value.isEmpty ? '—' : e.value.join('\n')
        else
          '有线 IP': noIp,
      },
      if (d.dogConnected && chassis != null && chassis.hardwareSn.isNotEmpty)
        '机身编号': chassis.hardwareSn,
      if (d.capabilities['cameras'] case final int count) '摄像头': '$count 路',
      if (d.capabilities['firmware'] case final String fw) '固件版本': fw,
    };
    Widget deviceRow(
      String label,
      String value, {
      bool dot = false,
      Widget? action,
    }) => _info(
      label,
      value,
      dot: dot,
      action: action,
      verticalPadding: split && extras.length >= 3 ? 6 : 13,
    );

    final info = ConsolePanel(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Text('设备信息', style: _heading)),
              if (showAddresses &&
                  d.boardOnline &&
                  !robot.lanOnly &&
                  !robot.cloudExpired)
                IconButton(
                  tooltip: '刷新上装 IP',
                  constraints: const BoxConstraints.tightFor(
                    width: 36,
                    height: 36,
                  ),
                  padding: EdgeInsets.zero,
                  onPressed: _loadingAddresses ? null : _readAddresses,
                  icon: const Icon(Icons.refresh_rounded, size: 21),
                ),
            ],
          ),
          const SizedBox(height: 6),
          deviceRow('上装型号', d.boardModelLabel),
          deviceRow('机器狗型号', d.dogModel ?? '未识别', action: _bodyModelAction(d)),
          deviceRow('机身连接', d.dogStatus, dot: d.dogConnected),
          if (d.lastDogModel case final model?) deviceRow('上次识别', model),
          if (d.upperOnly && robot.isDesktop)
            deviceRow('当前操作', '可测试上装')
          else if (!d.canTakeControl && !d.canManageGo2)
            deviceRow('当前操作', d.boardOnline ? '仅查看和监看' : '不可用'),
          if (d.boardBoundGo2 || d.canManageGo2)
            deviceRow(
              '关联信息',
              d.boardBoundGo2
                  ? '已保存在上装'
                  : _link == null
                  ? '暂未获取'
                  : !_link!.linked
                  ? '未关联'
                  : chassis != null && _link!.matches(chassis)
                  ? '已关联'
                  : '机身编号不符',
              action: d.canManageGo2
                  ? TextButton.icon(
                      key: const Key('go2-authorize'),
                      onPressed: _busy ? null : () => _readGo2(authorize: true),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: const Size(40, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      iconAlignment: IconAlignment.end,
                      icon: const Icon(Icons.chevron_right, size: 18),
                      label: const Text('配置'),
                    )
                  : null,
            ),
          for (final entry in extras.entries) deviceRow(entry.key, entry.value),
        ],
      ),
    );
    final right = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _metrics(d, split ? (width - 16) * .45 : width),
        const SizedBox(height: 16),
        if (split) Expanded(child: info) else info,
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _twoColumns(
          short
              ? Align(alignment: Alignment.topCenter, child: identity)
              : split
              ? identity
              : SizedBox(height: height, child: identity),
          right,
          split: split,
          leftFlex: 55,
          rightFlex: 45,
        ),
        const SizedBox(height: 18),
        if (d.canUpgradeBoard ||
            robot.appUpdater != null ||
            d.canProvisionWifi ||
            _canUnbind(d))
          _maintenance(context, d, compact)
        else
          const Text('此型号仅支持查看资料和只读监看。'),
        if (_submitting) const LinearProgressIndicator(),
        if (_error != null) _notice(_error!),
      ],
    );
  });

  Widget _metrics(RobotDevice d, double width) {
    final reading = d.x1Reading;
    final power = reading != null ? reading.power : d.batteryPercent;
    final tiny = width < 410;
    final small = width < 490;
    final pad = tiny
        ? 8.0
        : small
        ? 12.0
        : 17.0;
    Widget metric(
      IconData icon,
      String name,
      String text, {
      bool battery = false,
    }) => Expanded(
      child: ConsolePanel(
        padding: EdgeInsets.symmetric(
          horizontal: pad,
          vertical: small ? 15 : 21,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                children: [
                  Icon(icon, size: tiny ? 18 : 24, color: _accent),
                  SizedBox(width: tiny ? 4 : 8),
                  Text(
                    name,
                    style: TextStyle(fontSize: small ? 14 : 16, color: _ink),
                  ),
                ],
              ),
            ),
            SizedBox(height: small ? 7 : 13),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                text,
                style: TextStyle(
                  color: text == '—' ? null : Colors.white,
                  fontSize: tiny
                      ? 26
                      : small
                      ? 32
                      : 38,
                  fontWeight: FontWeight.bold,
                  height: 1.14,
                  letterSpacing: -.7,
                ),
              ),
            ),
            if (battery) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: (power ?? 0) / 100,
                minHeight: small ? 7 : 12,
                borderRadius: BorderRadius.circular(10),
                color: power != null && power < 20
                    ? Colors.orangeAccent
                    : _accent,
              ),
            ],
          ],
        ),
      ),
    );
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          metric(
            Icons.battery_4_bar_rounded,
            '机身电量',
            power == null ? '—' : '$power%',
            battery: true,
          ),
          SizedBox(width: tiny ? 6 : 10),
          metric(Icons.memory_outlined, '上装 CPU 温度', d.boardCpuTemperatureText),
          if (d.chassis?.isX1 != true) ...[
            SizedBox(width: tiny ? 6 : 10),
            metric(Icons.thermostat_outlined, '机身温度', d.bodyTemperatureText),
          ],
        ],
      ),
    );
  }

  Widget _maintenance(BuildContext context, RobotDevice d, bool compact) {
    Widget action(IconData icon, String label, VoidCallback? onPressed) =>
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            padding: EdgeInsets.symmetric(
              horizontal: compact
                  ? 12
                  : MediaQuery.sizeOf(context).width >= 1180
                  ? 28
                  : 20,
            ),
            textStyle: consoleTheme.textTheme.labelLarge!.copyWith(
              fontSize: compact ? 14 : 17,
            ),
          ),
          onPressed: onPressed,
          icon: Icon(icon, size: 22),
          label: Text(label),
        );
    return ConsolePanel(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 14 : 24,
        vertical: 16,
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 14,
        runSpacing: 12,
        children: [
          const Text('设备维护', style: _heading),
          Wrap(
            spacing: 14,
            runSpacing: 8,
            children: [
              if (d.canUpgradeBoard || robot.appUpdater != null)
                action(
                  Icons.system_update_alt_rounded,
                  'OTA 升级',
                  _busy ? null : () => _switch(_Section.ota),
                ),
              if (d.supportsMaintenance)
                action(
                  Icons.upload_file_outlined,
                  '上传音频',
                  _busy || !d.enabled ? null : () => _upload(d),
                ),
              if (d.canProvisionWifi || d.supportsMaintenance)
                action(
                  Icons.bluetooth_rounded,
                  '蓝牙配网',
                  d.canProvisionWifi &&
                          robot.wifiSetupEnabled &&
                          !_busy &&
                          d.capabilities['occupied'] != true
                      ? () => owner._provision(context, d)
                      : null,
                ),
              if (_canUnbind(d))
                action(
                  Icons.link_off_rounded,
                  '解绑设备',
                  _busy ? null : () => _switch(_Section.unbind),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _otaDashboard(
    BuildContext context,
    RobotDevice d,
  ) => _content(context, 'ota', (width, split, compact) {
    final updater = robot.appUpdater;
    final board = _firmwareCard(d, compact);
    final tasks = _ota?.tasks ?? const <RobotOtaTask>[];
    // The server lists newest first. Keep in-flight tasks reachable even
    // when a legacy response returns an older task out of order.
    final visible = _allOtaTasks
        ? tasks
        : [
            for (final (index, task) in tasks.indexed)
              if (index < 3 || !task.finished) task,
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (updater != null)
          _twoColumns(_softwareCard(updater, compact), board, split: split)
        else
          board,
        if (d.canUpgradeBoard) ...[
          const SizedBox(height: 22),
          ConsolePanel(
            padding: EdgeInsets.all(compact ? 16 : 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sectionHeader('升级记录', Icons.history_rounded),
                const Divider(height: 24),
                if (tasks.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: compact ? 16 : 26),
                    child: Column(
                      children: [
                        const Icon(
                          Icons.history_rounded,
                          size: 66,
                          color: Colors.white54,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _reading
                              ? '正在获取记录'
                              : _ota == null
                              ? '尚未获取升级记录'
                              : '暂无升级记录',
                          style: _caption,
                        ),
                      ],
                    ),
                  ),
                for (final (index, task) in visible.indexed) ...[
                  if (index > 0) const Divider(height: 18),
                  if (task.finished)
                    _otaTaskRow(d, task)
                  else
                    ValueListenableBuilder<RobotOtaStatus?>(
                      key: ValueKey('ota-live-${task.id}'),
                      valueListenable: _otaUpdates,
                      builder: (_, state, _) => _otaTaskRow(
                        d,
                        state?.tasks
                                .where((t) => t.id == task.id)
                                .firstOrNull ??
                            task,
                      ),
                    ),
                ],
                if (_allOtaTasks || visible.length < tasks.length)
                  Align(
                    child: TextButton.icon(
                      onPressed: _toggleOtaHistory,
                      icon: Icon(
                        _allOtaTasks ? Icons.expand_less : Icons.expand_more,
                      ),
                      label: Text(
                        _allOtaTasks ? '收起记录' : '查看全部 ${tasks.length} 条记录',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  });

  Widget _otaTaskRow(RobotDevice device, RobotOtaTask task) {
    final problem = task.problem;
    final pendingCancel = task.id == _pendingCancellation && !task.finished;
    final stale =
        !task.finished &&
        (task.lastReportedAt == null ||
            DateTime.now().difference(task.lastReportedAt!).inSeconds > 90);
    final (icon, color) = switch (task.status) {
      'succeeded' => (Icons.check_circle_outline, _accent),
      'cancelled' => (Icons.cancel_outlined, _muted),
      'failed' ||
      'rollback_failed' => (Icons.error_outline, const Color(0xffff8787)),
      'rolled_back' => (Icons.restore_rounded, const Color(0xffffbc62)),
      _ => (Icons.schedule, _ink),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Wrap(
                spacing: 16,
                runSpacing: 3,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${task.version} · ${task.label}${task.finished ? '' : '  ${task.progress}%'}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  Text(
                    _time(task.updatedAt),
                    style: const TextStyle(color: _muted, fontSize: 13),
                  ),
                ],
              ),
            ),
            Tooltip(
              message: '升级问题反馈',
              child: TextButton(
                key: ValueKey('ota-feedback-${task.id}'),
                onPressed: _busy ? null : () => _otaFeedback(device, task),
                child: const Text('反馈'),
              ),
            ),
          ],
        ),
        if (problem != null)
          Padding(
            padding: const EdgeInsets.only(left: 30, bottom: 4),
            child: Text(
              problem,
              style: const TextStyle(color: _muted, fontSize: 14),
            ),
          ),
        if (!task.finished) ...[
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: task.progress / 100,
            borderRadius: BorderRadius.circular(4),
          ),
          if (stale || pendingCancel || task.canCancel && robot.otaAdmin)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (stale) const Text('等待设备回报，当前结果尚未确认'),
                  if (pendingCancel)
                    const Text('取消申请待确认')
                  else if (task.canCancel && robot.otaAdmin)
                    TextButton(
                      onPressed: _busy || _reading || _error != null
                          ? null
                          : () => _cancel(device, task),
                      child: const Text('取消任务'),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _softwareCard(SoftwareUpdater updater, bool compact) {
    final release = _available;
    final newer =
        release != null && _running != null && release.build > _running!.build;
    final progress = _progress.value;
    final noFeed = _softwareMessage == '暂未发布控制软件版本清单';
    return ConsolePanel(
      padding: EdgeInsets.all(compact ? 18 : 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeader(
            '控制软件',
            robot.isPhoneConsole
                ? Icons.phone_android_rounded
                : Icons.laptop_mac_rounded,
            trailing: _badge(updater.platformLabel),
          ),
          const SizedBox(height: 27),
          const Text('当前版本', style: _caption),
          const SizedBox(height: 4),
          if (_running case final version?)
            Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  version.version,
                  style: const TextStyle(
                    fontSize: 46,
                    fontWeight: FontWeight.bold,
                    height: 1.16,
                    letterSpacing: -1,
                  ),
                ),
                Text(
                  '(${version.build})',
                  style: const TextStyle(color: _muted, fontSize: 20),
                ),
              ],
            )
          else
            Text(_checking ? '正在读取版本' : '尚未获取'),
          const SizedBox(height: 22),
          const Divider(height: 1),
          _info(
            '版本清单',
            _checking
                ? '检查中…'
                : noFeed
                ? '暂未发布'
                : release?.label ?? '暂未获取',
            alignEnd: true,
          ),
          const SizedBox(height: 14),
          if (_checking) const LinearProgressIndicator(),
          if (progress != null)
            ValueListenableBuilder<double?>(
              valueListenable: _progress,
              builder: (_, raw, _) {
                final value = raw ?? progress;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LinearProgressIndicator(value: value),
                    Text(
                      value < 1 ? '下载中  ${(value * 100).floor()}%' : '正在校验安装包',
                    ),
                  ],
                );
              },
            )
          else if (noFeed)
            const Text('暂无可用版本信息', style: _caption)
          else if (_softwareMessage != null)
            Text(_softwareMessage!, style: _caption)
          else if (release != null)
            Text(
              newer
                  ? '可用版本  ${release.label} · ${(release.size / 1048576).toStringAsFixed(1)} MB'
                  : '已是最新版本',
              style: _caption,
            ),
          if (newer) ...[
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy || _reading || _ota?.hasActiveTask == true
                  ? null
                  : () => _installApp(updater, release),
              child: const Text('更新控制软件'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _firmwareCard(RobotDevice d, bool compact) {
    final state = _ota;
    final releases =
        state?.releases
            .where((r) => r.version != state.currentVersion)
            .toList() ??
        const <RobotRelease>[];
    final occupied = d.capabilities['occupied'] == true;
    final enabled =
        state != null &&
        robot.otaAdmin &&
        d.enabled &&
        !occupied &&
        state.ready &&
        !state.hasActiveTask &&
        _error == null &&
        !_busy &&
        !_reading;
    return ConsolePanel(
      padding: EdgeInsets.all(compact ? 18 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeader(
            '上装固件',
            Icons.memory_rounded,
            badge: d.displayName,
            trailing: IconButton(
              tooltip: '刷新升级状态',
              onPressed: !d.canUpgradeBoard || _busy || _reading
                  ? null
                  : _readOta,
              icon: const Icon(Icons.refresh_rounded, size: 26),
            ),
          ),
          const SizedBox(height: 8),
          Text('SN  ${d.sn}', style: _caption),
          const SizedBox(height: 8),
          if (!d.canUpgradeBoard)
            _notice('请使用有维护权限的云端账号登录并联网检查')
          else ...[
            if (_reading && state == null) const LinearProgressIndicator(),
            _info(
              '当前版本',
              state == null || state.currentVersion.isEmpty
                  ? '尚未获取'
                  : state.currentVersion,
              alignEnd: true,
            ),
            ValueListenableBuilder<RobotOtaStatus?>(
              valueListenable: _otaUpdates,
              builder: (_, live, _) =>
                  _info('最近上报', _time(live?.lastSeenAt), alignEnd: true),
            ),
            _info(
              '可用版本',
              state == null
                  ? '尚未获取'
                  : releases.isEmpty
                  ? '暂无已批准的新版本'
                  : releases.map((r) => r.version).join('、'),
              alignEnd: true,
              divider: false,
            ),
            if (_error != null)
              _notice(_error!)
            else if (occupied)
              _notice('设备正在被控制，退出接管后可升级')
            else if (state?.hasActiveTask == true)
              _notice('已有升级任务，设备会独立执行。安装期间不能取消，设备失联时请等待回报。')
            else if (state != null)
              _notice(
                state.ready ? '升级服务已就绪' : '升级服务未就绪，请检查设备连接',
                success: state.ready,
              ),
            if (!robot.otaAdmin)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('当前账号仅可查看升级状态', style: _caption),
              ),
            if (robot.usesLan(d.sn))
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('保持局域网连接，升级包由上装从云端下载。', style: _caption),
              ),
            if (state != null && !state.hasActiveTask)
              for (final release in releases)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${release.version}  ·  ${(release.size / 1048576).toStringAsFixed(1)} MB',
                      ),
                      FilledButton(
                        onPressed: enabled ? () => _start(d, release) : null,
                        child: const Text('更新上装'),
                      ),
                    ],
                  ),
                ),
          ],
        ],
      ),
    );
  }
}
