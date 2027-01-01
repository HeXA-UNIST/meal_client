import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransition;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meal_client/core/predictive_back_cupertino_page_transitions_builder.dart';

Future<Object?> _sendBackGesture(
  WidgetTester tester,
  String method, [
  Map<String, Object?>? arguments,
]) async {
  final encoded = const StandardMethodCodec().encodeMethodCall(
    MethodCall(method, arguments),
  );
  Object? decoded;
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.backGesture.name,
    encoded,
    (ByteData? data) {
      if (data != null) {
        decoded = const StandardMethodCodec().decodeEnvelope(data);
      }
    },
  );
  await tester.pump();
  return decoded;
}

Widget _buildTestApp(
  GlobalKey<NavigatorState> navigatorKey, {
  Widget home = const _PageMarker(label: '첫 화면'),
}) {
  const defaultTheme = PageTransitionsTheme();
  final pageTransitionsTheme = PageTransitionsTheme(
    builders: {
      ...defaultTheme.builders,
      TargetPlatform.android:
          const PredictiveBackCupertinoPageTransitionsBuilder(),
    },
  );
  return MaterialApp(
    navigatorKey: navigatorKey,
    theme: ThemeData(pageTransitionsTheme: pageTransitionsTheme),
    home: home,
  );
}

class _PageMarker extends StatelessWidget {
  const _PageMarker({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: ValueKey(label),
      body: Center(child: Text(label)),
    );
  }
}

void main() {
  testWidgets(
    '드래그 진행도를 Cupertino 슬라이드에 반영하고 커밋 시 점프 없이 pop한다',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_buildTestApp(navigatorKey));

      final navigator = navigatorKey.currentState!;
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const _PageMarker(label: '두 번째 화면'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CupertinoPageTransition), findsWidgets);

      final screenWidth = tester.getSize(find.byType(MaterialApp)).width;
      final started = await _sendBackGesture(tester, 'startBackGesture', {
        'touchOffset': <double>[5.0, 300.0],
        'progress': 0.0,
        'swipeEdge': 0,
      });
      expect(started, isTrue);
      expect(navigator.userGestureInProgress, isTrue);

      await _sendBackGesture(tester, 'updateBackGestureProgress', {
        'touchOffset': <double>[180.0, 300.0],
        'progress': 0.4,
        'swipeEdge': 0,
      });

      final secondDxAtDrag = tester
          .getTopLeft(find.byKey(const ValueKey('두 번째 화면')))
          .dx;
      final firstDxAtDrag = tester
          .getTopLeft(find.byKey(const ValueKey('첫 화면')))
          .dx;
      expect(secondDxAtDrag, closeTo(screenWidth * 0.4, 1.0));
      expect(firstDxAtDrag, closeTo(-screenWidth / 3.0 * 0.6, 1.0));

      await _sendBackGesture(tester, 'commitBackGesture');
      await tester.pump(const Duration(milliseconds: 50));

      final secondDxAfterCommit = tester
          .getTopLeft(find.byKey(const ValueKey('두 번째 화면')))
          .dx;
      expect(secondDxAfterCommit, greaterThan(secondDxAtDrag));

      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('두 번째 화면')), findsNothing);
      expect(tester.getTopLeft(find.byKey(const ValueKey('첫 화면'))).dx, 0.0);
      expect(navigator.userGestureInProgress, isFalse);
    },
  );

  testWidgets(
    '드래그 취소 시 화면이 원래 위치로 복귀하고 제스처 상태를 해제한다',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_buildTestApp(navigatorKey));

      final navigator = navigatorKey.currentState!;
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const _PageMarker(label: '두 번째 화면'),
        ),
      );
      await tester.pumpAndSettle();

      final screenWidth = tester.getSize(find.byType(MaterialApp)).width;
      final started = await _sendBackGesture(tester, 'startBackGesture', {
        'touchOffset': <double>[5.0, 300.0],
        'progress': 0.0,
        'swipeEdge': 0,
      });
      expect(started, isTrue);

      await _sendBackGesture(tester, 'updateBackGestureProgress', {
        'touchOffset': <double>[160.0, 300.0],
        'progress': 0.35,
        'swipeEdge': 0,
      });
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('두 번째 화면'))).dx,
        closeTo(screenWidth * 0.35, 1.0),
      );

      await _sendBackGesture(tester, 'cancelBackGesture');
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('두 번째 화면')), findsOneWidget);
      expect(tester.getTopLeft(find.byKey(const ValueKey('두 번째 화면'))).dx, 0.0);
      expect(navigator.userGestureInProgress, isFalse);
    },
  );

  testWidgets(
    '루트 화면, PopScope 차단, 버튼 이벤트에서는 제스처를 가로채지 않는다',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_buildTestApp(navigatorKey));

      final rootStarted = await _sendBackGesture(tester, 'startBackGesture', {
        'touchOffset': <double>[5.0, 300.0],
        'progress': 0.0,
        'swipeEdge': 0,
      });
      expect(rootStarted, isFalse);

      final navigator = navigatorKey.currentState!;
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const PopScope(
            canPop: false,
            child: _PageMarker(label: '차단된 화면'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final blockedStarted = await _sendBackGesture(
        tester,
        'startBackGesture',
        {
          'touchOffset': <double>[5.0, 300.0],
          'progress': 0.0,
          'swipeEdge': 0,
        },
      );
      expect(blockedStarted, isFalse);

      navigator.pop();
      await tester.pumpAndSettle();

      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const _PageMarker(label: '일반 화면'),
        ),
      );
      await tester.pumpAndSettle();

      final buttonStarted = await _sendBackGesture(tester, 'startBackGesture', {
        'touchOffset': null,
        'progress': 0.0,
        'swipeEdge': 0,
      });
      expect(buttonStarted, isFalse);
      expect(navigator.userGestureInProgress, isFalse);

      // 제스처가 시작되지 않은 커밋은 기본 handlePopRoute() fallback으로 pop 되어야 한다.
      await _sendBackGesture(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('일반 화면')), findsNothing);
      expect(find.byKey(const ValueKey('첫 화면')), findsOneWidget);
    },
  );

  testWidgets(
    '드래그 중 라우트가 강제로 제거돼도 예외나 제스처 상태 누수가 없다',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_buildTestApp(navigatorKey));

      final navigator = navigatorKey.currentState!;
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const _PageMarker(label: '두 번째 화면'),
        ),
      );
      await tester.pumpAndSettle();

      final started = await _sendBackGesture(tester, 'startBackGesture', {
        'touchOffset': <double>[5.0, 300.0],
        'progress': 0.0,
        'swipeEdge': 0,
      });
      expect(started, isTrue);

      await _sendBackGesture(tester, 'updateBackGestureProgress', {
        'touchOffset': <double>[140.0, 300.0],
        'progress': 0.3,
        'swipeEdge': 0,
      });

      navigator.popUntil((route) => route.isFirst);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('두 번째 화면')), findsNothing);
      expect(navigator.userGestureInProgress, isFalse);
    },
  );

  testWidgets(
    '하위 화면 퇴장 애니메이션 중에는 뒤로가기 제스처를 거부하고 완료 후 허용한다',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_buildTestApp(navigatorKey));

      final navigator = navigatorKey.currentState!;
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const _PageMarker(label: '두 번째 화면'),
        ),
      );
      await tester.pumpAndSettle();

      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const _PageMarker(label: '세 번째 화면'),
        ),
      );
      await tester.pumpAndSettle();

      navigator.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final startedDuringExit = await _sendBackGesture(
        tester,
        'startBackGesture',
        {
          'touchOffset': <double>[5.0, 300.0],
          'progress': 0.0,
          'swipeEdge': 0,
        },
      );
      expect(startedDuringExit, isFalse);
      expect(navigator.userGestureInProgress, isFalse);

      await tester.pumpAndSettle();

      final startedAfterExit = await _sendBackGesture(
        tester,
        'startBackGesture',
        {
          'touchOffset': <double>[5.0, 300.0],
          'progress': 0.0,
          'swipeEdge': 0,
        },
      );
      expect(startedAfterExit, isTrue);
      expect(navigator.userGestureInProgress, isTrue);

      await _sendBackGesture(tester, 'cancelBackGesture');
      await tester.pumpAndSettle();
      expect(navigator.userGestureInProgress, isFalse);
    },
  );
}
