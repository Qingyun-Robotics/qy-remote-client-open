import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'src/branding.dart';
import 'src/gamepad.dart';
import 'src/control.dart';
import 'src/official/desktop_style.dart';
import 'src/official/official_home.dart';
import 'src/home.dart';
import 'src/robot.dart';

const compactUi = bool.fromEnvironment('QY_COMPACT_UI');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerLicenses();
  await startApp();
}

void registerLicenses({String prefix = ''}) {
  LicenseRegistry.addLicense(() async* {
    const components = {
      'Go.txt': ['Go'],
      'Gorilla-WebSocket.txt': ['Gorilla WebSocket'],
      'Unitree-WebRTC.txt': ['unitree_webrtc_connect'],
      'WebRTC.txt': ['WebRTC'],
      'Apache-2.0.txt': [
        'LiveKit Android',
        'Kotlin Coroutines Android',
        'OkHttp',
      ],
    };
    for (final entry in components.entries) {
      yield LicenseEntryWithLineBreaks(
        entry.value,
        await rootBundle.loadString('${prefix}docs/licenses/${entry.key}'),
      );
    }
  });
}

/// Android UI with the public AAR transport. Route switching requires a
/// separate transport and must not be enabled just to select a layout.
class AndroidConsole extends RobotSdk {
  @override
  bool get isPhoneConsole => true;

  @override
  late final Stream<GamepadSample?> gamepad = androidGamepad();

  @override
  late final Stream<GamepadKey?> gamepadKeys = androidGamepadKeys();
}

Future<void> startApp() async {
  if (!compactUi) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }
  final robot = compactUi ? RobotSdk() : AndroidConsole();
  // 演示版也加载 AAR，通过本地版本查询确认 JNI 和 ABI 可用性。
  try {
    if (await robot.version() != '1.3.0') throw const RobotException('版本不兼容');
  } catch (_) {
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: Center(child: Text('机器人 SDK 初始化失败，请核对 AAR 版本和设备架构。')),
          ),
        ),
      ),
    );
    return;
  }
  runApp(PartnerApp(robot: robot));
}

class PartnerApp extends StatelessWidget {
  const PartnerApp({
    super.key,
    required this.robot,
    this.compact = compactUi,
    this.navigatorKey,
  });
  final GlobalKey<NavigatorState>? navigatorKey;
  final bool compact;
  final RobotSdk robot;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: appDisplayName,
    navigatorKey: navigatorKey,
    debugShowCheckedModeBanner: false,
    theme: consoleTheme.copyWith(platform: defaultTargetPlatform),
    home: compact ? PartnerHome(robot: robot) : OfficialHome(robot: robot),
    onGenerateRoute: (settings) {
      if (settings.name != '/control' || settings.arguments is! RobotDevice)
        return null;
      return MaterialPageRoute<bool>(
        settings: settings,
        builder: (_) => ControlPage(
          compact: compact,
          robot: robot,
          device: settings.arguments! as RobotDevice,
        ),
      );
    },
  );
}
