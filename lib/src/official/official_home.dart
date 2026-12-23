import 'package:flutter/material.dart';
import '../login_session.dart';
import '../robot.dart';
import 'functions_view.dart';
import 'login_view.dart';

/// 登录与设备监控共享同一个 SDK 实例。退出后销毁账号页面。
class OfficialHome extends StatelessWidget {
  const OfficialHome({super.key, required this.robot});
  final RobotSdk robot;

  @override
  Widget build(BuildContext context) => LoginSession(
    key: ObjectKey(robot),
    robot: robot,
    login: (onSignedIn) => LoginView(robot: robot, onSignedIn: onSignedIn),
    devices: (account, onExit, onClearFailed) => FunctionsView(
      robot: robot,
      account: account,
      onExit: onExit,
      onClearFailed: onClearFailed,
    ),
  );
}
