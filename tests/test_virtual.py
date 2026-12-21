import unittest

from verify_virtual import verify

HOST = "Sent min/avg/max 10/43/160\n" * 6 + "Source client released, camera idle"
VIEWER = "CMVideoDimensions(width: 1920, height: 1080)\n"
IDLE = "Frame min/avg/max 0/43/255\n"
VIDEO = "Frame min/avg/max 10/43/160\n"


class VirtualCameraTests(unittest.TestCase):
    def test_allows_startup_and_real_image_with_same_mean_as_idle(self):
        self.assertEqual(verify(HOST, VIEWER + IDLE * 3 + VIDEO * 12), 12)

    def test_rejects_midstream_dropout(self):
        with self.assertRaisesRegex(ValueError, "idle graphic returned"):
            verify(HOST, VIEWER + VIDEO * 6 + IDLE + VIDEO * 8)

    def test_rejects_idle_or_blank(self):
        for frame in [IDLE, "Frame min/avg/max 43/43/43\n"]:
            with self.assertRaisesRegex(ValueError, "0 samples"):
                verify(HOST, VIEWER + frame * 20)
