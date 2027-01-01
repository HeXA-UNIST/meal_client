import 'package:meal_client/domain/meal.dart';
import 'package:meal_client/features/info/app_info.dart';
import 'package:meal_client/features/meal/meal_data_source.dart';

/// 스토어 스크린샷 촬영용 고정 시각: 2026-05-13(수) 12:10 KST.
///
/// 눈 효과 기간(12~1월)을 피해 무한 Ticker가 돌지 않게 하고,
/// 평일 점심 운영시간 중이라 카드에 운영중 배지가 표시되도록 맞춘다.
final screenshotNowUtc = DateTime.utc(2026, 5, 13, 3, 10);

final screenshotCurrentWeekMeta = WeekMeta(
  startDate: DateTime.utc(2026, 5, 11),
  isCurrentWeek: true,
  nextWeekStart: '2026-05-18',
);

/// 실제 `/v2/info` 운영시간을 반영한다. 시작 공지 팝업 방지를 위해 announcement는 null로 둔다.
AppInfo screenshotAppInfo() => const AppInfo(
  announcement: null,
  operatingHours: OperatingHours(
    weekday: OperatingHoursPeriod({
      Cafeteria.dormitory: {
        MealOfDay.breakfast: OperatingTimeRange(start: '08:00', end: '09:20'),
        MealOfDay.lunch: OperatingTimeRange(start: '11:30', end: '13:30'),
        MealOfDay.dinner: OperatingTimeRange(start: '17:30', end: '19:20'),
      },
      Cafeteria.student: {
        MealOfDay.lunch: OperatingTimeRange(start: '11:00', end: '13:30'),
        MealOfDay.dinner: OperatingTimeRange(start: '17:00', end: '19:00'),
      },
      Cafeteria.faculty: {
        MealOfDay.lunch: OperatingTimeRange(start: '11:00', end: '13:00'),
        MealOfDay.dinner: OperatingTimeRange(start: '17:30', end: '19:30'),
      },
    }),
    weekend: OperatingHoursPeriod({
      Cafeteria.dormitory: {
        MealOfDay.breakfast: OperatingTimeRange(start: '08:00', end: '09:20'),
        MealOfDay.lunch: OperatingTimeRange(start: '11:30', end: '13:30'),
        MealOfDay.dinner: OperatingTimeRange(start: '17:30', end: '19:00'),
      },
    }),
  ),
);

MealResponse screenshotCurrentWeekMealResponse() => (
  weekMeal: screenshotCurrentWeekMeal(),
  weekMeta: screenshotCurrentWeekMeta,
);

/// 현재 주 식단 (2026-12-21 / 2026-12-28 실제 UNIST 식단 텍스트 조합).
/// 촬영 요일(수요일) 점심에 4개 카드와 특별식 구분선이 모두 보이도록 구성한다.
WeekMeal screenshotCurrentWeekMeal() {
  final week = WeekMeal.empty();

  // 수요일 아침
  _fillDayBreakfast(week, DayOfWeek.wed);

  // 수요일 점심 (메인 촬영 화면, 4개 카드)
  week[DayOfWeek.wed][MealOfDay.lunch][Cafeteria.dormitory]
    ..add(
      KoreanMeal(
        sections: [
          MealSection(
            type: MealSectionType.regular,
            kcal: 1055,
            menu: const [
              MealMenuItem(ko: '귀리쌀밥', en: 'Oat Rice'),
              MealMenuItem(ko: '냉이된장국', en: 'Herb Doenjang Soup'),
              MealMenuItem(ko: '고추장돼지불고기', en: 'Spicy Pork Bulgogi'),
              MealMenuItem(ko: '초간장알배기배추찜', en: 'Steamed Cabbage'),
              MealMenuItem(ko: '우엉채간장조림', en: 'Braised Burdock'),
              MealMenuItem(ko: '배추김치', en: 'Kimchi'),
            ],
          ),
        ],
      ),
    )
    ..add(
      HalalMeal(
        sections: [
          MealSection(
            type: MealSectionType.regular,
            kcal: 1023,
            menu: const [
              MealMenuItem(ko: '쌀밥', en: 'Rice'),
              MealMenuItem(ko: '야채춘권&사모사', en: 'Spring Roll/Samosa'),
              MealMenuItem(ko: '계란후라이2EA', en: '2 Fried Eggs'),
              MealMenuItem(ko: '닭살볶음우동', en: 'Chicken Udon'),
              MealMenuItem(ko: '배추김치', en: 'Kimchi'),
              MealMenuItem(ko: '아이스티', en: 'Iced Tea'),
            ],
          ),
        ],
      ),
    );

  week[DayOfWeek.wed][MealOfDay.lunch][Cafeteria.student].add(
    Meal(
      sections: [
        MealSection(
          type: MealSectionType.regular,
          kcal: 1016,
          menu: const [
            MealMenuItem(ko: '쌀밥', en: 'Rice'),
            MealMenuItem(ko: '우삼겹된장찌개', en: 'Beef Soybean Stew'),
            MealMenuItem(ko: '소떡소떡볶음', en: 'Sausage Rice Cakes'),
            MealMenuItem(ko: '야채계란찜', en: 'Steamed Egg'),
            MealMenuItem(ko: '매콤콩나물무침', en: 'Spicy Bean Sprouts'),
            MealMenuItem(ko: '배추김치', en: 'Kimchi'),
          ],
        ),
        MealSection(
          type: MealSectionType.special,
          kcal: 1015,
          menu: const [
            MealMenuItem(ko: '한그릇)봉골레파스타', en: 'Vongole Pasta'),
            MealMenuItem(ko: '순살치킨카츠&소스', en: 'Chicken Katsu'),
          ],
        ),
      ],
    ),
  );

  week[DayOfWeek.wed][MealOfDay.lunch][Cafeteria.faculty].add(
    Meal(
      sections: [
        MealSection(
          type: MealSectionType.regular,
          kcal: 977,
          menu: const [
            MealMenuItem(ko: '쌀밥', en: 'Steamed Rice'),
            MealMenuItem(ko: '조개살미역국', en: 'Clam Seaweed Soup'),
            MealMenuItem(ko: '숯불향제육볶음', en: 'Grilled Spicy Pork'),
            MealMenuItem(ko: '알배기배추쌈&쌈장', en: 'Cabbage Wraps'),
            MealMenuItem(ko: '맛살미역줄기볶음', en: 'Seaweed Stems'),
            MealMenuItem(ko: '배추김치', en: 'Kimchi'),
            MealMenuItem(ko: '캐모마일차', en: 'Chamomile Tea'),
          ],
        ),
      ],
    ),
  );

  // 수요일 저녁
  _fillDayDinner(week, DayOfWeek.wed);

  // 주변 요일도 실제 식단으로 채워 스와이프·탭 시 빈 화면이 보이지 않게 한다.
  for (final day in [
    DayOfWeek.mon,
    DayOfWeek.tue,
    DayOfWeek.thu,
    DayOfWeek.fri,
  ]) {
    _fillDayBreakfast(week, day);
    _fillSimpleLunch(week, day);
    _fillDayDinner(week, day);
  }

  return week;
}

/// 다음 주 미리보기 식단 (실제 UNIST 식단 텍스트 조합).
/// 월요일 아침(천원의아침밥·간편식)과 월요일 점심(4개 카드 + 특별식)을 모두 채운다.
WeekMeal screenshotNextWeekMeal() {
  final week = WeekMeal.empty();

  week[DayOfWeek.mon][MealOfDay.breakfast][Cafeteria.dormitory].add(
    KoreanMeal(
      sections: [
        MealSection(
          type: MealSectionType.regular,
          title: const MealSectionTitle(
            ko: '천원의아침밥',
            en: 'Thousand Won Breakfast',
          ),
          kcal: 976,
          menu: const [
            MealMenuItem(ko: '쌀밥', en: 'Rice'),
            MealMenuItem(ko: '맑은콩나물국', en: 'Bean Sprout Soup'),
            MealMenuItem(ko: '양념두부조림', en: 'Braised Tofu in Seasoned Sauce'),
            MealMenuItem(ko: '고기산적구이*케찹', en: 'Grilled Meat Patties & Ketchup'),
            MealMenuItem(ko: '배추김치', en: 'Kimchi'),
          ],
        ),
        MealSection(
          type: MealSectionType.convenience,
          menu: const [
            MealMenuItem(ko: '꼬마꿀호떡', en: 'Mini Honey Hotteok'),
            MealMenuItem(ko: '후랑크바', en: 'Frank Hot Bar'),
            MealMenuItem(ko: '쌀식혜', en: 'Rice Sikhye'),
          ],
        ),
      ],
    ),
  );

  week[DayOfWeek.mon][MealOfDay.lunch][Cafeteria.dormitory]
    ..add(
      KoreanMeal(
        sections: [
          MealSection(
            type: MealSectionType.regular,
            kcal: 956,
            menu: const [
              MealMenuItem(ko: '쌀밥', en: 'Rice'),
              MealMenuItem(ko: '돈육김치찌개', en: 'Pork Kimchi Stew'),
              MealMenuItem(ko: '부추어묵잡채', en: 'Fish Cake Japchae'),
              MealMenuItem(ko: '계란후라이2EA*비빔간장', en: '2 Fried Eggs'),
              MealMenuItem(ko: '참나물얼갈이무침', en: 'Seasoned Greens'),
              MealMenuItem(ko: '양념무말랭이지', en: 'Dried Radish'),
            ],
          ),
        ],
      ),
    )
    ..add(
      HalalMeal(
        sections: [
          MealSection(
            type: MealSectionType.regular,
            kcal: 991,
            menu: const [
              MealMenuItem(ko: '쌀밥', en: 'Rice'),
              MealMenuItem(ko: '고등어구이', en: 'Grilled Mackerel'),
              MealMenuItem(ko: '계란야채스크램블', en: 'Scrambled Eggs'),
              MealMenuItem(ko: '닭살푸실리샐러드', en: 'Chicken Salad'),
              MealMenuItem(ko: '배추김치', en: 'Kimchi'),
              MealMenuItem(ko: '아이스티', en: 'Iced Tea'),
            ],
          ),
        ],
      ),
    );

  week[DayOfWeek.mon][MealOfDay.lunch][Cafeteria.student].add(
    Meal(
      sections: [
        MealSection(
          type: MealSectionType.regular,
          kcal: 1042,
          menu: const [
            MealMenuItem(ko: '쌀밥', en: 'Rice'),
            MealMenuItem(ko: '청양초콩나물국', en: 'Bean Sprout Soup'),
            MealMenuItem(ko: '간장돼지불백', en: 'Soy Pork Bulgogi'),
            MealMenuItem(ko: '미역줄기볶음', en: 'Seaweed Stems'),
            MealMenuItem(ko: '양념깻잎지', en: 'Perilla Leaves'),
            MealMenuItem(ko: '배추김치', en: 'Kimchi'),
          ],
        ),
        MealSection(
          type: MealSectionType.special,
          kcal: 1073,
          menu: const [
            MealMenuItem(ko: '한그릇)참치김치마요덮밥', en: 'Tuna Mayo Bowl'),
            MealMenuItem(ko: '유부우동국', en: 'Tofu Udon Soup'),
          ],
        ),
      ],
    ),
  );

  week[DayOfWeek.mon][MealOfDay.lunch][Cafeteria.faculty].add(
    Meal(
      sections: [
        MealSection(
          type: MealSectionType.regular,
          kcal: 1179,
          menu: const [
            MealMenuItem(ko: '쌀밥', en: 'Steamed Rice'),
            MealMenuItem(ko: '순살감자탕', en: 'Pork Bone Soup'),
            MealMenuItem(ko: '수라간떡갈비구이', en: 'Short Rib Patties'),
            MealMenuItem(ko: '호박야채채전', en: 'Zucchini Fritters'),
            MealMenuItem(ko: '미나리숙주나물', en: 'Bean Sprout Salad'),
            MealMenuItem(ko: '깍두기', en: 'Radish Kimchi'),
            MealMenuItem(ko: '현미녹차', en: 'Green Tea'),
          ],
        ),
      ],
    ),
  );

  _fillDayDinner(week, DayOfWeek.mon);
  for (final day in [
    DayOfWeek.tue,
    DayOfWeek.wed,
    DayOfWeek.thu,
    DayOfWeek.fri,
  ]) {
    _fillDayBreakfast(week, day);
    _fillSimpleLunch(week, day);
    _fillDayDinner(week, day);
  }

  return week;
}

void _fillDayBreakfast(WeekMeal week, DayOfWeek day) {
  week[day][MealOfDay.breakfast][Cafeteria.dormitory].add(
    KoreanMeal(
      sections: [
        MealSection(
          type: MealSectionType.regular,
          title: const MealSectionTitle(
            ko: '천원의아침밥',
            en: 'Thousand Won Breakfast',
          ),
          kcal: 989,
          menu: const [
            MealMenuItem(ko: '쌀밥', en: 'Rice'),
            MealMenuItem(ko: '호박고추장국', en: 'Pumpkin Gochujang Soup'),
            MealMenuItem(ko: '스크램블에그', en: 'Scrambled Eggs'),
            MealMenuItem(ko: '동그랑땡난자완스', en: 'Mini Meat Patties'),
            MealMenuItem(ko: '배추김치', en: 'Kimchi'),
          ],
        ),
        MealSection(
          type: MealSectionType.convenience,
          menu: const [
            MealMenuItem(ko: '슈크림빵', en: 'Cream Puff'),
            MealMenuItem(ko: '삼각김밥', en: 'Triangle Gimbap'),
            MealMenuItem(ko: '과일주스', en: 'Fruit Juice'),
          ],
        ),
      ],
    ),
  );
}

void _fillSimpleLunch(WeekMeal week, DayOfWeek day) {
  week[day][MealOfDay.lunch][Cafeteria.dormitory].add(
    KoreanMeal(
      sections: [
        MealSection(
          type: MealSectionType.regular,
          kcal: 1028,
          menu: const [
            MealMenuItem(ko: '쌀밥', en: 'Rice'),
            MealMenuItem(ko: '청국장된장찌개', en: 'Soybean Paste Stew'),
            MealMenuItem(ko: '매콤양념순두부찜', en: 'Steamed Soft Tofu'),
            MealMenuItem(ko: '배추김치', en: 'Kimchi'),
          ],
        ),
      ],
    ),
  );
  week[day][MealOfDay.lunch][Cafeteria.faculty].add(
    Meal(
      sections: [
        MealSection(
          type: MealSectionType.regular,
          kcal: 956,
          menu: const [
            MealMenuItem(ko: '쌀밥', en: 'Steamed Rice'),
            MealMenuItem(ko: '얼큰소고기육개장', en: 'Spicy Beef Yukgaejang'),
            MealMenuItem(ko: '연두부찜*양념장', en: 'Steamed Soft Tofu'),
            MealMenuItem(ko: '배추김치', en: 'Napa Cabbage Kimchi'),
          ],
        ),
      ],
    ),
  );
}

void _fillDayDinner(WeekMeal week, DayOfWeek day) {
  week[day][MealOfDay.dinner][Cafeteria.dormitory].add(
    KoreanMeal(
      sections: [
        MealSection(
          type: MealSectionType.regular,
          kcal: 1013,
          menu: const [
            MealMenuItem(ko: '쌀밥', en: 'Rice'),
            MealMenuItem(ko: '얼큰닭개장', en: 'Spicy Chicken Soup'),
            MealMenuItem(ko: '사각어묵볶음', en: 'Stir-fried Square Fish Cakes'),
            MealMenuItem(ko: '배추김치', en: 'Kimchi'),
          ],
        ),
      ],
    ),
  );
  week[day][MealOfDay.dinner][Cafeteria.faculty].add(
    Meal(
      sections: [
        MealSection(
          type: MealSectionType.regular,
          kcal: 1275,
          menu: const [
            MealMenuItem(ko: '쌀밥', en: 'Steamed Rice'),
            MealMenuItem(ko: '돼지고기김치찜', en: 'Braised Pork with Kimchi'),
            MealMenuItem(ko: '맛초킹탕수육', en: 'Soy-Glazed Crispy Pork'),
            MealMenuItem(ko: '배추김치', en: 'Napa Cabbage Kimchi'),
          ],
        ),
      ],
    ),
  );
}
