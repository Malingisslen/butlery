import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/views/family/household_portions_sheet.dart';
import 'package:butlery/widgets/common/list/butlery_disclosure_row.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/family/meal_fit_section.dart';

/// "Menyn" on Mitt hushåll: the default portions behind a fold. The page owns
/// whether it is open; the folded row still says the value, so closing it
/// hides nothing the person needs to read.
class FamilyMealsSection extends StatefulWidget {
  const FamilyMealsSection({
    required this.expanded,
    required this.onToggle,
    this.householdId,
    super.key,
  });

  /// Null where the person has no household.
  final String? householdId;

  final bool expanded;
  final VoidCallback onToggle;

  @override
  State<FamilyMealsSection> createState() => _FamilyMealsSectionState();
}

class _FamilyMealsSectionState extends State<FamilyMealsSection> {
  late final OwnProfileReader _userService;

  @override
  void initState() {
    super.initState();
    _userService = ServiceLocator.get<OwnProfileReader>();
    _userService.addListener(_onProfileChanged);
  }

  @override
  void dispose() {
    _userService.removeListener(_onProfileChanged);
    super.dispose();
  }

  void _onProfileChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final size = _userService.currentUserProfile?.householdSize;
    final value = size?.toString() ?? l10n.householdSizeRecipeDefault;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ButleryDisclosureRow(
          title: l10n.familyMealsSection,
          summary: value,
          expanded: widget.expanded,
          identifier: 'family-meals',
          onTap: widget.onToggle,
        ),
        if (widget.expanded) ...[
          ButleryListSection(
            rows: [
              ButleryListRow(
                label: l10n.householdPortionsTitle,
                value: value,
                onTap: () => showHouseholdPortionsSheet(context),
              ),
            ],
          ),
          if (widget.householdId case final id?)
            MealFitSection(householdId: id),
          const SizedBox(height: AppDimensions.space16),
        ],
      ],
    );
  }
}
