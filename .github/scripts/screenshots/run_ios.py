"""iOS 시뮬레이터로 App Store 스토어 스크린샷을 자동 캡처한다.

macOS + Xcode 27.3+ 환경에서 동작하며, 호스트 로컬 TCP 훅 서버를 통해
실제 상태표시줄과 기기 해상도가 포함된 라이브 화면을 캡처한 뒤
24-bit RGB PNG 변환 및 App Store 규격 검증까지 수행한다.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import socketserver
import subprocess
import sys
import tempfile
import threading
import time
from dataclasses import dataclass
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(Path(__file__).resolve().parent))

import png_validate  # noqa: E402

DEFAULT_SHOTS = (
    "01_home_light,02_home_dark,03_next_week_light,04_operation_hours_light,05_drawer_light"
)
DEFAULT_TARGETS = "iphone_6_3,ipad_13,iphone_duo_outer,iphone_duo_inner"
IOS_HOOK_PORT = 18765
IOS_BUNDLE_ID = "com.wjddnwls7879.unistbab"
DEBUG_SIM_APP_REL = Path("build/ios/iphonesimulator/Runner.app")
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
_VERSION_RE = re.compile(r"(\d+)")
_IOS_RUNTIME_RE = re.compile(r"\.SimRuntime\.iOS-(\d+(?:-\d+)*)")
_DISPLAY_ID_RE = re.compile(r"\bDisplay(?:\s+ID)?\s*[:=#]?\s*(\d+)\b", re.IGNORECASE)
_PORT_START_RE = re.compile(r"^\s*Port\s*:", re.IGNORECASE)
_UUID_RE = re.compile(
    r"\b[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\b"
)


@dataclass(frozen=True)
class TargetSpec:
    name: str
    group: str
    sim_name: str
    device_name_candidates: tuple[str, ...]
    category: str
    prefix: str
    hinge_command: str | None
    orientation: str
    expected_size: tuple[int, int]
    cellular_mode: str
    shots: str


TARGETS: dict[str, TargetSpec] = {
    "iphone_6_3": TargetSpec(
        name="iphone_6_3",
        group="iphone_6_3",
        sim_name="bapu_ss_iphone_6_3",
        device_name_candidates=("iPhone 18 Pro", "iPhone 17 Pro", "iPhone 16 Pro"),
        category="iphone_6_3",
        prefix="",
        hinge_command=None,
        orientation="portrait",
        expected_size=(1206, 2622),
        cellular_mode="active",
        shots=DEFAULT_SHOTS,
    ),
    "ipad_13": TargetSpec(
        name="ipad_13",
        group="ipad_13",
        sim_name="bapu_ss_ipad_13",
        device_name_candidates=(
            "iPad Pro 13-inch (M5)",
            "iPad Pro 13-inch (M4)",
            "iPad Pro 13-inch",
        ),
        category="ipad_13",
        prefix="",
        hinge_command=None,
        orientation="landscape-left",
        expected_size=(2752, 2064),
        cellular_mode="notSupported",
        shots=DEFAULT_SHOTS,
    ),
    "iphone_duo_outer": TargetSpec(
        name="iphone_duo_outer",
        group="iphone_duo",
        sim_name="bapu_ss_iphone_duo",
        device_name_candidates=("iPhone Duo",),
        category="iphone_duo",
        prefix="01_outer_",
        hinge_command="close",
        orientation="portrait",
        expected_size=(1398, 2034),
        cellular_mode="active",
        shots="01_home_light,02_home_dark",
    ),
    "iphone_duo_inner": TargetSpec(
        name="iphone_duo_inner",
        group="iphone_duo",
        sim_name="bapu_ss_iphone_duo",
        device_name_candidates=("iPhone Duo",),
        category="iphone_duo",
        prefix="02_inner_",
        hinge_command="open",
        # iPhone Duo 펼침 화면(LCD-1, rot90)은 기기 방향 portrait에서 2853x2007 가로로 캡처된다.
        orientation="portrait",
        expected_size=(2853, 2007),
        cellular_mode="active",
        shots=DEFAULT_SHOTS,
    ),
}

_DEVICECTL_ORIENTATION_MAP = {
    "portrait": "portrait",
    "landscape-left": "landscapeLeft",
    "landscape-right": "landscapeRight",
}


def parse_runtime_version(runtime: dict) -> tuple[int, ...]:
    """simctl 런타임 딕셔너리에서 숫자 버전 튜플을 추출한다."""
    raw_version = runtime.get("version")
    if isinstance(raw_version, str) and raw_version.strip():
        parts = tuple(int(p) for p in _VERSION_RE.findall(raw_version))
        if parts:
            return parts
    identifier = str(runtime.get("identifier", ""))
    match = _IOS_RUNTIME_RE.search(identifier)
    if match:
        return tuple(int(p) for p in match.group(1).split("-"))
    return (0,)


def _candidate_devicetypes(
    devicetypes: list[dict],
    candidates: tuple[str, ...],
) -> list[dict]:
    # 정확 일치를 우선하고, 없으면 후보 접두사 일치 항목을 순서대로 반환한다.
    matched: list[dict] = []
    seen_ids: set[str] = set()

    def _add(dt: dict) -> None:
        dt_id = str(dt.get("identifier", ""))
        if dt_id and dt_id not in seen_ids:
            seen_ids.add(dt_id)
            matched.append(dt)

    for candidate in candidates:
        for dt in devicetypes:
            if dt.get("name") == candidate:
                _add(dt)
        if candidate == "iPhone Duo":
            for dt in devicetypes:
                if dt.get("identifier") == "com.apple.CoreSimulator.SimDeviceType.iPhone-Duo":
                    _add(dt)
    for candidate in candidates:
        for dt in devicetypes:
            name = str(dt.get("name", ""))
            if name.startswith(candidate):
                _add(dt)
    return matched


def _runtime_supports_devicetype(runtime: dict, devicetype_id: str) -> bool:
    supported = runtime.get("supportedDeviceTypes")
    if not isinstance(supported, list):
        # 호환 기기 목록이 없는 런타임은 잘못된 페어링을 막기 위해 후보에서 제외한다.
        return False
    for item in supported:
        if isinstance(item, str) and item == devicetype_id:
            return True
        if isinstance(item, dict) and item.get("identifier") == devicetype_id:
            return True
    return False


def select_simulator_spec(
    simctl_data: dict,
    device_name_candidates: tuple[str, ...],
) -> tuple[str, str, str]:
    """simctl devicetypes/runtimes JSON에서 최적의 (기기명, devicetype ID, runtime ID)를 고른다."""
    devicetypes = simctl_data.get("devicetypes", [])
    matched_dts = _candidate_devicetypes(devicetypes, device_name_candidates)
    if not matched_dts:
        available = [dt.get("name") for dt in devicetypes if "iPhone" in str(dt.get("name", "")) or "iPad" in str(dt.get("name", ""))]
        raise RuntimeError(
            f"요청한 시뮬레이터 기기 타입을 찾을 수 없습니다: {device_name_candidates} "
            f"(가용 예시: {available[:15]})"
        )

    runtimes = simctl_data.get("runtimes", [])
    for matched_dt in matched_dts:
        dt_name = str(matched_dt["name"])
        dt_id = str(matched_dt["identifier"])
        candidates: list[tuple[tuple[int, ...], str]] = []
        for runtime in runtimes:
            if not runtime.get("isAvailable", False):
                continue
            rt_id = str(runtime.get("identifier", ""))
            if ".SimRuntime.iOS-" not in rt_id:
                continue
            if not _runtime_supports_devicetype(runtime, dt_id):
                continue
            candidates.append((parse_runtime_version(runtime), rt_id))
        if candidates:
            candidates.sort(key=lambda item: (item[0], item[1]), reverse=True)
            return dt_name, dt_id, candidates[0][1]

    available_rts = [
        rt.get("identifier")
        for rt in runtimes
        if rt.get("isAvailable") and ".SimRuntime.iOS-" in str(rt.get("identifier", ""))
    ]
    matched_names = [str(dt.get("name")) for dt in matched_dts]
    raise RuntimeError(
        f"후보 기기 {matched_names}을 지원하는 가용 iOS 런타임이 없습니다. "
        f"(가용 iOS 런타임: {available_rts})"
    )


def find_existing_simulator(
    simctl_data: dict,
    devicetype_id: str,
    runtime_id: str,
) -> tuple[str, str] | None:
    """지정된 devicetype/runtime과 일치하는 사전 생성 시뮬레이터(bapu_ss_* 제외)를 찾는다."""
    runtime_devices = simctl_data.get("devices", {}).get(runtime_id, [])
    matches: list[tuple[int, str, str]] = []
    for dev in runtime_devices:
        if not dev.get("isAvailable", False):
            continue
        if dev.get("deviceTypeIdentifier") != devicetype_id:
            continue
        name = str(dev.get("name", ""))
        if name.startswith("bapu_ss_"):
            continue
        udid = str(dev.get("udid", ""))
        if not udid:
            continue
        priority = 1 if dev.get("state") == "Booted" else 0
        matches.append((priority, name, udid))
    if not matches:
        return None
    matches.sort(key=lambda item: item[0], reverse=True)
    return matches[0][1], matches[0][2]


def parse_enumerate_displays(output: str) -> list[str]:
    """`xcrun simctl io <udid> enumerate` 출력에서 디스플레이 ID/포트 UUID 후보를 추출한다."""
    results: list[str] = []
    seen: set[str] = set()

    def _add(value: str) -> None:
        cleaned = value.strip()
        if cleaned and cleaned not in seen:
            seen.add(cleaned)
            results.append(cleaned)

    block_ids: list[str] = []
    block_uuids: list[str] = []
    block_is_display = False
    in_port_block = False

    def _flush_block() -> None:
        nonlocal block_ids, block_uuids, block_is_display
        if block_is_display:
            for item in block_ids:
                _add(item)
            for item in block_uuids:
                _add(item)
        block_ids = []
        block_uuids = []
        block_is_display = False

    for line in output.splitlines():
        if _PORT_START_RE.match(line):
            _flush_block()
            in_port_block = True
            continue

        stripped = line.strip()
        lower = stripped.lower()
        if in_port_block:
            if not stripped:
                _flush_block()
                in_port_block = False
                continue
            if "display" in lower or "screen" in lower:
                block_is_display = True
            for match in _DISPLAY_ID_RE.finditer(stripped):
                block_ids.append(match.group(1))
            for uuid in _UUID_RE.findall(stripped):
                block_uuids.append(uuid)
        else:
            if "display" in lower or "screen" in lower:
                for match in _DISPLAY_ID_RE.finditer(stripped):
                    _add(match.group(1))
                for uuid in _UUID_RE.findall(stripped):
                    _add(uuid)

    _flush_block()
    return results


def parse_hinge_posture(output: str) -> tuple[str | None, str | None]:
    """`hinge posture --json` 출력에서 (활성 디스플레이 이름, 현재 방향)을 추출한다."""
    try:
        data = json.loads(output)
    except json.JSONDecodeError:
        return None, None
    if not isinstance(data, dict):
        return None, None
    active_display: str | None = None
    raw_active = data.get("activeDisplay")
    if isinstance(raw_active, str) and raw_active.strip():
        active_display = raw_active.strip()
    else:
        displays = data.get("displays")
        if isinstance(displays, list):
            for item in displays:
                if not isinstance(item, dict):
                    continue
                if item.get("active") is True:
                    name = item.get("name")
                    if isinstance(name, str) and name.strip():
                        active_display = name.strip()
                        break
    raw_orientation = data.get("orientation")
    orientation = (
        raw_orientation.strip()
        if isinstance(raw_orientation, str) and raw_orientation.strip()
        else None
    )
    return active_display, orientation


def parse_hinge_posture_display(output: str) -> str | None:
    """`hinge posture --json` 출력에서 활성 디스플레이 이름을 추출한다."""
    return parse_hinge_posture(output)[0]


def _run(
    cmd: list[str],
    *,
    env: dict[str, str] | None = None,
    cwd: Path | None = None,
    check: bool = True,
    capture: bool = False,
    timeout: float | None = None,
) -> subprocess.CompletedProcess[str]:
    print(f"[run] {' '.join(cmd)}", flush=True)
    return subprocess.run(
        cmd,
        env=env,
        cwd=str(cwd) if cwd else None,
        check=check,
        text=True,
        capture_output=capture,
        encoding="utf-8",
        errors="replace",
        timeout=timeout,
    )


def _run_best_effort(cmd: list[str], *, timeout: float) -> None:
    """정리/보조 명령의 시간 초과가 본 예외를 덮어쓰지 않도록 경고만 남기고 무시한다."""
    try:
        _run(cmd, check=False, timeout=timeout)
    except subprocess.TimeoutExpired:
        print(
            f"[warn] 명령 시간 초과(무시, {timeout}s): {' '.join(cmd)}",
            flush=True,
        )


def _load_simctl_metadata() -> dict:
    dt_proc = _run(["xcrun", "simctl", "list", "devicetypes", "--json"], capture=True)
    rt_proc = _run(["xcrun", "simctl", "list", "runtimes", "--json"], capture=True)
    dev_proc = _run(["xcrun", "simctl", "list", "devices", "available", "--json"], capture=True)
    return {
        "devicetypes": json.loads(dt_proc.stdout).get("devicetypes", []),
        "runtimes": json.loads(rt_proc.stdout).get("runtimes", []),
        "devices": json.loads(dev_proc.stdout).get("devices", {}),
    }


def _delete_existing_simulators_by_name(sim_name: str) -> None:
    proc = _run(["xcrun", "simctl", "list", "devices", "--json"], capture=True)
    devices_map = json.loads(proc.stdout).get("devices", {})
    for runtime_devices in devices_map.values():
        for dev in runtime_devices:
            if dev.get("name") == sim_name:
                udid = dev["udid"]
                print(f"[sim] 기존 시뮬레이터 정리: {sim_name} ({udid})", flush=True)
                _run(["xcrun", "simctl", "shutdown", udid], check=False)
                _run(["xcrun", "simctl", "delete", udid], check=False)


def _create_simulator(sim_name: str, devicetype_id: str, runtime_id: str) -> str:
    _delete_existing_simulators_by_name(sim_name)
    proc = _run(
        ["xcrun", "simctl", "create", sim_name, devicetype_id, runtime_id],
        capture=True,
    )
    udid = proc.stdout.strip().splitlines()[-1].strip()
    if not udid:
        raise RuntimeError(f"시뮬레이터 생성 후 UDID를 얻지 못했습니다: {sim_name}")
    print(f"[sim] 생성 완료: {sim_name} -> {udid} ({devicetype_id} / {runtime_id})", flush=True)
    return udid


def _boot_simulator(udid: str) -> None:
    # -b 옵션은 미부팅 시뮬레이터를 부팅하고 이미 부팅 중/완료 상태여도 완료까지 대기한다.
    _run(["xcrun", "simctl", "bootstatus", udid, "-b"], timeout=360)


def _apply_status_bar(udid: str, cellular_mode: str) -> None:
    """상태표시줄을 스토어 기준(9:41, 배터리 100%, Wi-Fi 풀)으로 고정한다."""
    cmd = [
        "xcrun",
        "simctl",
        "status_bar",
        udid,
        "override",
        "--time",
        "9:41",
        "--dataNetwork",
        "wifi",
        "--wifiMode",
        "active",
        "--wifiBars",
        "3",
        "--operatorName",
        "",
        "--batteryState",
        "charged",
        "--batteryLevel",
        "100",
    ]
    if cellular_mode == "active":
        cmd.extend(["--cellularMode", "active", "--cellularBars", "4"])
    else:
        cmd.extend(["--cellularMode", "notSupported"])
    _run(cmd, check=False)


def _clear_status_bar(udid: str) -> None:
    _run_best_effort(["xcrun", "simctl", "status_bar", udid, "clear"], timeout=90)


def _capture_with_simctl(udid: str, display: str | None = None) -> bytes | None:
    with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tmp:
        tmp_path = Path(tmp.name)
    try:
        cmd = ["xcrun", "simctl", "io", udid, "screenshot", "--type=png"]
        if display:
            cmd.append(f"--display={display}")
        cmd.append(str(tmp_path))
        try:
            res = subprocess.run(
                cmd,
                text=True,
                capture_output=True,
                encoding="utf-8",
                errors="replace",
                check=False,
                timeout=120,
            )
        except subprocess.TimeoutExpired:
            print(f"[warn] simctl screenshot 시간 초과 (udid={udid}, display={display})", flush=True)
            return None
        if res.returncode != 0 or not tmp_path.is_file():
            return None
        data = tmp_path.read_bytes()
        return data if data.startswith(PNG_SIGNATURE) else None
    finally:
        tmp_path.unlink(missing_ok=True)


def _capture_with_hinge(hinge_bin: str, udid: str) -> bytes | None:
    with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tmp:
        tmp_path = Path(tmp.name)
    try:
        try:
            res = subprocess.run(
                [hinge_bin, "-d", udid, "screenshot", str(tmp_path)],
                text=True,
                capture_output=True,
                encoding="utf-8",
                errors="replace",
                check=False,
                timeout=120,
            )
        except subprocess.TimeoutExpired:
            print(f"[warn] hinge screenshot 시간 초과 (udid={udid})", flush=True)
            return None
        if res.returncode != 0 or not tmp_path.is_file():
            return None
        data = tmp_path.read_bytes()
        return data if data.startswith(PNG_SIGNATURE) else None
    finally:
        tmp_path.unlink(missing_ok=True)


def _inspect_png_bytes(data: bytes) -> png_validate.PngInfo:
    with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tmp:
        tmp_path = Path(tmp.name)
    try:
        tmp_path.write_bytes(data)
        return png_validate.inspect_png(tmp_path)
    finally:
        tmp_path.unlink(missing_ok=True)


def _capture_ios_png(
    udid: str,
    *,
    expected_size: tuple[int, int],
    is_duo: bool,
    hinge_bin: str | None,
    preferred_display: str | None = None,
) -> tuple[bytes, str]:
    """iOS 시뮬레이터 화면을 PNG 바이트로 캡처하고 출처 라벨을 함께 반환한다."""
    if not is_duo:
        data = _capture_with_simctl(udid)
        if data is None:
            raise RuntimeError(f"simctl screenshot 실패 (udid={udid})")
        info = _inspect_png_bytes(data)
        if (info.width, info.height) != expected_size:
            raise RuntimeError(
                f"캡처 해상도 불일치 (udid={udid}): "
                f"{info.width}x{info.height} != {expected_size[0]}x{expected_size[1]}"
            )
        return data, "simctl"

    if preferred_display is not None:
        disp_arg = None if preferred_display == "default" else preferred_display
        data = _capture_with_simctl(udid, display=disp_arg)
        if data is not None:
            info = _inspect_png_bytes(data)
            if (info.width, info.height) == expected_size:
                return data, f"simctl(display={preferred_display})"
            if (info.height, info.width) == expected_size:
                raise RuntimeError(
                    f"iPhone Duo 방향/해상도 불일치 ({info.width}x{info.height} != "
                    f"{expected_size[0]}x{expected_size[1]})"
                )
        print(
            f"[capture] 캐시된 디스플레이({preferred_display}) 실패/불일치, 재탐색합니다.",
            flush=True,
        )

    if hinge_bin:
        data = _capture_with_hinge(hinge_bin, udid)
        if data is not None:
            info = _inspect_png_bytes(data)
            if (info.width, info.height) == expected_size:
                return data, "hinge"
            if (info.height, info.width) == expected_size:
                raise RuntimeError(
                    f"iPhone Duo 방향/해상도 불일치 ({info.width}x{info.height} != "
                    f"{expected_size[0]}x{expected_size[1]})"
                )
            print(
                f"[capture] hinge 해상도 불일치 ({info.width}x{info.height} != "
                f"{expected_size[0]}x{expected_size[1]}), simctl --display 폴백 시도",
                flush=True,
            )

    enum_proc = _run(["xcrun", "simctl", "io", udid, "enumerate"], capture=True, check=False)
    candidates: list[str | None] = []
    seen: set[str | None] = set()
    for disp in ["LCD", "LCD-1", *parse_enumerate_displays(enum_proc.stdout), "1", "3", "internal", None]:
        if disp not in seen:
            seen.add(disp)
            candidates.append(disp)

    observed: list[str] = []
    for disp in candidates:
        data = _capture_with_simctl(udid, display=disp)
        if data is None:
            continue
        info = _inspect_png_bytes(data)
        observed.append(f"{disp or 'default'}={info.width}x{info.height}")
        if (info.width, info.height) == expected_size:
            return data, f"simctl(display={disp or 'default'})"

    raise RuntimeError(
        f"iPhone Duo 기대 해상도 {expected_size[0]}x{expected_size[1]}와 일치하는 디스플레이를 "
        f"찾지 못했습니다 (확인된 결과: {observed})"
    )


def _set_orientation(
    udid: str,
    orientation: str,
    expected_size: tuple[int, int],
    *,
    is_duo: bool,
    hinge_bin: str | None,
    preferred_display: str | None = None,
) -> None:
    """폴더블은 hinge, 비폴더블은 devicectl로 방향을 전환하고 실제 캡처 방향을 검증한다."""
    expect_landscape = expected_size[0] > expected_size[1]

    def _apply_once() -> None:
        started = time.monotonic()
        if is_duo and hinge_bin:
            res = _run([hinge_bin, "-d", udid, "orient", orientation], check=False, timeout=240)
            elapsed = time.monotonic() - started
            print(f"[orient] 방향 명령 완료 ({elapsed:.1f}s)", flush=True)
            if res.returncode == 0:
                return
            started = time.monotonic()
        devicectl_orient = _DEVICECTL_ORIENTATION_MAP.get(orientation, orientation)
        _run(
            ["xcrun", "devicectl", "device", "orientation", "set", devicectl_orient, "-d", udid, "-q"],
            check=False,
            timeout=240,
        )
        elapsed = time.monotonic() - started
        print(f"[orient] 방향 명령 완료 ({elapsed:.1f}s)", flush=True)

    for attempt in range(2):
        _apply_once()
        time.sleep(0.5 if attempt == 0 else 1.5)
        try:
            probe = _capture_with_simctl(udid) if not is_duo else _capture_ios_png(
                udid,
                expected_size=expected_size,
                is_duo=True,
                hinge_bin=hinge_bin,
                preferred_display=preferred_display,
            )[0]
        except Exception as exc:
            print(f"[orient] 프로브 캡처 확인 실패 (시도 {attempt + 1}/2): {exc}", flush=True)
            continue
        if probe is None:
            continue
        info = _inspect_png_bytes(probe)
        is_landscape = info.width > info.height
        if is_landscape == expect_landscape:
            print(
                f"[orient] 방향 확인 완료: {orientation} ({info.width}x{info.height})",
                flush=True,
            )
            return
        print(
            f"[orient] 방향 미반영 감지 (시도 {attempt + 1}/2): "
            f"{info.width}x{info.height}, 기대={'landscape' if expect_landscape else 'portrait'}",
            flush=True,
        )
    raise RuntimeError(
        f"기대 방향({orientation}, {expected_size[0]}x{expected_size[1]})을 "
        f"2회 시도 후에도 확인하지 못했습니다 (udid={udid})."
    )


def _apply_hinge_posture(hinge_bin: str | None, udid: str, command: str) -> tuple[str | None, str | None]:
    if not hinge_bin:
        raise RuntimeError(
            "iPhone Duo 힌지 제어를 위해 'hinge' CLI가 필요합니다. "
            "`brew install artemnovichkov/tap/hinge`로 설치한 뒤 다시 실행하세요."
        )
    _run([hinge_bin, "-d", udid, command, "--wait"], timeout=240)
    proc = _run([hinge_bin, "-d", udid, "posture", "--json"], capture=True, check=False, timeout=60)
    if proc.stdout:
        print(proc.stdout.rstrip(), flush=True)
    return parse_hinge_posture(proc.stdout) if proc.returncode == 0 and proc.stdout else (None, None)


class _IosScreenshotHookServer(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True

    def __init__(
        self,
        *,
        udid: str,
        output_dir: Path,
        spec: TargetSpec,
        hinge_bin: str | None,
        locales: list[str],
        shots: list[str],
        initial_duo_display: str | None = None,
        port: int = IOS_HOOK_PORT,
    ) -> None:
        self.udid = udid
        self.output_dir = output_dir
        self.spec = spec
        self.hinge_bin = hinge_bin
        self.locales = locales
        self.shots = shots
        self._lock = threading.Lock()
        self._first_shot = True
        self._cached_duo_display: str | None = initial_duo_display
        self._use_simctl_duo: bool = initial_duo_display is not None
        self.config_event = threading.Event()
        self.done_event = threading.Event()
        self.error_message: str | None = None
        self.captured_files: list[Path] = []
        super().__init__(("127.0.0.1", port), _IosScreenshotHookHandler)


class _IosScreenshotHookHandler(socketserver.StreamRequestHandler):
    def handle(self) -> None:
        raw_line = self.rfile.readline()
        if not raw_line:
            return
        name = raw_line.decode("utf-8", errors="replace").strip()
        srv: _IosScreenshotHookServer = self.server  # type: ignore[assignment]
        if name == "CONFIG":
            srv.config_event.set()
            payload = json.dumps({"locales": srv.locales, "shots": srv.shots}) + "\n"
            self.wfile.write(payload.encode("utf-8"))
            self.wfile.flush()
            return
        if name == "DONE":
            srv.done_event.set()
            self.wfile.write(b"OK\n")
            self.wfile.flush()
            return
        if name.startswith("FAIL:"):
            srv.error_message = name[len("FAIL:") :].strip()
            srv.done_event.set()
            self.wfile.write(b"OK\n")
            self.wfile.flush()
            return
        try:
            if "/" in name:
                locale, shot = name.split("/", 1)
            else:
                locale, shot = "ko", name
            out_file = srv.output_dir / locale / srv.spec.category / f"{srv.spec.prefix}{shot}.png"
            out_file.parent.mkdir(parents=True, exist_ok=True)
            with srv._lock:
                if srv._first_shot:
                    # 앱 기동 직후 상태표시줄 오버라이드를 1회 고정한다.
                    _apply_status_bar(srv.udid, srv.spec.cellular_mode)
                    time.sleep(0.35)
                    srv._first_shot = False
                data, source = _capture_ios_png(
                    srv.udid,
                    expected_size=srv.spec.expected_size,
                    is_duo=srv.spec.hinge_command is not None,
                    hinge_bin=srv.hinge_bin,
                    preferred_display=(
                        srv._cached_duo_display if srv._use_simctl_duo else None
                    ),
                )
                if source.startswith("simctl(display=") and source.endswith(")"):
                    srv._cached_duo_display = source[len("simctl(display=") : -1]
                    srv._use_simctl_duo = True
                tmp_path = out_file.with_suffix(f"{out_file.suffix}.tmp.{os.getpid()}")
                tmp_path.write_bytes(data)
                os.replace(tmp_path, out_file)
                srv.captured_files.append(out_file)
            print(
                f"[screenshot] saved {out_file} ({len(data)} bytes, source={source})",
                flush=True,
            )
            self.wfile.write(b"OK\n")
            self.wfile.flush()
        except Exception as exc:
            msg = str(exc).replace("\n", " ")
            print(f"[screenshot] ERROR ({name}): {msg}", file=sys.stderr, flush=True)
            self.wfile.write(f"ERR:{msg}\n".encode("utf-8"))
            self.wfile.flush()


def _build_debug_simulator_app(flutter: str) -> Path:
    """모든 iOS 시뮬레이터 타겟에서 재사용할 디버그 Runner.app을 1회 빌드한다."""
    cmd = [
        flutter,
        "build",
        "ios",
        "--simulator",
        "--debug",
        "--no-codesign",
        "--no-pub",
        "--target=integration_test/screenshot_test.dart",
        f"--dart-define=SCREENSHOT_HOOK_PORT={IOS_HOOK_PORT}",
    ]
    print("\n=== iOS 시뮬레이터 디버그 앱 1회 빌드 시작 ===", flush=True)
    _run(cmd, cwd=REPO_ROOT)
    app_path = REPO_ROOT / DEBUG_SIM_APP_REL
    if not app_path.is_dir():
        raise FileNotFoundError(f"빌드된 iOS 시뮬레이터 앱을 찾을 수 없습니다: {app_path}")
    print(f"[build] Runner.app 준비 완료: {app_path}", flush=True)
    return app_path


def _parse_csv(raw: str) -> list[str]:
    return [part.strip() for part in raw.split(",") if part.strip()]


def _run_app_ios(
    udid: str,
    *,
    app_path: Path,
    output_dir: Path,
    spec: TargetSpec,
    locales: str,
    hinge_bin: str | None,
    initial_duo_display: str | None = None,
    install_app: bool = True,
) -> None:
    """flutter drive 오버헤드/행 없이 simctl로 Runner.app을 직접 설치·기동하고 TCP 훅으로 완료를 기다린다."""
    locale_list = _parse_csv(locales)
    shot_list = _parse_csv(spec.shots)
    expected_count = len(locale_list) * len(shot_list)
    server = _IosScreenshotHookServer(
        udid=udid,
        output_dir=output_dir,
        spec=spec,
        hinge_bin=hinge_bin,
        locales=locale_list,
        shots=shot_list,
        initial_duo_display=initial_duo_display,
    )
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    launched = False
    try:
        # iOS 시뮬레이터는 호스트 루프백(127.0.0.1)을 공유하므로 포트 포워딩이나 flutter drive가 필요 없다.
        if install_app:
            install_started = time.monotonic()
            # 부팅 직후 첫 대용량 디버그 앱(Firebase 포함) 설치는 xcode-27에서 3~5분 걸릴 수 있다.
            _run(["xcrun", "simctl", "install", udid, str(app_path)], timeout=480)
            print(f"[app] Runner.app 설치 완료 ({time.monotonic() - install_started:.1f}s)", flush=True)

        for attempt in range(2):
            if attempt > 0 or not install_app:
                _run_best_effort(
                    ["xcrun", "simctl", "terminate", udid, IOS_BUNDLE_ID],
                    timeout=60,
                )
            server.config_event.clear()
            server.done_event.clear()
            server.error_message = None
            server.captured_files.clear()
            launch_started = time.monotonic()
            _run(["xcrun", "simctl", "launch", udid, IOS_BUNDLE_ID], timeout=240)
            launched = True
            print(
                f"[app] Runner.app 기동 완료 ({time.monotonic() - launch_started:.1f}s), CONFIG 대기 중...",
                flush=True,
            )
            if not server.config_event.wait(timeout=180):
                if attempt == 0:
                    print(
                        f"[app] CONFIG 핸드셰이크 미수신 ({spec.name}), 1회 재시도합니다.",
                        flush=True,
                    )
                    continue
                raise RuntimeError(
                    f"앱 기동 후 180s 내 CONFIG 핸드셰이크를 받지 못했습니다 "
                    f"(target={spec.name}, udid={udid})."
                )
            print(
                f"[app] CONFIG 수신 완료 ({time.monotonic() - launch_started:.1f}s)",
                flush=True,
            )
            if not server.done_event.wait(timeout=240):
                raise RuntimeError(
                    f"CONFIG 수신 후 240s 내 DONE 신호를 받지 못했습니다 "
                    f"(target={spec.name}, udid={udid}, captured={len(server.captured_files)}/{expected_count})."
                )
            if server.error_message:
                raise RuntimeError(
                    f"스크린샷 테스트 실패 (target={spec.name}): {server.error_message}"
                )
            if len(server.captured_files) != expected_count:
                raise RuntimeError(
                    f"캡처 장수 불일치 (target={spec.name}): "
                    f"{len(server.captured_files)} != {expected_count}"
                )
            return
    finally:
        if launched:
            _run_best_effort(
                ["xcrun", "simctl", "terminate", udid, IOS_BUNDLE_ID],
                timeout=60,
            )
        server.shutdown()
        server.server_close()
        thread.join(timeout=5)


def _capture_group(
    specs: list[TargetSpec],
    *,
    simctl_data: dict,
    app_path: Path,
    output_dir: Path,
    locales: str,
    hinge_bin: str | None,
    keep_simulators: bool,
    reuse_existing: bool,
) -> None:
    first = specs[0]
    is_duo_group = any(spec.hinge_command is not None for spec in specs)
    if is_duo_group and not hinge_bin:
        raise RuntimeError(
            "iPhone Duo 타겟을 촬영하려면 'hinge' CLI가 필요합니다. "
            "`brew install artemnovichkov/tap/hinge`로 설치한 뒤 다시 실행하세요."
        )

    dt_name, dt_id, runtime_id = select_simulator_spec(simctl_data, first.device_name_candidates)
    print(
        f"\n=== [{first.group}] 시뮬레이터 준비: {dt_name} ({dt_id}) / {runtime_id} ===",
        flush=True,
    )
    created = False
    existing = find_existing_simulator(simctl_data, dt_id, runtime_id) if reuse_existing else None
    if existing is not None:
        existing_name, udid = existing
        print(f"[sim] 사전 생성 시뮬레이터 재사용: {existing_name} -> {udid}", flush=True)
    else:
        udid = _create_simulator(first.sim_name, dt_id, runtime_id)
        created = True
    try:
        _boot_simulator(udid)
        if is_duo_group:
            # 부팅 직후 홈 화면에서는 첫 폴드가 무시되는 시뮬레이터 버그를 피하기 위해 앱을 1회 연다.
            _run_best_effort(
                ["xcrun", "simctl", "launch", udid, "com.apple.Preferences"],
                timeout=240,
            )

        app_installed = False
        for spec in specs:
            print(f"\n--- [{spec.name}] 촬영 시작 (기대 {spec.expected_size[0]}x{spec.expected_size[1]}) ---", flush=True)
            active_display: str | None = None
            current_orientation: str | None = None
            if spec.hinge_command is not None:
                active_display, current_orientation = _apply_hinge_posture(
                    hinge_bin, udid, spec.hinge_command
                )
            if spec.hinge_command is None:
                if spec.orientation != "portrait":
                    _set_orientation(
                        udid,
                        spec.orientation,
                        spec.expected_size,
                        is_duo=False,
                        hinge_bin=hinge_bin,
                        preferred_display=active_display,
                    )
            elif current_orientation == spec.orientation:
                print(
                    f"[orient] 현재 방향({current_orientation})이 기대 방향과 일치해 회전을 생략합니다.",
                    flush=True,
                )
            else:
                _set_orientation(
                    udid,
                    spec.orientation,
                    spec.expected_size,
                    is_duo=True,
                    hinge_bin=hinge_bin,
                    preferred_display=active_display,
                )
            _run_app_ios(
                udid,
                app_path=app_path,
                output_dir=output_dir,
                spec=spec,
                locales=locales,
                hinge_bin=hinge_bin,
                initial_duo_display=active_display,
                install_app=not app_installed,
            )
            app_installed = True
    finally:
        _clear_status_bar(udid)
        _run_best_effort(["xcrun", "simctl", "shutdown", udid], timeout=90)
        if created and not keep_simulators:
            _run_best_effort(["xcrun", "simctl", "delete", udid], timeout=90)


def main(argv: list[str] | None = None) -> int:
    in_ci = os.environ.get("CI") == "true" or os.environ.get("GITHUB_ACTIONS") == "true"
    parser = argparse.ArgumentParser(description="iOS App Store 스크린샷 자동 캡처")
    parser.add_argument("--targets", default=DEFAULT_TARGETS)
    parser.add_argument("--locales", default="ko,en")
    parser.add_argument("--output-dir", type=Path, default=Path("out/screenshots/app_store"))
    parser.add_argument("--keep-simulators", action="store_true", help="종료 후 생성한 시뮬레이터 유지")
    parser.add_argument(
        "--reuse-existing",
        action=argparse.BooleanOptionalAction,
        default=in_ci,
        help="사전 생성된 동일 기기·런타임 시뮬레이터 재사용 (CI 환경 기본 활성)",
    )
    parser.add_argument("--skip-validate", action="store_true")
    args = parser.parse_args(argv)

    target_names = [t.strip() for t in args.targets.split(",") if t.strip()]
    unknown = [t for t in target_names if t not in TARGETS]
    if unknown:
        raise ValueError(f"지원하지 않는 타겟입니다: {unknown}")
    if not target_names:
        raise ValueError("최소 1개 이상의 타겟을 지정해야 합니다.")

    if sys.platform != "darwin":
        raise RuntimeError(
            "iOS 시뮬레이터 캡처는 macOS + Xcode 환경에서만 실행할 수 있습니다. "
            "Windows에서는 GitHub Actions `xcode-27` 워커(.github/workflows/screenshots.yml)를 사용하세요."
        )

    flutter = shutil.which("flutter")
    if not flutter:
        raise FileNotFoundError("flutter 실행 파일을 찾을 수 없습니다.")
    hinge_bin = shutil.which("hinge")
    if hinge_bin:
        print(f"[tool] hinge 확인 완료: {hinge_bin}", flush=True)
    else:
        print("[tool] 경고: hinge 미설치 (iPad 회전 폴백은 devicectl 사용, iPhone Duo는 필수)", flush=True)

    simctl_data = _load_simctl_metadata()
    if hinge_bin and any(TARGETS[name].hinge_command is not None for name in target_names):
        # 시뮬레이터 부팅 중 clang 컴파일 경합을 막기 위해 헬퍼를 먼저 빌드·캐시한다.
        _run([hinge_bin, "build-helper"], check=False)

    needs_devicectl = any(
        name == "ipad_13" or TARGETS[name].hinge_command is not None for name in target_names
    )
    warmup_proc: subprocess.Popen[bytes] | None = None
    warmup_started = 0.0
    if needs_devicectl:
        print("[warmup] devicectl 백그라운드 워밍업 시작", flush=True)
        warmup_started = time.monotonic()
        warmup_proc = subprocess.Popen(
            ["xcrun", "devicectl", "list", "devices", "-q"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    try:
        app_path = _build_debug_simulator_app(flutter)
    finally:
        if warmup_proc is not None:
            if warmup_proc.poll() is None:
                try:
                    warmup_proc.wait(timeout=30)
                except subprocess.TimeoutExpired:
                    warmup_proc.terminate()
                    try:
                        warmup_proc.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        warmup_proc.kill()
                        warmup_proc.wait(timeout=5)
                    print(
                        f"[warmup] devicectl 워밍업 시간 초과로 종료 ({time.monotonic() - warmup_started:.1f}s)",
                        flush=True,
                    )
                else:
                    print(
                        f"[warmup] devicectl 워밍업 완료 ({time.monotonic() - warmup_started:.1f}s, rc={warmup_proc.returncode})",
                        flush=True,
                    )
            else:
                print(
                    f"[warmup] devicectl 워밍업 완료 ({time.monotonic() - warmup_started:.1f}s, rc={warmup_proc.returncode})",
                    flush=True,
                )
    output_dir = args.output_dir if args.output_dir.is_absolute() else (REPO_ROOT / args.output_dir)

    # 요청 순서를 보존하면서 같은 시뮬레이터 그룹(iPhone Duo outer/inner)은 한 번만 부팅한다.
    groups: dict[str, list[TargetSpec]] = {}
    for name in target_names:
        spec = TARGETS[name]
        groups.setdefault(spec.group, []).append(spec)

    for group_specs in groups.values():
        _capture_group(
            group_specs,
            simctl_data=simctl_data,
            app_path=app_path,
            output_dir=output_dir,
            locales=args.locales,
            hinge_bin=hinge_bin,
            keep_simulators=args.keep_simulators,
            reuse_existing=args.reuse_existing,
        )

    if args.skip_validate:
        return 0

    selected = set(target_names)
    complete_categories: list[str] = []
    if "iphone_6_3" in selected:
        complete_categories.append("iphone_6_3")
    if "ipad_13" in selected:
        complete_categories.append("ipad_13")
    duo_complete = {"iphone_duo_outer", "iphone_duo_inner"}.issubset(selected)
    if duo_complete:
        complete_categories.append("iphone_duo")

    if not duo_complete and (selected & {"iphone_duo_outer", "iphone_duo_inner"}):
        partial_pngs: list[Path] = []
        duo_dirs = [output_dir / loc.strip() / "iphone_duo" for loc in args.locales.split(",") if loc.strip()]
        for duo_dir in duo_dirs:
            if duo_dir.is_dir():
                partial_pngs.extend(sorted(duo_dir.glob("*.png")))
        if partial_pngs:
            png_validate.batch_strip_alpha_to_rgb24(partial_pngs)
        print("[validate] iPhone Duo 일부만 실행되어 해당 PNG는 RGB24 변환만 수행했습니다.")

    if not complete_categories:
        return 0

    return png_validate.main(
        [
            "--store",
            "app_store",
            "--root",
            str(output_dir),
            "--locales",
            args.locales,
            "--categories",
            ",".join(complete_categories),
            "--convert",
        ]
    )


if __name__ == "__main__":
    raise SystemExit(main())
