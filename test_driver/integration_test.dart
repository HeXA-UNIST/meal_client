import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

const _pngSignature = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

bool _hasPngSignature(List<int> bytes) {
  if (bytes.length < _pngSignature.length) return false;
  for (var i = 0; i < _pngSignature.length; i++) {
    if (bytes[i] != _pngSignature[i]) return false;
  }
  return true;
}

Future<void> main() async {
  // 호스트 TCP 훅이 라이브 캡처를 전담하는 경우에는 onScreenshot 콜백을 생략한다.
  if (Platform.environment['SCREENSHOT_USE_HOOK'] == '1') {
    await integrationDriver();
    return;
  }

  final outputDir =
      Platform.environment['SCREENSHOT_OUTPUT_DIR'] ??
      'out/screenshots/google_play';
  final category = Platform.environment['SCREENSHOT_CATEGORY'] ?? 'phone';
  final prefix = Platform.environment['SCREENSHOT_PREFIX'] ?? '';
  final deviceId = Platform.environment['SCREENSHOT_DEVICE_ID'];
  final adbPath = Platform.environment['ADB_PATH'] ?? 'adb';
  final captureMode =
      Platform.environment['SCREENSHOT_CAPTURE_MODE'] ??
      (deviceId != null && deviceId.isNotEmpty ? 'adb' : 'flutter');

  await integrationDriver(
    onScreenshot:
        (
          String name,
          List<int> screenshotBytes, [
          Map<String, Object?>? args,
        ]) async {
          final slashIndex = name.indexOf('/');
          final locale = slashIndex > 0 ? name.substring(0, slashIndex) : 'ko';
          final shot = slashIndex > 0 ? name.substring(slashIndex + 1) : name;

          final outFile = File('$outputDir/$locale/$category/$prefix$shot.png');
          await outFile.parent.create(recursive: true);

          final List<int> bytes;
          if (captureMode == 'adb') {
            if (deviceId == null || deviceId.isEmpty) {
              throw StateError(
                'SCREENSHOT_CAPTURE_MODE=adb일 때는 SCREENSHOT_DEVICE_ID가 필요합니다.',
              );
            }
            // Windows에서 바이너리 PNG가 깨지지 않도록 stdoutEncoding을 null로 둔다.
            final result = await Process.run(adbPath, [
              '-s',
              deviceId,
              'exec-out',
              'screencap',
              '-p',
            ], stdoutEncoding: null);
            if (result.exitCode != 0) {
              throw StateError(
                'adb screencap 실패 (exit ${result.exitCode}): ${result.stderr}',
              );
            }
            bytes = result.stdout as List<int>;
          } else {
            bytes = screenshotBytes;
          }

          if (!_hasPngSignature(bytes)) {
            throw StateError('캡처 결과가 유효한 PNG가 아닙니다: ${outFile.path}');
          }

          await outFile.writeAsBytes(bytes, flush: true);
          stdout.writeln(
            '[screenshot] saved ${outFile.path} (${bytes.length} bytes, mode=$captureMode)',
          );
          return true;
        },
  );
}
