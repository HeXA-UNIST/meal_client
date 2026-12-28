package pro.hexa.meal.meal_client

import org.junit.Assert.assertEquals
import org.junit.Test

class BapUWidgetDataHelperTest {
    @Test
    fun `메뉴 단축은 일품) 같은 접두사와 끝의 설명만 제거하고 앞과 중간의 괄호는 유지한다`() {
        val cases = listOf(
            "규동(소고기덮밥) (소불고기, 계란, 쯔유, 양파, 대파)" to "규동(소고기덮밥)",
            "후리가케김가루밥 (꼬지어묵,우동면,쯔유,대파)" to "후리가케김가루밥",
            "일품)돈까스" to "돈까스",
            "일품) 규동(소고기덮밥) (소불고기, 계란)" to "규동(소고기덮밥)",
            "(특선)비빔밥 (나물, 고추장)" to "(특선)비빔밥",
            "(특선) 규동(소고기덮밥) (소불고기)" to "(특선) 규동(소고기덮밥)",
            "돈까스 (국내산) & 샐러드" to "돈까스 (국내산) & 샐러드",
            "돈까스(국내산)&샐러드" to "돈까스(국내산)&샐러드",
            "  (자율배식)  " to "(자율배식)",
            "일품) (국내산)" to "일품)",
            "   " to "",
        )
        for ((input, expected) in cases) {
            assertEquals(expected, formatWidgetMenuItem(input))
        }
    }

    @Test
    fun `위젯 dp 크기를 AOSP 셀 공식 기준 크기 라벨로 변환한다`() {
        assertEquals("2x2", androidWidgetCellSizeLabel(110f, 110f))
        assertEquals("3x3", androidWidgetCellSizeLabel(180f, 180f))
        assertEquals("4x2", androidWidgetCellSizeLabel(250f, 110f))
        assertEquals(null, androidWidgetCellSizeLabel(0f, 110f))
        assertEquals(null, androidWidgetCellSizeLabel(110f, -10f))
        assertEquals(null, androidWidgetCellSizeLabel(Float.NaN, 110f))
        assertEquals(null, androidWidgetCellSizeLabel(110f, Float.POSITIVE_INFINITY))
    }
}
