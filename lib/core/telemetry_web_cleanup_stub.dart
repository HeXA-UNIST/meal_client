/// 비웹 환경에서는 별도 브라우저 정리를 수행하지 않는다.
void setWebAnalyticsDisabledFlag(
  String? measurementId, {
  required bool disabled,
}) {}

/// 비웹 환경에서는 별도 브라우저 저장소 정리를 수행하지 않는다.
Future<void> clearWebAnalyticsData() async {}
