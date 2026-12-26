import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/wish_slips.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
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
  final answer = await showButleryDialog<AllergyDoubtAnswer>(
    context: context,
    builder: (context) => AllergyDoubtDialog(doubt: doubt),
  );
  return answer ?? AllergyDoubtAnswer.editWish;
}

/// The wish with [doubt] replaced by "utan" and its allergen, the user having
/// said that is what it meant. Appended when the phrase cannot be found as
/// written, so the answer is never lost.
String rewriteWishForAllergen(String wish, AllergyDoubt doubt) {
  if (doubt.suggestedDiet case final diet?) {
    return WishSlips.asDemand(wish, WishSlip(typed: doubt.phrase, read: diet));
  }
  final allergen = doubt.suggestedAllergen;
  if (allergen == null) return wish;
  // "utan mjökl" becomes "utan mjölk", not "utan utan mjölk".
  // "nä. nötter" is asked about as "nä nötter".
  final pattern = RegExp(
    '(?:(?<![a-zåäö])(?:utan|tan|inga|ingen|inget|ing|inte|ite|ej|unga) +)?'
    '${doubt.phrase.split(' ').map(RegExp.escape).join(r'[\s.,;:!?…&–-]+')}',
    caseSensitive: false,
  );
  if (pattern.hasMatch(wish)) {
    return wish.replaceFirst(pattern, 'utan $allergen');
  }
  final trimmed = wish.trimRight();
  return trimmed.isEmpty ? 'utan $allergen' : '$trimmed, utan $allergen';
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
