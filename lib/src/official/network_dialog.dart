part of '../control.dart';

// Stay in the control route. Opening the dialog never changes the radio,
// drops the video surface, or hides the emergency button.
extension _NetworkDialog on _ControlPageState {
  Widget _networkDialog(Size size) {
    final compact = size.height < 360;
    final link = _network;
    final loading = _networkPending && link == null;
    final dual = link?.dual == true;
    final ip = _localRoute
        ? _status['activeIpv4'] as String?
        : link?.activeIpv4;
    final ipStatus = switch (link) {
      _ when loading || _working => '读取中…',
      null => '暂不可用',
      _ => '未上报',
    };
    final active = switch (_localRoute
        ? _status['network']
        : link?.displayNetwork) {
      'wifi' => 'Wi-Fi',
      'ethernet' => '有线网络',
      '5g' => '5G',
      '4g' => '4G',
      'cellular' => '蜂窝网络',
      _ => '—',
    };
    final online =
        _ready &&
        _idle &&
        _video &&
        !_boardLatched &&
        !_inputInterrupted &&
        _bodyPending == null;
    final canChoose =
        !_localRoute &&
        online &&
        widget.robot.networkAdmin &&
        link != null &&
        link.ready &&
        !_networkStale &&
        !_networkPending &&
        link.canChange;
    final canClose = !_working && !_panelBusy;
    void close() => _openOverlay(null);
    final message = switch (link) {
      _ when _localRoute => '当前为局域网直连。请先转到云端，再选择上装网络，避免关闭 Wi-Fi 后失联。',
      _ when _working => '正在切换网络，视频可能短暂中断…',
      _ when loading => '正在读取上装网络…',
      null => _networkNote ?? '未获取到网络状态，请刷新重试。',
      _ when _networkStale => _networkNote ?? '正在重新确认网络',
      _ when !widget.robot.networkAdmin => '当前客户端仅可查看网络状态。',
      _ when dual && _confirmNetwork =>
        '改为${link.preferWifi ? link.cellName : "Wi-Fi"}优先，保留两条连接。视频可能短暂中断。',
      _ when dual && link.wifiOnline == false && link.cellularOnline == false =>
        '两条线路均未连通，正在自动检测',
      _
          when dual &&
              link.preferredNetwork != link.network &&
              (link.preferWifi ? link.wifiOnline : link.cellularOnline) ==
                  false =>
        '首选${link.preferredName}暂不可用，恢复稳定后将自动切回。',
      _ when dual =>
        _networkNote ?? '首选${link.preferredName}，断网自动切换。选择首选网络不会关闭 Wi-Fi。',
      _ when link.wifi && !link.cellular =>
        '蜂窝网络未就绪，将保持 Wi-Fi 连接。请检查 SIM 卡和运营商服务。',
      _ when !online || !link.ready => '请等待控制和视频就绪，停稳后再切换。',
      _ when _confirmNetwork && link.wifi => '将关闭上装 Wi-Fi，改用蜂窝网络。视频可能短暂中断。',
      _ when _confirmNetwork => '将开启上装 Wi-Fi，连接已保存的热点。视频可能短暂中断。',
      _ when link.wifi && link.network == 'cellular' =>
        'Wi-Fi 已开启，当前使用蜂窝网络。连上已保存的热点后将自动切回 Wi-Fi。',
      _ => _networkNote ?? 'Wi-Fi 优先时，断开后会自动使用可用的蜂窝网络。',
    };
    Widget option(bool wifi) {
      final dbm = _networkStale ? null : _signalDbm(link, wifi);
      final current = link?.preferWifi == wifi;
      final selected = link != null && (current != _confirmNetwork);
      final enabled = canChoose && !selected;
      final color = selected
          ? consoleAccent
          : current || enabled
          ? Colors.white
          : Colors.white38;
      return Expanded(
        child: Semantics(
          selected: selected,
          button: true,
          enabled: enabled,
          child: InkWell(
            key: Key(wifi ? 'network-wifi' : 'network-cellular'),
            borderRadius: BorderRadius.circular(12),
            onTap: enabled ? () => _selectNetwork(wifi) : null,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: compact ? 9 : 15,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: selected ? consoleAccent : Colors.white24,
                ),
                color: selected
                    ? consoleAccent.withValues(alpha: .10)
                    : Colors.white.withValues(alpha: .04),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        wifi ? Icons.wifi_rounded : Icons.cell_tower_rounded,
                        color: color,
                        size: 20,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          wifi
                              ? 'Wi-Fi 优先'
                              : dual
                              ? '${link!.cellName}优先'
                              : '蜂窝网络',
                          style: TextStyle(
                            fontSize: compact ? 14 : 16,
                            color: color,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (selected)
                        const Icon(
                          Icons.check_circle_rounded,
                          size: 17,
                          color: consoleAccent,
                        ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text.rich(
                    TextSpan(
                      text: dual
                          ? link!.linkState(wifi)
                          : wifi
                          ? '自动切换'
                          : link?.cellular == false
                          ? '未就绪'
                          : '5G / 4G 自动选择',
                      children: [
                        if (dbm != null)
                          TextSpan(
                            text: ' · $dbm dBm',
                            style: TextStyle(
                              color: _signalColor(dbm, wifi),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: ModalBarrier(
            dismissible: canClose,
            onDismiss: close,
            color: Colors.black45,
            semanticsLabel: '关闭网络设置',
          ),
        ),
        SizedBox(
          width: math.min(460, size.width - 20),
          child: ConsoleGlass(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                18,
                compact ? 2 : 9,
                14,
                compact ? 8 : 16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        '上装网络',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _networkStale
                              ? '上次  $active'
                              : dual
                              ? '主网络  $active'
                              : '当前  $active',
                          style: const TextStyle(
                            fontSize: 13,
                            color: consoleAccent,
                          ),
                        ),
                      ),
                      if (!_localRoute)
                        IconButton(
                          tooltip: '刷新网络',
                          icon: const Icon(Icons.refresh_rounded, size: 20),
                          onPressed: !_networkPending && !_working && _ready
                              ? _refreshNetworkDialog
                              : null,
                        ),
                      IconButton(
                        tooltip: '关闭网络设置',
                        icon: const Icon(Icons.close_rounded, size: 20),
                        onPressed: canClose ? close : null,
                      ),
                    ],
                  ),
                  Padding(
                    padding: EdgeInsets.only(bottom: compact ? 7 : 12),
                    child: Row(
                      children: [
                        const Text(
                          '上装 IP',
                          style: TextStyle(color: Colors.white70, fontSize: 14),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            ip ?? ipStatus,
                            key: const Key('network-ip'),
                            style: TextStyle(
                              color: ip == null ? Colors.white60 : Colors.white,
                              fontSize: ip == null ? 14 : 17,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                ui.FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!_localRoute)
                    Row(
                      children: [
                        option(true),
                        const SizedBox(width: 10),
                        option(false),
                      ],
                    ),
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: compact ? 7 : 14),
                    child: Text(
                      message,
                      style: TextStyle(
                        color:
                            !_localRoute && !_working && !loading && !canChoose
                            ? Colors.orangeAccent
                            : Colors.white70,
                        fontSize: compact ? 12 : 14,
                        height: 1.4,
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: canClose ? close : null,
                        child: const Text('取消'),
                      ),
                      const SizedBox(width: 10),
                      if (_localRoute)
                        FilledButton(
                          key: const Key('network-open-cloud'),
                          onPressed:
                              online &&
                                  !widget.robot.demo &&
                                  widget.onTransfer != null
                              ? () {
                                  close();
                                  unawaited(
                                    _changeControlMode(showNetwork: true),
                                  );
                                }
                              : null,
                          child: const Text('转到云端继续'),
                        )
                      else
                        FilledButton(
                          key: const Key('network-confirm'),
                          onPressed: canChoose && _confirmNetwork
                              ? _changeNetwork
                              : null,
                          child: Text(_working ? '切换中…' : '确认切换'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
