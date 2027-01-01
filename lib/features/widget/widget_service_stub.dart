typedef WidgetTelemetrySnapshot = ({
  bool hasWidget,
  List<String>? androidSizes,
});

Future<void> refreshWidgets({bool throwOnFailure = false}) async {}

Future<void> syncWidgetThemeMode(String mode) async {}

Future<void> updateHomeWidgets() {
  return refreshWidgets();
}

Future<WidgetTelemetrySnapshot?> readWidgetTelemetrySnapshot() async => null;
