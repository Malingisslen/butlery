// "Allergier i hushållet" on Familj & hushåll: the three household allergen
// switches live in one sheet instead of filling the page (Malin, Mitt hushåll
// D). Each switch still hides itself while it does not apply.
library;

import 'package:flutter/material.dart';
import 'package:butlery/core/utils/logger.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/views/settings/widgets/household_allergen_filter_tile.dart';
import 'package:butlery/views/settings/widgets/household_allergen_sharing_tile.dart';
import 'package:butlery/views/settings/widgets/meal_allergen_scope_tile.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/household_service.dart';

Future<void> showHouseholdAllergensSheet(BuildContext context) {
  return showButlerySheet<void>(
    context: context,
    builder: (_) => const HouseholdAllergensSheet(),
  );
}

/// Public so widget tests can pump it without a route.
class HouseholdAllergensSheet extends StatefulWidget {
  const HouseholdAllergensSheet({super.key});

  @override
  State<HouseholdAllergensSheet> createState() =>
      _HouseholdAllergensSheetState();
}

class _HouseholdAllergensSheetState extends State<HouseholdAllergensSheet> {
  late bool _hasHousehold;

  @override
  void initState() {
    super.initState();
    final service = ServiceLocator.tryGet<HouseholdService>();
    _hasHousehold = service?.hasHousehold ?? false;
    if (!_hasHousehold && service != null) {
      ensureHouseholdFriendsReady()
          .catchError((Object error) {
            AppLogger.warning(
              'Household roster unavailable (${error.runtimeType})',
            );
          })
          .then((_) => service.checkHousehold())
          .then((_) {
            if (!mounted) return;
            final ready = service.hasHousehold;
            if (ready != _hasHousehold) {
              setState(() => _hasHousehold = ready);
            }
          });
    }
  }

  // BUT-1465, BUT-2362, BUT-1693.
  static const Widget _tiles = Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      HouseholdAllergenFilterTile(),
      MealAllergenScopeTile(dividerAbove: true),
      HouseholdAllergenSharingTile(dividerAbove: true),
    ],
  );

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
            // Every tile hides itself without a household, and an empty card
            // must not be left standing.
            if (_hasHousehold)
              const ButlerySheetListCard(margin: false, child: _tiles)
            else
              _tiles,
          ],
        ),
      ),
    );
  }
}
