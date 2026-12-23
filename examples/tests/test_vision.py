"""Run from the repository root with python -m unittest discover -s examples/tests."""
from contextlib import closing
from pathlib import Path
from types import SimpleNamespace
import io
import json
import sys
import unittest
from unittest.mock import Mock, patch

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import camera_rtsp
import classify_rknn
import people_count


class CameraTests(unittest.TestCase):
    @patch("camera_rtsp.cv2.VideoCapture")
    def test_invalid_inputs_do_not_open_a_stream(self, capture):
        for values in [(0, 8554, 1), (5, 8554, 1), (1, 0, 1), (1, 65536, 1), (1, 8554, 0)]:
            with self.assertRaises(ValueError):
                next(camera_rtsp.read_frames(*values))
        capture.assert_not_called()

    @patch("camera_rtsp.time.sleep")
    @patch("camera_rtsp.cv2.VideoCapture")
    def test_reconnect_only_reads_remaining_frames(self, capture, sleep):
        first, second = Mock(), Mock()
        image = np.zeros((160, 160, 3), dtype=np.uint8)
        first.read.side_effect = [(True, image), (False, None)]
        second.read.return_value = (True, image)
        capture.side_effect = [first, second]
        self.assertEqual(len(list(camera_rtsp.read_frames(4, 18554, 3))), 3)
        self.assertEqual(capture.call_args.args[0], "rtsp://127.0.0.1:18554/4")
        self.assertEqual(second.read.call_count, 2)
        first.release.assert_called_once()
        second.release.assert_called_once()
        sleep.assert_called_once()

    @patch("camera_rtsp.time.sleep")
    @patch("camera_rtsp.cv2.VideoCapture")
    def test_missing_camera_has_bounded_retries(self, capture, sleep):
        capture.return_value.isOpened.return_value = False
        with self.assertRaises(RuntimeError):
            next(camera_rtsp.read_frames(2))
        self.assertEqual(capture.return_value.release.call_count, 3)
        self.assertEqual(sleep.call_count, 2)

    @patch("camera_rtsp.cv2.VideoCapture")
    def test_early_exit_releases_reader(self, capture):
        capture.return_value.read.return_value = (True, np.zeros((2, 3, 3)))
        with closing(camera_rtsp.read_frames(1)) as reader:
            next(reader)
        capture.return_value.release.assert_called_once()


class VisionTests(unittest.TestCase):
    @patch("people_count.read_frames")
    @patch("sys.argv", ["people_count.py", "--demo", "--frames", "6"])
    @patch("sys.stdout", new_callable=io.StringIO)
    def test_builtin_detector_offline(self, stdout, read):
        people_count.main()
        read.assert_not_called()
        self.assertEqual([json.loads(line) for line in stdout.getvalue().splitlines()],
                         [{"camera": "demo", "frame": i, "people": 0} for i in (1, 6)])

    def test_tiny_frame_rejected_before_inference(self):
        with self.assertRaises(ValueError):
            people_count.count_people(None, np.zeros((10, 20, 3), np.uint8))

    def test_rknn_rgb_and_class_order(self):
        runtime = Mock()
        runtime.inference.return_value = [np.array([[-1.5, 2.0, 0.125]])]
        frame = np.full((640, 480, 3), [1, 2, 3], dtype=np.uint8)
        self.assertEqual(classify_rknn.classify(runtime, frame), {"class_id": 1, "score": 2.0})
        batch = runtime.inference.call_args.kwargs["inputs"][0]
        self.assertEqual(batch.shape, (1, 224, 224, 3))
        self.assertEqual(batch.dtype, np.uint8)
        self.assertEqual(batch[0, 0, 0].tolist(), [3, 2, 1])

    def test_rknn_rejects_unexpected_outputs(self):
        runtime = Mock()
        for result in (None, [], [np.zeros((1, 4, 2))], [np.array([[1, np.nan]])]):
            runtime.inference.return_value = result
            with self.assertRaises(ValueError):
                classify_rknn.classify(runtime, np.zeros((32, 32, 3), np.uint8))

    @patch("classify_rknn.read_frames")
    def test_failed_npu_initialization_releases_runtime_without_opening_camera(self, read):
        runtime = Mock()
        runtime.load_rknn.return_value = 0
        runtime.init_runtime.return_value = -1
        with self.assertRaises(RuntimeError):
            classify_rknn.run(runtime, SimpleNamespace(model="test.rknn"))
        read.assert_not_called()
        runtime.release.assert_called_once()


if __name__ == "__main__":
    unittest.main()
