/// BUT-2483: the alternatives the app picks on a dish's choice lines ("smör
/// eller margarin") when the dish is put in a week.
///
/// Pure functions, no IO: the recipes and what each meal avoids come in from
/// memory, so picking costs no read and no AI. Nothing here decides safety;
/// the calendar's verdict is always worked out from the recipe.
library;

import 'package:collection/collection.dart' show ListEquality;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/entry_choices.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/household_choice_verdict.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';

abstract final class EntryChoiceWriter {
  /// [next] with automatic choices on each dish that is new since [previous]
  /// or has another recipe there, and carries no variants. A dish that stood
  /// in [previous] with the same recipe keeps its variants as they are, none
  /// included, so taking a choice away holds.
  ///
  /// [avoidedAt] is what the people eating a meal avoid. The week never
  /// holds more than [maxVariantsOn] it: a dish past that gets none.
  /// Returns [next] itself when nothing was added.
  static WeeklyMenuPlan apply(
    WeeklyMenuPlan next, {
    required WeeklyMenuPlan? previous,
    required Recipe? Function(String recipeId) recipeFor,
    required UserAllergenPreferences Function(DayOfWeek day, MealSlot slot)
    avoidedAt,
  }) {
    final recipeBefore = {
      for (final e in previous?.entries ?? const <WeeklyMenuPlanEntry>[])
        e.id: e.recipeId,
    };
    bool fresh(WeeklyMenuPlanEntry e) =>
        e.variants.isEmpty && recipeBefore[e.id] != e.recipeId;
    var room = maxVariantsOn(next);
    for (final e in next.entries) {
      if (!fresh(e)) room -= e.variants.length;
    }
    var added = false;
    final entries = <WeeklyMenuPlanEntry>[];
    for (final entry in next.entries) {
      final recipe = room > 0 && fresh(entry)
          ? recipeFor(entry.recipeId)
          : null;
      final avoided = recipe == null ? null : avoidedAt(entry.day, entry.meal);
      final picks = recipe == null || avoided == null
          ? const <EntryVariant>[]
          : choicesFor(
              recipe,
              allergens: avoided.trackedAllergens,
              diets: avoided.trackedDietary,
            ).take(room).toList();
      if (picks.isEmpty) {
        entries.add(entry);
        continue;
      }
      room -= picks.length;
      added = true;
      entries.add(entry.copyWith(variants: List.unmodifiable(picks)));
    }
    return added ? next.copyWith(entries: entries) : next;
  }

  /// How many variants [plan] may hold: a household week's rules take fewer
  /// rows than a person's own week's (`householdWeekVariantsOk`).
  static int maxVariantsOn(WeeklyMenuPlan plan) =>
      plan.householdId != null ? kMaxHouseholdWeekVariants : kMaxWeekVariants;

  /// [plan] without each choice made for a key neither [avoided] nor the guests
  /// of a party at that dish hold (the server's own rule, `guestNeeds` in
  /// `week-reason-scrub.ts`). A choice stores only the first key it was made
  /// for, so one that also serves a key still held stays, under that key
  /// instead; that takes the recipe in memory ([recipeFor]). One only the
  /// guests explain goes under a key of the household's when it serves one, as
  /// the guests' needs are over with the day. Returns [plan] itself when nothing
  /// changes.
  ///
  /// Only choices are taken away: without its swap a dish would be judged as
  /// the recipe is written (BUT-2488). A choice on a dish whose swap cannot
  /// be read now stays too, since nothing can be said of what it serves.
  static WeeklyMenuPlan withoutUnexplained(
    WeeklyMenuPlan plan, {
    required UserAllergenPreferences avoided,
    required Recipe? Function(String recipeId) recipeFor,
  }) {
    final held = {...avoided.trackedAllergens, ...avoided.trackedDietary};
    var changed = false;
    final entries = [
      for (final entry in plan.entries)
        if (entry.variants.every(
          (v) => !v.isChoice || held.contains(v.reasonKey),
        ))
          entry
        else
          () {
            final recipe = recipeFor(entry.recipeId);
            final cooked = recipe == null
                ? null
                : SwappedDish.asCooked(recipe, entry.variants);
            final kept = [
              for (final v in entry.variants)
                if (!v.isChoice ||
                    held.contains(v.reasonKey) ||
                    cooked?.settled == false)
                  v
                else if (_keyStillServed(
                          cooked?.recipe,
                          entry,
                          v,
                          household: avoided,
                          all: PartyNeedsVerdict.withGuests(
                            avoided,
                            plan,
                            entry,
                          ),
                          orGuests: !_guestsNeed(plan, entry, v),
                        ) ??
                        (_guestsNeed(plan, entry, v) ? v.reasonKey : null)
                    case final key?)
                  EntryVariant(
                    ingredientIndex: v.ingredientIndex,
                    lineHash: v.lineHash,
                    chosen: v.chosen,
                    kind: v.kind,
                    reasonKey: key,
                    auto: v.auto,
                    personId: v.personId,
                  ),
            ];
            if (const ListEquality<EntryVariant>().equals(
              kept,
              entry.variants,
            )) {
              return entry;
            }
            changed = true;
            return entry.copyWith(variants: List.unmodifiable(kept));
          }(),
    ];
    return changed ? plan.copyWith(entries: entries) : plan;
  }

  /// Whether the guests of a party at [entry] need what [variant] is for.
  static bool _guestsNeed(
    WeeklyMenuPlan plan,
    WeeklyMenuPlanEntry entry,
    EntryVariant variant,
  ) => PartyNeedsVerdict.needsAt(
    plan,
    entry.day,
    entry.meal,
  ).contains(variant.reasonKey);

  /// The first key that [variant] helps make [entry] free of: one of
  /// [household]'s, allergens before diets, and with [orGuests] then one of the
  /// guests'. [all] is what both avoid. Null when there is none or the recipe is
  /// unknown. The server's `keyStillServed` tries them in the same order.
  static String? _keyStillServed(
    Recipe? recipe,
    WeeklyMenuPlanEntry entry,
    EntryVariant variant, {
    required UserAllergenPreferences household,
    required UserAllergenPreferences all,
    required bool orGuests,
  }) {
    if (recipe == null || variant.reasonKey == null) return null;
    final verdict = AllergenVerdict.forEntry(
      recipe,
      entry.variants,
      allergens: all.trackedAllergens,
      diets: all.trackedDietary,
    );
    final home = {...household.trackedAllergens, ...household.trackedDietary};
    for (final atHome in [true, if (orGuests) false]) {
      for (final byKey in [verdict.allergens, verdict.diets]) {
        for (final key in byKey.keys.toList()..sort()) {
          if (home.contains(key) == atHome &&
              byKey[key]!.picks.containsKey(variant.ingredientIndex)) {
            return key;
          }
        }
      }
    }
    return null;
  }

  /// The choices that make [recipe] "fritt med val" for someone avoiding
  /// [allergens] and [diets], one per line, in line order: the alternative
  /// [AllergenVerdict.forHousehold] picked, for the allergen it serves
  /// before any diet, the first key in sort order. Empty when no key reads
  /// [ChoiceVerdict.freeWithChoice].
  static List<EntryVariant> choicesFor(
    Recipe recipe, {
    required Set<String> allergens,
    required Set<String> diets,
  }) {
    if (allergens.isEmpty && diets.isEmpty) return const [];
    final verdict = AllergenVerdict.forHousehold(
      recipe,
      allergens: allergens,
      diets: diets,
    );
    final picks = <int, LineAlternative>{};
    final reasons = <int, String>{};
    void collect(Map<String, KeyChoiceVerdict> byKey) {
      for (final key in byKey.keys.toList()..sort()) {
        final answer = byKey[key]!;
        if (answer.verdict != ChoiceVerdict.freeWithChoice) continue;
        for (final MapEntry(key: index, value: pick) in answer.picks.entries) {
          picks[index] = pick;
          reasons.putIfAbsent(index, () => key);
        }
      }
    }

    collect(verdict.allergens);
    collect(verdict.diets);
    final variants = <EntryVariant>[];
    for (final index in picks.keys.toList()..sort()) {
      final line = EntryChoices.lineAt(recipe, index);
      if (line == null) continue;
      final variant = EntryVariant(
        ingredientIndex: index,
        lineHash: line.hash,
        chosen: picks[index]!.name,
        reasonKey: reasons[index],
        auto: true,
      );
      if (variant.isWithinBounds) variants.add(variant);
    }
    return variants;
  }

  /// [plan] with [swaps] made on the dish [entryId] (BUT-2488), each in
  /// place of the swap or choice its row had. Null, and nothing changed, when
  /// a row cannot be swapped or the week has no room for them all: a dish must
  /// never be shown as swapped when only part of it is.
  static WeeklyMenuPlan? withSwaps(
    WeeklyMenuPlan plan,
    String entryId,
    Recipe recipe,
    Map<int, String> swaps, {
    Map<int, Set<String>>? portionFor,
  }) {
    final at = plan.entries.indexWhere((e) => e.id == entryId);
    if (at < 0 || plan.entries[at].recipeId != recipe.id) return null;
    final variants = variantsWith(
      plan.entries[at].variants,
      recipe,
      swaps,
      portionFor: portionFor,
    );
    return variants == null ? null : _replaced(plan, at, variants);
  }

  /// [before] with [swaps] made on [recipe], each in place of what its row
  /// had; null when a row cannot be swapped. [auto] marks the ones the app
  /// makes by itself, which lapse when the table no longer offers the food.
  /// A row in [portionFor] is swapped on the portion of whoever has one of the
  /// needs there, and its own choice stays for the others.
  static List<EntryVariant>? variantsWith(
    List<EntryVariant> before,
    Recipe recipe,
    Map<int, String> swaps, {
    bool auto = false,
    Map<int, Set<String>>? portionFor,
  }) {
    final rows = recipe.core.ingredients;
    final made = <EntryVariant>[];
    for (final MapEntry(key: index, value: row) in swaps.entries) {
      if (index < 0 || index >= rows.length) return null;
      final needs = portionFor?[index];
      if (needs != null && needs.isEmpty) return null;
      for (final need in needs?.toList() ?? const [null]) {
        final swap = EntryVariant(
          ingredientIndex: index,
          lineHash: LineChoices.hashOf(rows[index]),
          chosen: row.trim(),
          kind: need == null
              ? EntryVariantKind.swap
              : EntryVariantKind.portionSwap,
          reasonKey: need,
          auto: auto,
        );
        if (!swap.isWithinBounds) return null;
        made.add(swap);
      }
    }
    return [
      for (final v in before)
        if (v.kind == EntryVariantKind.unreadable ||
            v.personId != null ||
            (v.isChoice &&
                (portionFor?.containsKey(v.ingredientIndex) ?? false)) ||
            !swaps.containsKey(v.ingredientIndex))
          v,
      ...made,
    ];
  }

  /// [plan] without each swap on one person's portion whose need nobody has
  /// any more: [explains] says no, and no guest of a party at the dish has it.
  /// The dish is then cooked for that person as for the others, and its row must
  /// not go on telling a need.
  static WeeklyMenuPlan withoutGonePortions(
    WeeklyMenuPlan plan,
    bool Function(String need) explains,
  ) {
    bool gone(WeeklyMenuPlanEntry e, EntryVariant v) =>
        v.isPortionSwap &&
        !explains(v.reasonKey.orEmpty()) &&
        !_guestsNeed(plan, e, v);
    bool anyGone(WeeklyMenuPlanEntry e) => e.variants.any((v) => gone(e, v));
    if (!plan.entries.any(anyGone)) return plan;
    return plan.copyWith(
      entries: [
        for (final e in plan.entries)
          if (anyGone(e))
            e.copyWith(
              variants: List.unmodifiable([
                for (final v in e.variants)
                  if (!gone(e, v)) v,
              ]),
            )
          else
            e,
      ],
    );
  }

  /// [plan] without the dish's swaps on [rows] of [entryId], or without
  /// all of them when [rows] is null; [only] narrows which swaps are taken off.
  /// [plan] itself when it had none there.
  static WeeklyMenuPlan withoutSwaps(
    WeeklyMenuPlan plan,
    String entryId, {
    Set<int>? rows,
    List<EntryVariant>? only,
  }) {
    final at = plan.entries.indexWhere((e) => e.id == entryId);
    if (at < 0) return plan;
    final before = plan.entries[at].variants;
    final kept = [
      for (final v in before)
        if (v.isChoice ||
            v.kind == EntryVariantKind.unreadable ||
            v.personId != null ||
            !(rows?.contains(v.ingredientIndex) ?? true) ||
            !(only?.contains(v) ?? true))
          v,
    ];
    if (kept.length == before.length) return plan;
    return _replaced(plan, at, kept) ?? plan;
  }

  /// [plan] with [variants] on the dish at [at], in row order; null when the
  /// week would hold more than its rules take.
  static WeeklyMenuPlan? _replaced(
    WeeklyMenuPlan plan,
    int at,
    List<EntryVariant> variants,
  ) {
    final id = plan.entries[at].id;
    final elsewhere = plan.entries
        .where((e) => e.id != id)
        .fold<int>(0, (sum, e) => sum + e.variants.length);
    if (elsewhere + variants.length > maxVariantsOn(plan) &&
        variants.length > plan.entries[at].variants.length) {
      return null;
    }
    final sorted = [...variants]
      ..sort((a, b) => a.ingredientIndex.compareTo(b.ingredientIndex));
    final entries = List<WeeklyMenuPlanEntry>.of(plan.entries);
    entries[at] = entries[at].copyWith(variants: List.unmodifiable(sorted));
    return plan.copyWith(entries: entries);
  }

  /// [plan] with the choice on [entryId]'s line [ingredientIndex] taken
  /// away, so the dish reads as the recipe is written. Returns [plan] itself
  /// when that dish has no choice on that line.
  static WeeklyMenuPlan withoutChoice(
    WeeklyMenuPlan plan,
    String entryId,
    int ingredientIndex,
  ) {
    final at = plan.entries.indexWhere((e) => e.id == entryId);
    if (at < 0) return plan;
    final entry = plan.entries[at];
    final kept = [
      for (final v in entry.variants)
        if (!v.isChoice || v.ingredientIndex != ingredientIndex) v,
    ];
    if (kept.length == entry.variants.length) return plan;
    final entries = List<WeeklyMenuPlanEntry>.of(plan.entries);
    entries[at] = entry.copyWith(variants: List.unmodifiable(kept));
    return plan.copyWith(entries: entries);
  }

  /// [plan] with [variant] on [entryId], in place of any choice that dish has
  /// on the same line: the way back from [withoutChoice] (Ångra). Returns
  /// [plan] itself when the dish is gone or the variant is out of bounds.
  static WeeklyMenuPlan withChoice(
    WeeklyMenuPlan plan,
    String entryId,
    EntryVariant variant,
  ) {
    final at = plan.entries.indexWhere((e) => e.id == entryId);
    if (at < 0 || !variant.isWithinBounds) return plan;
    final entry = plan.entries[at];
    final kept = [
      for (final v in entry.variants)
        // A swap on one person's portion leaves the others their choice.
        if (!v.isChoice ||
            variant.isPortionSwap ||
            v.ingredientIndex != variant.ingredientIndex)
          v,
      variant,
    ]..sort((a, b) => a.ingredientIndex.compareTo(b.ingredientIndex));
    final elsewhere = plan.entries
        .where((e) => e.id != entryId)
        .fold<int>(0, (sum, e) => sum + e.variants.length);
    if (elsewhere + kept.length > maxVariantsOn(plan)) return plan;
    final entries = List<WeeklyMenuPlanEntry>.of(plan.entries);
    entries[at] = entry.copyWith(variants: List.unmodifiable(kept));
    return plan.copyWith(entries: entries);
  }
}
