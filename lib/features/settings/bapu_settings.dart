import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart' show kIsWeb, kReleaseMode;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:meal_client/core/constants.dart';
import 'package:meal_client/core/telemetry/analytics.dart';
import 'package:meal_client/core/telemetry/telemetry.dart';
import 'package:meal_client/domain/allergen.dart';
import 'package:meal_client/features/widget/widget_service.dart';
import 'package:meal_client/domain/meal.dart';
import 'package:meal_client/features/notification/meal_notification_period.dart';
import 'package:meal_client/features/notification/notification_scheduler.dart';
import 'package:meal_client/features/notification/notification_service.dart';
import 'package:meal_client/features/notification/notification_platform.dart';
import 'package:meal_client/features/meal/meal_cache.dart';
import 'package:meal_client/features/meal/meal_background_refresh.dart';
import 'package:meal_client/features/meal/meal_data_source.dart';

import 'allergy/allergy_settings.dart';
import 'notification/notification_settings.dart';
import 'notification/notification_settings_store.dart';
import 'locale_settings.dart';

typedef NotificationAuthorizationStatusReader =
    Future<MealNotificationAuthorizationStatus> Function();
typedef AppResumeListenerRegistrar = VoidCallback Function(
  VoidCallback onResume,
);
typedef ForegroundMealRefresher = Future<void> Function(
  DateTime now,
  bool waitForNextWeekPrefetch,
);
typedef MealCacheRevisionSnapshot = ({
  MealCacheRevision? current,
  MealCacheRevision? next,
});
typedef MealCacheRevisionSnapshotReader =
    Future<MealCacheRevisionSnapshot> Function();
typedef NotificationPersistenceRunner = Future<bool> Function(
  Future<bool> Function() write,
);
typedef WidgetTelemetrySnapshotReader =
    Future<WidgetTelemetrySnapshot?> Function();

const foregroundMealRefreshInterval = Duration(hours: 1);

enum NotificationEnableResult {
  enabled,
  permissionDenied,
  exactAlarmPermissionDenied,
  failed,
}

class BapuSettings extends ChangeNotifier {
  final SharedPreferences _prefs;

  AllergySettings _allergy;
  NotificationSettings _notification;
  ThemeMode _themeMode;
  bool? _snowfallEnabled;
  bool _telemetryEnabled;
  bool _telemetryUpdating = false;
  Future<void> _telemetryMutationQueue = Future.value();
  final TelemetryPreferenceApplier _applyTelemetryPreference;
  final TelemetryPlatformAdapter _telemetryPlatformAdapter;
  final AnalyticsUserPropertiesRecorder _recordAnalyticsUserProperties;
  final WidgetTelemetrySnapshotReader _readWidgetTelemetrySnapshot;
  Locale _locale;
  final NotificationScheduleCoordinator _notificationScheduleCoordinator;
  final Future<bool> Function() _requestNotificationPermission;
  final Future<bool> Function() _requestExactAlarmPermission;
  final Future<void> Function() _openNotificationSettings;
  final NotificationAuthorizationStatusReader _readAuthorizationStatus;
  final MealNotificationPlatform _notificationPlatform;
  final DateTime Function() _clock;
  final ForegroundMealRefresher _refreshForegroundMeal;
  final MealCacheRevisionSnapshotReader _readMealCacheRevisions;
  final NotificationPersistenceRunner _runNotificationPersistence;
  VoidCallback? _disposeResumeListener;
  ({String? current, String? next})? _observedCacheContent;
  Future<void> _notificationMutationQueue = Future.value();
  Future<void> _themeMutationQueue = Future.value();
  bool _disposed = false;
  MealNotificationAuthorizationStatus? _notificationAuthorizationStatus;
  bool _notificationSyncFailed = false;
  int _authorizationRefreshRevision = 0;
  bool _continueNotificationRecoveryOnResume = false;

  AllergySettings get allergy => _allergy;
  NotificationSettings get notification => _notification;
  ThemeMode get themeMode => _themeMode;

  /// 사용자가 고른 눈 효과 사용 여부. 고르지 않았으면 null이며, 실제 기본값은
  /// OS 접근성 설정에 따라 정한다(`resolveSnowfallPreference`).
  bool? get snowfallEnabled => _snowfallEnabled;

  /// 사용 통계(Analytics) 및 오류 보고(Crashlytics) 수집 허용 여부. 기본값 true.
  bool get telemetryEnabled => _telemetryEnabled;

  /// 수집 설정 적용·데이터 삭제가 진행 중인지 여부.
  bool get isTelemetryUpdating => _telemetryUpdating;
  Locale get locale => _locale;
  MealNotificationAuthorizationStatus? get notificationAuthorizationStatus =>
      _notificationAuthorizationStatus;
  bool get notificationSyncFailed => _notificationSyncFailed;
  bool get exactAlarmPermissionRequired =>
      _notificationPlatform == MealNotificationPlatform.android &&
      _notification.enabled &&
      _notificationAuthorizationStatus ==
          MealNotificationAuthorizationStatus.exactAlarmNotAuthorized;

  /// 저장된 활성화 설정과 현재 플랫폼 권한으로 시작 안내 여부를 판단한다.
  Future<MealNotificationAuthorizationStatus?>
  notificationPermissionReminderStatus() async {
    if (_disposed ||
        !_notification.enabled ||
        _notificationPlatform == MealNotificationPlatform.unsupported) {
      return null;
    }
    final status = await _readAuthorizationStatus();
    return !_disposed && _notification.enabled && status.needsPermission
        ? status
        : null;
  }

  Future<void> openNotificationSettings() => _openNotificationSettings();

  /// 권한 요청으로 해결되지 않는 알림 차단은 시스템 설정에서 복구한다.
  Future<NotificationEnableResult> restoreNotificationPermission() async {
    final result = await setNotificationEnabled(true);
    if (!_disposed && result == NotificationEnableResult.permissionDenied) {
      // 표시 권한을 수동으로 허용한 뒤 남은 정확한 알람 권한까지 이어서 확인한다.
      // 일반적인 앱 복귀에서는 요청하지 않고 사용자가 시작한 복구에만 적용한다.
      try {
        await openNotificationSettings();
        _continueNotificationRecoveryOnResume =
            !_disposed &&
            _notificationPlatform == MealNotificationPlatform.android &&
            _notification.enabled;
      } catch (_) {
        _continueNotificationRecoveryOnResume = false;
        _setNotificationSyncFailed(true);
        rethrow;
      }
    }
    return result;
  }

  Future<MealNotificationAuthorizationStatus>
  _requestNotificationAuthorization() async {
    if (!await _requestNotificationPermission()) {
      return MealNotificationAuthorizationStatus.notAuthorized;
    }
    if (_disposed) return MealNotificationAuthorizationStatus.notApplicable;
    if (_notificationPlatform == MealNotificationPlatform.unsupported) {
      return MealNotificationAuthorizationStatus.enabled;
    }
    var status = await _readAuthorizationStatus();
    if (_disposed) return MealNotificationAuthorizationStatus.notApplicable;
    if (_notificationPlatform == MealNotificationPlatform.android &&
        status == MealNotificationAuthorizationStatus.exactAlarmNotAuthorized) {
      await _requestExactAlarmPermission();
      if (_disposed) return MealNotificationAuthorizationStatus.notApplicable;
      status = await _readAuthorizationStatus();
    }
    return status;
  }

  BapuSettings(
    this._prefs, {
    Locale? initialLocale,
    NotificationScheduleCoordinator? notificationScheduleCoordinator,
    Future<bool> Function()? notificationPermissionRequester,
    Future<bool> Function()? exactAlarmPermissionRequester,
    Future<void> Function()? notificationSettingsOpener,
    NotificationAuthorizationStatusReader?
    notificationAuthorizationStatusReader,
    MealNotificationPlatform? notificationPlatform,
    AppResumeListenerRegistrar? resumeListenerRegistrar,
    DateTime Function()? clock,
    ForegroundMealRefresher? foregroundMealRefresher,
    MealCacheRevisionSnapshotReader? mealCacheRevisionSnapshotReader,
    NotificationPersistenceRunner? notificationPersistenceRunner,
    TelemetryPreferenceApplier? telemetryPreferenceApplier,
    TelemetryPlatformAdapter? telemetryPlatformAdapter,
    AnalyticsUserPropertiesRecorder? analyticsUserPropertiesRecorder,
    WidgetTelemetrySnapshotReader? widgetTelemetrySnapshotReader,
  }) : _notificationScheduleCoordinator =
           notificationScheduleCoordinator ?? NotificationScheduleCoordinator(),
       _requestNotificationPermission =
           notificationPermissionRequester ?? requestNotificationPermission,
       _requestExactAlarmPermission =
           exactAlarmPermissionRequester ?? requestExactMealAlarmPermission,
       _openNotificationSettings =
           notificationSettingsOpener ?? openMealNotificationSettings,
       _readAuthorizationStatus =
           notificationAuthorizationStatusReader ??
           mealNotificationAuthorizationStatus,
       _notificationPlatform = notificationPlatform ?? mealNotificationPlatform,
       _clock = clock ?? DateTime.now,
       _refreshForegroundMeal =
           foregroundMealRefresher ?? _defaultForegroundMealRefresh,
       _readMealCacheRevisions =
           mealCacheRevisionSnapshotReader ?? _defaultMealCacheRevisionSnapshot,
       _runNotificationPersistence =
           notificationPersistenceRunner ?? _defaultNotificationPersistence,
       _applyTelemetryPreference =
           telemetryPreferenceApplier ?? applyDefaultTelemetryPreference,
       _telemetryPlatformAdapter =
           telemetryPlatformAdapter ?? defaultTelemetryPlatformAdapter,
       _recordAnalyticsUserProperties =
           analyticsUserPropertiesRecorder ?? recordAnalyticsUserProperties,
       _readWidgetTelemetrySnapshot =
           widgetTelemetrySnapshotReader ?? readWidgetTelemetrySnapshot,
       _allergy = _loadAllergy(_prefs),
       _notification = loadNotificationSettings(_prefs),
       _themeMode = _loadThemeMode(_prefs),
       _snowfallEnabled = _prefs.getBool(StorageKeys.snowfallEnabled),
       _telemetryEnabled = loadTelemetryEnabled(_prefs),
       _locale = initialLocale ?? loadAppLocale(_prefs) {
    setTelemetryCollectionPreference(_telemetryEnabled);
    // 기존 설치에서 저장한 화면 모드도 첫 실행 때 위젯에 전달한다.
    unawaited(_syncThemeMode(_themeMode, persist: false));
    if (_notificationPlatform != MealNotificationPlatform.unsupported) {
      _disposeResumeListener =
          (resumeListenerRegistrar ?? _registerResumeListener)(
            () => unawaited(
              _handleAppResume().catchError((Object error, StackTrace stack) {
                _setNotificationSyncFailed(true);
                debugPrint(
                  '[BapU] app resume notification refresh failed: $error',
                );
                debugPrintStack(stackTrace: stack);
              }),
            ),
          );
    }
  }

  // --- 알레르기 ---

  void toggleAllergen(int id) {
    _allergy = _allergy.toggle(id);
    _prefs.setStringList(
      StorageKeys.allergenIds,
      _allergy.enabledIds.map((e) => '$e').toList(),
    );
    notifyListeners();
    _syncTelemetryProperties({
      'allergy_enabled': '${_allergy.enabledIds.isNotEmpty}',
      'allergy_count': '${_allergy.enabledIds.length}',
    });
  }

  // --- 알림 ---

  Future<NotificationEnableResult> setNotificationEnabled(bool v) async {
    return _enqueueNotificationMutation(() async {
      if (_disposed) return NotificationEnableResult.failed;
      _authorizationRefreshRevision++;
      final previousAuthorizationStatus = _notificationAuthorizationStatus;
      if (v) {
        final MealNotificationAuthorizationStatus status;
        try {
          status = await _requestNotificationAuthorization();
        } catch (error, stackTrace) {
          _setNotificationSyncFailed(true);
          debugPrint(
            '[BapU] notification authorization request failed: $error',
          );
          debugPrintStack(stackTrace: stackTrace);
          return NotificationEnableResult.failed;
        }
        if (_disposed) return NotificationEnableResult.failed;
        _notificationAuthorizationStatus = status;
        if (status != MealNotificationAuthorizationStatus.enabled) {
          notifyListeners();
          return switch (status) {
            MealNotificationAuthorizationStatus.notAuthorized =>
              NotificationEnableResult.permissionDenied,
            MealNotificationAuthorizationStatus.exactAlarmNotAuthorized =>
              NotificationEnableResult.exactAlarmPermissionDenied,
            _ => NotificationEnableResult.failed,
          };
        }
      } else {
        _notificationAuthorizationStatus = null;
      }

      final applied = await _applyNotificationMutation(
        next: _notification.copyWith(enabled: v),
        persist: () => _prefs.setBool(StorageKeys.notificationEnabled, v),
        immediately: true,
        rollbackOnSyncFailure: v,
        rollbackPersist: () => _prefs.setBool(
          StorageKeys.notificationEnabled,
          _notification.enabled,
        ),
      );
      // 예약 실패로 설정이 되돌아간 경우도 저장된 최종 상태를 기준으로 판단한다.
      await syncMealBackgroundRefresh();
      if (!applied) {
        // 설정 저장·예약 실패가 실제로 허용된 OS 권한까지 되돌리지는 않는다.
        if (!v) _notificationAuthorizationStatus = previousAuthorizationStatus;
        notifyListeners();
        return NotificationEnableResult.failed;
      }
      return NotificationEnableResult.enabled;
    });
  }

  /// 앱 시작 시 현재 알림 설정을 플랫폼 예약 방식에 반영한다.
  void rescheduleMealNotifications() {
    if (_notification.enabled) {
      _runUnawaitedNotificationOperation(
        _enqueueNotificationMutation(_reconcileFromCache),
        'app launch reconciliation',
      );
    }
  }

  /// foreground 식단 갱신이 cache 내용을 바꿨을 때만 네이티브 예약을 다시 만든다.
  Future<bool> reconcileMealNotificationsAfterForegroundRefresh() async {
    if (_disposed) return false;
    if (!_notification.enabled) return true;
    if (_notificationPlatform == MealNotificationPlatform.unsupported) {
      return false;
    }
    try {
      return await _enqueueNotificationMutation(() async {
        if (_disposed) return false;
        await _reconcileChangedForegroundMeal();
        return !_disposed &&
            !_notificationSyncFailed &&
            (!_notification.enabled ||
                _notificationAuthorizationStatus ==
                    MealNotificationAuthorizationStatus.enabled);
      });
    } catch (error, stackTrace) {
      _setNotificationSyncFailed(true);
      debugPrint('[BapU] foreground cache reconciliation failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  Future<void> _handleAppResume() async {
    if (_disposed) return;
    await syncMealBackgroundRefresh();
    if (_disposed) return;
    unawaited(_syncWidgetTelemetryUserProperties());
    // 알림을 켜지 않았으면 권한이 없는 게 정상이라 확인할 이유가 없다.
    // 단, 권한 거부 안내에서 시스템 설정을 열었다가 돌아온 경우는 확인해야
    // 저장된 notAuthorized 상태가 갱신된다.
    if (_notification.enabled ||
        _notificationAuthorizationStatus ==
            MealNotificationAuthorizationStatus.notAuthorized ||
        _notificationAuthorizationStatus ==
            MealNotificationAuthorizationStatus.exactAlarmNotAuthorized) {
      await refreshNotificationAuthorizationStatus();
    }
    if (_continueNotificationRecoveryOnResume) {
      _continueNotificationRecoveryOnResume = false;
      if (!_disposed &&
          _notification.enabled &&
          _notificationAuthorizationStatus ==
              MealNotificationAuthorizationStatus.exactAlarmNotAuthorized) {
        await setNotificationEnabled(true);
      }
    }
    if (_disposed || !_notification.enabled) return;
    await _enqueueNotificationMutation(
      () => _reconcileFromCache(refreshAuthorization: false),
    );
    if (_disposed) return;
    await _performForegroundMealRefresh();
  }

  /// 앱 launch/resume 공통 재조정 진입점이다. Android 재부팅 복구 정책은
  /// `AndroidManifest.xml`의 `ScheduledNotificationReceiver` 주석을 따른다.
  Future<void> _reconcileFromCache({bool refreshAuthorization = true}) async {
    if (_disposed || !_notification.enabled) return;
    if (refreshAuthorization) {
      await refreshNotificationAuthorizationStatus();
    }
    if (_disposed) return;
    if (_notificationPlatform != MealNotificationPlatform.unsupported) {
      _rememberCacheContent(await _readMealCacheRevisions());
    }
    if (_disposed) return;
    await _runNotificationReschedule(immediately: true);
  }

  Future<void> _reconcileChangedForegroundMeal() async {
    final revisions = await _readMealCacheRevisions();
    if (_disposed) return;
    final isFirstObservation = _observedCacheContent == null;
    if (!_rememberCacheContent(revisions) && !isFirstObservation) return;
    await _runNotificationReschedule(immediately: true);
  }

  Future<void> _performForegroundMealRefresh() async {
    try {
      final now = _clock();
      final before = await _readMealCacheRevisions();
      if (_disposed) return;
      final currentUpdatedAt = before.current?.updatedAt;
      final currentIsFresh =
          currentUpdatedAt != null &&
          _revisionTargetsWeek(before.current!, kstWeekStartForInstant(now)) &&
          now.difference(currentUpdatedAt) <= foregroundMealRefreshInterval;
      final needsSundayTopUp = _needsSundayNextWeekTopUp(before.next, now);
      if (currentIsFresh && !needsSundayTopUp) return;

      await _refreshForegroundMeal(now, needsSundayTopUp);
      if (_disposed) return;
      final after = await _readMealCacheRevisions();
      if (_disposed) return;
      if (_rememberCacheContent(after)) {
        try {
          await _enqueueNotificationMutation(
            () => _runNotificationReschedule(immediately: true),
          );
        } catch (error, stackTrace) {
          _setNotificationSyncFailed(true);
          debugPrint(
            '[BapU] foreground cache notification reconciliation failed: $error',
          );
          debugPrintStack(stackTrace: stackTrace);
        }
      }
    } catch (error, stackTrace) {
      debugPrint('[BapU] foreground meal refresh on resume failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  bool _rememberCacheContent(MealCacheRevisionSnapshot revisions) {
    final next = (
      current: revisions.current?.rawMeal,
      next: revisions.next?.rawMeal,
    );
    final changed =
        _observedCacheContent != null && _observedCacheContent != next;
    _observedCacheContent = next;
    return changed;
  }

  /// 외부 설정에서 바뀐 네이티브 권한 상태를 설정 화면에 반영한다.
  Future<void> refreshNotificationAuthorizationStatus() async {
    final revision = ++_authorizationRefreshRevision;
    final status = await _readAuthorizationStatus();
    if (_disposed ||
        revision != _authorizationRefreshRevision ||
        status == MealNotificationAuthorizationStatus.notApplicable ||
        status == _notificationAuthorizationStatus) {
      return;
    }
    _notificationAuthorizationStatus = status;
    notifyListeners();
  }

  void addNotificationKeyword(String kw) {
    final trimmed = kw.trim();
    if (trimmed.isEmpty) return;
    unawaited(
      _enqueueNotificationMutation(() async {
        if (_notification.keywords.contains(trimmed)) return;
        final keywords = [..._notification.keywords, trimmed];
        await _applyNotificationMutation(
          next: _notification.copyWith(keywords: keywords),
          persist: () =>
              _prefs.setStringList(StorageKeys.notificationKeywords, keywords),
        );
      }),
    );
  }

  void removeNotificationKeyword(String kw) {
    unawaited(
      _enqueueNotificationMutation(() async {
        if (!_notification.keywords.contains(kw)) return;
        final keywords = _notification.keywords
            .where((keyword) => keyword != kw)
            .toList();
        await _applyNotificationMutation(
          next: _notification.copyWith(keywords: keywords),
          persist: () =>
              _prefs.setStringList(StorageKeys.notificationKeywords, keywords),
        );
      }),
    );
  }

  /// [time]이 null이면 해당 시간대 알림을 끈다(마지막 선택 시각은 기억해 둔다).
  /// 그렇지 않으면 해당 시간대에 지정 시각으로 알림을 등록한다.
  void setPeriodAlertTime(MealNotificationPeriod period, TimeOfDay? time) {
    unawaited(
      _enqueueNotificationMutation(() async {
        final alertTimes = Map<MealNotificationPeriod, TimeOfDay?>.from(
          _notification.alertTimes,
        );
        final rememberedTimes = Map<MealNotificationPeriod, TimeOfDay>.from(
          _notification.rememberedTimes,
        );
        if (time == null) {
          alertTimes.remove(period);
        } else {
          alertTimes[period] = time;
          rememberedTimes[period] = time;
        }
        final key = '${StorageKeys.notificationPeriodTimePrefix}${period.name}';
        await _applyNotificationMutation(
          next: _notification.copyWith(
            alertTimes: alertTimes,
            rememberedTimes: rememberedTimes,
          ),
          persist: () => time == null
              ? _prefs.remove(key)
              : Future.wait([
                  _prefs.setString(key, _formatTime(time)),
                  _prefs.setString(
                    '${StorageKeys.notificationPeriodRememberedPrefix}${period.name}',
                    _formatTime(time),
                  ),
                ]).then((results) => results.every((result) => result)),
        );
      }),
    );
  }

  /// 학생·교직원 식당 알림 대상을 설정한다. 기숙사 식당은 여기서 다루지 않고
  /// [setNotificationDormMenuTypes]가 전담한다 (진실 공급원을 하나로 유지).
  void setNotificationCafeterias(Set<Cafeteria> cafeterias) {
    final filtered = cafeterias.where((c) => c != Cafeteria.dormitory).toSet();
    unawaited(
      _enqueueNotificationMutation(
        () => _applyNotificationMutation(
          next: _notification.copyWith(cafeterias: filtered),
          persist: () => _prefs.setStringList(
            StorageKeys.notificationCafeterias,
            filtered.map((cafeteria) => cafeteria.name).toList(),
          ),
        ),
      ),
    );
  }

  /// 기숙사 식당 알림 대상 메뉴 종류(한식/할랄)를 설정한다.
  /// 이 값이 비어있으면 기숙사 식당 자체가 알림 대상에서 빠진 것으로 취급된다.
  void setNotificationDormMenuTypes(Set<DormMenuType> types) {
    final snapshot = Set<DormMenuType>.from(types);
    unawaited(
      _enqueueNotificationMutation(
        () => _applyNotificationMutation(
          next: _notification.copyWith(dormMenuTypes: snapshot),
          persist: () => _prefs.setStringList(
            StorageKeys.notificationDormMenuTypes,
            snapshot.map((type) => type.name).toList(),
          ),
        ),
      ),
    );
  }

  /// 알림을 받을 요일 집합을 설정하고, 다음 활성 메뉴 요일로 다시 예약한다.
  void setNotificationDays(Set<DayOfWeek> days) {
    final snapshot = Set<DayOfWeek>.from(days);
    unawaited(
      _enqueueNotificationMutation(
        () => _applyNotificationMutation(
          next: _notification.copyWith(days: snapshot),
          persist: () => _prefs.setStringList(
            StorageKeys.notificationDays,
            snapshot.map((day) => day.name).toList(),
          ),
        ),
      ),
    );
  }

  Future<bool> _applyNotificationMutation({
    required NotificationSettings next,
    required Future<bool> Function() persist,
    bool immediately = false,
    bool rollbackOnSyncFailure = false,
    Future<bool> Function()? rollbackPersist,
  }) async {
    final previous = _notification;
    _notification = next;
    notifyListeners();
    try {
      final persisted = await _runNotificationPersistence(persist);
      if (!persisted) {
        throw StateError('Notification preferences write failed');
      }
    } catch (error, stackTrace) {
      _notification = previous;
      if (!_disposed) {
        _notificationSyncFailed = true;
        notifyListeners();
      }
      debugPrint('[BapU] notification persistence failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }

    try {
      if (_disposed) return false;
      if (next.enabled) {
        if (immediately) {
          await _runNotificationReschedule(immediately: true);
        } else {
          await _startDebouncedNotificationReschedule();
          _syncTelemetryProperties(
            buildNotificationAnalyticsUserProperties(_notification),
          );
          return true;
        }
      } else {
        await _runCancelAllMealNotifications();
      }
      _setNotificationSyncFailed(false);
      _syncTelemetryProperties(
        buildNotificationAnalyticsUserProperties(_notification),
      );
      return true;
    } catch (error, stackTrace) {
      if (rollbackOnSyncFailure) {
        _notification = previous;
        if (rollbackPersist != null) {
          try {
            final restored = await _runNotificationPersistence(rollbackPersist);
            if (!restored) {
              throw StateError('Notification preference rollback failed');
            }
          } catch (rollbackError, rollbackStackTrace) {
            debugPrint(
              '[BapU] notification persistence rollback failed: $rollbackError',
            );
            debugPrintStack(stackTrace: rollbackStackTrace);
          }
        }
        try {
          await _runCancelAllMealNotifications();
        } catch (cleanupError, cleanupStackTrace) {
          debugPrint(
            '[BapU] failed enable notification cleanup failed: $cleanupError',
          );
          debugPrintStack(stackTrace: cleanupStackTrace);
        }
      } else {
        _syncTelemetryProperties(
          buildNotificationAnalyticsUserProperties(_notification),
        );
      }
      _setNotificationSyncFailed(true);
      debugPrint('[BapU] notification synchronization failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  Future<T> _enqueueNotificationMutation<T>(Future<T> Function() operation) {
    final queued = _notificationMutationQueue.then<T>((_) => operation());
    _notificationMutationQueue = queued.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return queued;
  }

  Future<NotificationScheduleOutcome> _runNotificationReschedule({
    bool immediately = false,
  }) async {
    await _advanceNotificationMutationGeneration();
    if (_disposed) return NotificationScheduleOutcome.disposed;
    final outcome = immediately
        ? await _notificationScheduleCoordinator.scheduleNow(_notification)
        : await _notificationScheduleCoordinator.schedule(_notification);
    if (outcome == NotificationScheduleOutcome.scheduled) {
      _setNotificationSyncFailed(false);
    }
    return outcome;
  }

  /// 설정 저장 순서는 mutation queue에서 보장하되, debounce 완료까지 queue를
  /// 붙잡지 않는다. 그래야 뒤따르는 설정도 coordinator에 도달해 최신 상태로 합쳐진다.
  Future<void> _startDebouncedNotificationReschedule() async {
    await _advanceNotificationMutationGeneration();
    if (_disposed) return;
    final scheduling = _notificationScheduleCoordinator.schedule(_notification);
    _runUnawaitedNotificationOperation(
      scheduling.then<void>((outcome) {
        if (outcome == NotificationScheduleOutcome.scheduled) {
          _setNotificationSyncFailed(false);
        }
      }),
      'notification synchronization',
    );
  }

  Future<void> _runCancelAllMealNotifications() async {
    await _advanceNotificationMutationGeneration();
    if (_disposed) return;
    await _notificationScheduleCoordinator.cancelAll();
    _setNotificationSyncFailed(false);
  }

  /// 실패한 저장·예약을 현재 화면의 설정 스냅샷으로 한 번 다시 적용한다.
  Future<bool> retryNotificationSync() =>
      _enqueueNotificationMutation(() async {
        if (_disposed) return false;
        try {
          final persisted = await _runNotificationPersistence(
            () => _persistNotificationSnapshot(_notification),
          );
          if (!persisted) {
            throw StateError('Notification preferences write failed');
          }
          if (_notification.enabled) {
            await refreshNotificationAuthorizationStatus();
            await _runNotificationReschedule(immediately: true);
          } else {
            await _runCancelAllMealNotifications();
          }
          _setNotificationSyncFailed(false);
          _syncTelemetryProperties(
            buildNotificationAnalyticsUserProperties(_notification),
          );
          return true;
        } catch (error, stackTrace) {
          _setNotificationSyncFailed(true);
          debugPrint('[BapU] notification retry failed: $error');
          debugPrintStack(stackTrace: stackTrace);
          return false;
        }
      });

  Future<bool> _persistNotificationSnapshot(
    NotificationSettings settings,
  ) async {
    final writes = <Future<bool>>[
      _prefs.setBool(StorageKeys.notificationEnabled, settings.enabled),
      _prefs.setStringList(StorageKeys.notificationKeywords, settings.keywords),
      _prefs.setStringList(
        StorageKeys.notificationCafeterias,
        settings.cafeterias.map((cafeteria) => cafeteria.name).toList(),
      ),
      _prefs.setStringList(
        StorageKeys.notificationDormMenuTypes,
        settings.dormMenuTypes.map((type) => type.name).toList(),
      ),
      _prefs.setStringList(
        StorageKeys.notificationDays,
        settings.days.map((day) => day.name).toList(),
      ),
    ];
    for (final period in MealNotificationPeriod.values) {
      final alertTime = settings.alertTimeOf(period);
      writes.add(
        alertTime == null
            ? _prefs.remove(
                '${StorageKeys.notificationPeriodTimePrefix}${period.name}',
              )
            : _prefs.setString(
                '${StorageKeys.notificationPeriodTimePrefix}${period.name}',
                _formatTime(alertTime),
              ),
      );
      final rememberedTime = settings.rememberedTimes[period];
      writes.add(
        rememberedTime == null
            ? _prefs.remove(
                '${StorageKeys.notificationPeriodRememberedPrefix}${period.name}',
              )
            : _prefs.setString(
                '${StorageKeys.notificationPeriodRememberedPrefix}${period.name}',
                _formatTime(rememberedTime),
              ),
      );
    }
    return (await Future.wait(writes)).every((result) => result);
  }

  void _setNotificationSyncFailed(bool failed) {
    if (_disposed || _notificationSyncFailed == failed) return;
    _notificationSyncFailed = failed;
    notifyListeners();
  }

  Future<void> _advanceNotificationMutationGeneration() async {
    if (_notificationPlatform == MealNotificationPlatform.unsupported) {
      return;
    }
    final next =
        (_prefs.getInt(StorageKeys.notificationMutationGeneration) ?? 0) + 1;
    final persisted = await _runNotificationPersistence(
      () => _prefs.setInt(StorageKeys.notificationMutationGeneration, next),
    );
    if (!persisted) {
      throw StateError('Notification generation write failed');
    }
  }

  void _runUnawaitedNotificationOperation(
    Future<void> operation,
    String label,
  ) {
    unawaited(
      operation.catchError((Object error, StackTrace stackTrace) {
        _setNotificationSyncFailed(true);
        debugPrint('[BapU] $label failed: $error');
        debugPrintStack(stackTrace: stackTrace);
      }),
    );
  }
  // --- 언어 ---

  Future<void> setLocale(Locale locale) =>
      _enqueueNotificationMutation(() async {
        if (_disposed || _locale == locale) return;
        if (locale != const Locale('ko') && locale != const Locale('en')) {
          throw ArgumentError.value(locale, 'locale');
        }
        final persisted = await _runNotificationPersistence(
          () => saveAppLocale(_prefs, locale),
        );
        if (!persisted) throw StateError('App locale write failed');
        if (_disposed) return;
        _locale = locale;
        notifyListeners();
        _syncTelemetryProperties({'app_locale': locale.languageCode});
        if (_notificationPlatform != MealNotificationPlatform.unsupported) {
          try {
            await refreshWidgets(throwOnFailure: true);
          } catch (error, stackTrace) {
            reportAppLocaleError('widget refresh', error, stackTrace);
          }
        }
        if (_notification.enabled) {
          try {
            await _runNotificationReschedule(immediately: true);
          } catch (error, stackTrace) {
            _setNotificationSyncFailed(true);
            reportAppLocaleError('notification refresh', error, stackTrace);
          }
        }
        // 알림을 꺼 두어도 OS 설정에 표시되는 채널명은 앱 언어를 따른다.
        if (_notificationPlatform == MealNotificationPlatform.android) {
          try {
            await refreshMealNotificationChannel();
          } catch (error, stackTrace) {
            reportAppLocaleError(
              'notification channel refresh',
              error,
              stackTrace,
            );
          }
        }
      });

  // --- 테마 ---

  Future<void> setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    notifyListeners();
    _syncTelemetryProperties({'theme_mode': mode.name});
    return _syncThemeMode(mode);
  }

  Future<void> _syncThemeMode(ThemeMode mode, {bool persist = true}) {
    // 빠르게 연속 선택하거나 초기화해도 마지막 선택이 공유 저장소에 남는다.
    _themeMutationQueue = _themeMutationQueue
        .then((_) async {
          if (persist &&
              !await _prefs.setString(StorageKeys.themeMode, mode.name)) {
            throw StateError('App theme write failed');
          }
          await syncWidgetThemeMode(mode.name);
        })
        .catchError((Object error, StackTrace stackTrace) {
          debugPrint('[BapU] widget theme synchronization failed: $error');
          debugPrintStack(stackTrace: stackTrace);
        });
    return _themeMutationQueue;
  }

  // --- 눈 효과 ---

  /// null을 넘기면 선택을 지워 기본값으로 돌아간다.
  Future<void> setSnowfallEnabled(bool? enabled) async {
    if (_snowfallEnabled == enabled) return;
    _snowfallEnabled = enabled;
    notifyListeners();
    try {
      final written = enabled == null
          ? await _prefs.remove(StorageKeys.snowfallEnabled)
          : await _prefs.setBool(StorageKeys.snowfallEnabled, enabled);
      if (!written) {
        throw StateError('Snowfall preference write failed');
      }
    } catch (error, stackTrace) {
      // 저장에 실패해도 이번 실행 동안은 선택한 값을 유지한다.
      debugPrint('[BapU] snowfall preference write failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  // --- 개인정보(사용 통계 및 오류 보고) ---

  /// 사용 통계·오류 보고 수집 허용 여부를 변경한다.
  /// 끄는 경우 즉시 수집을 중단하고 기기 내 분석 데이터·식별자 및 미전송 오류 보고(Web은 쿠키)를 삭제한다.
  /// 저장·적용이 실패하면 켜기/끄기 모두 이전 상태로 롤백해 UI와 저장 상태를 일치시킨다.
  Future<bool> setTelemetryEnabled(bool enabled) {
    // Web 시작 초기화가 큐를 점유 중일 때 opt-out 의도를 즉시 반영해
    // 다음 await 지점에서 consent/collection 활성화를 중단한다.
    if (!enabled && !_disposed && _telemetryEnabled) {
      setTelemetryCollectionPreference(false);
    }
    return _enqueueTelemetry(() async {
      if (_disposed) return false;
      if (_telemetryEnabled == enabled) return true;
      final previous = _telemetryEnabled;
      var persistedNewValue = false;
      _telemetryUpdating = true;
      notifyListeners();
      try {
        final written = await saveTelemetryEnabled(_prefs, enabled);
        if (!written) {
          if (!enabled) {
            setTelemetryCollectionPreference(previous);
          }
          return false;
        }
        persistedNewValue = true;
        setTelemetryCollectionPreference(enabled);
        final applied = await _applyTelemetryPreference(
          enabled: enabled,
          clearData: !enabled,
        );
        if (!applied) {
          await _rollbackTelemetryPreference(previous, reconcileSdk: true);
          return false;
        }
        _telemetryEnabled = enabled;
        setTelemetryCollectionPreference(enabled);
        if (enabled) {
          unawaited(syncTelemetryUserProperties());
        }
        return true;
      } catch (error, stackTrace) {
        if (persistedNewValue) {
          await _rollbackTelemetryPreference(previous, reconcileSdk: true);
        } else if (!enabled) {
          setTelemetryCollectionPreference(previous);
        }
        debugPrint('[BapU] telemetry preference update failed: $error');
        debugPrintStack(stackTrace: stackTrace);
        return false;
      } finally {
        _telemetryUpdating = false;
        if (!_disposed) notifyListeners();
      }
    });
  }

  Future<void> _rollbackTelemetryPreference(
    bool previous, {
    bool reconcileSdk = false,
  }) async {
    setTelemetryCollectionPreference(previous);
    if (reconcileSdk) {
      try {
        final reconciled = await _applyTelemetryPreference(
          enabled: previous,
          clearData: false,
        );
        if (!reconciled) {
          debugPrint('[BapU] telemetry SDK rollback returned false');
        }
      } catch (error, stackTrace) {
        debugPrint('[BapU] telemetry SDK rollback failed: $error');
        debugPrintStack(stackTrace: stackTrace);
      }
    }
    try {
      final reverted = await saveTelemetryEnabled(_prefs, previous);
      if (!reverted) {
        debugPrint('[BapU] telemetry preference rollback returned false');
      }
    } catch (error, stackTrace) {
      debugPrint('[BapU] telemetry preference rollback failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  /// 앱 첫 프레임 이후 Web Analytics 초기화를 텔레메트리 직렬화 큐 안에서 실행한다.
  /// 초기 로딩 도중 사용자가 opt-out해도 두 작업이 경합하지 않도록 같은 큐를 사용한다.
  Future<void> startWebTelemetryOnLaunch({
    bool isWeb = kIsWeb,
    bool isReleaseMode = kReleaseMode,
  }) async {
    if (!isWeb) return;
    if (!_telemetryEnabled) {
      // 사용자가 수집을 끈 경우 Web SDK를 초기화하지 않고 차단 플래그만 세운다.
      _telemetryPlatformAdapter.setWebDisabledFlag(
        _telemetryPlatformAdapter.webMeasurementId,
        disabled: true,
      );
      return;
    }
    if (!isReleaseMode) return;
    await _enqueueTelemetry(() async {
      if (_disposed || !_telemetryEnabled || !isTelemetryCollectionEnabled) {
        return;
      }
      await initializeWebAnalytics(adapter: _telemetryPlatformAdapter);
      if (_disposed || !_telemetryEnabled || !isTelemetryCollectionEnabled) {
        return;
      }
      await syncTelemetryUserProperties(includeWidgets: false);
    });
  }

  /// 현재 설정 상태(테마·언어·알레르기·모바일 알림·홈 화면 위젯)를 GA4 사용자 속성으로 동기화한다.
  Future<void> syncTelemetryUserProperties({bool includeWidgets = true}) async {
    if (_disposed || !_telemetryEnabled) return;
    final includeMobile =
        _notificationPlatform != MealNotificationPlatform.unsupported;
    WidgetTelemetrySnapshot? widgetSnapshot;
    if (includeMobile && includeWidgets) {
      widgetSnapshot = await _readWidgetTelemetrySnapshot();
      if (_disposed || !_telemetryEnabled) return;
    }
    final properties = buildSettingsAnalyticsUserProperties(
      themeMode: _themeMode.name,
      languageCode: _locale.languageCode,
      allergyEnabledIds: _allergy.enabledIds,
      notification: _notification,
      includeMobileFeatures: includeMobile,
      widgetSnapshot: widgetSnapshot,
    );
    await _recordAnalyticsUserProperties(properties);
  }

  Future<void> _syncWidgetTelemetryUserProperties() async {
    if (_disposed ||
        !_telemetryEnabled ||
        _notificationPlatform == MealNotificationPlatform.unsupported) {
      return;
    }
    final snapshot = await _readWidgetTelemetrySnapshot();
    if (_disposed || !_telemetryEnabled || snapshot == null) return;
    await _recordAnalyticsUserProperties(
      buildWidgetAnalyticsUserProperties(snapshot),
    );
  }

  void _syncTelemetryProperties(Map<String, String> properties) {
    if (_disposed || !_telemetryEnabled) return;
    unawaited(_recordAnalyticsUserProperties(properties));
  }

  Future<T> _enqueueTelemetry<T>(Future<T> Function() action) {
    final queued = _telemetryMutationQueue.then<T>((_) => action());
    _telemetryMutationQueue = queued.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return queued;
  }

  // --- 전체 초기화 ---

  void resetAll() {
    // 개인정보(수집 허용) 설정은 언어 설정과 마찬가지로 초기화 대상에서 제외한다.
    _allergy = _allergy.reset();
    unawaited(_prefs.setStringList(StorageKeys.allergenIds, []));
    _syncTelemetryProperties(const {
      'allergy_enabled': 'false',
      'allergy_count': '0',
    });
    unawaited(setThemeMode(ThemeMode.system));
    unawaited(setSnowfallEnabled(null));
    unawaited(
      _enqueueNotificationMutation(() async {
        final previousAuthorizationStatus = _notificationAuthorizationStatus;
        _notificationAuthorizationStatus = null;
        final applied = await _applyNotificationMutation(
          next: _notification.reset(),
          persist: () async {
            final writes = <Future<bool>>[
              _prefs.setBool(StorageKeys.notificationEnabled, false),
              _prefs.setStringList(StorageKeys.notificationKeywords, []),
              _prefs.remove(StorageKeys.notificationCafeterias),
              _prefs.remove(StorageKeys.notificationDormMenuTypes),
              _prefs.remove(StorageKeys.notificationDays),
            ];
            for (final period in MealNotificationPeriod.values) {
              writes.addAll([
                _prefs.remove(
                  '${StorageKeys.notificationPeriodTimePrefix}${period.name}',
                ),
                _prefs.remove(
                  '${StorageKeys.notificationPeriodRememberedPrefix}${period.name}',
                ),
              ]);
            }
            return (await Future.wait(writes)).every((result) => result);
          },
          immediately: true,
        );
        if (!applied) {
          _notificationAuthorizationStatus = previousAuthorizationStatus;
          notifyListeners();
        }
      }),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _disposeResumeListener?.call();
    _notificationScheduleCoordinator.dispose();
    super.dispose();
  }

  // --- 로드 헬퍼 ---

  static AllergySettings _loadAllergy(SharedPreferences p) {
    final ids = (p.getStringList(StorageKeys.allergenIds) ?? [])
        .map(int.tryParse)
        .whereType<int>()
        .where(isValidAllergenId)
        .toSet();
    return AllergySettings(enabledIds: ids);
  }

  static ThemeMode _loadThemeMode(SharedPreferences p) =>
      ThemeMode.values.asNameMap()[p.getString(StorageKeys.themeMode)] ??
      ThemeMode.system;

  // --- 시간 문자열 파싱/포매팅 헬퍼 ---

  static String _formatTime(TimeOfDay t) => '${t.hour}:${t.minute}';
}

VoidCallback _registerResumeListener(VoidCallback onResume) {
  final listener = AppLifecycleListener(onResume: onResume);
  return listener.dispose;
}

Future<void> _defaultForegroundMealRefresh(
  DateTime now,
  bool waitForNextWeekPrefetch,
) async {
  await fetchAndCacheCanonicalMealData(
    now: now,
    waitForNextWeekPrefetch: waitForNextWeekPrefetch,
  );
}

Future<MealCacheRevisionSnapshot> _defaultMealCacheRevisionSnapshot() async => (
  current: await MealCache().readRevision(),
  next: await MealCache(fileName: StorageKeys.nextMealCacheFile).readRevision(),
);

Future<bool> _defaultNotificationPersistence(Future<bool> Function() write) =>
    write();

bool _needsSundayNextWeekTopUp(MealCacheRevision? revision, DateTime now) {
  final nowKst = MealTimeConfig.toKst(now);
  if (nowKst.weekday != DateTime.sunday) return false;
  final expectedWeek = kstWeekStartForInstant(now).add(const Duration(days: 7));
  if (revision == null || !_revisionTargetsWeek(revision, expectedWeek)) {
    return true;
  }
  final writtenAt = revision.updatedAt;
  final writtenKst = MealTimeConfig.toKst(writtenAt);
  return writtenKst.year != nowKst.year ||
      writtenKst.month != nowKst.month ||
      writtenKst.day != nowKst.day;
}

bool _revisionTargetsWeek(MealCacheRevision revision, DateTime expectedWeek) {
  try {
    final actual = parseWeekMeta(revision.rawMeal).startDate;
    return actual.year == expectedWeek.year &&
        actual.month == expectedWeek.month &&
        actual.day == expectedWeek.day;
  } on FormatException {
    return false;
  }
}
