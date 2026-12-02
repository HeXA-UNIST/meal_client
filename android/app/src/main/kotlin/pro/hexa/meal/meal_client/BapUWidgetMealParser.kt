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
        var dormKoreanMenu: List<String>? = null
        var dormHalalMenu: List<String>? = null
        var studentMenu: List<String>? = null
        var facultyMenu: List<String>? = null
        val closedCafeterias = mutableSetOf<Int>()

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
                val presentGroups = mutableSetOf<WidgetCafeteria>()
                for (k in 0 until menuGroups.length()) {
                    val groupJson = menuGroups.getJSONObject(k)
                    // 그룹(한식·할랄) 플래그가 있으면 우선하고, 생략된 이전 데이터는 끼니 단위
                    // 플래그를 따른다. 그룹 값이 boolean이 아니면 휴무로 보지 않는다.
                    val groupClosed = if (groupJson.has("isClosed")) {
                        groupJson.opt("isClosed") == true
                    } else {
                        mealClosed
                    }
                    closedWidgetCafeteria(cafeteria, groupJson.optString("menuType"))?.let {
                        presentGroups.add(it)
                        if (groupClosed) closedCafeterias.add(it.prefValue)
                    }
                    val parsed = parseRegularMenuGroup(groupJson, languageCode) ?: continue

                    when (cafeteria) {
                        BapUWidgetContract.Api.CAFETERIA_DORMITORY -> when (groupJson.optString("menuType")) {
                            BapUWidgetContract.Api.MENU_KOREAN -> if (dormKoreanMenu == null) {
                                dormKoreanMenu = parsed
                            }
                            BapUWidgetContract.Api.MENU_HALAL -> if (dormHalalMenu == null) {
                                dormHalalMenu = parsed
                            }
                        }
                        BapUWidgetContract.Api.CAFETERIA_STUDENT ->
                            if (groupJson.optString("menuType") == BapUWidgetContract.Api.MENU_KOREAN && studentMenu == null) {
                                studentMenu = parsed
                            }
                        BapUWidgetContract.Api.CAFETERIA_FACULTY ->
                            if (groupJson.optString("menuType") == BapUWidgetContract.Api.MENU_KOREAN && facultyMenu == null) {
                                facultyMenu = parsed
                            }
                    }
                }

                // 해당 그룹 항목이 아예 없으면 끼니 단위 플래그를 따른다(이전 동작 유지).
                if (mealClosed) {
                    for (target in widgetCafeteriasOf(cafeteria)) {
                        if (target !in presentGroups) closedCafeterias.add(target.prefValue)
                    }
                }
            }
        }

        return WidgetMealData(
            mealOfDay = mealOfDay.index,
            dormKoreanMenu = dormKoreanMenu ?: emptyList(),
            dormHalalMenu = dormHalalMenu ?: emptyList(),
            studentMenu = studentMenu ?: emptyList(),
            facultyMenu = facultyMenu ?: emptyList(),
            closedCafeterias = closedCafeterias,
        )
    }

    /** 휴무인 메뉴 그룹이 대응하는 위젯 식당. 위젯이 다루지 않는 그룹은 null이다. */
    private fun closedWidgetCafeteria(cafeteria: String, menuType: String): WidgetCafeteria? =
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
