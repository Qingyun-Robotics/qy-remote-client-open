"""Read numbered, loopback-only RTSP streams from the upper unit."""
import argparse
import os
import time

import cv2


def add_input(parser, *, positional=False):
    parser.add_argument("camera" if positional else "--camera", type=int,
                        choices=range(1, 5), default=1, help="摄像头编号 1–4")
    parser.add_argument("--port", type=int, default=8554, help="上装或 SSH 隧道的本机端口")
    parser.add_argument("--frames", type=int, default=30, help="读取帧数，默认 30")


def validate(parser, args):
    if not 1 <= args.port <= 65535 or args.frames < 1:
        parser.error("端口范围 1–65535，帧数必须为正数")


def read_frames(camera, port=8554, frames=30):
    """Yield BGR frames. Close the generator when stopping early."""
    if camera not in range(1, 5) or not 1 <= port <= 65535 or frames < 1:
        raise ValueError("invalid camera, port or frame count")
    os.environ["OPENCV_FFMPEG_CAPTURE_OPTIONS"] = "rtsp_transport;tcp"
    url = f"rtsp://127.0.0.1:{port}/{camera}"
    remaining = frames
    for attempt in range(3):
        video = cv2.VideoCapture(url, cv2.CAP_FFMPEG, [
            cv2.CAP_PROP_OPEN_TIMEOUT_MSEC, 10000,
            cv2.CAP_PROP_READ_TIMEOUT_MSEC, 10000,
        ])
        try:
            if video.isOpened():
                while remaining:
                    ok, frame = video.read()
                    if not ok or frame is None or not frame.size:
                        break
                    remaining -= 1
                    yield frame
                if not remaining:
                    return
        finally:
            video.release()
        if attempt < 2:
            time.sleep(1)
    raise RuntimeError("未能完成取流，请检查编号、USB 带宽、推流服务或 SSH 隧道。")


def main():
    parser = argparse.ArgumentParser(description="读取具安1号本机 RTSP 视频，无需接管机器人")
    add_input(parser, positional=True)
    args = parser.parse_args()
    validate(parser, args)
    try:
        for frame in read_frames(args.camera, args.port, args.frames):
            height, width = frame.shape[:2]
    except (RuntimeError, cv2.error) as exc:
        raise SystemExit(str(exc)) from None
    print(f"摄像头 {args.camera} 已读取 {args.frames} 帧，{width} × {height}")


if __name__ == "__main__":
    main()
