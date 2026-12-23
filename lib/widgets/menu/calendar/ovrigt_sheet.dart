/// The sheet behind an Övrigt cell: every dish in the place, and a way to add
/// one. The cell shows the first dish and "+N", so this is where the rest are
/// reached; a dish opens the same actions as a dish in any other place.
library;

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';

sealed class OvrigtSheetResult {
  const OvrigtSheetResult();
}

/// A dish was chosen; what to do with it is asked next, as for any dish.
class OvrigtPickDish extends OvrigtSheetResult {
  const OvrigtPickDish(this.entry);
  final WeeklyMenuPlanEntry entry;
}

/// "Lägg till rätt".
class OvrigtAddDish extends OvrigtSheetResult {
  const OvrigtAddDish();
}

Future<OvrigtSheetResult?> showOvrigtSheet(
  BuildContext context, {
  required String dayName,
  required List<WeeklyMenuPlanEntry> entries,
  required String Function(WeeklyMenuPlanEntry entry) titleOf,
}) {
  return showButlerySheet<OvrigtSheetResult>(
    context: context,
    builder: (sheetContext) {
      final cs = Theme.of(sheetContext).colorScheme;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppDimensions.space24,
            0,
            AppDimensions.space24,
            AppDimensions.space24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                sheetContext.l10n.weeklyMenuOvrigtSheetTitle(dayName),
                style: AppTextStyles.headlineSmall.copyWith(
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: AppDimensions.space12),
              Flexible(
                child: ButlerySheetListCard(
                  margin: false,
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => const ButleryDivider(
                      spacing: 1,
                      indent: AppDimensions.space16,
                      endIndent: AppDimensions.space16,
                    ),
                    itemBuilder: (_, i) => Semantics(
                      button: true,
                      label: sheetContext.l10n.a11yMenuPlanRecipeOpen,
                      child: Material(
                        type: MaterialType.transparency,
                        child: PressFill(
                          surface: PressSurface.base,
                          child: InkWell(
                            onTap: () => Navigator.pop(
                              sheetContext,
                              OvrigtPickDish(entries[i]),
                            ),
                            child: Container(
                              constraints: const BoxConstraints(
                                minHeight: AppDimensions.minTouchTarget,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppDimensions.space16,
                                vertical: AppDimensions.space8,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      titleOf(entries[i]),
                                      style: AppTextStyles.labelLargeBold
                                          .copyWith(
                                            color: cs.onSurface,
                                          ),
                                    ),
                                  ),
                                  const ButleryChevron(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppDimensions.space16),
              ActionButtons.outlinedButton(
                sheetContext,
                onPressed: () =>
                    Navigator.pop(sheetContext, const OvrigtAddDish()),
                icon: ButleryIcons.plus,
                label: sheetContext.l10n.weeklyMenuOvrigtSheetAdd,
                isExpanded: true,
              ),
            ],
          ),
        ),
      );
    },
  );
}
