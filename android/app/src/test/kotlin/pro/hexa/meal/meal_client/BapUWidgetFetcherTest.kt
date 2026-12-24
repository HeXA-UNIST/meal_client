package pro.hexa.meal.meal_client

import org.junit.Assert.assertEquals
import org.junit.Test

class BapUWidgetFetcherTest {
    @Test
    fun `운영시간 캐시 부재는 보고 없이 오류 화면을 유지한다`() {
        val reports = mutableListOf<Throwable>()
        val data = BapUWidgetFetcher.fetch(
            { throw WidgetInfoCacheMissingException() }, { reports.add(it) },
        )
        assertEquals(true, data.isError)
        assertEquals(0, reports.size)
    }

    @Test
    fun `캐시 장애는 한 번 보고하고 보고 실패에도 오류 화면을 유지한다`() {
        val failure = WidgetInfoCacheException("invalid info cache")
        val reports = mutableListOf<Throwable>()
        val data = BapUWidgetFetcher.fetch(
            { throw failure },
            {
                reports.add(it)
                throw IllegalStateException("report failed")
            },
        )
        assertEquals(true, data.isError)
        assertEquals(listOf(failure), reports)
    }

    @Test
    fun `v2 JSON에서 선택한 요일과 끼니의 REGULAR 메뉴만 위젯 데이터로 파싱한다`() {
        val json = """
            {
              "week": {
                "startDate": "2026-06-15",
                "isCurrentWeek": true,
                "nextWeekStart": null
              },
              "lastUpdated": "2026-06-15T09:00:00+09:00",
              "data": [
                {
                  "cafeteria": "DORMITORY",
                  "meals": [
                    {
                      "date": "2026-06-15",
                      "dayOfWeek": "MON",
                      "timeType": "BREAKFAST",
                      "menusByType": [
                        {
                          "menuType": "KOREAN",
                          "sections": [
                            {
                              "sectionType": "REGULAR",
                              "sectionTitle": null,
                              "calorie": 935,
                              "sectionAllergens": null,
                              "menus": [
                                { "ko": "쌀밥", "en": "Rice", "allergens": [] },
                                { "ko": "황태해장국", "en": "Dried pollack soup", "allergens": [1, 5] }
                              ]
                            },
                            {
                              "sectionType": "CONVENIENCE",
                              "sectionTitle": { "ko": "간편식", "en": "Grab-and-go" },
                              "calorie": 300,
                              "sectionAllergens": [1],
                              "menus": [
                                { "ko": "삼각김밥", "en": "Triangle gimbap", "allergens": null }
                              ]
                            }
                          ]
                        },
                        {
                          "menuType": "HALAL",
                          "sections": [
                            {
                              "sectionType": "REGULAR",
                              "sectionTitle": null,
                              "calorie": 958,
                              "sectionAllergens": null,
                              "menus": [
                                { "ko": "할랄밥", "en": "Halal rice", "allergens": [] }
                              ]
                            }
                          ]
                        }
                      ]
                    }
                  ]
                },
                {
                  "cafeteria": "STUDENT",
                  "meals": [
                    {
                      "date": "2026-06-15",
                      "dayOfWeek": "MON",
                      "timeType": "BREAKFAST",
                      "menusByType": [
                        {
                          "menuType": "KOREAN",
                          "sections": [
                            {
                              "sectionType": "REGULAR",
                              "sectionTitle": null,
                              "calorie": null,
                              "sectionAllergens": null,
                              "menus": [
                                { "ko": "학생식당 조식", "en": null, "allergens": null }
                              ]
                            }
                          ]
                        }
                      ]
                    }
                  ]
                },
                {
                  "cafeteria": "FACULTY",
                  "meals": [
                    {
                      "date": "2026-06-15",
                      "dayOfWeek": "MON",
                      "timeType": "BREAKFAST",
                      "menusByType": [
                        {
                          "menuType": "KOREAN",
                          "sections": [
                            {
                              "sectionType": "REGULAR",
                              "sectionTitle": null,
                              "calorie": 730,
                              "sectionAllergens": null,
                              "menus": [
                                { "ko": "교직원식당 조식", "en": null, "allergens": null }
                              ]
                            }
                          ]
                        }
                      ]
                    }
                  ]
                }
              ]
            }
        """.trimIndent()

        val data = BapUWidgetFetcher.parseWidgetMealData(json, "MON", "BREAKFAST", 0)

        assertEquals(listOf("쌀밥", "황태해장국"), data.dormKoreanMenu)
        assertEquals(listOf("할랄밥"), data.dormHalalMenu)
        assertEquals(listOf("학생식당 조식"), data.studentMenu)
        assertEquals(listOf("교직원식당 조식"), data.facultyMenu)
    }

    @Test
    fun `영어 locale에서는 영어 메뉴명을 쓰고 없으면 한국어로 폴백한다`() {
        val json = """
            {
              "week": {
                "startDate": "2026-06-15",
                "isCurrentWeek": true,
                "nextWeekStart": null
              },
              "lastUpdated": "2026-06-15T09:00:00+09:00",
              "data": [
                {
                  "cafeteria": "DORMITORY",
                  "meals": [
                    {
                      "date": "2026-06-15",
                      "dayOfWeek": "MON",
                      "timeType": "BREAKFAST",
                      "menusByType": [
                        {
                          "menuType": "KOREAN",
                          "sections": [
                            {
                              "sectionType": "REGULAR",
                              "sectionTitle": null,
                              "calorie": 935,
                              "sectionAllergens": null,
                              "menus": [
                                { "ko": "쌀밥", "en": "Rice", "allergens": [] },
                                { "ko": "된장국", "en": null, "allergens": [] },
                                { "ko": "김치", "en": "", "allergens": [] }
                              ]
                            }
                          ]
                        }
                      ]
                    }
                  ]
                }
              ]
            }
        """.trimIndent()

        val data = BapUWidgetFetcher.parseWidgetMealData(
            json,
            "MON",
            "BREAKFAST",
            0,
            languageCode = "en"
        )

        assertEquals(listOf("Rice", "된장국", "김치"), data.dormKoreanMenu)
    }

    @Test
    fun `여러 REGULAR 섹션이 있으면 메뉴를 순서대로 합친다`() {
        val json = """
            {
              "week": {
                "startDate": "2026-06-15",
                "isCurrentWeek": true,
                "nextWeekStart": null
              },
              "lastUpdated": "2026-06-15T09:00:00+09:00",
              "data": [
                {
                  "cafeteria": "DORMITORY",
                  "meals": [
                    {
                      "date": "2026-06-16",
                      "dayOfWeek": "TUE",
                      "timeType": "LUNCH",
                      "menusByType": [
                        {
                          "menuType": "KOREAN",
                          "sections": [
                            {
                              "sectionType": "REGULAR",
                              "sectionTitle": null,
                              "calorie": 700,
                              "sectionAllergens": null,
                              "menus": [
                                { "ko": "쌀밥", "en": "Rice", "allergens": [] }
                              ]
                            },
                            {
                              "sectionType": "REGULAR",
                              "sectionTitle": null,
                              "calorie": 700,
                              "sectionAllergens": null,
                              "menus": [
                                { "ko": "된장국", "en": "Soybean paste soup", "allergens": [] }
                              ]
                            }
                          ]
                        }
                      ]
                    }
                  ]
                }
              ]
            }
        """.trimIndent()

        val data = BapUWidgetFetcher.parseWidgetMealData(json, "TUE", "LUNCH", 1)

        assertEquals(listOf("쌀밥", "된장국"), data.dormKoreanMenu)
    }

    @Test
    fun `data가 빈 배열이면 모든 메뉴는 빈 목록이다`() {
        val json = """
            {
              "week": {
                "startDate": "2026-06-15",
                "isCurrentWeek": true,
                "nextWeekStart": null
              },
              "lastUpdated": "2026-06-15T09:00:00+09:00",
              "data": []
            }
        """.trimIndent()

        val data = BapUWidgetFetcher.parseWidgetMealData(json, "MON", "BREAKFAST", 0)

        assertEquals(emptyList<String>(), data.dormKoreanMenu)
        assertEquals(emptyList<String>(), data.dormHalalMenu)
        assertEquals(emptyList<String>(), data.studentMenu)
        assertEquals(emptyList<String>(), data.facultyMenu)
    }

    private fun closedMealJson(
        dormClosedField: String,
        studentClosedField: String = "",
        dormDinnerClosedField: String = "",
    ): String = """
        {
          "week": { "startDate": "2026-06-15", "isCurrentWeek": true, "nextWeekStart": null },
          "lastUpdated": "2026-06-15T09:00:00+09:00",
          "data": [
            {
              "cafeteria": "DORMITORY",
              "meals": [{
                "date": "2026-06-15", "dayOfWeek": "MON", "timeType": "DINNER",
                $dormDinnerClosedField
                "menusByType": [{
                  "menuType": "KOREAN",
                  "sections": [{
                    "sectionType": "REGULAR", "sectionTitle": null, "calorie": 800,
                    "sectionAllergens": null,
                    "menus": [{ "ko": "저녁백반", "en": null, "allergens": [] }]
                  }]
                }]
              }, {
                "date": "2026-06-15", "dayOfWeek": "MON", "timeType": "LUNCH",
                $dormClosedField
                "menusByType": [{
                  "menuType": "KOREAN",
                  "sections": [{
                    "sectionType": "REGULAR", "sectionTitle": null, "calorie": null,
                    "sectionAllergens": null,
                    "menus": [{ "ko": "한글날", "en": "Hangul Day", "allergens": [] }]
                  }]
                }, {
                  "menuType": "HALAL",
                  "sections": [{
                    "sectionType": "REGULAR", "sectionTitle": null, "calorie": null,
                    "sectionAllergens": null,
                    "menus": [{ "ko": "한글날", "en": "Hangul Day", "allergens": [] }]
                  }]
                }]
              }]
            },
            {
              "cafeteria": "STUDENT",
              "meals": [{
                "date": "2026-06-15", "dayOfWeek": "MON", "timeType": "LUNCH",
                $studentClosedField
                "menusByType": [{
                  "menuType": "KOREAN",
                  "sections": [{
                    "sectionType": "REGULAR", "sectionTitle": null, "calorie": 700,
                    "sectionAllergens": null,
                    "menus": [{ "ko": "학생덮밥", "en": null, "allergens": [] }]
                  }]
                }]
              }]
            }
          ]
        }
    """.trimIndent()

    @Test
    fun `isClosed가 true인 식당은 휴무로 파싱하고 기숙사는 한식과 할랄 모두 휴무다`() {
        val data = BapUWidgetFetcher.parseWidgetMealData(
            closedMealJson(dormClosedField = "\"isClosed\": true,"),
            "MON", "LUNCH", 1,
        )

        assertEquals(
            setOf(WidgetCafeteria.DORM_KOREAN.prefValue, WidgetCafeteria.DORM_HALAL.prefValue),
            data.closedCafeterias,
        )
        // 휴무 문구는 일반 메뉴처럼 그대로 읽는다.
        assertEquals(listOf("한글날"), data.dormKoreanMenu)
    }

    @Test
    fun `isClosed가 false이거나 생략되면 휴무가 아니다`() {
        val explicitFalse = BapUWidgetFetcher.parseWidgetMealData(
            closedMealJson(dormClosedField = "\"isClosed\": false,"),
            "MON", "LUNCH", 1,
        )
        val omitted = BapUWidgetFetcher.parseWidgetMealData(
            closedMealJson(dormClosedField = ""),
            "MON", "LUNCH", 1,
        )

        assertEquals(emptySet<Int>(), explicitFalse.closedCafeterias)
        assertEquals(emptySet<Int>(), omitted.closedCafeterias)
    }

    @Test
    fun `boolean이 아닌 isClosed 값은 휴무로 변환하지 않는다`() {
        val data = BapUWidgetFetcher.parseWidgetMealData(
            closedMealJson(
                dormClosedField = "\"isClosed\": \"true\",",
                studentClosedField = "\"isClosed\": 1,",
            ),
            "MON", "LUNCH", 1,
        )

        assertEquals(emptySet<Int>(), data.closedCafeterias)
    }

    @Test
    fun `휴무 판정은 해당 식당과 끼니에만 적용한다`() {
        val json = closedMealJson(
            dormClosedField = "\"isClosed\": true,",
            studentClosedField = "\"isClosed\": false,",
            dormDinnerClosedField = "\"isClosed\": false,",
        )
        val lunch = BapUWidgetFetcher.parseWidgetMealData(json, "MON", "LUNCH", 1)
        val dinner = BapUWidgetFetcher.parseWidgetMealData(json, "MON", "DINNER", 2)

        // 같은 날 기숙사 점심만 휴무이고 학생 식당과 기숙사 저녁은 영향을 받지 않는다.
        assertEquals(
            setOf(WidgetCafeteria.DORM_KOREAN.prefValue, WidgetCafeteria.DORM_HALAL.prefValue),
            lunch.closedCafeterias,
        )
        assertEquals(emptySet<Int>(), dinner.closedCafeterias)
        assertEquals(listOf("저녁백반"), dinner.dormKoreanMenu)
    }

    @Test
    fun `저녁만 휴무이면 점심은 휴무로 표시하지 않는다`() {
        val json = closedMealJson(
            dormClosedField = "\"isClosed\": false,",
            dormDinnerClosedField = "\"isClosed\": true,",
        )
        val lunch = BapUWidgetFetcher.parseWidgetMealData(json, "MON", "LUNCH", 1)
        val dinner = BapUWidgetFetcher.parseWidgetMealData(json, "MON", "DINNER", 2)

        assertEquals(emptySet<Int>(), lunch.closedCafeterias)
        assertEquals(
            setOf(WidgetCafeteria.DORM_KOREAN.prefValue, WidgetCafeteria.DORM_HALAL.prefValue),
            dinner.closedCafeterias,
        )
    }

    // 점심 한 끼니의 끼니·그룹 단위 isClosed 필드를 각각 주입하는 fixture(필드는 `"isClosed": true,` 꼴).
    private fun groupClosedMealJson(
        mealField: String = "",
        dormKoreanField: String = "",
        dormHalalField: String = "",
        studentField: String = "",
        facultyField: String = "",
    ): String = """
        {
          "week": { "startDate": "2026-06-15", "isCurrentWeek": true, "nextWeekStart": null },
          "lastUpdated": "2026-06-15T09:00:00+09:00",
          "data": [
            {
              "cafeteria": "DORMITORY",
              "meals": [{
                "date": "2026-06-15", "dayOfWeek": "MON", "timeType": "LUNCH",
                $mealField
                "menusByType": [{
                  "menuType": "KOREAN",
                  $dormKoreanField
                  "sections": [{
                    "sectionType": "REGULAR", "sectionTitle": null, "calorie": 800,
                    "sectionAllergens": null,
                    "menus": [{ "ko": "한식", "en": null, "allergens": [] }]
                  }]
                }, {
                  "menuType": "HALAL",
                  $dormHalalField
                  "sections": [{
                    "sectionType": "REGULAR", "sectionTitle": null, "calorie": 800,
                    "sectionAllergens": null,
                    "menus": [{ "ko": "할랄", "en": null, "allergens": [] }]
                  }]
                }]
              }]
            },
            {
              "cafeteria": "STUDENT",
              "meals": [{
                "date": "2026-06-15", "dayOfWeek": "MON", "timeType": "LUNCH",
                $mealField
                "menusByType": [{
                  "menuType": "KOREAN",
                  $studentField
                  "sections": [{
                    "sectionType": "REGULAR", "sectionTitle": null, "calorie": 700,
                    "sectionAllergens": null,
                    "menus": [{ "ko": "학생덮밥", "en": null, "allergens": [] }]
                  }]
                }]
              }]
            },
            {
              "cafeteria": "FACULTY",
              "meals": [{
                "date": "2026-06-15", "dayOfWeek": "MON", "timeType": "LUNCH",
                "menusByType": [{
                  "menuType": "KOREAN",
                  $facultyField
                  "sections": [{
                    "sectionType": "REGULAR", "sectionTitle": null, "calorie": 700,
                    "sectionAllergens": null,
                    "menus": [{ "ko": "교직원덮밥", "en": null, "allergens": [] }]
                  }]
                }]
              }]
            }
          ]
        }
    """.trimIndent()

    private fun parseGroupClosed(json: String): Set<Int> =
        BapUWidgetFetcher.parseWidgetMealData(json, "MON", "LUNCH", 1).closedCafeterias

    @Test
    fun `중복 그룹에서는 첫 일반 메뉴와 같은 그룹의 휴무 상태를 쓴다`() {
        val json = """
            {"data": [{"cafeteria": "DORMITORY", "meals": [{
              "dayOfWeek": "MON", "timeType": "LUNCH", "isClosed": true,
              "menusByType": [
                {"menuType": "KOREAN", "isClosed": true, "sections": []},
                {"menuType": "KOREAN", "isClosed": false, "sections": [
                  {"sectionType": "REGULAR", "menus": [{"ko": "쌀밥"}]}
                ]},
                {"menuType": "KOREAN", "isClosed": true, "sections": [
                  {"sectionType": "REGULAR", "menus": [{"ko": "휴무"}]}
                ]}
              ]
            }]}]}
        """.trimIndent()

        val data = BapUWidgetFetcher.parseWidgetMealData(json, "MON", "LUNCH", 1)

        assertEquals(listOf("쌀밥"), data.dormKoreanMenu)
        // 할랄 그룹이 없으므로 할랄만 끼니 단위 휴무를 따른다.
        assertEquals(setOf(WidgetCafeteria.DORM_HALAL.prefValue), data.closedCafeterias)
    }

    @Test
    fun `중복 그룹에 일반 메뉴가 없으면 첫 그룹의 휴무 상태를 쓴다`() {
        val json = """
            {"data": [{"cafeteria": "STUDENT", "meals": [{
              "dayOfWeek": "MON", "timeType": "LUNCH", "isClosed": true,
              "menusByType": [
                {"menuType": "KOREAN", "isClosed": false, "sections": []},
                {"menuType": "KOREAN", "isClosed": true, "sections": []}
              ]
            }]}]}
        """.trimIndent()

        val data = BapUWidgetFetcher.parseWidgetMealData(json, "MON", "LUNCH", 1)

        assertEquals(emptyList<String>(), data.studentMenu)
        assertEquals(emptySet<Int>(), data.closedCafeterias)
    }

    @Test
    fun `같은 식당과 끼니 레코드가 중복되면 첫 레코드의 메뉴와 휴무 상태를 함께 쓴다`() {
        val json = """
            {"data": [{"cafeteria": "STUDENT", "meals": [
              {"dayOfWeek": "MON", "timeType": "LUNCH", "isClosed": false, "menusByType": [
                {"menuType": "KOREAN", "sections": [
                  {"sectionType": "REGULAR", "menus": [{"ko": "쌀밥"}]}
                ]}
              ]},
              {"dayOfWeek": "MON", "timeType": "LUNCH", "isClosed": true, "menusByType": [
                {"menuType": "KOREAN", "sections": [
                  {"sectionType": "REGULAR", "menus": [{"ko": "휴무"}]}
                ]}
              ]}
            ]}]}
        """.trimIndent()

        val data = BapUWidgetFetcher.parseWidgetMealData(json, "MON", "LUNCH", 1)

        assertEquals(listOf("쌀밥"), data.studentMenu)
        assertEquals(emptySet<Int>(), data.closedCafeterias)
    }

    @Test
    fun `할랄 그룹만 휴무이면 기숙사 할랄만 휴무다`() {
        val closed = parseGroupClosed(
            groupClosedMealJson(
                mealField = "\"isClosed\": false,",
                dormKoreanField = "\"isClosed\": false,",
                dormHalalField = "\"isClosed\": true,",
            ),
        )

        assertEquals(setOf(WidgetCafeteria.DORM_HALAL.prefValue), closed)
    }

    @Test
    fun `한식 그룹만 휴무이면 기숙사 한식만 휴무다`() {
        val closed = parseGroupClosed(
            groupClosedMealJson(
                mealField = "\"isClosed\": false,",
                dormKoreanField = "\"isClosed\": true,",
                dormHalalField = "\"isClosed\": false,",
            ),
        )

        assertEquals(setOf(WidgetCafeteria.DORM_KOREAN.prefValue), closed)
    }

    @Test
    fun `그룹 플래그가 끼니 단위 플래그보다 우선한다`() {
        val closed = parseGroupClosed(
            groupClosedMealJson(
                mealField = "\"isClosed\": true,",
                dormKoreanField = "\"isClosed\": true,",
                dormHalalField = "\"isClosed\": false,",
            ),
        )

        // 끼니 단위 true를 받은 학생 식당(그룹 키 없음)은 그대로 휴무다.
        assertEquals(
            setOf(WidgetCafeteria.DORM_KOREAN.prefValue, WidgetCafeteria.STUDENT.prefValue),
            closed,
        )
    }

    @Test
    fun `그룹 플래그가 생략된 그룹만 끼니 단위 플래그를 따른다`() {
        val closed = parseGroupClosed(
            groupClosedMealJson(
                mealField = "\"isClosed\": true,",
                dormHalalField = "\"isClosed\": false,",
            ),
        )

        assertEquals(
            setOf(
                WidgetCafeteria.DORM_KOREAN.prefValue,
                WidgetCafeteria.STUDENT.prefValue,
            ),
            closed,
        )
    }

    @Test
    fun `학생·교직원 식당은 한식 그룹 플래그를 따른다`() {
        val closed = parseGroupClosed(
            groupClosedMealJson(
                studentField = "\"isClosed\": true,",
                facultyField = "\"isClosed\": true,",
            ),
        )

        assertEquals(
            setOf(WidgetCafeteria.STUDENT.prefValue, WidgetCafeteria.FACULTY.prefValue),
            closed,
        )
    }

    @Test
    fun `boolean이 아닌 그룹 isClosed 값은 휴무로 변환하지 않는다`() {
        val closed = parseGroupClosed(
            groupClosedMealJson(
                dormKoreanField = "\"isClosed\": \"true\",",
                dormHalalField = "\"isClosed\": 1,",
                studentField = "\"isClosed\": null,",
            ),
        )

        assertEquals(emptySet<Int>(), closed)
    }
}
