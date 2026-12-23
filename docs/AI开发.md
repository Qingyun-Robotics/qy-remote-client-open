# 具安1号视觉 AI 开发

本指南针对上装 0.1.23。Android 示例由控制端和 SDK 驱动，视觉模型可作为独立的普通用户进程运行。只读识别不需要申请控制、解析通信协议或读取设备凭证。可先在开发电脑用合成帧验证，再接入已授权的上装。

| 任务 | 输入 | 输出 |
| --- | --- | --- |
| [验证视频源](../examples/camera_rtsp.py) | 本机或 SSH 转发的 H.264 流 | 读取帧数、分辨率 |
| [行人检测](../examples/people_count.py) | 空白帧或 RTSP，使用 OpenCV 自带的 HOG + SVM | 每个抽样帧的人形框数量 |
| [RKNN 分类](../examples/classify_rknn.py) | RTSP 和自备的分类模型 | 类别索引、原始分数 |

三个脚本均不保存视频、不上传图像、不发送机器人指令。示例只打印少量结果，应用方决定是否将统计数据送入自己的界面。实际环境中请先确认图像采集和处理已获授权。

## 1. 在电脑上验证推理

从仓库根目录执行。实测环境为 Python 3.12、NumPy 2.2.6、OpenCV 4.14。需要带 FFmpeg 和 HOG 的 OpenCV 4.x。建议用单独的虚拟环境，避免覆盖上装系统的 Python 包。

```sh
python3 -m venv .venv
. .venv/bin/activate
python -m pip install -r examples/requirements.txt
python -m unittest discover -s examples/tests -v
python examples/people_count.py --demo --frames 6
```

Windows PowerShell 可用 `py -3 -m venv .venv` 创建环境，将后续命令的 `python` 换为 `.\.venv\Scripts\python.exe`。离线模式不连接 RTSP。默认每 5 帧取一次，因此 6 帧会输出两行。

```jsonl
{"camera": "demo", "frame": 1, "people": 0}
{"camera": "demo", "frame": 6, "people": 0}
```

空白帧可以验证程序执行和结果格式。要评价模型效果，请另用已授权且有标注的样本测量误检、漏检和耗时。每帧检测框数可能有重复或遗漏，不能作为去重人数、避障判断或运动依据。

## 2. 接入摄像头

上装自动识别 USB 摄像头后，在回环地址提供 `/1` 至 `/4`。编号与物理端口绑定，和安装方向无固定对应关系。先在上装本机测一路。

```sh
python examples/camera_rtsp.py 1 --frames 30
python examples/people_count.py --camera 1 --frames 300 --every 5
```

在电脑上开发时，先按[摄像头取流指南](摄像头取流.md#从开发电脑访问)建立已授权的 SSH 本机转发。随后在电脑终端运行下列命令。Wi-Fi 切换或 IP 变化可能中断隧道，应核对上装当前 IP、重新建立隧道并重新打开原编号。Android 端可点信号图标查看已上报的地址。上装局域网直连服务的自动换址不会替你重建 SSH 连接。

```sh
python examples/camera_rtsp.py 1 --port 18554 --frames 30
python examples/people_count.py --camera 1 --port 18554 --frames 60 --every 10
```

`read_frames` 使用 RTSP over TCP，返回 BGR 的 NumPy 数组。打开与读取超时分别设置为 10 秒。最多打开三次，断开重连后继续累计剩余帧数。每次失败都释放旧连接，未读完时进程返回非零退出码。多次连接累计的帧号只代表处理顺序。

## 3. 换成自己的模型

在 `examples/` 下新建脚本。模型在循环外初始化，按模型要求处理缩放、颜色、归一化、张量布局和后处理。以下片段将抽样帧交给自定义函数，异常或中途退出也会关闭取流。

```python
from contextlib import closing
from camera_rtsp import read_frames

def predict_stream(predict, camera=1, port=8554):
    with closing(read_frames(camera, port, frames=300)) as source:
        for index, bgr in enumerate(source):
            if index % 5 == 0:
                result = predict(bgr)
                print(index + 1, result["count"])
```

先限制为单路、单线程、小输入，观察 CPU 温度、内存、画面延迟、掉帧和控制状态。抽帧只降低推理频率，解码仍需资源。长时间运行可将解码与推理分开，只保留最新帧，避免延迟累积。出现资源竞争应先退出模型、释放读者，再核对远控视频。复用 RTSP 流可避免与系统争抢相机。模型服务无需访问原始视频设备、系统服务配置、设备密钥或管理端口。

### 选用 NPU

仅适用于已提供兼容 Rockchip NPU、驱动、运行库、设备授权及 RKNN Toolkit Lite2 的上装。先确认 Python 版本和厂商运行环境匹配。请使用项目方为目标芯片准备的环境。运行库、模型及其许可独立提供。CPU 示例不依赖 RKNN。

[分类适配器](../examples/classify_rknn.py)要求本地可信的 `.rknn` 模型，输入为 `[1,224,224,3]` RGB uint8，NHWC，直接缩放，归一化由模型处理。输出应为一个 `[1,类别数]` 的有限数值数组。脚本取最大分值和从 0 开始的类别编号，分数不一定是概率。检测、分割模型需要单独实现预处理和输出解码。

```sh
python examples/classify_rknn.py --model "$HOME/models/classifier.rknn" --camera 1 --frames 60 --every 5
```

本仓库的单元测试使用模拟运行时核对 RGB、尺寸、结果解析、异常和资源释放。真机验收还需用已知样本与参考模型对照，并测量实际负载。若 NPU 无权限或缺运行库，请联系项目方配置获授权的运行环境，也可先用开发电脑和 SSH 转发。无需给推理脚本 sudo 权限。

## 4. 使用 AI 编程助手

可将下列任务和公开代码一起提供给助手。账号、密钥、真实图像和未脱敏日志留在本机。

> 阅读 docs/AI开发.md、docs/摄像头取流.md 和 examples/people_count.py。请在 examples 下实现一个只读统计示例，复用 read_frames。默认使用离线空白帧，显式指定编号才取流。每 5 帧抽样，只打印帧号与目标数。为断流、无目标、异常退出和资源释放编写测试。保持远控、账号、服务配置与设备状态不变。先给出可在电脑上运行的验证命令。

若要在 Android 页面展现结果，可先用模拟统计数据做只读组件。应用与自有推理服务之间的身份验证、数据保留和访问权限需自行设计。SDK 没有代发任意控制指令或上传模型的入口。

## 常见问题

| 表现 | 检查方法 |
| --- | --- |
| 连接被拒绝 | 确认服务运行、端口正确，电脑访问时确认隧道所在机器与脚本所在机器相同 |
| 404 或通道空缺 | 核对 USB 端口和实际接入编号，缺号时其他编号不自动前移 |
| 有通道但没有帧 | 等待关键帧，检查主路和 USB 带宽，先退出其他读者，逐路测试 |
| OpenCV 后端不可用 | 用 `python -c "import cv2; print(cv2.getBuildInformation())"` 核对 FFmpeg 支持，避免同一环境混装多种 OpenCV 包 |
| 手柄控制或视频变慢 | 停止视觉进程，对比基线，降低输入尺寸或推理频率。模型不得自动改动远控画质和网络 |
