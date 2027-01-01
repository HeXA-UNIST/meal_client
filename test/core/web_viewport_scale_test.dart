import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meal_client/core/web_viewport_scale.dart';

void main() {
  group('resolveWebViewportScale', () {
    test('비정상 크기나 좁거나 낮은 뷰포트는 배율 1.0을 반환한다', () {
      const unscaledSizes = [
        Size.zero,
        Size(-1200, 800),
        Size(double.infinity, 800),
        Size(double.nan, 800),
        Size(390, 844),
        Size(840, 700),
        Size(960, 700),
        Size(1440, 500),
      ];

      for (final size in unscaledSizes) {
        expect(resolveWebViewportScale(size), 1.0, reason: 'size=$size');
      }
    });

    test('폭과 높이 중 작은 비율의 제곱근을 0.01 단위로 내린다', () {
      expect(resolveWebViewportScale(const Size(979, 700)), 1.00);
      expect(resolveWebViewportScale(const Size(980, 700)), 1.01);
      expect(resolveWebViewportScale(const Size(1008, 588)), 1.02);
      expect(resolveWebViewportScale(const Size(1280, 640)), 1.06);
      expect(resolveWebViewportScale(const Size(1200, 700)), 1.11);
      expect(resolveWebViewportScale(const Size(1440, 900)), 1.22);
    });

    test('각 배율 경계에서 정확히 한 단계 올라가고 1.25를 넘지 않는다', () {
      for (var step = 101; step <= 125; step++) {
        final scale = step / 100;
        final width = 960 * scale * scale;
        final height = 560 * scale * scale;
        expect(resolveWebViewportScale(Size(width, height)), scale);
        expect(
          resolveWebViewportScale(Size(width - 0.01, height)),
          (step - 1) / 100,
        );
        expect(
          resolveWebViewportScale(Size(width, height - 0.01)),
          (step - 1) / 100,
        );
      }
      expect(resolveWebViewportScale(const Size(1920, 950)), 1.25);
    });

    test('확대 후 논리 크기가 최소 기준(960×560) 아래로 내려가지 않는다', () {
      for (var w = 960.0; w <= 2000.0; w += 17.0) {
        for (var h = 560.0; h <= 1200.0; h += 23.0) {
          final scale = resolveWebViewportScale(Size(w, h));
          expect(w / scale, greaterThanOrEqualTo(960.0 - 1e-6));
          expect(h / scale, greaterThanOrEqualTo(560.0 - 1e-6));
        }
      }
    });
  });

  group('WebViewportScaler', () {
    testWidgets('enabled가 false이면 MediaQuery를 변경하지 않는다', (tester) async {
      MediaQueryData? observed;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(1920, 1080),
            devicePixelRatio: 2.0,
            padding: EdgeInsets.all(20),
          ),
          child: WebViewportScaler(
            enabled: false,
            child: _MediaQueryProbe(onBuild: (data) => observed = data),
          ),
        ),
      );

      expect(observed, isNotNull);
      expect(observed!.size, const Size(1920, 1080));
      expect(observed!.devicePixelRatio, 2.0);
      expect(observed!.padding, const EdgeInsets.all(20));
    });

    testWidgets('enabled가 true이면 MediaQuery·레이아웃 제약·우측 하단 히트 테스트를 보정한다', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1500, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      MediaQueryData? observed;
      BoxConstraints? observedConstraints;
      var tapped = false;
      const customTextScaler = TextScaler.linear(1.1);

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(1500, 900),
              devicePixelRatio: 2.0,
              padding: EdgeInsets.all(20),
              viewPadding: EdgeInsets.all(20),
              viewInsets: EdgeInsets.only(bottom: 40),
              systemGestureInsets: EdgeInsets.symmetric(horizontal: 10),
              textScaler: customTextScaler,
            ),
            child: WebViewportScaler(
              enabled: true,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  observed = MediaQuery.of(context);
                  observedConstraints = constraints;
                  return Align(
                    alignment: Alignment.bottomRight,
                    child: SizedBox(
                      width: 120,
                      height: 60,
                      child: ElevatedButton(
                        onPressed: () => tapped = true,
                        child: const Text('하단 버튼'),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      expect(observed, isNotNull);
      expect(observed!.size, const Size(1200, 720));
      expect(observed!.devicePixelRatio, 2.5);
      expect(observed!.padding, const EdgeInsets.all(16));
      expect(observed!.viewPadding, const EdgeInsets.all(16));
      expect(observed!.viewInsets, const EdgeInsets.only(bottom: 32));
      expect(
        observed!.systemGestureInsets,
        const EdgeInsets.symmetric(horizontal: 8),
      );
      expect(observed!.textScaler, customTextScaler);
      expect(observedConstraints!.maxWidth, 1200);
      expect(observedConstraints!.maxHeight, 720);

      final buttonRect = tester.getRect(find.byType(ElevatedButton));
      expect(buttonRect.right, closeTo(1500, 1e-3));
      expect(buttonRect.bottom, closeTo(900, 1e-3));

      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();
      expect(tapped, isTrue);
    });

    testWidgets('배율 1.0과 1.25 경계를 오가도 하위 StatefulWidget 상태가 유지된다', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(900, 700);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(builder: _scalerBuilder, home: _CounterWidget()),
      );

      expect(find.text('0'), findsOneWidget);
      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();
      expect(find.text('1'), findsOneWidget);

      tester.view.physicalSize = const Size(1500, 900);
      await tester.pump();
      expect(find.text('1'), findsOneWidget);

      tester.view.physicalSize = const Size(900, 700);
      await tester.pump();
      expect(find.text('1'), findsOneWidget);
    });
  });
}

Widget _scalerBuilder(BuildContext context, Widget? child) {
  return WebViewportScaler(enabled: true, child: child!);
}

class _MediaQueryProbe extends StatelessWidget {
  const _MediaQueryProbe({required this.onBuild});

  final ValueChanged<MediaQueryData>? onBuild;

  @override
  Widget build(BuildContext context) {
    onBuild?.call(MediaQuery.of(context));
    return const SizedBox.shrink();
  }
}

class _CounterWidget extends StatefulWidget {
  const _CounterWidget();

  @override
  State<_CounterWidget> createState() => _CounterWidgetState();
}

class _CounterWidgetState extends State<_CounterWidget> {
  int _count = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () => setState(() => _count++),
          child: Text('$_count'),
        ),
      ),
    );
  }
}
