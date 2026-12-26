package pro.hexa.meal.meal_client

import org.json.JSONException

internal fun reportWidgetCacheFailure(error: Throwable) {
    // JSON 예외 메시지에 응답 원문이 포함될 수 있어 JSONException만 마스킹하고,
    // 그 외 예외는 타입·메시지·원인 체인(cause)과 이슈 그룹핑을 보존한다.
    val report = if (error is JSONException) {
        IllegalStateException("Widget cache JSON parse failure").apply {
            stackTrace = error.stackTrace
        }
    } else {
        error
    }
    reportNativeNonFatal(report)
}
