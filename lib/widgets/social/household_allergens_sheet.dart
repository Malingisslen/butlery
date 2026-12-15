// "Allergier i hushållet" on Familj & hushåll: the three household allergen
// switches live in one sheet instead of filling the page (Malin, Mitt hushåll
// D). Each switch still hides itself while it does not apply.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/views/settings/widgets/household_allergen_filter_tile.dart';
import 'package:butlery/views/settings/widgets/household_allergen_sharing_tile.dart';
import 'package:butlery/views/settings/widgets/meal_allergen_scope_tile.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

Future<void> showHouseholdAllergensSheet(BuildContext context) {
  return showButlerySheet<void>(
    context: context,
    builder: (_) => const HouseholdAllergensSheet(),
  );
}

/// Public so widget tests can pump it without a route.
class HouseholdAllergensSheet extends StatelessWidget {
  const HouseholdAllergensSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppDimensions.space16,
          AppDimensions.space16,
          AppDimensions.space16,
          AppDimensions.space24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                context.l10n.familyAllergiesSection,
                style: AppTextStyles.titleBold.copyWith(color: cs.onSurface),
              ),
            ),
            const SizedBox(height: AppDimensions.space8),
            // BUT-1465, BUT-2362, BUT-1693.
            const HouseholdAllergenFilterTile(),
            const MealAllergenScopeTile(dividerAbove: true),
            const HouseholdAllergenSharingTile(dividerAbove: true),
          ],
        ),
      ),
    );
  }
}
