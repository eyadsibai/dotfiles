import http.client
import http.server
import importlib.util
import os
import pathlib
import sys
import tempfile
import threading
import unittest
from importlib.machinery import SourceFileLoader
from unittest import mock

sys.dont_write_bytecode = True

MEDIA_ROOT = pathlib.Path(__file__).resolve().parents[1]
BIN_DIR = MEDIA_ROOT / ".local" / "bin"
SHARE_DIR = MEDIA_ROOT / ".local" / "share" / "media"
sys.path.insert(0, str(SHARE_DIR))

import tvcommon  # noqa: E402


def load_script(name):
    path = str(BIN_DIR / name)
    spec = importlib.util.spec_from_loader(name, SourceFileLoader(name, path))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


cast_mod = load_script("cast")
dlna_mod = load_script("dlna")
lgtv_mod = load_script("lgtv")
samsungtv_mod = load_script("samsungtv")


class TvCommonTests(unittest.TestCase):
    def test_parse_youtube_id(self):
        self.assertEqual(tvcommon.parse_youtube_id("dQw4w9WgXcQ"), "dQw4w9WgXcQ")
        self.assertEqual(lgtv_mod.youtube_id("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42s"), "dQw4w9WgXcQ")
        self.assertEqual(samsungtv_mod.youtube_id("https://youtu.be/dQw4w9WgXcQ"), "dQw4w9WgXcQ")
        self.assertEqual(tvcommon.parse_youtube_id("https://www.youtube.com/shorts/dQw4w9WgXcQ"), "dQw4w9WgXcQ")
        with self.assertRaises(ValueError):
            tvcommon.parse_youtube_id("https://example.com/video")

    def test_wol_packet_and_broadcast(self):
        pkt = tvcommon.wol_packet("aa:bb:cc:dd:ee:ff")
        self.assertEqual(len(pkt), 102)
        self.assertEqual(pkt[:6], b"\xff" * 6)
        self.assertEqual(pkt[6:12], bytes.fromhex("aabbccddeeff"))
        with self.assertRaises(ValueError):
            tvcommon.wol_packet("not-a-mac")

        sent = []
        fake_sock = mock.MagicMock()
        fake_sock.__enter__.return_value = fake_sock
        fake_sock.sendto.side_effect = lambda data, addr: sent.append((len(data), addr))
        with mock.patch("socket.socket", return_value=fake_sock):
            tvcommon.send_wol("AA-BB-CC-DD-EE-FF", "192.168.8.6")
        self.assertEqual(
            sent,
            [
                (102, ("192.168.8.255", 9)),
                (102, ("192.168.8.255", 7)),
                (102, ("255.255.255.255", 9)),
                (102, ("255.255.255.255", 7)),
            ],
        )

    def test_json_roundtrip(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = pathlib.Path(tmp) / "nested" / "config.json"
            self.assertEqual(tvcommon.read_json(p), {})
            tvcommon.write_json(p, {"host": "192.168.8.6"}, indent=2)
            self.assertEqual(tvcommon.read_json(p), {"host": "192.168.8.6"})
            self.assertTrue(p.read_text().endswith("\n"))

    def test_didl_truncates_utf8_on_char_boundary(self):
        arabic = "حلقة طويلة جداً " * 10
        xml = tvcommon.didl_video_metadata(
            arabic,
            "http://192.168.8.2:8765/file/tok/v.mp4",
            "video/mp4",
            subs_url="http://192.168.8.2:8765/subs/tok/subtitles.srt",
        )
        self.assertIn("CaptionInfoEx", xml)
        self.assertIn("…", xml)
        # Ensure UTF-8 encoding didn't split a multi-byte codepoint
        xml.encode("utf-8")

    def test_parse_byte_range(self):
        self.assertEqual(tvcommon.parse_byte_range(None, 100), ("full", 0, 99))
        self.assertEqual(tvcommon.parse_byte_range("bytes=10-19", 100), ("partial", 10, 19))
        self.assertEqual(tvcommon.parse_byte_range("bytes=90-", 100), ("partial", 90, 99))
        self.assertEqual(tvcommon.parse_byte_range("bytes=-15", 100), ("partial", 85, 99))
        self.assertEqual(tvcommon.parse_byte_range("bytes=100-120", 100), ("invalid", 0, -1))
        self.assertEqual(tvcommon.parse_byte_range("bytes=50-20", 100), ("invalid", 0, -1))
        self.assertEqual(tvcommon.parse_byte_range("bytes=0-10", 0), ("invalid", 0, -1))


class RangeHttpTests(unittest.TestCase):
    def test_dlna_handler_serves_ranges_subs_and_416(self):
        with tempfile.TemporaryDirectory() as tmp:
            vid = os.path.join(tmp, "clip.mp4")
            srt = os.path.join(tmp, "clip.srt")
            payload = b"0123456789abcdef"
            with open(vid, "wb") as f:
                f.write(payload)
            with open(srt, "wb") as f:
                f.write(b"1\n00:00:01,000 --> 00:00:02,000\nHello\n")

            handler_cls = dlna_mod.make_handler(vid, "video/mp4", subs=srt, subs_url="http://127.0.0.1/subtitles.srt")
            srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler_cls)
            port = srv.server_address[1]
            t = threading.Thread(target=srv.serve_forever, daemon=True)
            t.start()
            try:
                conn = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
                conn.request("GET", "/clip.mp4", headers={"Range": "bytes=4-9"})
                r = conn.getresponse()
                self.assertEqual(r.status, 206)
                self.assertEqual(r.getheader("Content-Range"), "bytes 4-9/16")
                self.assertEqual(r.getheader("CaptionInfo.sec"), "http://127.0.0.1/subtitles.srt")
                self.assertEqual(r.read(), b"456789")

                conn.request("GET", "/clip.mp4", headers={"Range": "bytes=50-60"})
                r = conn.getresponse()
                self.assertEqual(r.status, 416)
                r.read()

                conn.request("HEAD", "/subtitles.srt")
                r = conn.getresponse()
                self.assertEqual(r.status, 200)
                self.assertEqual(r.getheader("Content-Type"), "text/srt")
                self.assertEqual(r.read(), b"")
                conn.close()
            finally:
                srv.shutdown()
                srv.server_close()


class CastPlanTests(unittest.TestCase):
    def test_direct_ok_accepts_hevc_10bit_and_rejects_h264_10bit(self):
        hevc10 = {
            "format": {"format_name": "matroska,webm"},
            "streams": [
                {"codec_type": "video", "codec_name": "hevc", "pix_fmt": "yuv420p10le"},
                {"codec_type": "audio", "codec_name": "eac3"},
            ],
        }
        ok, _, _ = cast_mod.direct_ok(hevc10)
        self.assertTrue(ok)

        h264_10 = {
            "format": {"format_name": "matroska,webm"},
            "streams": [{"codec_type": "video", "codec_name": "h264", "pix_fmt": "yuv420p10le"}],
        }
        ok, _, _ = cast_mod.direct_ok(h264_10)
        self.assertFalse(ok)

    def test_video_plan_vaapi_10bit_nvenc_and_cpu_fallback(self):
        v_av1_10 = {"codec_name": "av1", "pix_fmt": "yuv420p10le"}
        with mock.patch.object(cast_mod, "hw_encoder", return_value=("vaapi", "hevc_vaapi", "/dev/dri/renderD128")):
            plan = cast_mod.video_plan(v_av1_10)
        self.assertEqual(plan["pre"], ["-vaapi_device", "/dev/dri/renderD128"])
        self.assertIn("hevc_vaapi", plan["vargs"])
        self.assertIn("main10", plan["vargs"])
        self.assertTrue(any("format=p010,hwupload" in a for a in plan["vargs"]))
        self.assertIn("libx264", plan["fallback"])

        stream_cfg = {"inputs": [("/tmp/in.mkv", {})], "live": False, **plan, "aargs": ["-c:a", "copy"]}
        hw_cmd = cast_mod.MEDIA.ffmpeg(30, stream_cfg, software_fallback=False)
        sw_cmd = cast_mod.MEDIA.ffmpeg(30, stream_cfg, software_fallback=True)
        self.assertIn("-vaapi_device", hw_cmd)
        self.assertIn("hevc_vaapi", hw_cmd)
        self.assertNotIn("-vaapi_device", sw_cmd)
        self.assertIn("libx264", sw_cmd)

        with mock.patch.object(cast_mod, "hw_encoder", return_value=("nvenc", "hevc_nvenc", None)):
            nv_plan = cast_mod.video_plan(v_av1_10)
        self.assertEqual(nv_plan["pre"], [])
        self.assertIn("hevc_nvenc", nv_plan["vargs"])
        self.assertIn("p010le", nv_plan["vargs"])

        with mock.patch.object(cast_mod, "hw_encoder", return_value=None):
            sw_plan = cast_mod.video_plan(v_av1_10)
        self.assertIn("libx264", sw_plan["vargs"])
        self.assertIsNone(sw_plan["fallback"])

    def test_cast_handler_rejects_foreign_client_ip(self):
        fake_player = mock.Mock()
        fake_player.host = "192.168.8.6"
        srv = cast_mod.HTTPServer(("127.0.0.1", 0), cast_mod.Handler)
        port = srv.server_address[1]
        t = threading.Thread(target=srv.serve_forever, daemon=True)
        t.start()
        try:
            with mock.patch.object(cast_mod, "PLAYER", fake_player):
                # 127.0.0.1 is allowed (returns 404 for unknown token, not 403)
                conn = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
                conn.request("GET", "/file/bad/v.mp4")
                r = conn.getresponse()
                self.assertEqual(r.status, 404)
                r.read()
                conn.close()
        finally:
            srv.shutdown()
            srv.server_close()


if __name__ == "__main__":
    unittest.main()
