"""오픈소스 AOSP 에뮬레이터로 Android 스토어 스크린샷을 자동 캡처한다.

기본 시스템 이미지는 SystemUI(Demo Mode)를 유지하면서 Google APIs/Play Store를
제외한 가장 가벼운 오픈소스 AOSP 이미지(`system-images;android-37.0;default;x86_64`)를 쓴다.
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
import threading
import time
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))

import png_validate  # noqa: E402

DEFAULT_SYSTEM_IMAGE = "system-images;android-37.0;default;x86_64"
DEFAULT_SHOTS = "01_home_light,02_home_dark,03_next_week_light,04_operation_hours_light,05_drawer_light"
DEVICE_HOOK_PORT = 18765
DEBUG_APK_REL = Path("build/app/outputs/flutter-apk/app-debug.apk")
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
_DISPLAY_ID_RE = re.compile(r"Display\s+(\d+)\b")


def _find_android_sdk() -> Path:
    for env_key in ("ANDROID_SDK_ROOT", "ANDROID_HOME"):
        value = os.environ.get(env_key)
        if value and Path(value).is_dir():
            return Path(value)
    if sys.platform == "win32":
        local = os.environ.get("LOCALAPPDATA")
        if local:
            candidate = Path(local) / "Android" / "Sdk"
            if candidate.is_dir():
                return candidate
    home = Path.home()
    for candidate in (home / "Android" / "Sdk", home / "Library" / "Android" / "sdk"):
        if candidate.is_dir():
            return candidate
    raise FileNotFoundError("Android SDK 경로를 찾을 수 없습니다.")


def _find_tool(sdk: Path, *relative_candidates: str, fallback: str | None = None) -> str:
    for rel in relative_candidates:
        candidate = sdk / rel
        if candidate.is_file():
            return str(candidate)
    if fallback:
        found = shutil.which(fallback)
        if found:
            return found
    raise FileNotFoundError(f"필수 도구를 찾을 수 없습니다: {relative_candidates} / {fallback}")


def _run(
    cmd: list[str],
    *,
    env: dict[str, str] | None = None,
    cwd: Path | None = None,
    check: bool = True,
    capture: bool = False,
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
    )


def _find_android_cli(sdk: Path) -> str | None:
    for rel in ("cmdline-tools/latest/bin/android.bat", "cmdline-tools/latest/bin/android"):
        candidate = sdk / rel
        if candidate.is_file():
            return str(candidate)
    return shutil.which("android")


def _android_cli_supports_no_metrics(android_cli: str) -> bool:
    res = subprocess.run(
        [android_cli, "--help"],
        text=True,
        capture_output=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )
    return "--no-metrics" in f"{res.stdout}\n{res.stderr}"


def _ensure_system_image(sdk: Path, system_image: str) -> None:
    rel = Path(*system_image.split(";"))
    image_dir = sdk / rel
    if (image_dir / "system.img").is_file():
        print(f"[sdk] 시스템 이미지 확인 완료: {image_dir}", flush=True)
        return

    slash_pkg = system_image.replace(";", "/")
    android_cli = _find_android_cli(sdk)
    if android_cli:
        cmd = [android_cli]
        if _android_cli_supports_no_metrics(android_cli):
            cmd.append("--no-metrics")
        cmd.extend(["--sdk", str(sdk), "sdk", "install", slash_pkg])
        print(f"[sdk] 오픈소스 이미지 설치 시작: {slash_pkg}", flush=True)
        _run(cmd)
    else:
        sdkmanager = _find_tool(
            sdk,
            "cmdline-tools/latest/bin/sdkmanager.bat",
            "cmdline-tools/latest/bin/sdkmanager",
            fallback="sdkmanager",
        )
        print(f"[sdk] 오픈소스 이미지 설치 시작(sdkmanager): {system_image}", flush=True)
        # CI 환경에서 라이선스 프롬프트에 멈추지 않도록 자동 동의한다.
        subprocess.run(
            [sdkmanager, "--licenses"],
            input="y\n" * 20,
            text=True,
            check=False,
        )
        subprocess.run(
            [sdkmanager, system_image],
            input="y\n" * 20,
            text=True,
            check=True,
        )

    if not (image_dir / "system.img").is_file():
        raise RuntimeError(f"시스템 이미지 설치 후에도 system.img를 찾을 수 없습니다: {image_dir}")


def _find_avd_dir(avd_name: str, avdmanager: str | None = None) -> Path:
    """실제 생성된 AVD 디렉터리 경로를 `avdmanager list avd` 및 표준 경로에서 탐색한다."""
    if avdmanager:
        res = subprocess.run(
            [avdmanager, "list", "avd"],
            text=True,
            capture_output=True,
            encoding="utf-8",
            errors="replace",
            check=False,
        )
        if res.returncode == 0:
            current_name: str | None = None
            for line in res.stdout.splitlines():
                stripped = line.strip()
                if stripped.startswith("Name:"):
                    current_name = stripped.split(":", 1)[1].strip()
                elif stripped.startswith("Path:") and current_name == avd_name:
                    candidate = Path(stripped.split(":", 1)[1].strip())
                    if (candidate / "config.ini").is_file():
                        return candidate

    candidates: list[Path] = []
    avd_home = os.environ.get("ANDROID_AVD_HOME")
    if avd_home:
        candidates.append(Path(avd_home))
    user_home = os.environ.get("ANDROID_USER_HOME")
    if user_home:
        candidates.append(Path(user_home) / "avd")
    xdg_config = os.environ.get("XDG_CONFIG_HOME")
    if xdg_config:
        candidates.append(Path(xdg_config) / ".android" / "avd")
    candidates.append(Path.home() / ".config" / ".android" / "avd")
    candidates.append(Path.home() / ".android" / "avd")

    for base in candidates:
        avd_dir = base / f"{avd_name}.avd"
        if (avd_dir / "config.ini").is_file():
            return avd_dir

    fallback_base = Path(avd_home) if avd_home else Path.home() / ".android" / "avd"
    return fallback_base / f"{avd_name}.avd"


def _cleanup_avd_snapshots(avd_dir: Path) -> None:
    """AVD의 snapshots 디렉터리를 정리한다.

    Android 37.0 에뮬레이터는 -no-snapshot 및 config.ini 비활성화 상태에서도
    런타임 RAM 백킹 파일(snapshots/default_boot/ram.img, 약 4GB)을 생성하고
    종료 후 남겨두므로, 에뮬레이터 종료 직후 재시도하며 삭제한다.
    """
    snapshots_dir = avd_dir / "snapshots"
    if not snapshots_dir.is_dir():
        return
    last_error: Exception | None = None
    for attempt in range(10):
        try:
            shutil.rmtree(snapshots_dir)
            print(f"[avd] 스냅샷 정리 완료: {snapshots_dir}", flush=True)
            return
        except Exception as exc:
            last_error = exc
            if attempt < 9:
                time.sleep(0.5)
    print(f"[avd] 경고: 스냅샷 정리 실패 ({snapshots_dir}): {last_error}", file=sys.stderr, flush=True)


def _patch_config_ini(config_path: Path, updates: dict[str, str]) -> None:
    if not config_path.is_file():
        raise FileNotFoundError(f"AVD config.ini를 찾을 수 없습니다: {config_path}")
    lines = config_path.read_text(encoding="utf-8").splitlines()
    remaining = dict(updates)
    new_lines: list[str] = []
    for line in lines:
        if "=" in line and not line.lstrip().startswith("#"):
            key = line.split("=", 1)[0].strip()
            if key in remaining:
                new_lines.append(f"{key}={remaining.pop(key)}")
                continue
        new_lines.append(line)
    for key, value in remaining.items():
        new_lines.append(f"{key}={value}")
    config_path.write_text("\n".join(new_lines) + "\n", encoding="utf-8")


def _ensure_avd(
    avdmanager: str,
    avd_name: str,
    device_id: str,
    system_image: str,
    gpu_mode: str = "auto",
) -> Path:
    tag = system_image.split(";")[2]
    print(f"[avd] 생성/갱신: {avd_name} (device={device_id}, image={system_image})", flush=True)
    subprocess.run(
        [
            avdmanager,
            "create",
            "avd",
            "-n",
            avd_name,
            "-k",
            system_image,
            "-d",
            device_id,
            "-g",
            tag,
            "--force",
        ],
        input="no\n",
        text=True,
        check=True,
    )
    avd_dir = _find_avd_dir(avd_name, avdmanager)
    config_path = avd_dir / "config.ini"
    updates = {
        "hw.keyboard": "yes",
        "hw.gpu.enabled": "yes",
        "hw.gpu.mode": gpu_mode,
        "hw.ramSize": "2048",
        "showDeviceFrame": "no",
        "fastboot.forceFastBoot": "no",
        "fastboot.forceColdBoot": "yes",
        "fastboot.forceChosenSnapshotBoot": "no",
        "firstboot.bootFromDownloadableSnapshot": "no",
        "firstboot.bootFromLocalSnapshot": "no",
        "firstboot.saveToLocalSnapshot": "no",
    }
    if avd_name == "bapu_ss_phone":
        updates.update(
            {
                "hw.lcd.width": "1440",
                "hw.lcd.height": "2560",
                "hw.lcd.density": "560",
                "skin.name": "1440x2560",
                "skin.dynamic": "yes",
            }
        )
    elif avd_name == "bapu_ss_foldable_outer":
        # 오픈소스 AOSP default 이미지에는 듀얼 디스플레이 devicestate 설정이 없어
        # foldable_4_3 접힘 외부 화면 규격(1260x2016 @ 420 dpi)을 전용 AVD로 맞춘다.
        updates.update(
            {
                "hw.lcd.width": "1260",
                "hw.lcd.height": "2016",
                "hw.lcd.density": "420",
                "skin.name": "1260x2016",
                "skin.dynamic": "yes",
            }
        )
    _patch_config_ini(config_path, updates)
    _cleanup_avd_snapshots(avd_dir)
    return avd_dir


def _adb_shell(adb: str, serial: str, *args: str, check: bool = True) -> str:
    res = subprocess.run(
        [adb, "-s", serial, "shell", *args],
        text=True,
        capture_output=True,
        encoding="utf-8",
        errors="replace",
        check=check,
    )
    return res.stdout.strip()


def _wait_for_boot(adb: str, serial: str, timeout_s: int = 240) -> None:
    print(f"[emu] 부팅 대기 중 ({serial})...", flush=True)
    _run([adb, "-s", serial, "wait-for-device"])
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        booted = _adb_shell(adb, serial, "getprop", "sys.boot_completed", check=False)
        anim = _adb_shell(adb, serial, "getprop", "init.svc.bootanim", check=False)
        if booted == "1" and anim in ("stopped", ""):
            print(f"[emu] 부팅 완료 ({serial})", flush=True)
            time.sleep(1)
            return
        time.sleep(1)
    raise TimeoutError(f"에뮬레이터 부팅 시간 초과 ({timeout_s}초): {serial}")


def _apply_demo_mode(adb: str, serial: str) -> None:
    """단일 adb shell 호출로 Demo Mode를 적용한다.

    exit -> enter로 이전 상태를 비운 뒤 나머지 5개 브로드캐스트를 병렬 전송해
    ART 프로세스 순차 기동 대기 시간을 줄인다.
    """
    script = (
        "settings put global sysui_demo_allowed 1; "
        "am broadcast -a com.android.systemui.demo -e command exit; "
        "am broadcast -a com.android.systemui.demo -e command enter; "
        "am broadcast -a com.android.systemui.demo -e command clock -e hhmm 0941 & "
        "am broadcast -a com.android.systemui.demo -e command battery -e level 100 -e plugged false & "
        "am broadcast -a com.android.systemui.demo -e command network "
        "-e airplane hide -e wifi show -e level 4 -e fully true -e mobile hide & "
        "am broadcast -a com.android.systemui.demo -e command notifications -e visible false & "
        "am broadcast -a com.android.systemui.demo -e command status "
        "-e volume hide -e alarm hide -e sync hide -e bluetooth hide "
        "-e location hide -e mute hide -e speakerphone hide & "
        "wait"
    )
    _adb_shell(adb, serial, "sh", "-c", script, check=False)


def _configure_device(adb: str, serial: str) -> None:
    """부팅 직후 기본 기기 설정만 적용한다(Demo Mode 브로드캐스트는 첫 캡처 직전 1회 실행)."""
    commands = [
        "settings put global stay_on_while_plugged_in 3",
        "settings put global sysui_demo_allowed 1",
        "input keyevent KEYCODE_WAKEUP",
        "wm dismiss-keyguard",
        "settings put global window_animation_scale 1",
        "settings put global transition_animation_scale 1",
        "settings put global animator_duration_scale 1",
        # 전체 화면/제스처 내비게이션으로 전환해 3버튼 바 공간 낭비를 없앤다.
        "cmd overlay enable com.android.internal.systemui.navbar.gestural",
    ]
    _adb_shell(adb, serial, "sh", "-c", "; ".join(commands), check=False)


def _exit_demo_mode(adb: str, serial: str) -> None:
    _adb_shell(adb, serial, "am", "broadcast", "-a", "com.android.systemui.demo", "-e", "command", "exit", check=False)


def _get_surfaceflinger_display_ids(adb: str, serial: str) -> list[str]:
    output = _adb_shell(adb, serial, "dumpsys", "SurfaceFlinger", "--display-id", check=False)
    return _DISPLAY_ID_RE.findall(output)


def _capture_png_bytes(adb: str, serial: str, display_id: str | None) -> bytes:
    cmd = [adb, "-s", serial, "exec-out", "screencap"]
    if display_id:
        cmd.extend(["-d", display_id])
    cmd.append("-p")
    result = subprocess.run(cmd, check=False, capture_output=True)
    if result.returncode != 0:
        err = result.stderr.decode("utf-8", errors="replace").strip()
        raise RuntimeError(f"adb screencap 실패 (exit {result.returncode}): {err}")
    if not result.stdout.startswith(PNG_SIGNATURE):
        raise RuntimeError("adb screencap 출력이 유효한 PNG가 아닙니다.")
    return result.stdout


class _ScreenshotHookServer(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True

    def __init__(
        self,
        *,
        adb: str,
        serial: str,
        output_dir: Path,
        category: str,
        prefix: str,
        display_id: str | None,
        locales: list[str],
        shots: list[str],
    ) -> None:
        self.adb = adb
        self.serial = serial
        self.output_dir = output_dir
        self.category = category
        self.prefix = prefix
        self.display_id = display_id
        self.locales = locales
        self.shots = shots
        self._lock = threading.Lock()
        self._first_shot = True
        self.captured_files: list[Path] = []
        super().__init__(("127.0.0.1", 0), _ScreenshotHookHandler)


class _ScreenshotHookHandler(socketserver.StreamRequestHandler):
    def handle(self) -> None:
        raw_line = self.rfile.readline()
        if not raw_line:
            return
        name = raw_line.decode("utf-8", errors="replace").strip()
        srv: _ScreenshotHookServer = self.server  # type: ignore[assignment]
        if name == "CONFIG":
            payload = json.dumps({"locales": srv.locales, "shots": srv.shots}) + "\n"
            self.wfile.write(payload.encode("utf-8"))
            self.wfile.flush()
            return
        if name == "DONE" or name.startswith("FAIL:"):
            self.wfile.write(b"OK\n")
            self.wfile.flush()
            return
        try:
            if "/" in name:
                locale, shot = name.split("/", 1)
            else:
                locale, shot = "ko", name
            out_file = srv.output_dir / locale / srv.category / f"{srv.prefix}{shot}.png"
            out_file.parent.mkdir(parents=True, exist_ok=True)
            with srv._lock:
                if srv._first_shot:
                    # 앱 기동 직후 SystemUI가 안정된 시점에 Demo Mode를 한 번 더 적용한다.
                    _apply_demo_mode(srv.adb, srv.serial)
                    time.sleep(0.35)
                    srv._first_shot = False
                data = _capture_png_bytes(srv.adb, srv.serial, srv.display_id)
                tmp_path = out_file.with_suffix(f"{out_file.suffix}.tmp.{os.getpid()}")
                tmp_path.write_bytes(data)
                os.replace(tmp_path, out_file)
                srv.captured_files.append(out_file)
            print(
                f"[screenshot] saved {out_file} ({len(data)} bytes, display={srv.display_id or 'default'})",
                flush=True,
            )
            self.wfile.write(b"OK\n")
            self.wfile.flush()
        except Exception as exc:
            msg = str(exc).replace("\n", " ")
            print(f"[screenshot] ERROR ({name}): {msg}", file=sys.stderr, flush=True)
            self.wfile.write(f"ERR:{msg}\n".encode("utf-8"))
            self.wfile.flush()


_ABI_TO_TARGET_PLATFORM = {
    "x86_64": "android-x64",
    "arm64-v8a": "android-arm64",
    "armeabi-v7a": "android-arm",
}


def _build_debug_apk(flutter: str, system_image: str) -> Path:
    """모든 AVD 타겟에서 재사용할 스크린샷 테스트용 디버그 APK를 1회 빌드한다."""
    cmd = [
        flutter,
        "build",
        "apk",
        "--debug",
        "--no-pub",
        "--target=integration_test/screenshot_test.dart",
        f"--dart-define=SCREENSHOT_HOOK_PORT={DEVICE_HOOK_PORT}",
    ]
    abi = system_image.split(";")[-1]
    target_platform = _ABI_TO_TARGET_PLATFORM.get(abi)
    if target_platform:
        cmd.append(f"--target-platform={target_platform}")
    print("\n=== 디버그 APK 1회 빌드 시작 ===", flush=True)
    _run(cmd, cwd=REPO_ROOT)
    apk_path = REPO_ROOT / DEBUG_APK_REL
    if not apk_path.is_file():
        raise FileNotFoundError(f"빌드된 디버그 APK를 찾을 수 없습니다: {apk_path}")
    print(f"[build] APK 준비 완료: {apk_path}", flush=True)
    return apk_path


def _parse_csv(raw: str) -> list[str]:
    return [part.strip() for part in raw.split(",") if part.strip()]


def _run_drive(
    flutter: str,
    adb: str,
    serial: str,
    *,
    apk_path: Path,
    output_dir: Path,
    category: str,
    prefix: str,
    locales: str,
    shots: str,
    display_id: str | None = None,
) -> None:
    server = _ScreenshotHookServer(
        adb=adb,
        serial=serial,
        output_dir=output_dir,
        category=category,
        prefix=prefix,
        display_id=display_id,
        locales=_parse_csv(locales),
        shots=_parse_csv(shots),
    )
    host_port = server.server_address[1]
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    _run([adb, "-s", serial, "reverse", f"tcp:{DEVICE_HOOK_PORT}", f"tcp:{host_port}"])
    try:
        env = os.environ.copy()
        env["SCREENSHOT_USE_HOOK"] = "1"
        cmd = [
            flutter,
            "drive",
            "--debug",
            "--no-pub",
            f"--use-application-binary={apk_path}",
            "--driver=test_driver/integration_test.dart",
            "--target=integration_test/screenshot_test.dart",
            "-d",
            serial,
        ]
        _run(cmd, env=env, cwd=REPO_ROOT)
    finally:
        subprocess.run(
            [adb, "-s", serial, "reverse", "--remove", f"tcp:{DEVICE_HOOK_PORT}"],
            check=False,
            capture_output=True,
        )
        server.shutdown()
        server.server_close()
        thread.join(timeout=5)


def _print_wm_size(adb: str, serial: str, label: str) -> None:
    wm_size = _adb_shell(adb, serial, "wm", "size", check=False)
    wm_density = _adb_shell(adb, serial, "wm", "density", check=False)
    ids = _get_surfaceflinger_display_ids(adb, serial)
    print(f"[emu] {label} | {wm_size} | {wm_density} | displays={ids}", flush=True)


def _stop_emulator(adb: str, serial: str, proc: subprocess.Popen[bytes]) -> None:
    try:
        subprocess.run([adb, "-s", serial, "emu", "kill"], check=False, capture_output=True)
        proc.wait(timeout=20)
    except Exception:
        proc.kill()
        try:
            proc.wait(timeout=10)
        except Exception:
            pass


def _capture_target(
    target: str,
    *,
    adb: str,
    emulator: str,
    avdmanager: str,
    flutter: str,
    apk_path: Path,
    system_image: str,
    output_dir: Path,
    locales: str,
    port: int,
    show_window: bool,
    gpu_mode: str,
) -> None:
    serial = f"emulator-{port}"
    spec = {
        "phone": ("bapu_ss_phone", "medium_phone"),
        "foldable_1_1": ("bapu_ss_foldable_1_1", "foldable_1_1"),
        "foldable_4_3": ("bapu_ss_foldable_4_3", "foldable_4_3"),
        "foldable_outer": ("bapu_ss_foldable_outer", "medium_phone"),
    }[target]
    avd_name, device_id = spec
    avd_dir = _ensure_avd(avdmanager, avd_name, device_id, system_image, gpu_mode=gpu_mode)

    emu_cmd = [
        emulator,
        "-avd",
        avd_name,
        "-port",
        str(port),
        "-no-audio",
        "-no-boot-anim",
        "-no-snapshot",
        "-gpu",
        gpu_mode,
    ]
    if not show_window:
        emu_cmd.append("-no-window")

    print(f"\n=== [{target}] 에뮬레이터 시작: {' '.join(emu_cmd)} ===", flush=True)
    proc = subprocess.Popen(emu_cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        _wait_for_boot(adb, serial)

        if target == "phone":
            _configure_device(adb, serial)
            _print_wm_size(adb, serial, "phone initial")
            _run_drive(
                flutter,
                adb,
                serial,
                apk_path=apk_path,
                output_dir=output_dir,
                category="phone",
                prefix="",
                locales=locales,
                shots=DEFAULT_SHOTS,
            )
        elif target == "foldable_1_1":
            _run([adb, "-s", serial, "emu", "unfold"], check=False)
            time.sleep(2)
            _configure_device(adb, serial)
            _print_wm_size(adb, serial, "foldable_1_1 unfolded")
            ids = _get_surfaceflinger_display_ids(adb, serial)
            _run_drive(
                flutter,
                adb,
                serial,
                apk_path=apk_path,
                output_dir=output_dir,
                category="foldable",
                prefix="01_square_1x1_",
                locales=locales,
                shots="01_home_light,02_home_dark",
                display_id=ids[0] if ids else None,
            )
        elif target == "foldable_4_3":
            _run([adb, "-s", serial, "emu", "unfold"], check=False)
            _adb_shell(adb, serial, "wm", "user-rotation", "lock", "0", check=False)
            time.sleep(2)
            _configure_device(adb, serial)
            _print_wm_size(adb, serial, "foldable_4_3 unfolded")
            unfolded_ids = _get_surfaceflinger_display_ids(adb, serial)
            _run_drive(
                flutter,
                adb,
                serial,
                apk_path=apk_path,
                output_dir=output_dir,
                category="foldable",
                prefix="02_wide_4x3_",
                locales=locales,
                shots="01_home_light,03_next_week_light",
                display_id=unfolded_ids[0] if unfolded_ids else None,
            )
        elif target == "foldable_outer":
            _configure_device(adb, serial)
            _print_wm_size(adb, serial, "foldable_outer initial")
            _run_drive(
                flutter,
                adb,
                serial,
                apk_path=apk_path,
                output_dir=output_dir,
                category="foldable",
                prefix="03_outer_10x16_",
                locales=locales,
                shots="01_home_light",
            )
        _exit_demo_mode(adb, serial)
    finally:
        _stop_emulator(adb, serial, proc)
        _cleanup_avd_snapshots(avd_dir)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Android 스토어 스크린샷 자동 캡처")
    parser.add_argument("--targets", default="phone,foldable_1_1,foldable_4_3,foldable_outer")
    parser.add_argument("--locales", default="ko,en")
    parser.add_argument("--system-image", default=DEFAULT_SYSTEM_IMAGE)
    parser.add_argument("--output-dir", type=Path, default=Path("out/screenshots/google_play"))
    parser.add_argument("--port", type=int, default=5584)
    parser.add_argument(
        "--gpu",
        default="auto",
        help="에뮬레이터 GPU 모드 (기본 auto, 물리 GPU 없는 CI에서는 swiftshader_indirect 지정)",
    )
    parser.add_argument("--window", action="store_true", help="에뮬레이터 창 표시")
    parser.add_argument("--build-only", action="store_true", help="단일 ABI 디버그 APK만 빌드하고 종료")
    parser.add_argument("--apk", type=Path, default=None, help="사전 빌드된 디버그 APK 경로")
    parser.add_argument("--skip-validate", action="store_true")
    args = parser.parse_args(argv)

    if args.build_only and args.apk is not None:
        raise ValueError("--build-only와 --apk는 동시에 지정할 수 없습니다.")

    flutter = shutil.which("flutter") or shutil.which("flutter.bat")
    if not flutter:
        raise FileNotFoundError("flutter 실행 파일을 찾을 수 없습니다.")

    if args.build_only:
        _build_debug_apk(flutter, args.system_image)
        return 0

    gpu_mode = args.gpu

    targets = [t.strip() for t in args.targets.split(",") if t.strip()]
    valid_targets = {"phone", "foldable_1_1", "foldable_4_3", "foldable_outer"}
    unknown = [t for t in targets if t not in valid_targets]
    if unknown:
        raise ValueError(f"지원하지 않는 타겟입니다: {unknown}")

    sdk = _find_android_sdk()
    adb = _find_tool(sdk, "platform-tools/adb.exe", "platform-tools/adb", fallback="adb")
    emulator = _find_tool(sdk, "emulator/emulator.exe", "emulator/emulator", fallback="emulator")
    avdmanager = _find_tool(
        sdk,
        "cmdline-tools/latest/bin/avdmanager.bat",
        "cmdline-tools/latest/bin/avdmanager",
        fallback="avdmanager",
    )

    _ensure_system_image(sdk, args.system_image)
    if args.apk is not None:
        apk_path = args.apk if args.apk.is_absolute() else (REPO_ROOT / args.apk)
        if not apk_path.is_file():
            raise FileNotFoundError(f"지정한 사전 빌드 APK를 찾을 수 없습니다: {apk_path}")
        print(f"[build] 사전 빌드 APK 재사용: {apk_path}", flush=True)
    else:
        apk_path = _build_debug_apk(flutter, args.system_image)

    output_dir = args.output_dir if args.output_dir.is_absolute() else (REPO_ROOT / args.output_dir)
    for target in targets:
        _capture_target(
            target,
            adb=adb,
            emulator=emulator,
            avdmanager=avdmanager,
            flutter=flutter,
            apk_path=apk_path,
            system_image=args.system_image,
            output_dir=output_dir,
            locales=args.locales,
            port=args.port,
            show_window=args.window,
            gpu_mode=gpu_mode,
        )

    if args.skip_validate:
        return 0

    selected = set(targets)
    foldable_targets = {"foldable_1_1", "foldable_4_3", "foldable_outer"}
    categories: list[str] = []
    if "phone" in selected:
        categories.append("phone")
    foldable_complete = foldable_targets.issubset(selected)
    if foldable_complete:
        categories.append("foldable")

    if not foldable_complete and (selected & foldable_targets):
        partial_pngs: list[Path] = []
        for loc in (part.strip() for part in args.locales.split(",") if part.strip()):
            foldable_dir = output_dir / loc / "foldable"
            if foldable_dir.is_dir():
                partial_pngs.extend(sorted(foldable_dir.glob("*.png")))
        if partial_pngs:
            png_validate.batch_strip_alpha_to_rgb24(partial_pngs)
        print("[validate] 폴더블 일부만 실행되어 해당 PNG는 RGB24 변환만 수행했습니다.")

    if not categories:
        return 0

    return png_validate.main(
        [
            "--store",
            "google_play",
            "--root",
            str(output_dir),
            "--locales",
            args.locales,
            "--categories",
            ",".join(categories),
            "--convert",
        ]
    )


if __name__ == "__main__":
    raise SystemExit(main())
