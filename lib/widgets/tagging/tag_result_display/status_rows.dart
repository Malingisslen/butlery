// lib/widgets/tagging/tag_result_display/status_rows.dart
//
// The recipe's allergens and diets as rows in one white card, each with what
// it rests on when that is more than the app's own reading (BUT-2483).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/models/tagging/tag_decision.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/services/tagging/status_basis.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/allergen_label.dart';
import 'package:butlery/widgets/common/buttons/app_icon_button.dart';
import 'package:butlery/widgets/common/feedback/partial_outcome.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/tagging/tag_result_display/choice_key_row.dart';
import 'package:butlery/widgets/tagging/tag_result_display/tag_decision_sheet.dart';

/// Resolves the status a screen should show for a key, so the rows agree with
/// the menu and sharing (see `AllergenVerdict`) rather than reading the
/// tagger's raw answer.
typedef AllergenStatusOf = TriState Function(String key);

typedef StatusBasisOf = StatusBasis? Function(ChoiceKeyKind kind, String key);

/// The [keys] whose status is UNKNOWN, in their order: the one test behind
/// "Ej kontrollerat", in the assessment here and in the recipe page's head
/// tags, so the two cannot disagree about which allergens are unchecked.
List<String> uncheckedAllergenKeys(
  Iterable<String> keys,
  AllergenStatusOf statusOf,
) => [
  for (final key in keys)
    if (statusOf(key) == TriState.unknown) key,
];

/// The warnings come first, then what is not checked, then what the recipe is
/// free of, then the diets. A key the reader has corrected always has a row
/// of its own, tracked or not, so a correction is never invisible.
class StatusRows extends StatelessWidget {
  const StatusRows({
    required this.tagResult,
    required this.trackedAllergens,
    required this.trackedDiets,
    required this.allergenStatusOf,
    required this.dietaryStatusOf,
    this.overrides,
    this.basisOf,
    this.choiceOf,
    this.unknownFoods = const [],
    super.key,
  });

  static const uncheckedKey = ValueKey('status-row-unchecked');

  static ValueKey<String> keyFor(ChoiceKeyKind kind, String key) =>
      ValueKey('status-row-${kind.name}-$key');

  /// Null for a recipe that was never tagged.
  final TagResult? tagResult;

  /// Null or empty means every allergen the tagger settled.
  final Set<String>? trackedAllergens;

  /// Null or empty means every diet the recipe suits.
  final Set<String>? trackedDiets;

  final AllergenStatusOf allergenStatusOf;
  final AllergenStatusOf dietaryStatusOf;
  final TagOverrides? overrides;
  final StatusBasisOf? basisOf;

  /// A key this answers for is shown as "Blir … om du väljer …".
  final ChoiceDisplayOf? choiceOf;

  /// The names the app does not know, when they are why something is not
  /// checked.
  final List<String> unknownFoods;

  bool _corrected(ChoiceKeyKind kind, String key) =>
      basisOf?.call(kind, key) is ChangedByViewer;

  bool get _tracksAllergens => trackedAllergens?.isNotEmpty ?? false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final rows = _rows(l10n);
    if (rows.isEmpty) {
      final cs = Theme.of(context).colorScheme;
      return Text(
        l10n.tagResultNoAllergens,
        style: AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant),
      );
    }
    return ButlerySheetCard(margin: false, rows: rows);
  }

  List<Widget> _rows(AppLocalizations l10n) {
    final corrected = [
      for (final key in overrides?.allergenOverrides.keys ?? const <String>[])
        if (_corrected(ChoiceKeyKind.allergen, key)) key,
    ];
    final keys = {
      ...(_tracksAllergens
          ? trackedAllergens!
          : tagResult?.allergenStatus.keys ?? const <String>[]),
      ...corrected,
    };
    final contains = <Widget>[];
    final choices = <Widget>[];
    final unchecked = <String>[];
    final ownUnchecked = <Widget>[];
    final free = <Widget>[];
    final freeTogether = <String>[];

    for (final key in keys) {
      if (choiceOf?.call(ChoiceKeyKind.allergen, key) case final choice?) {
        choices.add(_choice(ChoiceKeyKind.allergen, key, choice));
        continue;
      }
      final own = corrected.contains(key);
      switch (allergenStatusOf(key)) {
        case TriState.contains:
          contains.add(_allergen(l10n, key, TriState.contains));
        case TriState.unknown when own:
          ownUnchecked.add(_allergen(l10n, key, TriState.unknown));
        case TriState.unknown:
          unchecked.add(key);
        case TriState.free when own || _tracksAllergens:
          free.add(_allergen(l10n, key, TriState.free));
        case TriState.free:
          freeTogether.add(key);
      }
    }

    final diets = <Widget>[];
    for (final key in _diets()) {
      if (choiceOf?.call(ChoiceKeyKind.diet, key) case final choice?) {
        choices.add(_choice(ChoiceKeyKind.diet, key, choice));
      } else {
        diets.add(_diet(l10n, key));
      }
    }

    return [
      ...contains,
      ...choices,
      if (unchecked.isNotEmpty || keys.isEmpty)
        StatusRow(
          key: uncheckedKey,
          kind: ChoiceKeyKind.allergen,
          status: TriState.unknown,
          // Without tracked allergens the list would name every key the app
          // has; the note says what it means instead.
          text: _tracksAllergens && unchecked.isNotEmpty
              ? l10n.recipeAllergenRowUnchecked(_names(l10n, unchecked))
              : l10n.allergenUncheckedLabel,
          note: switch (unknownFoods) {
            [] => l10n.allergenUncheckedDetail,
            [final food] => l10n.statusUnknownFood(food),
            _ => l10n.statusUnknownFoods(unknownFoods.length),
          },
        ),
      ...ownUnchecked,
      ...free,
      if (freeTogether.isNotEmpty)
        StatusRow(
          kind: ChoiceKeyKind.allergen,
          status: TriState.free,
          text: l10n.statusFreeOfAll(_names(l10n, freeTogether)),
        ),
      ...diets,
    ];
  }

  List<String> _diets() {
    final own = [
      for (final key in overrides?.dietaryOverrides.keys ?? const <String>[])
        if (_corrected(ChoiceKeyKind.diet, key)) key,
    ];
    final tracked = trackedDiets ?? const <String>{};
    final shown = {
      if (tracked.any((d) => !DietaryConfig.hiddenFromUsers.contains(d)))
        ...tracked
      else
        for (final diet in DietaryConfig.userVisibleKeys)
          if (dietaryStatusOf(diet) == TriState.free) diet,
      ...own,
    };
    return [
      for (final diet in shown)
        if (!DietaryConfig.hiddenFromUsers.contains(diet)) diet,
    ];
  }

  static String _names(AppLocalizations l10n, List<String> keys) =>
      keys.map((key) => allergenLabel(l10n, key).toLowerCase()).join(', ');

  Widget _choice(ChoiceKeyKind kind, String key, ChoiceDisplay choice) =>
      Padding(
        key: keyFor(kind, key),
        // The row brings space8 of its own at the top.
        padding: const EdgeInsets.only(bottom: AppDimensions.space8),
        child: ChoiceKeyRow(kind: kind, keyName: key, choice: choice),
      );

  Widget _allergen(
    AppLocalizations l10n,
    String key,
    TriState status,
  ) {
    final name = allergenLabel(l10n, key).toLowerCase();
    return StatusRow(
      key: keyFor(ChoiceKeyKind.allergen, key),
      kind: ChoiceKeyKind.allergen,
      keyName: key,
      status: status,
      text: switch (status) {
        TriState.contains => l10n.recipeAllergenRowContains(name),
        TriState.free => _capitalised(
          AllergenConfig.getByKey(key)?.freeTag ?? l10n.allergenFreeLabel(name),
        ),
        TriState.unknown => l10n.recipeAllergenRowUnchecked(name),
      },
      note: _note(l10n, ChoiceKeyKind.allergen, key),
      decision: tagResult?.getAllergenDecision(key),
    );
  }

  Widget _diet(AppLocalizations l10n, String key) {
    final status = dietaryStatusOf(key);
    final name = _capitalised(DietaryConfig.getByKey(key)?.tagSv ?? key);
    return StatusRow(
      key: keyFor(ChoiceKeyKind.diet, key),
      kind: ChoiceKeyKind.diet,
      keyName: key,
      status: status,
      text: switch (status) {
        TriState.free => name,
        TriState.contains => l10n.dietaryStatusNotLabel(name.toLowerCase()),
        TriState.unknown => l10n.dietaryStatusUnknownLabel(name),
      },
      note: _note(l10n, ChoiceKeyKind.diet, key),
      decision: tagResult?.getDietaryDecision(key),
    );
  }

  String? _note(AppLocalizations l10n, ChoiceKeyKind kind, String key) =>
      switch (basisOf?.call(kind, key)) {
        ChangedByViewer(:final app) => l10n.statusChangedByYou(
          statusWord(l10n, kind, app).toLowerCase(),
        ),
        FromHousehold(:final foods) => l10n.statusFromHousehold(
          PartialOutcome.joinNames(foods, l10n.partialOutcomeListAnd),
        ),
        null => null,
      };

  static String _capitalised(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// "Innehåller", "Passar inte" and so on: a status alone, beside its name.
String statusWord(AppLocalizations l10n, ChoiceKeyKind kind, TriState status) =>
    switch ((kind, status)) {
      (_, TriState.unknown) => l10n.allergenUncheckedLabel,
      (ChoiceKeyKind.allergen, TriState.contains) =>
        l10n.tagAllergenChoiceContains,
      (ChoiceKeyKind.allergen, TriState.free) => l10n.tagAllergenChoiceFree,
      (ChoiceKeyKind.diet, TriState.contains) => l10n.tagDietChoiceNot,
      (ChoiceKeyKind.diet, TriState.free) => l10n.tagDietChoiceFits,
    };

/// One status with what it rests on.
class StatusRow extends StatelessWidget {
  const StatusRow({
    required this.kind,
    required this.status,
    required this.text,
    this.keyName,
    this.note,
    this.decision,
    super.key,
  });

  final ChoiceKeyKind kind;
  final TriState status;
  final String text;

  /// The one allergen or diet the row is about; null when it names several.
  final String? keyName;

  final String? note;

  /// Why the app says so, when the recipe was tagged in this session.
  final TagDecision? decision;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final warning =
        kind == ChoiceKeyKind.allergen && status == TriState.contains;
    final icon = switch (status) {
      TriState.contains =>
        warning ? ButleryIcons.triangleAlert : ButleryIcons.x,
      TriState.free => ButleryIcons.circleCheck,
      TriState.unknown => ButleryIcons.info,
    };
    final ink = warning
        ? cs.error
        : status == TriState.free
        ? cs.onSurface
        : cs.onSurfaceVariant;
    final decision = this.decision;
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: AppDimensions.minTouchTarget,
      ),
      child: Row(
        children: [
          ExcludeSemantics(
            child: ButleryIcon(
              icon,
              size: AppDimensions.iconSize18,
              color: ink,
            ),
          ),
          const SizedBox(width: AppDimensions.space12),
          Expanded(
            child: Semantics(
              container: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppDimensions.space8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      text,
                      style:
                          (warning
                                  ? AppTextStyles.bodyBold
                                  : AppTextStyles.bodyMedium)
                              .copyWith(color: ink),
                    ),
                    if (note case final note?)
                      Text(
                        note,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (decision != null)
            AppIconButton(
              icon: ButleryIcons.info,
              semanticLabel: context.l10n.a11yTagStatusInfo,
              onPressed: () => showTagDecisionSheet(context, decision),
            ),
        ],
      ),
    );
  }
}
