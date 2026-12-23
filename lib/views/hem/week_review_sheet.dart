// lib/views/hem/week_review_sheet.dart
//
// The week review's "Ändra": last week's dinners, all ticked as cooked. The
// ones already marked cooked are locked and ticked; the dish name opens the
// family rating.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/menu/week_review/week_review_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/views/family/family_rating_entry_view.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

/// Opens the sheet and returns the entry ids left ticked, or null when it was
/// dismissed.
Future<Set<String>?> showWeekReviewSheet(
  BuildContext context,
  WeekReviewCard card,
) => showButlerySheet<Set<String>>(
  context: context,
  maxHeightFraction: 0.85,
  builder: (_) => WeekReviewSheet(
    card: card,
    onSave: (ids) => Navigator.of(context).pop(ids),
  ),
);

class WeekReviewSheet extends StatefulWidget {
  const WeekReviewSheet({required this.card, required this.onSave, super.key});

  final WeekReviewCard card;
  final ValueChanged<Set<String>> onSave;

  @override
  State<WeekReviewSheet> createState() => _WeekReviewSheetState();
}

class _WeekReviewSheetState extends State<WeekReviewSheet> {
  late final Set<String> _ticked = {
    for (final d in widget.card.dinners) d.entry.id,
  };

  String _day(BuildContext context, DateTime date) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    return DateFormat('EEEE', locale).format(date);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppDimensions.space24,
          AppDimensions.space12,
          AppDimensions.space24,
          AppDimensions.space24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                l10n.hemWeekReviewSheetTitle,
                style: AppTextStyles.headlineSmall.copyWith(
                  color: cs.onSurface,
                ),
              ),
            ),
            const SizedBox(height: AppDimensions.space12),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  ButlerySheetCard(
                    margin: false,
                    rows: [
                      for (final dinner in widget.card.dinners)
                        _row(context, dinner),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppDimensions.space16),
            ActionButtons.primaryButton(
              context,
              label: l10n.commonSave,
              isExpanded: true,
              onPressed: () => widget.onSave(Set.of(_ticked)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, WeekReviewDinner dinner) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final entry = dinner.entry;
    final locked = dinner.alreadyCooked;
    final cookedOn = dinner.cookedOn;
    final day = _day(context, dinner.date);
    return ButleryCheckboxTile(
      key: ValueKey('week-review-${entry.id}'),
      boxFirst: true,
      value: locked || _ticked.contains(entry.id),
      onChanged: locked
          ? null
          : (on) => setState(() {
              if (on) {
                _ticked.add(entry.id);
              } else {
                _ticked.remove(entry.id);
              }
            }),
      title: Semantics(
        button: true,
        label: l10n.a11yWeekReviewOpenRating,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => showFamilyRatingEntry(
            context,
            recipeId: entry.recipeId,
            recipeTitle: entry.recipeTitle,
          ),
          child: Text(
            entry.recipeTitle,
            style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
          ),
        ),
      ),
      subtitle: Text(
        cookedOn == null
            ? day
            : l10n.hemWeekReviewCookedOn(
                _day(context, cookedOn).toLowerCase(),
              ),
        style: AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant),
      ),
    );
  }
}
