/// The words a party (BUT-2546) is told in: its courses, what its food must be
/// and what a dish holds that a guest cannot eat.
library;

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/week_parties.dart';
import 'package:butlery/utils/allergen_label.dart';
import 'package:butlery/widgets/tagging/choice_text.dart';

String courseLabel(AppLocalizations l10n, PartyCourse course) =>
    switch (course) {
      PartyCourse.starter => l10n.partyCourseStarter,
      PartyCourse.side => l10n.partyCourseSide,
      PartyCourse.dessert => l10n.partyCourseDessert,
    };

/// "Nötfri", "Vegetarisk". A key this app does not know is shown as stored.
String needLabel(AppLocalizations l10n, String key) {
  final id = choiceAdjectiveIds[key];
  return id == null || !PartyNeeds.keys.contains(key)
      ? key
      : l10n.partyNeedName(id);
}

/// "Nötfri, laktosfri", in the app's own order; empty without needs.
String needsLabel(AppLocalizations l10n, Set<String> needs) {
  final words = [
    for (final key in PartyNeeds.keys)
      if (needs.contains(key)) needLabel(l10n, key),
    for (final key in needs)
      if (!PartyNeeds.keys.contains(key)) key,
  ];
  if (words.isEmpty) return '';
  return [
    words.first,
    for (final w in words.skip(1)) w.toLowerCase(),
  ].join(', ');
}

/// What a dish that breaks [diet] holds: "kött eller fisk".
String brokenDietPhrase(AppLocalizations l10n, String diet) => switch (diet) {
  'vegetarisk' => l10n.partyContainsVegetarian,
  'vegansk' => l10n.partyContainsVegan,
  _ => diet,
};

/// "Innehåller mjölk och kött eller fisk" for the broken needs [broken].
String containsLine(AppLocalizations l10n, Set<String> broken) =>
    l10n.partyContains(foodsOf(l10n, broken));

/// The foods [needs] rule out, as in "mjölk och kött eller fisk". A key this
/// app does not know is shown as stored.
String foodsOf(AppLocalizations l10n, Set<String> needs) => choiceList(l10n, [
  for (final key in PartyNeeds.keys)
    if (needs.contains(key))
      PartyNeeds.diets.contains(key)
          ? brokenDietPhrase(l10n, key)
          : allergenLabel(l10n, key).toLowerCase(),
  for (final key in needs)
    if (!PartyNeeds.keys.contains(key)) key,
]);
