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

    return Scaffold(
      appBar: AppBar(title: Text(l10n.manageAllergies)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(
              l10n.allergyNotice,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const Divider(height: 16, indent: 16, endIndent: 16),
          for (var id = minAllergenId; id <= maxAllergenId; id++)
            CheckboxListTile.adaptive(
              title: Text('$id. ${allergenName(l10n, id)}'),
              value: enabledIds.contains(id),
              activeColor: theme.colorScheme.primary,
              onChanged: (_) => context.read<BapuSettings>().toggleAllergen(id),
            ),
        ],
      ),
    );
  }
}
