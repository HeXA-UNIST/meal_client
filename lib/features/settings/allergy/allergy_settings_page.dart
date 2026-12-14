import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:meal_client/domain/allergen.dart';
import 'package:meal_client/l10n/app_localizations.dart';

import '../bapu_settings.dart';
import 'allergy_settings.dart';

class AllergySettingsPage extends StatelessWidget {
  const AllergySettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final enabledIds = context.watch<BapuSettings>().allergy.enabledIds;
    final noteStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.manageAllergies)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Text(l10n.allergyNoticeTitle, style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Text(l10n.allergyNotice, style: noteStyle),
          const Divider(height: 32),
          Text(l10n.allergySelectionHint, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var id = minAllergenId; id <= maxAllergenId; id++)
                FilterChip(
                  // 선택해도 줄바꿈이 달라지지 않도록 아이콘 자리를 항상 유지한다.
                  showCheckmark: false,
                  avatar: Icon(
                    enabledIds.contains(id) ? Icons.check : Icons.add,
                    size: 18,
                  ),
                  label: Text(allergenName(l10n, id, short: true)),
                  labelStyle: const TextStyle(fontWeight: FontWeight.w600),
                  selected: enabledIds.contains(id),
                  onSelected: (_) =>
                      context.read<BapuSettings>().toggleAllergen(id),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(l10n.allergyEggNote, style: noteStyle),
          Text(l10n.allergyShellfishNote, style: noteStyle),
        ],
      ),
    );
  }
}
