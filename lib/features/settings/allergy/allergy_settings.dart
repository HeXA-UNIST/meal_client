import 'package:meal_client/l10n/app_localizations.dart';

class AllergySettings {
  final Set<int> enabledIds;

  AllergySettings({Set<int> enabledIds = const {}})
    : enabledIds = Set.unmodifiable(enabledIds);

  AllergySettings toggle(int id) {
    final next = Set<int>.of(enabledIds);
    next.contains(id) ? next.remove(id) : next.add(id);
    return AllergySettings(enabledIds: next);
  }

  AllergySettings reset() => AllergySettings();
}

String allergenName(AppLocalizations l10n, int id, {bool short = false}) =>
    switch (id) {
      1 => l10n.allergenEgg,
      2 => l10n.allergenMilk,
      3 => l10n.allergenBuckwheat,
      4 => l10n.allergenPeanut,
      5 => l10n.allergenSoybean,
      6 => l10n.allergenWheat,
      7 => l10n.allergenMackerel,
      8 => l10n.allergenCrab,
      9 => l10n.allergenShrimp,
      10 => l10n.allergenPork,
      11 => l10n.allergenPeach,
      12 => l10n.allergenTomato,
      13 => l10n.allergenSulfites,
      14 => l10n.allergenWalnut,
      15 => l10n.allergenChicken,
      16 => l10n.allergenBeef,
      17 => l10n.allergenSquid,
      18 => short ? l10n.allergenShellfishShort : l10n.allergenShellfish,
      19 => l10n.allergenPineNut,
      _ => throw ArgumentError.value(id, 'id'),
    };

/// 번호 오름차순으로 이름을 나열한다.
String allergenNames(
  AppLocalizations l10n,
  Iterable<int> ids, {
  bool short = false,
}) => (ids.toList()..sort())
    .map((id) => allergenName(l10n, id, short: short))
    .join(', ');
