package pro.hexa.meal.meal_client

import org.json.JSONObject

object BapUWidgetMealParser {
    fun parse(
        json: String,
        dayType: String,
        mealType: String,
        mealOfDay: WidgetMealOfDay,
        languageCode: String = "ko"
    ): WidgetMealData {
        val root = JSONObject(json)
        val cafeterias = root.getJSONArray("data")
        val menus = mutableMapOf<WidgetCafeteria, List<String>>()
        val closedCafeterias = mutableSetOf<Int>()
        val resolvedCafeterias = mutableSetOf<WidgetCafeteria>()

        for (i in 0 until cafeterias.length()) {
            val cafeteriaJson = cafeterias.getJSONObject(i)
            val cafeteria = cafeteriaJson.optString("cafeteria")
            val meals = cafeteriaJson.getJSONArray("meals")

            for (j in 0 until meals.length()) {
                val mealJson = meals.getJSONObject(j)
                if (mealJson.optString("dayOfWeek") != dayType) continue
                if (mealJson.optString("timeType") != mealType) continue

                // 생략된 이전 데이터는 휴무가 아니다. optBoolean은 "true" 같은 문자열도
                // 참으로 바꾸므로 실제 boolean 값만 인정한다.
                val mealClosed = mealJson.opt("isClosed") == true

                val menuGroups = mealJson.getJSONArray("menusByType")
                val selectedGroups = mutableMapOf<WidgetCafeteria, MenuGroup>()
                for (k in 0 until menuGroups.length()) {
                    val groupJson = menuGroups.getJSONObject(k)
                    val target = widgetCafeteria(cafeteria, groupJson.optString("menuType")) ?: continue
                    val menu = parseRegularMenuGroup(groupJson, languageCode)
                    val previous = selectedGroups[target]
                    // 첫 일반 메뉴를 우선하고, 모두 비어 있으면 첫 그룹의 휴무 상태를 쓴다.
                    if (previous != null && (previous.menu != null || menu == null)) continue
                    val isClosed = if (groupJson.has("isClosed")) {
                        groupJson.opt("isClosed") == true
                    } else {
                        mealClosed
                    }
                    selectedGroups[target] = MenuGroup(menu, isClosed)
                }

                for (target in widgetCafeteriasOf(cafeteria)) {
                    // 같은 식당·끼니 레코드가 여러 개면 iOS처럼 첫 레코드만 쓴다.
                    // 메뉴와 휴무 상태를 같은 레코드에서 읽어야 서로 어긋나지 않는다.
                    if (!resolvedCafeterias.add(target)) continue
                    val group = selectedGroups[target]
                    group?.menu?.let { menus[target] = it }
                    if (group?.isClosed ?: mealClosed) closedCafeterias.add(target.prefValue)
                }
            }
        }

        return WidgetMealData(
            mealOfDay = mealOfDay.index,
            dormKoreanMenu = menus[WidgetCafeteria.DORM_KOREAN].orEmpty(),
            dormHalalMenu = menus[WidgetCafeteria.DORM_HALAL].orEmpty(),
            studentMenu = menus[WidgetCafeteria.STUDENT].orEmpty(),
            facultyMenu = menus[WidgetCafeteria.FACULTY].orEmpty(),
            closedCafeterias = closedCafeterias,
        )
    }

    private data class MenuGroup(val menu: List<String>?, val isClosed: Boolean)

    private fun widgetCafeteria(cafeteria: String, menuType: String): WidgetCafeteria? =
        when (cafeteria) {
            BapUWidgetContract.Api.CAFETERIA_DORMITORY -> when (menuType) {
                BapUWidgetContract.Api.MENU_KOREAN -> WidgetCafeteria.DORM_KOREAN
                BapUWidgetContract.Api.MENU_HALAL -> WidgetCafeteria.DORM_HALAL
                else -> null
            }
            BapUWidgetContract.Api.CAFETERIA_STUDENT ->
                if (menuType == BapUWidgetContract.Api.MENU_KOREAN) WidgetCafeteria.STUDENT else null
            BapUWidgetContract.Api.CAFETERIA_FACULTY ->
                if (menuType == BapUWidgetContract.Api.MENU_KOREAN) WidgetCafeteria.FACULTY else null
            else -> null
        }

    /** 서버 식당이 대응하는 위젯 식당 목록. */
    private fun widgetCafeteriasOf(cafeteria: String): List<WidgetCafeteria> = when (cafeteria) {
        BapUWidgetContract.Api.CAFETERIA_DORMITORY -> listOf(WidgetCafeteria.DORM_KOREAN, WidgetCafeteria.DORM_HALAL)
        BapUWidgetContract.Api.CAFETERIA_STUDENT -> listOf(WidgetCafeteria.STUDENT)
        BapUWidgetContract.Api.CAFETERIA_FACULTY -> listOf(WidgetCafeteria.FACULTY)
        else -> emptyList()
    }

    private fun parseRegularMenuGroup(groupJson: JSONObject, languageCode: String): List<String>? {
        val sections = groupJson.getJSONArray("sections")
        val menu = mutableListOf<String>()

        for (i in 0 until sections.length()) {
            val sectionJson = sections.getJSONObject(i)
            if (sectionJson.optString("sectionType") != BapUWidgetContract.Api.SECTION_REGULAR) continue

            val menus = sectionJson.getJSONArray("menus")
            for (j in 0 until menus.length()) {
                val itemJson = menus.getJSONObject(j)
                menu.add(localizedMenuName(itemJson, languageCode))
            }
        }

        if (menu.isEmpty()) return null
        return menu
    }

    private fun localizedMenuName(itemJson: JSONObject, languageCode: String): String {
        val ko = itemJson.getString("ko")
        if (!languageCode.startsWith("en")) return ko

        val en = itemJson.optString("en", "")
        return en.takeIf { it.isNotBlank() } ?: ko
    }
}
