import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';

/// Google Analytics 측정 차단 전역 플래그(`ga-disable-<measurementId>`)를 갱신한다.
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

/// 브라우저의 GA 쿠키(`_ga`, `_ga_*`)를 만료시키고 Firebase 관련 IndexedDB를 삭제한다.
Future<void> clearWebAnalyticsData() async {
  _expireGaCookies();
  _deleteFirebaseIndexedDatabases();
}

void _expireGaCookies() {
  try {
    final document = globalContext['document'];
    if (document == null || document.isUndefinedOrNull) return;
    final docObj = document as JSObject;
    final cookieRaw = (docObj['cookie'] as JSString?)?.toDart ?? '';
    if (cookieRaw.isEmpty) return;

    final names = <String>{};
    for (final entry in cookieRaw.split(';')) {
      final separator = entry.indexOf('=');
      final name = (separator >= 0 ? entry.substring(0, separator) : entry)
          .trim();
      if (name == '_ga' || name.startsWith('_ga_')) {
        names.add(name);
      }
    }
    if (names.isEmpty) return;

    final domains = _cookieDomainCandidates();
    for (final name in names) {
      docObj.setProperty(
        'cookie'.toJS,
        '$name=; expires=Thu, 01 Jan 1970 00:00:00 GMT; path=/'.toJS,
      );
      for (final domain in domains) {
        docObj.setProperty(
          'cookie'.toJS,
          '$name=; expires=Thu, 01 Jan 1970 00:00:00 GMT; path=/; domain=$domain'
              .toJS,
        );
      }
    }
  } catch (error, stack) {
    debugPrint('Web Analytics cookie cleanup failed: $error');
    debugPrintStack(stackTrace: stack);
  }
}

List<String> _cookieDomainCandidates() {
  final candidates = <String>{};
  try {
    final location = globalContext['location'];
    if (location == null || location.isUndefinedOrNull) return const [];
    final hostname =
        ((location as JSObject)['hostname'] as JSString?)?.toDart ?? '';
    if (hostname.isEmpty) return const [];
    candidates.add(hostname);
    candidates.add('.$hostname');
    final parts = hostname.split('.');
    for (var i = 1; i < parts.length - 1; i++) {
      candidates.add('.${parts.sublist(i).join('.')}');
    }
  } catch (_) {
    return const [];
  }
  return candidates.toList();
}

void _deleteFirebaseIndexedDatabases() {
  final databases = [
    'firebaseLocalStorageDb',
    'firebase-installations-database',
  ];
  try {
    final idb = globalContext['indexedDB'];
    if (idb == null || idb.isUndefinedOrNull) return;
    final idbObj = idb as JSObject;
    for (final dbName in databases) {
      try {
        idbObj.callMethod<JSAny?>('deleteDatabase'.toJS, dbName.toJS);
      } catch (error, stack) {
        debugPrint('IndexedDB delete failed ($dbName): $error');
        debugPrintStack(stackTrace: stack);
      }
    }
  } catch (error, stack) {
    debugPrint('Web IndexedDB cleanup failed: $error');
    debugPrintStack(stackTrace: stack);
  }
}
