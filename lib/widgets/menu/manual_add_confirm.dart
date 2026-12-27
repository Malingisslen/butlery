// lib/widgets/menu/manual_add_confirm.dart

import 'package:collection/collection.dart' show groupBy;
import 'package:flutter/material.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/widgets/menu/party/party_labels.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/guest_questions.dart';
import 'package:butlery/viewmodels/menu/manual_add_check.dart';
import 'package:butlery/widgets/common/dialogs/confirmation_dialogs.dart';

/// Asks before recipes that conflict with the household's allergies or
/// dislikes go into the menu by hand. True means go ahead: nothing conflicts,
/// the person chose to add anyway, or the check itself failed. A failed check
/// must not block adding, but it is logged.
Future<bool> confirmManualAdd(
  BuildContext context,
  List<Recipe> recipes, {
  Set<String> guestNeeds = const {},
  Future<List<ManualAddFinding>> Function(List<Recipe>)? findingsFor,
}) => _confirm(
  context,
  () => findingsFor != null
      ? findingsFor(recipes)
      : const ManualAddCheck().check(recipes, guestNeeds: guestNeeds),
);

/// [confirmManualAdd] for dishes as they are cooked, with their choices and
/// swaps. One whose recipe is not read here is asked about by name where
/// [guestNeeds] says something.
Future<bool> confirmPlacedDishes(
  BuildContext context,
  List<PlacedDish> dishes, {
  Set<String> guestNeeds = const {},
}) => _confirm(
  context,
  () => const ManualAddCheck().checkDishes(dishes, guestNeeds: guestNeeds),
);

/// Asks before [dishes] the guests may not eat are put before them by hand:
/// one question per set of needs. True to go ahead.
Future<bool> confirmDishesForGuests(
  BuildContext context,
  List<GuestDish> dishes,
) async {
  final groups = groupBy(dishes, (d) => ([...d.needs]..sort()).join());
  for (final group in groups.values) {
    final ok = await confirmPlacedDishes(
      context,
      [for (final d in group) d.dish],
      guestNeeds: group.first.needs,
    );
    if (!ok || !context.mounted) return false;
  }
  return true;
}

Future<bool> _confirm(
  BuildContext context,
  Future<List<ManualAddFinding>> Function() check,
) async {
  final List<ManualAddFinding> findings;
  try {
    findings = await check();
  } catch (e) {
    AppLogger.error('Manual add check failed', e);
    return true;
  }
  final blocking = findings.where((f) => f.needsConfirmation).toList();
  if (blocking.isEmpty || !context.mounted) return true;

  final l = context.l10n;
  String titleOf(ManualAddFinding f) =>
      f.title.isEmpty ? l.lunchboxMark : f.title;
  // The same dish can stand at a meal and in a box: it is named once.
  final lines = <String>{
    for (final f in blocking) ...[
      if (f.containsAllergens.isNotEmpty || f.brokenDiets.isNotEmpty)
        l.menuManualAddContains(
          titleOf(f),
          [
            ...f.containsAllergens,
            for (final diet in f.brokenDiets) brokenDietPhrase(l, diet),
          ].join(', '),
        ),
      if (f.disliked) l.menuManualAddDislikes(titleOf(f)),
      if (f.uncheckedAllergens.isNotEmpty)
        l.menuManualAddUnchecked(titleOf(f))
      else if (f.uncheckedDiets.isNotEmpty)
        l.partyUncheckedDiet(titleOf(f)),
    ],
  };
  return ConfirmationDialogs.showConfirmationDialog(
    context,
    title: l.menuManualAddTitle,
    message: lines.join('\n'),
    confirmText: l.menuManualAddConfirm,
  );
}
