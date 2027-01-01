/// 비웹 환경에서는 별도 브라우저 플래그 설정을 수행하지 않는다.
void setWebAnalyticsDisabledFlag(
  String? measurementId, {
  required bool disabled,
}) {}

/// 비웹 환경에서는 별도 브라우저 쿠키 정리를 수행하지 않는다.
Future<void> clearWebAnalyticsData({
  Set<String> hostOnlyCookieNames = const {},
  Set<String> legacyDomainCookieNames = const {},
}) async {}
