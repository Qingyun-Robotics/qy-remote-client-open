import 'package:flutter/material.dart';

import '../robot.dart';
import 'desktop_style.dart';

/// Switch the provisioning dialog's content in place so that losing permission
/// to maintain this device also dismisses the network list.
class WifiPicker extends StatefulWidget {
  const WifiPicker({
    super.key,
    required this.scanner,
    required this.selected,
    required this.onSelect,
    required this.onBack,
  });
  final WifiScanner scanner;
  final String selected;
  final void Function(String? name, bool passwordless) onSelect;
  final VoidCallback onBack;

  @override
  State<WifiPicker> createState() => _WifiPickerState();
}

class _WifiPickerState extends State<WifiPicker> {
  late Future<WifiNetworks> _scan = widget.scanner.scan();

  @override
  void dispose() {
    widget.scanner.cancelScan();
    super.dispose();
  }

  Widget _results(AsyncSnapshot<WifiNetworks> snapshot) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 12),
            Text('正在搜索附近的 Wi-Fi…'),
          ],
        ),
      );
    }
    final networks = snapshot.data;
    if (networks == null || networks.names.isEmpty) {
      final error = snapshot.error;
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            error is RobotException ? error.message : '未找到附近的 Wi-Fi，请刷新或手动输入。',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: networks.names.length,
      itemBuilder: (context, index) {
        final name = networks.names[index];
        final supported = supportsWifiName(name);
        final current = networks.current == name;
        final selected = widget.selected == name;
        return ListTile(
          enabled: supported,
          selected: selected,
          leading: Icon(selected ? Icons.check_circle : Icons.wifi_rounded),
          title: Text(name, overflow: TextOverflow.ellipsis, maxLines: 2),
          trailing: !supported
              ? const Text('上装不支持此名称')
              : current
              ? const Text('手机已连接', style: TextStyle(color: consoleAccent))
              : null,
          onTap: supported
              ? () =>
                    widget.onSelect(name, networks.passwordless.contains(name))
              : null,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) widget.onBack();
    },
    child: Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints.tightFor(width: 560),
      child: SizedBox(
        height: 400,
        child: FutureBuilder<WifiNetworks>(
          future: _scan,
          builder: (context, snapshot) {
            final done = snapshot.connectionState == ConnectionState.done;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 8, 6),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '选择 Wi-Fi',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: done
                            ? () => setState(() {
                                _scan = widget.scanner.scan();
                              })
                            : null,
                        icon: const Icon(Icons.refresh),
                        label: const Text('刷新'),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(child: _results(snapshot)),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      TextButton(
                        onPressed: widget.onBack,
                        child: const Text('返回'),
                      ),
                      Expanded(
                        child: Text(
                          done && snapshot.data?.cached == true
                              ? '手机上次扫描结果'
                              : '由手机扫描',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
                            color: consoleMuted,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => widget.onSelect(null, false),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('手动输入'),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
