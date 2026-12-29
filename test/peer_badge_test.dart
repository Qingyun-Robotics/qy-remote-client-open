import 'package:d1_partner/src/official/desktop_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('162 connection options fit handheld and narrow screens', (
    t,
  ) async {
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    for (final size in [const Size(960, 540), const Size(320, 240)]) {
      t.view.physicalSize = size;
      ConnectionChoice? choice;
      var closes = 0;
      Future<void> show(bool? auto, {bool local = false}) => t.pumpWidget(
        MaterialApp(
          theme: consoleTheme,
          home: Scaffold(
            body: ConnectionModePicker(
              local: local,
              peerAuto: auto,
              videoRoute: local ? 'lanDirect' : 'cloudRelay',
              onSelect: (mode) => choice = mode,
              onClose: () => closes++,
            ),
          ),
        ),
      );
      await show(true);
      for (final mode in ConnectionChoice.values) {
        final button = find.byKey(Key('mode-${mode.name}'));
        expect(button.hitTestable(), findsOneWidget);
        await t.tap(button);
        expect(choice, mode);
      }
      await show(false);
      await t.tap(find.byKey(const Key('mode-cloud')));
      expect(closes, 1);
      await show(true, local: true);
      expect(find.text('当前视频 · 局域网'), findsOneWidget);
      await t.tap(find.byKey(const Key('mode-peer')));
      expect(choice, ConnectionChoice.peer);
      await show(null);
      expect(
        t.widget<FilledButton>(find.byKey(const Key('mode-peer'))).enabled,
        isFalse,
      );
      expect(t.takeException(), isNull);
    }
  });

  testWidgets(
    'Only direct video replaces the cloud symbol, route picker remains working',
    (t) async {
      int calls = 0;
      Future<void> show(bool local, bool direct) => t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DesktopConnectionMode(
              local: local,
              peerVideo: direct,
              symbolsOnly: true,
              onPressed: () {
                calls++;
              },
            ),
          ),
        ),
      );
      await show(false, false);
      expect(find.byIcon(Icons.cloud_outlined), findsOneWidget);
      await show(false, true);
      expect(find.text('P2P'), findsOneWidget);
      await t.tap(find.text('P2P'));
      expect(calls, 1);
      await show(true, true);
      expect(find.text('P2P'), findsNothing);
      expect(find.byIcon(Icons.lan_outlined), findsOneWidget);
    },
  );
}
