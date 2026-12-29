# 具安远控 · Android 开源示例

**控制端 2.2.0（191） · Android SDK 1.3.0（191 构建） · 上装 0.1.37**

该工程只使用 Android AAR 的云端链路，默认进入离线演示。实机需要项目方提供的服务与设备授权。桌面原生适配、局域网、P2P 视频和实时雷达、实时 GPS 地图和现场日志采集由控制台宿主实现。公开 AAR 未启用这些能力，示例按能力隐藏入口。SDK 的接口版本仍为 1.3.0，二进制已重新构建。升级时请同时更新 AAR、界面源码和 Android 宿主，并按包内 SHA256SUMS 核对文件。

[下载 191 配套源码、SDK 和校验文件](https://github.com/Qingyun-Robotics/qy-remote-client-open/releases/tag/v2.2.0-191)。升级时请用本次发布的 AAR 替换同名旧文件。

本仓库提供可修改的 Flutter 界面、Android 手柄输入适配和 Python 视觉示例。首次启动进入离线演示，无需账号、上装或云端连接。通信、鉴权、音视频和控制由随仓库提供的[闭源 Android AAR](android/app/libs/README.md)实现。真实服务和设备需单独授权。

| 想完成的事 | 从这里开始 |
| --- | --- |
| 体验监看、设备管理和控制 | [运行安卓示例](#运行安卓示例) |
| 在自己的 Flutter 项目中接入 | [二次开发与验收](docs/二次开发.md) · [SDK 接口](docs/SDK-1.3.0.md) |
| 在上装或开发电脑部署模型 | [AI 开发](docs/AI开发.md) · [摄像头编号与取流](docs/摄像头取流.md) |
| 核对升级内容和兼容范围 | [191 版变更](CHANGELOG.md) |

## 界面预览

早期版本的 Android 模拟器离线演示，当前界面以 191 为准。所有设备、网络和遥测数据均为模拟值。

| 登录 | 设备监控 |
| --- | --- |
| [![离线登录](docs/screenshots/login.png)](docs/screenshots/login.png) | [![监控墙](docs/screenshots/monitor.png)](docs/screenshots/monitor.png) |
| **设备管理** | **全屏控制** |
| [![设备管理和温度](docs/screenshots/devices.png)](docs/screenshots/devices.png) | [![双摇杆](docs/screenshots/control.png)](docs/screenshots/control.png) |
| **画中画** | **上装网络** |
| [![模拟画中画](docs/screenshots/pip.png)](docs/screenshots/pip.png) | [![当前网络和 IP](docs/screenshots/network.png)](docs/screenshots/network.png) |

## 运行安卓示例

准备 Flutter 3.44.9、JDK 17、Android SDK 36、Build Tools 35.0.0 和 36.0.0、NDK 28.2.13676358、CMake 3.22.1。支持 Android 7.0（API 24）及以上的 `arm64-v8a` 和 `x86_64` 设备。首次构建需要联网获取依赖。

```sh
git clone https://github.com/Qingyun-Robotics/qy-remote-client-open.git
cd qy-remote-client-open
shasum -a 256 -c android/app/libs/SHA256SUMS
flutter doctor -v
flutter pub get --enforce-lockfile
flutter test
flutter run
```

Windows 可用 `Get-FileHash android/app/libs/qyrobot-1.3.0.aar -Algorithm SHA256` 与 [SHA256SUMS](android/app/libs/SHA256SUMS) 比较。有多个设备时用 `flutter devices` 确认目标，再用 `flutter run -d 设备ID`。

点「体验演示」，在设备监控点卡片右下角的省略号查看资料。点画面并确认进入模拟控制。巡检一号提供四个镜头，巡检二号为单摄。点信号图标查看模拟 IP，点「设置」查看镜头和画质。切换到精简界面可用 `flutter run --dart-define=QY_COMPACT_UI=true`。

**旧版用户请先在演示环境核对摇杆方向。** 左杆前后移动、左右平移，右杆水平转向。按住一侧拖出圆盘仍有效。双杆回中或全部松开时请求停止。方向键上下控制站起和趴下，左右选择平衡和速度。B 选择画面布局，Y 打开灯光，X 打开文字喊话，A 按住对讲。机身操作受底盘能力、权限与当前会话状态限制。

## 对接上装 0.1.37

- **远控**使用已授权的 HTTPS 云端地址。选择上装 Wi-Fi 或蜂窝网络会改变上装联网方式。本示例没有内置正式控制端的局域网直连传输、应用自更新、第三方账号登录适配或平台签名服务。
- **视觉**可独立读取本机 `rtsp://127.0.0.1:8554/1` 至 `/4`，无须登录或接管。编号对应物理端口，方向需现场核对。支持单、双、四摄源选择与侧摄设置。Android AAR 支持单画面、画中画，实际能力取决于可用视频轨道。设备监控最多每页 12 台。
- **上装升级**从设备管理的「OTA 升级」查询已授权版本、任务和更新说明。演示模拟从 0.1.36 升至 0.1.37，不写入真实设备。

### 连接测试环境

向项目方获取测试地址、专用账号和授权设备。示例域名无效，请替换为 HTTPS 主机及可选端口。地址会随构建进入应用。账号、密码、设备密钥与令牌不得写在代码、构建参数、偏好或日志中。首次联调先只读监看。

```sh
flutter run --dart-define=QY_SERVER=https://d1.example.invalid
```

### 启用获授权的维护功能

连接实机时三组写入开关默认关闭。根据授权将需要的参数加入构建命令。每次请求仍受服务端权限约束，客户端开关不能授予账号权限。

| 构建参数 | 适用操作 |
| --- | --- |
| `--dart-define=QY_DEVICE_ADMIN=true` | 绑定、编辑完整资料、解绑。仅改名称单独校验权限 |
| `--dart-define=QY_NETWORK_ADMIN=true` | 蓝牙检查与配网、切换上装网络 |
| `--dart-define=QY_OTA_ADMIN=true` | 发起、取消上装升级 |

## 源码入口

| 模块 | 文件 |
| --- | --- |
| 主题、启动校验、Android 手柄桥接 | [main.dart](lib/main.dart) · [MainActivity.kt](android/app/src/main/kotlin/com/example/d1_partner/MainActivity.kt) · [gamepad.dart](lib/src/gamepad.dart) |
| 登录、监控、资料、维护 | [登录](lib/src/official/login_view.dart) · [监控墙](lib/src/official/monitor_wall.dart) · [设备信息](lib/src/official/device_dashboard.dart) · [设置和 OTA](lib/src/official/device_settings.dart) |
| 触控、画面、对讲和急停 | [控制会话](lib/src/control.dart) · [控制台布局](lib/src/official/desktop_remote.dart) · [面板](lib/src/official/control/) |
| 设备接口及模拟数据 | [RobotSdk](lib/src/robot.dart) · [接口文档](docs/SDK-1.3.0.md) |

使用 `flutter build apk --release --target-platform android-arm64,android-x64` 生成 `build/app/outputs/flutter-apk/app-release.apk`。工程默认包名 `com.example.d1_partner.open`，使用本机调试签名，便于与正式应用并存。对外发行自有应用前更换包名、标识与签名，完成实机验收。

## 许可与反馈

自有界面、示例源码和文档采用 [MIT](LICENSE)。[SDK 二进制](android/app/libs/README.md)单独授权，[第三方组件](docs/第三方组件.md)保留各自许可。提交问题前，请移除真实账号、设备序列号、地址、令牌和视频。发现凭证泄露时请通过项目方私有渠道报告，避免公开粘贴原文。
