"""외부 패키지 없이 PNG RGBA→24-bit RGB 변환과 스토어 규격 검증을 수행한다."""

from __future__ import annotations

import argparse
import concurrent.futures
import os
import re
import shutil
import struct
import subprocess
import sys
import zlib
from dataclasses import dataclass
from pathlib import Path

PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
MAX_GOOGLE_PLAY_BYTES = 8 * 1024 * 1024
_GO_SCRIPT_PATH = Path(__file__).resolve().parent / "strip_alpha.go"
_VERSION_PART_RE = re.compile(r"\d+")


@dataclass(frozen=True)
class PngInfo:
    width: int
    height: int
    bit_depth: int
    color_type: int
    file_size: int

    @property
    def has_alpha(self) -> bool:
        return self.color_type in (4, 6)

    @property
    def is_rgb24(self) -> bool:
        return self.bit_depth == 8 and self.color_type == 2


def _chunk(chunk_type: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(chunk_type + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + chunk_type + data + struct.pack(">I", crc)


def _iter_chunks(raw: bytes):
    if not raw.startswith(PNG_SIGNATURE):
        raise ValueError("유효한 PNG 시그니처가 아닙니다.")
    offset = len(PNG_SIGNATURE)
    while offset < len(raw):
        if offset + 8 > len(raw):
            raise ValueError("PNG 청크 헤더가 잘려 있습니다.")
        length = struct.unpack_from(">I", raw, offset)[0]
        chunk_type = raw[offset + 4 : offset + 8]
        data_start = offset + 8
        data_end = data_start + length
        crc_end = data_end + 4
        if crc_end > len(raw):
            raise ValueError(f"PNG {chunk_type!r} 청크 데이터가 잘려 있습니다.")
        yield chunk_type, raw[data_start:data_end]
        offset = crc_end
        if chunk_type == b"IEND":
            break


def inspect_png(path: Path) -> PngInfo:
    raw = path.read_bytes()
    for chunk_type, data in _iter_chunks(raw):
        if chunk_type == b"IHDR":
            width, height, bit_depth, color_type, _comp, _filt, _inter = struct.unpack(
                ">IIBBBBB", data
            )
            return PngInfo(
                width=width,
                height=height,
                bit_depth=bit_depth,
                color_type=color_type,
                file_size=len(raw),
            )
    raise ValueError(f"IHDR 청크를 찾을 수 없습니다: {path}")


def _paeth_predictor(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def _unfilter_scanlines(raw_pixels: bytes, width: int, height: int, bpp: int) -> list[bytearray]:
    stride = width * bpp
    expected = (stride + 1) * height
    if len(raw_pixels) != expected:
        raise ValueError(
            f"압축 해제된 픽셀 길이가 맞지 않습니다 (expected={expected}, actual={len(raw_pixels)})"
        )

    rows: list[bytearray] = []
    pos = 0
    prev = bytearray(stride)
    for _ in range(height):
        filter_type = raw_pixels[pos]
        pos += 1
        src = raw_pixels[pos : pos + stride]
        pos += stride
        row = bytearray(stride)
        if filter_type == 0:
            row[:] = src
        elif filter_type == 1:
            for i in range(stride):
                left = row[i - bpp] if i >= bpp else 0
                row[i] = (src[i] + left) & 0xFF
        elif filter_type == 2:
            for i in range(stride):
                row[i] = (src[i] + prev[i]) & 0xFF
        elif filter_type == 3:
            for i in range(stride):
                left = row[i - bpp] if i >= bpp else 0
                up = prev[i]
                row[i] = (src[i] + ((left + up) >> 1)) & 0xFF
        elif filter_type == 4:
            for i in range(stride):
                left = row[i - bpp] if i >= bpp else 0
                up = prev[i]
                up_left = prev[i - bpp] if i >= bpp else 0
                row[i] = (src[i] + _paeth_predictor(left, up, up_left)) & 0xFF
        else:
            raise ValueError(f"지원하지 않는 PNG 필터 타입입니다: {filter_type}")
        rows.append(row)
        prev = row
    return rows


def _encode_rgb24_png(rows: list[bytearray], width: int, height: int) -> bytes:
    """알파가 제거된 8-bit RGB 행 목록을 PNG 바이트로 인코딩한다."""
    # 필터 0(None)으로 직렬화해 순수 파이썬 환경에서도 빠르게 변환한다.
    filtered = b"".join(b"\x00" + row for row in rows)
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    compressed = zlib.compress(filtered, level=6)
    return (
        PNG_SIGNATURE
        + _chunk(b"IHDR", ihdr)
        + _chunk(b"IDAT", compressed)
        + _chunk(b"IEND", b"")
    )


def strip_alpha_to_rgb24(path: Path) -> PngInfo:
    """RGBA(8-bit) PNG의 알파 채널을 제거해 24-bit RGB PNG로 원자적 교체한다."""
    raw = path.read_bytes()
    ihdr_data = None
    idat_parts: list[bytes] = []
    for chunk_type, data in _iter_chunks(raw):
        if chunk_type == b"IHDR":
            ihdr_data = data
        elif chunk_type == b"IDAT":
            idat_parts.append(data)

    if ihdr_data is None:
        raise ValueError(f"IHDR 청크가 없습니다: {path}")

    width, height, bit_depth, color_type, comp, filt, interlace = struct.unpack(
        ">IIBBBBB", ihdr_data
    )
    if comp != 0 or filt != 0 or interlace != 0:
        raise ValueError(f"비표준 PNG(interlace/compression)는 지원하지 않습니다: {path}")
    if bit_depth == 8 and color_type == 2:
        return PngInfo(width, height, bit_depth, color_type, len(raw))
    if bit_depth != 8 or color_type != 6:
        raise ValueError(
            f"지원하지 않는 PNG 포맷입니다 (bit_depth={bit_depth}, color_type={color_type}): {path}"
        )

    decompressed = zlib.decompress(b"".join(idat_parts))
    rgba_rows = _unfilter_scanlines(decompressed, width, height, bpp=4)
    rgb_rows: list[bytearray] = []
    for rgba in rgba_rows:
        rgb = bytearray(width * 3)
        rgb[0::3] = rgba[0::4]
        rgb[1::3] = rgba[1::4]
        rgb[2::3] = rgba[2::4]
        rgb_rows.append(rgb)

    encoded = _encode_rgb24_png(rgb_rows, width, height)
    tmp_path = path.with_suffix(f"{path.suffix}.tmp.{os.getpid()}")
    tmp_path.write_bytes(encoded)
    os.replace(tmp_path, path)
    return PngInfo(width, height, 8, 2, len(encoded))


def _find_go() -> str | None:
    found = shutil.which("go")
    if found:
        return found
    for env_key in ("RUNNER_TOOL_CACHE", "AGENT_TOOLSDIRECTORY"):
        root_str = os.environ.get(env_key)
        if not root_str:
            continue
        go_root = Path(root_str) / "go"
        if not go_root.is_dir():
            continue
        candidates: list[tuple[tuple[int, ...], Path]] = []
        for pattern in ("*/*/bin/go", "*/*/bin/go.exe"):
            for exe in go_root.glob(pattern):
                if exe.is_file():
                    ver_dir = exe.parent.parent.parent.name
                    ver = tuple(int(p) for p in _VERSION_PART_RE.findall(ver_dir)) or (0,)
                    candidates.append((ver, exe))
        if candidates:
            candidates.sort(key=lambda item: item[0], reverse=True)
            return str(candidates[0][1])
    return None


def _convert_with_go(paths: list[Path], go_bin: str) -> dict[Path, PngInfo]:
    if not _GO_SCRIPT_PATH.is_file():
        print(f"[png] 경고: Go 변환 스크립트가 없습니다: {_GO_SCRIPT_PATH}", file=sys.stderr, flush=True)
        return {}
    env = os.environ.copy()
    env["GOPROXY"] = "off"
    res = subprocess.run(
        [go_bin, "run", str(_GO_SCRIPT_PATH), *(str(p) for p in paths)],
        env=env,
        text=True,
        capture_output=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )
    if res.returncode != 0:
        detail = res.stderr.strip() or res.stdout.strip()
        print(
            f"[png] Go 변환 실패 (exit {res.returncode}), Python 병렬 변환으로 폴백합니다: {detail}",
            file=sys.stderr,
            flush=True,
        )
        return {}
    converted: dict[Path, PngInfo] = {}
    for p in paths:
        try:
            info = inspect_png(p)
        except Exception:
            continue
        if info.is_rgb24:
            converted[p] = info
    return converted


def _strip_alpha_worker(path: Path) -> tuple[Path, PngInfo | None, str | None]:
    try:
        return path, strip_alpha_to_rgb24(path), None
    except Exception as exc:
        return path, None, str(exc)


def _convert_with_python_pool(paths: list[Path]) -> dict[Path, PngInfo | Exception]:
    results: dict[Path, PngInfo | Exception] = {}
    if len(paths) == 1:
        p = paths[0]
        try:
            results[p] = strip_alpha_to_rgb24(p)
        except Exception as exc:
            results[p] = exc
        return results

    workers = min(len(paths), os.cpu_count() or 1)
    try:
        with concurrent.futures.ProcessPoolExecutor(max_workers=workers) as executor:
            for path, info, err in executor.map(_strip_alpha_worker, paths):
                if info is not None:
                    results[path] = info
                else:
                    results[path] = RuntimeError(err or "알 수 없는 PNG 변환 오류")
    except (PermissionError, OSError):
        for p in paths:
            try:
                results[p] = strip_alpha_to_rgb24(p)
            except Exception as exc:
                results[p] = exc
    return results


def batch_strip_alpha_to_rgb24(
    paths: list[Path],
    *,
    allow_go: bool = True,
) -> dict[Path, PngInfo | Exception]:
    """PNG 목록을 Go stdlib(우선) 또는 Python ProcessPoolExecutor(폴백)로 RGB24 병렬 변환한다."""
    results: dict[Path, PngInfo | Exception] = {}
    to_convert: list[Path] = []
    for p in paths:
        try:
            info = inspect_png(p)
        except Exception as exc:
            results[p] = exc
            continue
        if info.is_rgb24:
            results[p] = info
        else:
            to_convert.append(p)

    if not to_convert:
        return results

    remaining = to_convert
    if allow_go:
        go_bin = _find_go()
        if go_bin:
            converted = _convert_with_go(to_convert, go_bin)
            results.update(converted)
            if converted:
                print(f"[png] Go stdlib로 {len(converted)}장 RGB24 변환 완료", flush=True)
            remaining = [p for p in to_convert if p not in converted]

    if remaining:
        results.update(_convert_with_python_pool(remaining))
    return results


def _ratio_matches(width: int, height: int, target_w: int, target_h: int, tol: float = 0.01) -> bool:
    if height == 0:
        return False
    actual = width / height
    expected = target_w / target_h
    return abs(actual - expected) <= expected * tol


def validate_google_play(
    root_dir: Path,
    locales: list[str],
    categories: list[str],
    convert: bool = False,
) -> tuple[list[str], list[tuple[Path, PngInfo]]]:
    errors: list[str] = []
    results: list[tuple[Path, PngInfo]] = []
    files_by_key: dict[tuple[str, str], list[Path]] = {}
    all_files: list[Path] = []

    for locale in locales:
        for category in categories:
            cat_dir = root_dir / locale / category
            files = sorted(cat_dir.glob("*.png")) if cat_dir.is_dir() else []
            files_by_key[(locale, category)] = files
            all_files.extend(files)

    converted_map = batch_strip_alpha_to_rgb24(all_files) if (convert and all_files) else {}

    for locale in locales:
        for category in categories:
            cat_dir = root_dir / locale / category
            files = files_by_key[(locale, category)]
            if not files:
                errors.append(f"[{locale}/{category}] PNG 파일이 없습니다: {cat_dir}")
                continue

            infos: list[tuple[Path, PngInfo]] = []
            for f in files:
                try:
                    if convert:
                        outcome = converted_map[f]
                        if isinstance(outcome, Exception):
                            raise outcome
                        info = outcome
                    else:
                        info = inspect_png(f)
                except Exception as exc:
                    errors.append(f"[{locale}/{category}] {f.name}: PNG 처리 실패 - {exc}")
                    continue
                infos.append((f, info))
                results.append((f, info))
                if not info.is_rgb24:
                    errors.append(
                        f"[{locale}/{category}] {f.name}: 24-bit RGB(color_type=2)가 아닙니다 "
                        f"(bit_depth={info.bit_depth}, color_type={info.color_type})"
                    )
                if info.file_size > MAX_GOOGLE_PLAY_BYTES:
                    errors.append(
                        f"[{locale}/{category}] {f.name}: 파일 크기가 8 MB를 초과합니다 "
                        f"({info.file_size} bytes)"
                    )

            if category == "phone":
                if not (4 <= len(files) <= 8):
                    errors.append(
                        f"[{locale}/phone] 장수는 4~8장 권장/허용 범위여야 합니다 (현재 {len(files)}장)"
                    )
                for f, info in infos:
                    if (info.width, info.height) != (1440, 2560):
                        errors.append(
                            f"[{locale}/phone] {f.name}: 해상도가 1440x2560이 아닙니다 "
                            f"({info.width}x{info.height})"
                        )
                    short_side = min(info.width, info.height)
                    long_side = max(info.width, info.height)
                    if short_side < 320 or long_side > 3840 or long_side > short_side * 2:
                        errors.append(
                            f"[{locale}/phone] {f.name}: Google Play 변 길이/비율(<=2:1) 위반 "
                            f"({info.width}x{info.height})"
                        )
            elif category == "foldable":
                if not (3 <= len(files) <= 8):
                    errors.append(
                        f"[{locale}/foldable] 장수는 3~8장이어야 합니다 (현재 {len(files)}장)"
                    )
                has_1_1 = False
                has_4_3 = False
                has_10_16 = False
                for f, info in infos:
                    short_side = min(info.width, info.height)
                    long_side = max(info.width, info.height)
                    if short_side < 960 or long_side > 3840:
                        errors.append(
                            f"[{locale}/foldable] {f.name}: 각 변은 960~3840px이어야 합니다 "
                            f"({info.width}x{info.height})"
                        )
                    if _ratio_matches(info.width, info.height, 1, 1):
                        has_1_1 = True
                    if info.width > info.height and _ratio_matches(info.width, info.height, 4, 3):
                        has_4_3 = True
                    if info.height > info.width and _ratio_matches(info.width, info.height, 10, 16):
                        has_10_16 = True
                if not has_1_1:
                    errors.append(f"[{locale}/foldable] 펼친 정사각형 1:1 스크린샷이 없습니다.")
                if not has_4_3:
                    errors.append(
                        f"[{locale}/foldable] 일반 앱 필수 펼친 와이드 4:3 가로 스크린샷이 없습니다."
                    )
                if not has_10_16:
                    errors.append(
                        f"[{locale}/foldable] 일반 앱 필수 접힌 외부 10:16 세로 스크린샷이 없습니다."
                    )
            else:
                errors.append(f"[{locale}/{category}] 알 수 없는 Google Play 카테고리입니다.")

    return errors, results


def validate_app_store(
    root_dir: Path,
    locales: list[str],
    categories: list[str],
    convert: bool = False,
) -> tuple[list[str], list[tuple[Path, PngInfo]]]:
    errors: list[str] = []
    results: list[tuple[Path, PngInfo]] = []
    expected_sizes = {
        "iphone_6_3": {(1206, 2622)},
        "ipad_13": {(2752, 2064)},
        "iphone_duo": {(1398, 2034), (2853, 2007)},
    }
    files_by_key: dict[tuple[str, str], list[Path]] = {}
    all_files: list[Path] = []

    for locale in locales:
        for category in categories:
            cat_dir = root_dir / locale / category
            files = sorted(cat_dir.glob("*.png")) if cat_dir.is_dir() else []
            files_by_key[(locale, category)] = files
            all_files.extend(files)

    converted_map = batch_strip_alpha_to_rgb24(all_files) if (convert and all_files) else {}

    for locale in locales:
        for category in categories:
            cat_dir = root_dir / locale / category
            files = files_by_key[(locale, category)]
            if not files:
                errors.append(f"[{locale}/{category}] PNG 파일이 없습니다: {cat_dir}")
                continue
            if not (1 <= len(files) <= 10):
                errors.append(
                    f"[{locale}/{category}] 장수는 1~10장이어야 합니다 (현재 {len(files)}장)"
                )
            allowed = expected_sizes.get(category)
            if allowed is None:
                errors.append(f"[{locale}/{category}] 알 수 없는 App Store 카테고리입니다.")
                continue
            has_outer = False
            has_inner = False
            for f in files:
                try:
                    if convert:
                        outcome = converted_map[f]
                        if isinstance(outcome, Exception):
                            raise outcome
                        info = outcome
                    else:
                        info = inspect_png(f)
                except Exception as exc:
                    errors.append(f"[{locale}/{category}] {f.name}: PNG 처리 실패 - {exc}")
                    continue
                results.append((f, info))
                if not info.is_rgb24:
                    errors.append(
                        f"[{locale}/{category}] {f.name}: 24-bit RGB가 아닙니다 "
                        f"(bit_depth={info.bit_depth}, color_type={info.color_type})"
                    )
                if (info.width, info.height) not in allowed:
                    errors.append(
                        f"[{locale}/{category}] {f.name}: 허용 해상도 {sorted(allowed)} 불일치 "
                        f"({info.width}x{info.height})"
                    )
                if (info.width, info.height) == (1398, 2034):
                    has_outer = True
                if (info.width, info.height) == (2853, 2007):
                    has_inner = True
            if category == "iphone_duo" and not (has_outer and has_inner):
                errors.append(
                    f"[{locale}/iphone_duo] Outer(1398x2034)와 Inner(2853x2007) 모두 필요합니다."
                )

    return errors, results


def _parse_csv(raw: str) -> list[str]:
    return [part.strip() for part in raw.split(",") if part.strip()]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="스토어 스크린샷 RGB 변환 및 규격 검증")
    parser.add_argument("--store", choices=("google_play", "app_store"), default="google_play")
    parser.add_argument("--root", type=Path, default=Path("out/screenshots/google_play"))
    parser.add_argument("--locales", default="ko,en")
    parser.add_argument("--categories", default="")
    parser.add_argument("--convert", action="store_true", help="RGBA PNG를 24-bit RGB로 변환")
    args = parser.parse_args(argv)

    locales = _parse_csv(args.locales)
    if args.categories:
        categories = _parse_csv(args.categories)
    elif args.store == "google_play":
        categories = ["phone", "foldable"]
    else:
        categories = ["iphone_6_3", "ipad_13", "iphone_duo"]

    if args.store == "google_play":
        errors, results = validate_google_play(args.root, locales, categories, convert=args.convert)
    else:
        errors, results = validate_app_store(args.root, locales, categories, convert=args.convert)

    if results:
        print(f"{'파일':<60} {'해상도':<12} {'포맷':<10} {'크기(KB)':>9}")
        print("-" * 95)
        for path, info in results:
            fmt = "RGB24" if info.is_rgb24 else f"b{info.bit_depth}c{info.color_type}"
            print(
                f"{str(path):<60} {info.width}x{info.height:<7} {fmt:<10} {info.file_size / 1024:>9.1f}"
            )

    if errors:
        print("\n검증 실패:", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    print(f"\n검증 통과: 총 {len(results)}장 ({args.store})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
