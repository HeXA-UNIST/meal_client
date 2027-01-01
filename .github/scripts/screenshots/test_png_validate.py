"""png_validate.py의 RGBA→RGB24 변환 및 스토어 규격 검증 단위 테스트."""

from __future__ import annotations

import struct
import sys
import tempfile
import unittest
import zlib
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

import png_validate as pv  # noqa: E402


def _make_rgba_png(width: int, height: int, pixels: bytes, filter_types: list[int]) -> bytes:
    stride = width * 4
    raw = bytearray()
    prev = bytes(stride)
    for y in range(height):
        ft = filter_types[y % len(filter_types)]
        row = pixels[y * stride : (y + 1) * stride]
        raw.append(ft)
        for x in range(stride):
            left = row[x - 4] if x >= 4 else 0
            up = prev[x]
            up_left = prev[x - 4] if x >= 4 else 0
            if ft == 0:
                val = row[x]
            elif ft == 1:
                val = (row[x] - left) & 0xFF
            elif ft == 2:
                val = (row[x] - up) & 0xFF
            elif ft == 3:
                val = (row[x] - ((left + up) >> 1)) & 0xFF
            elif ft == 4:
                val = (row[x] - pv._paeth_predictor(left, up, up_left)) & 0xFF
            else:
                raise ValueError(ft)
            raw.append(val)
        prev = row
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    return (
        pv.PNG_SIGNATURE
        + pv._chunk(b"IHDR", ihdr)
        + pv._chunk(b"IDAT", zlib.compress(bytes(raw)))
        + pv._chunk(b"IEND", b"")
    )


def _make_solid_rgba_png(width: int, height: int, rgba_pixel: bytes) -> bytes:
    """대용량 단색 RGBA 더미 PNG를 필터 0으로 빠르게 생성한다."""
    row = b"\x00" + rgba_pixel * width
    raw = row * height
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    return (
        pv.PNG_SIGNATURE
        + pv._chunk(b"IHDR", ihdr)
        + pv._chunk(b"IDAT", zlib.compress(raw, level=1))
        + pv._chunk(b"IEND", b"")
    )


def _decode_rgb24_pixels(path: Path) -> tuple[int, int, list[bytearray]]:
    raw = path.read_bytes()
    idat = bytearray()
    w = h = 0
    for ctype, data in pv._iter_chunks(raw):
        if ctype == b"IHDR":
            w, h, bdepth, color, *_ = struct.unpack(">IIBBBBB", data)
            assert bdepth == 8 and color == 2
        elif ctype == b"IDAT":
            idat.extend(data)
    return w, h, pv._unfilter_scanlines(zlib.decompress(bytes(idat)), w, h, bpp=3)


class PngValidateTest(unittest.TestCase):
    def test_strip_alpha_all_filters_pixel_exact(self) -> None:
        w, h = 4, 5
        rgba = bytearray()
        for y in range(h):
            for x in range(w):
                rgba.extend([(x * 53 + y * 17) & 0xFF, (y * 61 + 11) & 0xFF, (x * 29 + 7) & 0xFF, 180])

        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "test.png"
            p.write_bytes(_make_rgba_png(w, h, bytes(rgba), [0, 1, 2, 3, 4]))
            info = pv.strip_alpha_to_rgb24(p)
            self.assertTrue(info.is_rgb24)
            self.assertEqual((info.width, info.height), (w, h))

            dw, dh, rows = _decode_rgb24_pixels(p)
            self.assertEqual((dw, dh), (w, h))
            for y in range(h):
                for x in range(w):
                    src_i = (y * w + x) * 4
                    dst_i = x * 3
                    self.assertEqual(bytes(rows[y][dst_i : dst_i + 3]), bytes(rgba[src_i : src_i + 3]))

    def test_google_play_phone_and_foldable_pass(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            phone = root / "ko" / "phone"
            fold = root / "ko" / "foldable"
            phone.mkdir(parents=True)
            fold.mkdir(parents=True)

            # 더미 픽셀 단색 PNG로 규격만 빠르게 검증한다.
            def write_dummy(path: Path, w: int, h: int, rgba: bool = False) -> None:
                if rgba:
                    path.write_bytes(_make_solid_rgba_png(w, h, bytes([10, 20, 30, 255])))
                else:
                    row = bytearray([10, 20, 30] * w)
                    path.write_bytes(pv._encode_rgb24_png([row] * h, w, h))

            for i in range(1, 5):
                write_dummy(phone / f"0{i}_shot.png", 1440, 2560, rgba=True)
            write_dummy(fold / "01_square_1x1_01_home_light.png", 2106, 2106, rgba=True)
            write_dummy(fold / "02_wide_4x3_01_home_light.png", 2688, 2016, rgba=True)
            write_dummy(fold / "03_outer_10x16_01_home_light.png", 1260, 2016, rgba=True)

            errors, _ = pv.validate_google_play(root, ["ko"], ["phone", "foldable"], convert=True)
            self.assertEqual(errors, [])

    def test_google_play_foldable_rejects_game_portrait_4_3(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            fold = root / "ko" / "foldable"
            fold.mkdir(parents=True)

            def write_rgb(path: Path, w: int, h: int) -> None:
                row = bytearray([10, 20, 30] * w)
                path.write_bytes(pv._encode_rgb24_png([row] * h, w, h))

            write_rgb(fold / "01_square.png", 2106, 2106)
            write_rgb(fold / "02_portrait_3x4.png", 2016, 2688)  # 게임 전용 3:4
            write_rgb(fold / "03_outer.png", 1260, 2016)

            errors, _ = pv.validate_google_play(root, ["ko"], ["foldable"], convert=False)
            self.assertTrue(any("4:3 가로" in e for e in errors), errors)

    def test_app_store_all_categories_pass_with_rgb_conversion(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            iphone_dir = root / "ko" / "iphone_6_3"
            ipad_dir = root / "ko" / "ipad_13"
            duo_dir = root / "ko" / "iphone_duo"
            iphone_dir.mkdir(parents=True)
            ipad_dir.mkdir(parents=True)
            duo_dir.mkdir(parents=True)

            def write_dummy(path: Path, w: int, h: int, rgba: bool = False) -> None:
                if rgba:
                    path.write_bytes(_make_solid_rgba_png(w, h, bytes([20, 30, 40, 255])))
                else:
                    row = bytearray([20, 30, 40] * w)
                    path.write_bytes(pv._encode_rgb24_png([row] * h, w, h))

            for i in range(1, 6):
                write_dummy(iphone_dir / f"0{i}_shot.png", 1206, 2622, rgba=(i == 1))
                write_dummy(ipad_dir / f"0{i}_shot.png", 2752, 2064, rgba=(i == 1))
            for i in range(1, 3):
                write_dummy(duo_dir / f"01_outer_0{i}_shot.png", 1398, 2034, rgba=(i == 1))
            for i in range(1, 6):
                write_dummy(duo_dir / f"02_inner_0{i}_shot.png", 2853, 2007, rgba=(i == 1))

            errors, results = pv.validate_app_store(
                root,
                ["ko"],
                ["iphone_6_3", "ipad_13", "iphone_duo"],
                convert=True,
            )
            self.assertEqual(errors, [])
            self.assertEqual(len(results), 17)
            self.assertTrue(all(info.is_rgb24 for _, info in results))

    def test_app_store_rejects_portrait_ipad_missing_inner_and_over_ten(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            ipad_dir = root / "ko" / "ipad_13"
            duo_dir = root / "ko" / "iphone_duo"
            iphone_dir = root / "ko" / "iphone_6_3"
            ipad_dir.mkdir(parents=True)
            duo_dir.mkdir(parents=True)
            iphone_dir.mkdir(parents=True)

            def write_rgb(path: Path, w: int, h: int) -> None:
                row = bytearray([10, 20, 30] * w)
                path.write_bytes(pv._encode_rgb24_png([row] * h, w, h))

            # 세로 iPad(2064x2752)는 가로 기준(2752x2064) 불일치로 거부돼야 한다.
            write_rgb(ipad_dir / "01_portrait.png", 2064, 2752)
            # iPhone Duo Inner 누락
            write_rgb(duo_dir / "01_outer_01_home.png", 1398, 2034)
            # iPhone 6.3" 11장 (상한 10장 초과)
            for i in range(11):
                write_rgb(iphone_dir / f"{i:02d}_shot.png", 1206, 2622)

            errors, _ = pv.validate_app_store(
                root,
                ["ko"],
                ["iphone_6_3", "ipad_13", "iphone_duo"],
                convert=False,
            )
            self.assertTrue(any("ipad_13" in e and "불일치" in e for e in errors), errors)
            self.assertTrue(any("Outer(1398x2034)와 Inner(2853x2007)" in e for e in errors), errors)
            self.assertTrue(any("1~10장" in e for e in errors), errors)

    def test_batch_strip_alpha_go_pixel_exact(self) -> None:
        if not pv._find_go():
            self.skipTest("Go가 설치되어 있지 않습니다.")
        w, h = 4, 5
        rgba = bytearray()
        for y in range(h):
            for x in range(w):
                rgba.extend([(x * 53 + y * 17) & 0xFF, (y * 61 + 11) & 0xFF, (x * 29 + 7) & 0xFF, 180])

        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "go_test.png"
            p.write_bytes(_make_rgba_png(w, h, bytes(rgba), [0, 1, 2, 3, 4]))
            results = pv.batch_strip_alpha_to_rgb24([p], allow_go=True)
            info = results[p]
            self.assertIsInstance(info, pv.PngInfo)
            assert isinstance(info, pv.PngInfo)
            self.assertTrue(info.is_rgb24)
            self.assertEqual((info.width, info.height), (w, h))

            dw, dh, rows = _decode_rgb24_pixels(p)
            self.assertEqual((dw, dh), (w, h))
            for y in range(h):
                for x in range(w):
                    src_i = (y * w + x) * 4
                    dst_i = x * 3
                    self.assertEqual(bytes(rows[y][dst_i : dst_i + 3]), bytes(rgba[src_i : src_i + 3]))

    def test_batch_strip_alpha_python_pool_fallback(self) -> None:
        w, h = 4, 5
        rgba = bytearray()
        for y in range(h):
            for x in range(w):
                rgba.extend([(x * 41 + 3) & 0xFF, (y * 37 + 9) & 0xFF, (x * 13 + y * 19) & 0xFF, 150])

        with tempfile.TemporaryDirectory() as tmp:
            paths = []
            for idx in range(3):
                p = Path(tmp) / f"pool_{idx}.png"
                p.write_bytes(_make_rgba_png(w, h, bytes(rgba), [0, 1, 2, 3, 4]))
                paths.append(p)
            results = pv.batch_strip_alpha_to_rgb24(paths, allow_go=False)
            for p in paths:
                info = results[p]
                self.assertIsInstance(info, pv.PngInfo)
                assert isinstance(info, pv.PngInfo)
                self.assertTrue(info.is_rgb24)
                _, _, rows = _decode_rgb24_pixels(p)
                for y in range(h):
                    for x in range(w):
                        src_i = (y * w + x) * 4
                        dst_i = x * 3
                        self.assertEqual(bytes(rows[y][dst_i : dst_i + 3]), bytes(rgba[src_i : src_i + 3]))

    def test_batch_strip_alpha_falls_back_when_go_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            p1 = Path(tmp) / "fb_1.png"
            p2 = Path(tmp) / "fb_2.png"
            p1.write_bytes(_make_solid_rgba_png(4, 4, bytes([11, 22, 33, 200])))
            p2.write_bytes(_make_solid_rgba_png(4, 4, bytes([44, 55, 66, 200])))
            with mock.patch.object(pv, "_find_go", return_value="nonexistent-go-binary"):
                with mock.patch.object(pv, "_convert_with_go", return_value={}):
                    results = pv.batch_strip_alpha_to_rgb24([p1, p2], allow_go=True)
            for p in (p1, p2):
                info = results[p]
                self.assertIsInstance(info, pv.PngInfo)
                assert isinstance(info, pv.PngInfo)
                self.assertTrue(info.is_rgb24)


if __name__ == "__main__":
    unittest.main()
