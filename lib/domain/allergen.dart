/// 식품의약품안전처 알레르기 유발물질 표시 번호 범위.
const minAllergenId = 1;
const maxAllergenId = 19;

bool isValidAllergenId(int id) => id >= minAllergenId && id <= maxAllergenId;
