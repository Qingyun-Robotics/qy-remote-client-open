"""Optional RKNN Lite2 adapter for a single-input RGB image classifier."""
import argparse
import json
from contextlib import closing
from pathlib import Path

import cv2
import numpy as np

from camera_rtsp import add_input, read_frames, validate


def classify(runtime, frame):
    # The model must already define normalization and accept RGB uint8 NHWC.
    resized = cv2.resize(frame, (224, 224), interpolation=cv2.INTER_LINEAR)
    batch = cv2.cvtColor(resized, cv2.COLOR_BGR2RGB)[None, ...]
    outputs = runtime.inference(inputs=[batch], data_format=["nhwc"])
    if outputs is None or len(outputs) != 1:
        raise ValueError("需要单输出分类模型")
    scores = np.asarray(outputs[0])
    if (scores.ndim != 2 or scores.shape[0] != 1 or scores.shape[1] < 2
            or not np.isfinite(scores).all()):
        raise ValueError("需要形状为 [1, 类别数] 的有效分类分数")
    index = int(scores[0].argmax())
    return {"class_id": index, "score": float(scores[0, index])}


def run(runtime, args):
    try:
        if runtime.load_rknn(str(args.model)) != 0:
            raise RuntimeError("无法加载模型，请核对目标芯片与模型格式")
        if runtime.init_runtime() != 0:
            raise RuntimeError("NPU 初始化失败，请核对运行库、驱动和账号授权")
        with closing(read_frames(args.camera, args.port, args.frames)) as source:
            for number, frame in enumerate(source, 1):
                if (number - 1) % args.every == 0:
                    print(json.dumps({"camera": args.camera, "frame": number,
                                      **classify(runtime, frame)}), flush=True)
    finally:
        runtime.release()


def main():
    parser = argparse.ArgumentParser(description="使用本地 RKNN 分类模型，仅输出类别和分数")
    add_input(parser)
    parser.add_argument("--model", type=Path, required=True, help="可信的本机 .rknn 分类模型")
    parser.add_argument("--every", type=int, default=5, help="每 N 帧推理一次")
    args = parser.parse_args()
    validate(parser, args)
    if args.every < 1 or not args.model.is_file() or args.model.suffix != ".rknn":
        parser.error("需要本机 .rknn 文件和正整数 --every")
    try:
        from rknnlite.api import RKNNLite
    except ImportError:
        parser.error("需要与上装和 Python 匹配的 RKNN Toolkit Lite2 运行环境")
    try:
        run(RKNNLite(), args)
    except (ValueError, RuntimeError, cv2.error) as exc:
        raise SystemExit(str(exc)) from None


if __name__ == "__main__":
    main()
