"""run_ios.py의 시뮬레이터 선택 및 디스플레이 파싱 로직 단위 테스트."""

from __future__ import annotations

import json
import socket
import sys
import threading
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import run_ios  # noqa: E402


class RunIosTest(unittest.TestCase):
    def test_select_iphone_priority_order(self) -> None:
        simctl_data = {
            "devicetypes": [
                {
                    "name": "iPhone 16 Pro",
                    "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro",
                },
                {
                    "name": "iPhone 17 Pro",
                    "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro",
                },
            ],
            "runtimes": [
                {
                    "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-2",
                    "version": "27.2",
                    "isAvailable": True,
                    "supportedDeviceTypes": [
                        {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro"},
                        {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro"},
                    ],
                },
                {
                    "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-3",
                    "version": "27.3",
                    "isAvailable": True,
                    "supportedDeviceTypes": [
                        {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro"},
                    ],
                },
            ],
        }
        name, dt_id, rt_id = run_ios.select_simulator_spec(
            simctl_data,
            ("iPhone 18 Pro", "iPhone 17 Pro", "iPhone 16 Pro"),
        )
        self.assertEqual(name, "iPhone 17 Pro")
        self.assertEqual(dt_id, "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro")
        self.assertEqual(rt_id, "com.apple.CoreSimulator.SimRuntime.iOS-27-3")

    def test_select_skips_devicetype_without_compatible_runtime(self) -> None:
        simctl_data = {
            "devicetypes": [
                {
                    "name": "iPhone 18 Pro",
                    "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro",
                },
                {
                    "name": "iPhone 17 Pro",
                    "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro",
                },
            ],
            "runtimes": [
                {
                    "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-3",
                    "version": "27.3",
                    "isAvailable": True,
                    "supportedDeviceTypes": [
                        {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro"},
                    ],
                },
            ],
        }
        name, dt_id, rt_id = run_ios.select_simulator_spec(
            simctl_data,
            ("iPhone 18 Pro", "iPhone 17 Pro", "iPhone 16 Pro"),
        )
        self.assertEqual(name, "iPhone 17 Pro")
        self.assertEqual(dt_id, "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro")
        self.assertEqual(rt_id, "com.apple.CoreSimulator.SimRuntime.iOS-27-3")

    def test_select_rejects_runtime_missing_supported_device_types(self) -> None:
        simctl_data = {
            "devicetypes": [
                {
                    "name": "iPhone 17 Pro",
                    "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro",
                },
            ],
            "runtimes": [
                {
                    "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-3",
                    "version": "27.3",
                    "isAvailable": True,
                },
            ],
        }
        with self.assertRaises(RuntimeError):
            run_ios.select_simulator_spec(simctl_data, ("iPhone 17 Pro",))

    def test_select_ipad_pro_13_m5_over_m4(self) -> None:
        simctl_data = {
            "devicetypes": [
                {
                    "name": "iPad Pro 13-inch (M4)",
                    "identifier": "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M4",
                },
                {
                    "name": "iPad Pro 13-inch (M5)",
                    "identifier": "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5",
                },
            ],
            "runtimes": [
                {
                    "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-3",
                    "version": "27.3",
                    "isAvailable": True,
                    "supportedDeviceTypes": [
                        {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M4"},
                        {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5"},
                    ],
                },
            ],
        }
        name, dt_id, rt_id = run_ios.select_simulator_spec(
            simctl_data,
            ("iPad Pro 13-inch (M5)", "iPad Pro 13-inch (M4)", "iPad Pro 13-inch"),
        )
        self.assertEqual(name, "iPad Pro 13-inch (M5)")
        self.assertEqual(dt_id, "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5")
        self.assertEqual(rt_id, "com.apple.CoreSimulator.SimRuntime.iOS-27-3")

    def test_select_iphone_duo_split_runtime(self) -> None:
        simctl_data = {
            "devicetypes": [
                {
                    "name": "iPhone Duo",
                    "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-Duo",
                },
            ],
            "runtimes": [
                {
                    "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-3",
                    "version": "27.3",
                    "isAvailable": True,
                    "supportedDeviceTypes": [
                        {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro"},
                    ],
                },
                {
                    "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4",
                    "version": "27.2",
                    "isAvailable": True,
                    "supportedDeviceTypes": [
                        {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-Duo"},
                    ],
                },
            ],
        }
        name, dt_id, rt_id = run_ios.select_simulator_spec(simctl_data, ("iPhone Duo",))
        self.assertEqual(name, "iPhone Duo")
        self.assertEqual(dt_id, "com.apple.CoreSimulator.SimDeviceType.iPhone-Duo")
        self.assertEqual(rt_id, "com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4")

    def test_select_iphone_duo_unified_runtime(self) -> None:
        simctl_data = {
            "devicetypes": [
                {
                    "name": "iPhone Duo",
                    "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-Duo",
                },
            ],
            "runtimes": [
                {
                    "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4",
                    "version": "27.2",
                    "isAvailable": True,
                    "supportedDeviceTypes": [
                        {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-Duo"},
                    ],
                },
                {
                    "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-3",
                    "version": "27.3",
                    "isAvailable": True,
                    "supportedDeviceTypes": [
                        {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-Duo"},
                    ],
                },
            ],
        }
        name, dt_id, rt_id = run_ios.select_simulator_spec(simctl_data, ("iPhone Duo",))
        self.assertEqual(name, "iPhone Duo")
        self.assertEqual(dt_id, "com.apple.CoreSimulator.SimDeviceType.iPhone-Duo")
        self.assertEqual(rt_id, "com.apple.CoreSimulator.SimRuntime.iOS-27-3")

    def test_parse_enumerate_displays(self) -> None:
        sample = """
IO Ports:
    Port:
        UUID: 11111111-2222-3333-4444-555555555555
        Class: DisplayPort
        Display ID: 1
        Screen Size: 1398x2034
    Port:
        UUID: 99999999-8888-7777-6666-555555555555
        Class: AudioPort
    Port:
        UUID: AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE
        Class: DisplayPort
        Display ID: 3
        Screen Size: 2853x2007
    Port:
        UUID: 11111111-2222-3333-4444-555555555555
        Display: 1
"""
        displays = run_ios.parse_enumerate_displays(sample)
        self.assertIn("11111111-2222-3333-4444-555555555555", displays)
        self.assertIn("AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE", displays)
        self.assertIn("1", displays)
        self.assertIn("3", displays)
        self.assertNotIn("99999999-8888-7777-6666-555555555555", displays)
        self.assertNotIn("s", displays)
        self.assertEqual(len(displays), len(set(displays)))

    def test_find_existing_simulator_reuses_matching_device(self) -> None:
        rt_id = "com.apple.CoreSimulator.SimRuntime.iOS-27-2"
        dt_id = "com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro"
        simctl_data = {
            "devices": {
                rt_id: [
                    {
                        "name": "bapu_ss_iphone_6_3",
                        "udid": "TEMP-UDID",
                        "deviceTypeIdentifier": dt_id,
                        "isAvailable": True,
                        "state": "Booted",
                    },
                    {
                        "name": "iPhone 18 Pro",
                        "udid": "PRECREATED-UDID",
                        "deviceTypeIdentifier": dt_id,
                        "isAvailable": True,
                        "state": "Shutdown",
                    },
                ]
            }
        }
        found = run_ios.find_existing_simulator(simctl_data, dt_id, rt_id)
        self.assertEqual(found, ("iPhone 18 Pro", "PRECREATED-UDID"))

    def test_find_existing_simulator_returns_none_when_unavailable(self) -> None:
        rt_id = "com.apple.CoreSimulator.SimRuntime.iOS-27-2"
        dt_id = "com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro"
        simctl_data = {
            "devices": {
                rt_id: [
                    {
                        "name": "iPhone 18 Pro",
                        "udid": "UNAVAILABLE-UDID",
                        "deviceTypeIdentifier": dt_id,
                        "isAvailable": False,
                        "state": "Shutdown",
                    },
                ]
            }
        }
        self.assertIsNone(run_ios.find_existing_simulator(simctl_data, dt_id, rt_id))

    def test_parse_hinge_posture_display_uses_active_display(self) -> None:
        """activeDisplay 필드가 있으면 해당 디스플레이 이름을 반환한다."""
        self.assertEqual(
            run_ios.parse_hinge_posture_display('{"activeDisplay": "LCD", "displays": []}'),
            "LCD",
        )
        self.assertEqual(
            run_ios.parse_hinge_posture_display('{"activeDisplay": "LCD-1", "displays": []}'),
            "LCD-1",
        )

    def test_parse_hinge_posture_display_falls_back_to_displays_array(self) -> None:
        """activeDisplay가 null이면 displays 배열의 active=true 항목 이름을 반환한다."""
        sample = """
{
  "activeDisplay": null,
  "displays": [
    {"name": "LCD", "active": false},
    {"name": "LCD-1", "active": true}
  ]
}
"""
        self.assertEqual(run_ios.parse_hinge_posture_display(sample), "LCD-1")

    def test_parse_hinge_posture_display_returns_none_on_invalid_or_missing(self) -> None:
        """잘못된 JSON이거나 활성 디스플레이가 없으면 None을 반환한다."""
        self.assertIsNone(run_ios.parse_hinge_posture_display("not json"))
        self.assertIsNone(
            run_ios.parse_hinge_posture_display(
                '{"activeDisplay": null, "displays": [{"name": "LCD", "active": false}]}'
            )
        )

    def test_parse_hinge_posture_returns_display_and_orientation(self) -> None:
        """activeDisplay와 orientation을 튜플로 함께 반환한다."""
        sample = '{"activeDisplay": "LCD-1", "orientation": "portrait", "displays": []}'
        self.assertEqual(run_ios.parse_hinge_posture(sample), ("LCD-1", "portrait"))
        self.assertEqual(run_ios.parse_hinge_posture("invalid"), (None, None))
        self.assertEqual(
            run_ios.parse_hinge_posture('{"activeDisplay": "LCD", "orientation": "  "}'),
            ("LCD", None),
        )

    def test_iphone_duo_inner_target_uses_portrait_for_landscape_capture(self) -> None:
        """iPhone Duo 펼침 화면(LCD-1, rot90)은 portrait에서 2853x2007 가로로 캡처한다."""
        spec = run_ios.TARGETS["iphone_duo_inner"]
        self.assertEqual(spec.orientation, "portrait")
        self.assertEqual(spec.expected_size, (2853, 2007))

    def _send_hook_line(self, port: int, line: str) -> str:
        with socket.create_connection(("127.0.0.1", port), timeout=5) as sock:
            sock.sendall((line + "\n").encode("utf-8"))
            with sock.makefile("r", encoding="utf-8") as reader:
                return reader.readline().strip()

    def test_hook_server_config_and_done_handshake(self) -> None:
        """훅 서버는 CONFIG 후 DONE 수신 시 이벤트를 설정하고 OK를 반환한다."""
        server = run_ios._IosScreenshotHookServer(
            udid="TEST-UDID",
            output_dir=Path("."),
            spec=run_ios.TARGETS["iphone_6_3"],
            hinge_bin=None,
            locales=["ko"],
            shots=["01_home_light"],
            port=0,
        )
        port = server.server_address[1]
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            config_resp = self._send_hook_line(port, "CONFIG")
            self.assertEqual(
                json.loads(config_resp),
                {"locales": ["ko"], "shots": ["01_home_light"]},
            )
            self.assertTrue(server.config_event.is_set())
            self.assertFalse(server.done_event.is_set())

            done_resp = self._send_hook_line(port, "DONE")
            self.assertEqual(done_resp, "OK")
            self.assertTrue(server.done_event.is_set())
            self.assertIsNone(server.error_message)
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=5)

    def test_hook_server_config_and_fail_handshake(self) -> None:
        """훅 서버는 CONFIG 후 FAIL:<메시지> 수신 시 오류를 기록하고 done_event를 설정한다."""
        server = run_ios._IosScreenshotHookServer(
            udid="TEST-UDID",
            output_dir=Path("."),
            spec=run_ios.TARGETS["iphone_6_3"],
            hinge_bin=None,
            locales=["ko"],
            shots=["01_home_light"],
            port=0,
        )
        port = server.server_address[1]
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            self._send_hook_line(port, "CONFIG")
            self.assertTrue(server.config_event.is_set())

            fail_resp = self._send_hook_line(port, "FAIL:테스트 오류")
            self.assertEqual(fail_resp, "OK")
            self.assertTrue(server.done_event.is_set())
            self.assertEqual(server.error_message, "테스트 오류")
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=5)


if __name__ == "__main__":
    unittest.main()
