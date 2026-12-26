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
/// The dinners that stay ticked, and the unticked ones asked for next week.
typedef WeekReviewAnswer = ({Set<String> cooked, Set<String> nextWeek});

Future<WeekReviewAnswer?> showWeekReviewSheet(
  BuildContext context,
  WeekReviewCard card, {
  bool Function(WeekReviewDinner dinner)? canTakeNextWeek,
}) => showButlerySheet<WeekReviewAnswer>(
  context: context,
  maxHeightFraction: 0.85,
  builder: (_) => WeekReviewSheet(
    card: card,
    canTakeNextWeek: canTakeNextWeek,
    onSave: (answer) => Navigator.of(context).pop(answer),
  ),
);

class WeekReviewSheet extends StatefulWidget {
  const WeekReviewSheet({
    required this.card,
    required this.onSave,
    this.canTakeNextWeek,
    super.key,
  });

  final WeekReviewCard card;
  final ValueChanged<WeekReviewAnswer> onSave;

  /// Whether an unticked dinner offers "Ta med nästa vecka".
  final bool Function(WeekReviewDinner dinner)? canTakeNextWeek;

  @override
  State<WeekReviewSheet> createState() => _WeekReviewSheetState();
}

class _WeekReviewSheetState extends State<WeekReviewSheet> {
  late final Set<String> _ticked = {
    for (final d in widget.card.dinners) d.entry.id,
  };

  // Not chosen from the start (BUT-2541).
  final Set<String> _nextWeek = {};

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
                        _withNextWeek(context, dinner),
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
              onPressed: () => widget.onSave((
                cooked: Set.of(_ticked),
                nextWeek: _nextWeek.difference(_ticked),
              )),
            ),
          ],
        ),
      ),
    );
  }

  /// The dinner's row and, once it is unticked, the choice under it.
  Widget _withNextWeek(BuildContext context, WeekReviewDinner dinner) {
    final id = dinner.entry.id;
    final offered =
        !dinner.alreadyCooked &&
        !_ticked.contains(id) &&
        (widget.canTakeNextWeek?.call(dinner) ?? false);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _row(context, dinner),
        if (offered)
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: AppDimensions.space32,
            ),
            child: ButleryCheckboxTile(
              key: ValueKey('week-review-next-week-$id'),
              boxFirst: true,
              value: _nextWeek.contains(id),
              onChanged: (on) => setState(() {
                if (on) {
                  _nextWeek.add(id);
                } else {
                  _nextWeek.remove(id);
                }
              }),
              title: Text(
                context.l10n.nextWeekAdd,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ),
      ],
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
            ? toBeginningOfSentenceCase(day)
            : l10n.hemWeekReviewCookedOn(
                _day(context, cookedOn).toLowerCase(),
              ),
        style: AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant),
      ),
    );
  }
}
