"""Offline person detection with OpenCV's built-in HOG/SVM. No model download."""
import argparse
import json
from contextlib import closing

import cv2
import numpy as np

from camera_rtsp import add_input, read_frames, validate


def count_people(detector, frame):
    height, width = frame.shape[:2]
    if width > 640:
        frame = cv2.resize(frame, (640, max(1, round(height * 640 / width))),
                           interpolation=cv2.INTER_AREA)
    # HOG's default people detector expects a window of at least 64 x 128.
    if frame.shape[0] < 128 or frame.shape[1] < 64:
        raise ValueError("画面小于检测窗口，请使用更高分辨率")
    boxes, _ = detector.detectMultiScale(frame, winStride=(8, 8), scale=1.08)
    return len(boxes)


def main():
    parser = argparse.ArgumentParser(description="仅输出抽样帧的人形检测框数量")
    add_input(parser)
    parser.add_argument("--demo", action="store_true", help="只输入本地空白帧")
    parser.add_argument("--every", type=int, default=5, help="每 N 帧检测一次，首帧总是检测")
    args = parser.parse_args()
    validate(parser, args)
    if args.every < 1:
        parser.error("--every 必须为正数")
    cv2.setNumThreads(1)
    detector = cv2.HOGDescriptor()
    detector.setSVMDetector(cv2.HOGDescriptor_getDefaultPeopleDetector())
    if args.demo:
        source = (np.zeros((240, 320, 3), np.uint8) for _ in range(args.frames))
    else:
        source = read_frames(args.camera, args.port, args.frames)
    try:
        with closing(source):
            for number, frame in enumerate(source, 1):
                if (number - 1) % args.every == 0:
                    print(json.dumps({"camera": "demo" if args.demo else args.camera,
                                      "frame": number, "people": count_people(detector, frame)}),
                          flush=True)
    except (ValueError, RuntimeError, cv2.error) as exc:
        raise SystemExit(str(exc)) from None


if __name__ == "__main__":
    main()
