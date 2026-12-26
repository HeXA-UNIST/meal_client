import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';

extension type _Window._(JSObject _) implements JSObject {
  external _Document? get document;
  external _Location? get location;
}

extension type _Document._(JSObject _) implements JSObject {
  external JSString? get cookie;
  external set cookie(JSString? value);
}

extension type _Location._(JSObject _) implements JSObject {
  external JSString? get hostname;
}

_Window get _window => _Window._(globalContext);

/// Google Analytics 측정 차단 전역 플래그(`ga-disable-<measurementId>`)를 갱신한다.
/// 프로퍼티 이름이 런타임에 결정되므로 이 위치에서만 `dart:js_interop_unsafe`를 사용한다.
void setWebAnalyticsDisabledFlag(
  String? measurementId, {
  required bool disabled,
}) {
  if (measurementId == null || measurementId.isEmpty) return;
  try {
    globalContext.setProperty('ga-disable-$measurementId'.toJS, disabled.toJS);
  } catch (error, stack) {
    debugPrint('Web Analytics disable flag update failed: $error');
    debugPrintStack(stackTrace: stack);
  }
}

/// BapU 전용 GA 쿠키(신규 접두사 쿠키 및 기존 측정 ID 전용 레거시 쿠키)를 만료시킨다.
Future<void> clearWebAnalyticsData({
  Set<String> hostOnlyCookieNames = const {},
  Set<String> legacyDomainCookieNames = const {},
}) async {
  _expireScopedGaCookies(
    hostOnlyCookieNames: hostOnlyCookieNames,
    legacyDomainCookieNames: legacyDomainCookieNames,
  );
}

void _expireScopedGaCookies({
  required Set<String> hostOnlyCookieNames,
  required Set<String> legacyDomainCookieNames,
}) {
  final document = _window.document;
  if (document == null) return;
  final cookieRaw = document.cookie?.toDart ?? '';
  if (cookieRaw.isEmpty) return;

  final presentNames = <String>{};
  for (final entry in cookieRaw.split(';')) {
    final separator = entry.indexOf('=');
    final name = (separator >= 0 ? entry.substring(0, separator) : entry)
        .trim();
    if (name.isNotEmpty) {
      presentNames.add(name);
    }
  }
  final hostOnlyTargets = presentNames.intersection(hostOnlyCookieNames);
  final legacyTargets = presentNames.intersection(legacyDomainCookieNames);
  if (hostOnlyTargets.isEmpty && legacyTargets.isEmpty) return;

  final hostname = _currentHostname();
  final hostDomains = hostname.isEmpty ? const <String>[] : <String>[hostname];
  final legacyDomains = _legacyCookieDomainCandidates(hostname);

  for (final name in hostOnlyTargets) {
    _expireCookieOnDomains(document, name, hostDomains);
  }
  for (final name in legacyTargets) {
    _expireCookieOnDomains(document, name, legacyDomains);
  }
}

void _expireCookieOnDomains(
  _Document document,
  String name,
  List<String> domains,
) {
  document.cookie =
      '$name=; expires=Thu, 01 Jan 1970 00:00:00 GMT; path=/'.toJS;
  for (final domain in domains) {
    document.cookie =
        '$name=; expires=Thu, 01 Jan 1970 00:00:00 GMT; path=/; domain=$domain'
            .toJS;
  }
}

String _currentHostname() {
  try {
    return _window.location?.hostname?.toDart ?? '';
  } catch (_) {
    return '';
  }
}

List<String> _legacyCookieDomainCandidates(String hostname) {
  if (hostname.isEmpty) return const [];
  final candidates = <String>{hostname, '.$hostname'};
  final parts = hostname.split('.');
  for (var i = 1; i < parts.length - 1; i++) {
    candidates.add('.${parts.sublist(i).join('.')}');
  }
  return candidates.toList();
}
