import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/week_edit_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/butlery_expanded_hit_area.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/week_edit_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/cards/styled_card.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/common/feedback/inline_warning.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/menu/party/party_labels.dart';
import 'package:butlery/widgets/menu/week_edit/week_edit_labels.dart';

/// What a sentence would do, shown before anything is written: one card per
/// [WeekEditPreview] of [field].
class WeekEditPreviewCard extends StatelessWidget {
  const WeekEditPreviewCard({
    required this.field,
    required this.onApply,
    required this.onDismiss,
    required this.onSubmitText,
    super.key,
  });

  final WeekEditViewModel field;
  final VoidCallback onApply;
  final VoidCallback onDismiss;

  /// An example or a suggestion was tapped: its sentence goes in the field
  /// and is read.
  final ValueChanged<String> onSubmitText;

  @override
  Widget build(BuildContext context) {
    final preview = field.preview;
    if (preview == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final nothingChanges = _Note(l10n.weekEditNothingChanges);

    Widget card({
      required String title,
      String? semanticsTitle,
      List<Widget> body = const [],
      List<Widget> actions = const [],
    }) => _Card(
      title: title,
      semanticsTitle: semanticsTitle,
      queue: _queueRow(context),
      body: body,
      actions: actions,
    );

    Widget okay() => ActionButtons.primaryButton(
      context,
      label: l10n.weekEditOkay,
      onPressed: onDismiss,
    );

    return switch (preview) {
      SwapPreview(:final entry, :final candidates) => () {
        final chosen = field.selectedCandidate;
        final day = context.weekEditDay(entry.day);
        final to = (chosen?.recipe.title).orEmpty();
        final warns = chosen?.warns ?? false;
        return card(
          title: l10n.weekEditSwapTitle(day, preview.currentTitle, to),
          semanticsTitle: l10n.weekEditSwapSemantics(
            day,
            preview.currentTitle,
            to,
          ),
          body: [
            if (field.showsOthers)
              for (var i = 0; i < candidates.length; i++)
                ButleryListRow(
                  key: ValueKey('week-edit-candidate-$i'),
                  label: candidates[i].recipe.title,
                  selected: i == field.selected,
                  onTap: () => field.select(i),
                ),
            if (warns)
              InlineWarning(
                icon: ButleryIcons.triangleAlert,
                color: cs.error,
                // A broken diet is a guest's (BUT-2546), so that line does
                // not say it is someone at home.
                text: chosen!.brokenDiets.isEmpty
                    ? l10n.weekEditContainsAvoided(
                        context.weekEditAllergens(chosen.containsAllergens),
                      )
                    : l10n.partyContains(
                        [
                          if (chosen.containsAllergens.isNotEmpty)
                            context.weekEditAllergens(chosen.containsAllergens),
                          for (final diet in chosen.brokenDiets)
                            brokenDietPhrase(l10n, diet),
                        ].join(', '),
                      ),
              ),
            if (chosen != null && chosen.uncheckedAllergens.isNotEmpty)
              _Note(l10n.menuManualAddUnchecked(chosen.recipe.title)),
            if (chosen != null && chosen.uncheckedDiets.isNotEmpty)
              _Note(l10n.partyUncheckedDiet(chosen.recipe.title)),
            nothingChanges,
          ],
          actions: [
            if (field.avoidQueue != null)
              ActionButtons.textButton(
                context,
                label: l10n.weekEditSkip,
                onPressed: field.skipQueued,
              ),
            if (candidates.length > 1)
              ActionButtons.textButton(
                context,
                label: field.showsOthers
                    ? l10n.weekEditHideOthers
                    : l10n.weekEditShowOthers,
                onPressed: field.toggleOthers,
              ),
            ActionButtons.primaryButton(
              context,
              label: warns ? l10n.weekEditSwapAnyway : l10n.weekEditSwap,
              onPressed: chosen == null ? null : onApply,
            ),
          ],
        );
      }(),
      NoMatchPreview(
        :final entry,
        :final currentTitle,
        :final dishText,
        :final suggestions,
      ) =>
        card(
          title: dishText == null
              ? l10n.weekEditNoSafeSwap(
                  context.weekEditDay(entry.day),
                  currentTitle,
                )
              : l10n.weekEditNoMatch(dishText),
          body: [
            if (suggestions.isNotEmpty)
              Wrap(
                spacing: AppDimensions.space8,
                runSpacing: AppDimensions.space8,
                children: [
                  for (final s in suggestions)
                    ButleryActionChip(
                      label: s.recipe.title,
                      // The reader only reads Swedish, so this is its
                      // sentence, not a UI string.
                      onPressed: () => onSubmitText(
                        'byt ${context.weekEditDayInSentence(entry.day)} '
                        'till ${s.recipe.title}',
                      ),
                    ),
                ],
              )
            else if (dishText != null) ...[
              _Note(l10n.weekEditTryExample),
              WeekEditExampleChips(onPick: onSubmitText),
            ],
          ],
          actions: [
            if (field.avoidQueue != null)
              ActionButtons.textButton(
                context,
                label: l10n.weekEditSkip,
                onPressed: field.skipQueued,
              )
            else if (dishText == null)
              okay(),
          ],
        ),
      RemovePreview(:final entry, :final title) => card(
        title: l10n.weekEditRemoveTitle(context.weekEditDay(entry.day), title),
        body: [nothingChanges],
        actions: [
          ActionButtons.primaryButton(
            context,
            label: l10n.weekEditRemove,
            onPressed: onApply,
          ),
        ],
      ),
      CountPreview(:final day, :final slot, :final after, :final unchanged) =>
        card(
          title: l10n.weekEditCountTitle(
            context.weekEditDay(day),
            slot.displayLabel,
            after,
          ),
          body: [if (!unchanged) nothingChanges],
          actions: [
            unchanged
                ? okay()
                : ActionButtons.primaryButton(
                    context,
                    label: l10n.weekEditChange,
                    onPressed: onApply,
                  ),
          ],
        ),
      AvoidPreview() => _avoidCard(context, preview, card, okay),
      QuestionPreview(:final doubt) =>
        doubt.suggestedAllergen == null && doubt.suggestedDiet == null
            ? card(
                title: l10n.weekEditNotUnderstood,
                body: [_Note(l10n.weekEditAskBody(doubt.phrase))],
                actions: [okay()],
              )
            : card(
                title: switch (doubt.suggestedDiet) {
                  final diet? => l10n.menuDietDoubtTitle(diet),
                  null => l10n.weekEditAskTitle(
                    context.weekEditAllergens([doubt.suggestedAllergen!]),
                  ),
                },
                body: [
                  _Note(
                    doubt.suggestedDiet == null
                        ? l10n.weekEditAskBody(doubt.phrase)
                        : l10n.weekEditAskDietBody(doubt.phrase),
                  ),
                ],
                actions: [
                  ActionButtons.textButton(
                    context,
                    label: l10n.commonNo,
                    onPressed: () => field.answerQuestion(yes: false),
                  ),
                  ActionButtons.primaryButton(
                    context,
                    label: l10n.commonYes,
                    onPressed: () => field.answerQuestion(yes: true),
                  ),
                ],
              ),
      EmptyDayPreview(:final day, :final slot) => card(
        title: l10n.weekEditEmptyDay(
          context.weekEditDay(day),
          slot.displayLabel,
        ),
        actions: [okay()],
      ),
      OneAtATimePreview() => card(
        title: l10n.weekEditOneAtATime,
        actions: [okay()],
      ),
      NotUnderstoodPreview() => card(
        title: l10n.weekEditNotUnderstood,
        body: [
          _Note(l10n.weekEditTryExample),
          WeekEditExampleChips(onPick: onSubmitText),
        ],
      ),
    };
  }

  Widget _avoidCard(
    BuildContext context,
    AvoidPreview preview,
    Widget Function({
      required String title,
      String? semanticsTitle,
      List<Widget> body,
      List<Widget> actions,
    })
    card,
    Widget Function() okay,
  ) {
    final l10n = context.l10n;
    final AvoidRequest(:allergens, :words, :day, :meal) = preview.request;
    final allergen = [
      if (allergens.isNotEmpty) context.weekEditAllergens(allergens),
      ...words,
    ].join(', ');
    Widget dishes(List<WeeklyMenuPlanEntry> entries) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final e in entries)
          Text(
            '${context.weekEditDay(e.day)}: ${e.recipeTitle}',
            style: AppTextStyles.bodySmall,
          ),
      ],
    );
    if (preview.allFree) {
      return card(
        // Never wider than the dishes looked at.
        title: switch ((day, meal)) {
          (null, _) => l10n.weekEditAvoidAllFree(allergen),
          (final day?, null) => l10n.weekEditAvoidDayFree(
            context.weekEditDayInSentence(day),
            allergen,
          ),
          (final day?, final meal?) => l10n.weekEditAvoidMealFree(
            meal.displayLabel,
            context.weekEditDayInSentence(day),
            allergen,
          ),
        },
        actions: [okay()],
      );
    }
    return card(
      title: preview.containing.isEmpty
          ? l10n.weekEditAvoidUnchecked(preview.unchecked.length, allergen)
          : l10n.weekEditAvoidContains(preview.containing.length, allergen),
      body: [
        if (preview.containing.isNotEmpty) dishes(preview.containing),
        if (preview.containing.isNotEmpty && preview.unchecked.isNotEmpty)
          _Note(
            l10n.weekEditAvoidUnchecked(preview.unchecked.length, allergen),
          ),
        if (preview.unchecked.isNotEmpty) dishes(preview.unchecked),
      ],
      actions: [okay()],
    );
  }

  Widget? _queueRow(BuildContext context) {
    final queue = field.avoidQueue;
    if (queue == null) return null;
    return _Note(
      context.l10n.weekEditAvoidProgress(queue.position, queue.total),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.title,
    required this.semanticsTitle,
    required this.queue,
    required this.body,
    required this.actions,
  });

  final String title;
  final String? semanticsTitle;
  final Widget? queue;
  final List<Widget> body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return StyledCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppDimensions.space8,
        children: [
          ?queue,
          // The heading is announced when a new card replaces the last.
          Semantics(
            liveRegion: true,
            container: true,
            label: semanticsTitle ?? title,
            excludeSemantics: true,
            child: Text(title, style: AppTextStyles.titleMedium),
          ),
          ...body,
          if (actions.isNotEmpty)
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppDimensions.space8,
              runSpacing: AppDimensions.space8,
              children: actions,
            ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: AppTextStyles.bodySmall.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

class WeekEditExampleChips extends StatelessWidget {
  const WeekEditExampleChips({required this.onPick, super.key});

  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // The chips answer touches past their own box; the Wrap's bounds would
    // cut that off at the first and last row, so the group reaches too.
    return ButleryExpandedHitArea(
      reach: const EdgeInsets.symmetric(vertical: ButleryActionChip.tightReach),
      child: Wrap(
        spacing: AppDimensions.space8,
        runSpacing: AppDimensions.space12,
        children: [
          for (final text in [
            l10n.weekEditExampleSwap,
            l10n.weekEditExampleRemove,
            l10n.weekEditExampleCount,
          ])
            ButleryActionChip(
              tight: true,
              label: text,
              onPressed: () => onPick(text),
            ),
        ],
      ),
    );
  }
}
