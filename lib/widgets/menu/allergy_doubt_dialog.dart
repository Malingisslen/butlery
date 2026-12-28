import 'dart:async';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/analytics/usage_tally_service.dart';
import 'package:butlery/services/menu/parser/agreed_wish.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/wish_slips.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/consent/own_allergen_offer.dart';
import 'package:flutter/material.dart';

/// What the user answered about one word that may name an allergy.
enum AllergyDoubtAnswer {
  /// "Ja, utan nötter": the suggested allergen is what they meant.
  useSuggestion,

  /// "Det är ingen allergi": make the menu without the word.
  notAnAllergy,

  /// "Ändra önskemålet", or the dialog was dismissed: no menu is made.
  editWish,
}

/// Asks about one unread word next to "utan", "inte", "-fri" or "allergi", or
/// one near a diet, before any menu is made from the wish (Malin 2026-12-04: stanna och
/// fråga). Dismissing it counts as "Ändra önskemålet".
Future<AllergyDoubtAnswer> askAboutAllergyDoubt(
  BuildContext context,
  AllergyDoubt doubt,
) async {
  final given = await showButleryDialog<AllergyDoubtAnswer>(
    context: context,
    builder: (context) => AllergyDoubtDialog(doubt: doubt),
  );
  final answer = given ?? AllergyDoubtAnswer.editWish;
  final tally = ServiceLocator.tryGet<UsageTallyService>();
  if (tally != null) {
    // Not awaited: the menu never waits for a count.
    unawaited(
      tally.countAllergyQuestion(switch (answer) {
        AllergyDoubtAnswer.useSuggestion => AllergyQuestionAnswer.yes,
        AllergyDoubtAnswer.notAnAllergy => AllergyQuestionAnswer.no,
        AllergyDoubtAnswer.editWish => AllergyQuestionAnswer.none,
      }),
    );
  }
  return answer;
}

/// Runs the week screen's allergy-doubt question loop on [controller], offering
/// [OwnAllergenOffer] for confirmed suggestions and unambiguous 1st-person
/// singular self-attributed allergens. Returns null when no menu should be made.
Future<Set<String>?> runAllergyDoubtLoop({
  required BuildContext context,
  required MenuViewModel menuVm,
  required TextEditingController controller,
  required bool Function() isMounted,
}) async {
  final answered = <String>{};
  final offered = <String>{};
  var mayOffer = true;
  while (true) {
    final doubts = await menuVm.allergyDoubtsFor(controller.text);
    if (!isMounted()) return null;
    final open = doubts.where((d) => !answered.contains(d.phrase));
    if (open.isEmpty) {
      if (mayOffer) {
        final self = await menuVm.selfAllergensFor(controller.text);
        if (!isMounted()) return null;
        for (final allergen in self) {
          if (!isMounted() || !mayOffer || !offered.add(allergen)) continue;
          if (!context.mounted) return null;
          mayOffer = await OwnAllergenOffer.show(context, allergen);
        }
      }
      return isMounted() ? answered : null;
    }
    if (!context.mounted) return null;
    final doubt = open.first;
    final answer = await askAboutAllergyDoubt(context, doubt);
    if (!isMounted() || answer == AllergyDoubtAnswer.editWish) return null;
    answered.add(doubt.phrase);
    if (answer == AllergyDoubtAnswer.useSuggestion) {
      controller.text = rewriteWishForAllergen(controller.text, doubt);
      final allergen = doubt.suggestedAllergen;
      if (allergen == null || !mayOffer || !offered.add(allergen)) continue;
      if (!context.mounted) return null;
      mayOffer = await OwnAllergenOffer.show(context, allergen);
      if (!isMounted()) return null;
    }
  }
}

/// The wish after a yes to [doubt]. What was agreed to goes in the wish's
/// last line and what the user typed is left as it is. Only a misspelled diet
/// with no "utan" before it is put right where it stands, since it may be
/// about one dish: "3 vegna middagar".
String rewriteWishForAllergen(String wish, AllergyDoubt doubt) {
  final agreed = AgreedWish.of(wish, CodeLexiconProvider.lexicon);
  final diet = doubt.suggestedDiet;
  if (diet == null) return agreed.and(allergen: doubt.suggestedAllergen).text;
  final typed = agreed.typed;
  return WishSlips.isRefused(doubt.phrase, typed)
      ? agreed.and(diet: diet).text
      : agreed
            .withTyped(
              WishSlips.applyTo(typed, [
                WishSlip(typed: doubt.phrase, read: diet),
              ]),
            )
            .text;
}

class AllergyDoubtDialog extends StatelessWidget {
  const AllergyDoubtDialog({required this.doubt, super.key});

  final AllergyDoubt doubt;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final allergen = doubt.suggestedAllergen;
    final diet = doubt.suggestedDiet;
    void answer(AllergyDoubtAnswer a) => Navigator.of(context).pop(a);
    return ButleryDialog(
      title: diet != null
          ? l.menuDietDoubtTitle(diet)
          : allergen == null
          ? l.menuAllergyDoubtTitle(doubt.phrase)
          : l.menuAllergyDoubtSuggestTitle(allergen),
      message: diet == null
          ? l.menuAllergyDoubtBody(doubt.phrase)
          : l.menuDietDoubtBody(doubt.phrase),
      actions: [
        ButleryTextButton(
          label: diet == null
              ? l.menuAllergyDoubtNotAllergy
              : l.menuDietDoubtSkip,
          onPressed: () => answer(AllergyDoubtAnswer.notAnAllergy),
        ),
        if (allergen == null && diet == null)
          ButleryDialogPrimary(
            label: l.menuAllergyDoubtEdit,
            onPressed: () => answer(AllergyDoubtAnswer.editWish),
          )
        else ...[
          ButleryTextButton(
            label: l.menuAllergyDoubtEdit,
            onPressed: () => answer(AllergyDoubtAnswer.editWish),
          ),
          ButleryDialogPrimary(
            label: diet == null
                ? l.menuAllergyDoubtUseSuggestion(allergen!)
                : l.menuDietDoubtYes(diet),
            onPressed: () => answer(AllergyDoubtAnswer.useSuggestion),
          ),
        ],
      ],
    );
  }
}
