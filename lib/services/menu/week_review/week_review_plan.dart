/// What settling a week takes and writes (hushållet del 8), as pure
/// functions over what the service has read.
library;

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/week_review_repository.dart';
import 'package:butlery/services/pantry/cooked_pantry_plan.dart';

/// One of the reviewed week's dinners.
class WeekReviewDinner {
  final WeeklyMenuPlanEntry entry;

  /// The day it is planned for, local midnight.
  final DateTime date;

  /// When it was already marked cooked ("Lagat idag" by the person, or the
  /// household's mark): shown locked as "Lagad tisdag" and never taken from
  /// the pantry again (S-12).
  final DateTime? cookedOn;

  const WeekReviewDinner({
    required this.entry,
    required this.date,
    required this.cookedOn,
  });

  bool get alreadyCooked => cookedOn != null;
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// The week's dinners with a recipe, in day order, a party's other dishes
/// after its main one. An entry the household
/// marked cooked, or whose recipe has a cook event of the person's in the
/// week, is already cooked. Each event is used once: first by a dinner of
/// its own day, then by the nearest open dinner of that recipe.
List<WeekReviewDinner> weekReviewDinners(
  WeeklyMenuPlan plan,
  List<({String recipeId, DateTime cookedAt})> events,
) {
  final dinners =
      [
        for (final e in plan.entries)
          if (e.meal == MealSlot.middag && e.recipeId.isNotEmpty) e,
      ]..sort((a, b) {
        final byDay = a.day.index.compareTo(b.day.index);
        int part(WeeklyMenuPlanEntry e) => (e.course?.index ?? -1);
        return byDay != 0 ? byDay : part(a).compareTo(part(b));
      });
  final start = plan.weekStartDate;
  DateTime dateOf(WeeklyMenuPlanEntry e) =>
      DateTime(start.year, start.month, start.day + e.day.index);
  final unused = [...events];
  final cookedOn = <String, DateTime>{};
  for (final entry in dinners) {
    if (plan.cooked.isCooked(entry.id)) cookedOn[entry.id] = dateOf(entry);
  }
  for (final entry in dinners) {
    if (cookedOn.containsKey(entry.id)) continue;
    final date = dateOf(entry);
    final i = unused.indexWhere(
      (ev) => ev.recipeId == entry.recipeId && _sameDay(ev.cookedAt, date),
    );
    if (i >= 0) cookedOn[entry.id] = unused.removeAt(i).cookedAt;
  }
  for (final entry in dinners) {
    if (cookedOn.containsKey(entry.id)) continue;
    final date = dateOf(entry);
    final matching = unused.where((ev) => ev.recipeId == entry.recipeId);
    if (matching.isEmpty) continue;
    final nearest = matching.reduce(
      (a, b) =>
          a.cookedAt.difference(date).abs() <= b.cookedAt.difference(date).abs()
          ? a
          : b,
    );
    unused.remove(nearest);
    cookedOn[entry.id] = nearest.cookedAt;
  }
  return [
    for (final entry in dinners)
      WeekReviewDinner(
        entry: entry,
        date: dateOf(entry),
        cookedOn: cookedOn[entry.id],
      ),
  ];
}

/// What [dishes], as each was cooked, take from [pantry], as one plan over one
/// snapshot (K5): a row two dinners use is taken once with both amounts,
/// never below zero, and a row is emptied only when nothing is left.
/// A dish is cooked in its `portions`, else at the recipe's own, as "Lagat
/// idag" does without a portion picked.
List<WeekReviewPantryTake> weekReviewTakes(
  List<({Recipe recipe, List<EntryVariant> variants, int? portions})> dishes,
  List<PantryItem> pantry,
) {
  final original = {for (final item in pantry) item.id: item};
  var snapshot = [...pantry];
  final taken = <String, double>{};
  for (final (:recipe, :variants, :portions) in dishes) {
    final takes = CookedPantryPlan.of(
      recipe,
      variants: variants,
      portions: portions ?? recipe.portions ?? 1,
      pantry: snapshot,
    );
    if (takes.isEmpty) continue;
    final byId = {for (final t in takes) t.item.id: t};
    final next = <PantryItem>[];
    for (final item in snapshot) {
      final take = byId[item.id];
      if (take == null) {
        next.add(item);
      } else if (!take.emptiesRow) {
        next.add(item.copyWith(quantity: take.left));
      }
    }
    snapshot = next;
    for (final t in takes) {
      taken[t.item.id] = (taken[t.item.id] ?? 0) + t.amount;
    }
  }
  final left = {for (final item in snapshot) item.id};
  return [
    for (final entry in taken.entries)
      if (original[entry.key] case final item?)
        WeekReviewPantryTake(
          itemId: entry.key,
          amount: entry.value,
          emptiesRow: !left.contains(entry.key),
          row: {
            'ingredientId': item.ingredientId,
            'ingredientName': item.ingredientName,
            'unit': item.unit,
            'location': item.location.name,
            if (item.isStaple) 'isStaple': true,
            // Only a row that goes away loses its dates; one that stays keeps
            // its own, which someone may have changed by Ångra.
            if (!left.contains(entry.key)) ...{
              if (item.addedAtKnown)
                'addedAtMs': item.addedAt.millisecondsSinceEpoch,
              'expiryDateMs': ?item.expiryDate?.millisecondsSinceEpoch,
            },
          },
        ),
  ];
}

/// An event id the recipe's undo rule accepts (`[A-Za-z0-9]{1,128}`), the
/// same for the same dinner on a retry (K6).
String weekReviewEventId(String weekKey, String entryId) {
  final raw = 'wr$weekKey$entryId'.replaceAll(RegExp('[^A-Za-z0-9]'), '');
  return raw.length > 128 ? raw.substring(0, 128) : raw;
}

/// The hour a dinner counts as cooked on its day.
const int kWeekReviewDinnerHour = 18;

/// The cook events an answer writes: one for each ticked dinner not already
/// cooked, at most one per day (K4) and one per other dish of a party, dated to the dinner's day and never
/// later than [now] (K8: Sunday answered on Sunday is today, so "Lagat
/// idag" after it is refused as a second cook). A recipe of the person's own
/// or one they are invited to ([libraryRecipe] finds it) is counted once even
/// when it was cooked twice. The recipe kept when an invitation ended is found
/// too, but under another id, and is not counted: the event names the dish's
/// recipe, and an own recipe's count must match its event.
List<WeekReviewCook> weekReviewCooks({
  required String weekKey,
  required List<WeekReviewDinner> ticked,
  required DateTime now,
  required Recipe? Function(String recipeId) libraryRecipe,
}) {
  final days = <DayOfWeek>{};
  final bumped = <String>{};
  final cooks = <WeekReviewCook>[];
  for (final dinner in ticked) {
    if (dinner.alreadyCooked) continue;
    if (dinner.entry.course == null && !days.add(dinner.entry.day)) continue;
    final recipeId = dinner.entry.recipeId;
    final d = dinner.date;
    final at = DateTime(d.year, d.month, d.day, kWeekReviewDinnerHour);
    final cookedAt = at.isAfter(now) ? now : at;
    final found = libraryRecipe(recipeId);
    final counted = found?.id == recipeId ? found : null;
    final bumps = counted != null && bumped.add(recipeId);
    cooks.add(
      WeekReviewCook(
        eventId: weekReviewEventId(weekKey, dinner.entry.id),
        recipeId: recipeId,
        cookedAt: cookedAt,
        bumpsRecipe: bumps,
        previousLastCookedAt: counted?.lastCookedAt,
        invitedCopyId: counted?.invitation?.copyId,
      ),
    );
  }
  return cooks;
}

/// The most cooked marks a household week holds; the rules refuse more.
const int kMaxWeekCookedMarks = 21;

/// The household week's entries an answer marks cooked: the ticked dinners
/// whose recipe another member owns. The mark is what counts the dish on the
/// owner's recipe (`household-week-cooked.ts`); [writer]'s own recipes are
/// counted by their cook event. A person's own week gives none.
List<String> weekReviewMarks(
  WeeklyMenuPlan week,
  List<WeekReviewDinner> ticked, {
  required String writer,
}) {
  if (week.householdId == null) return const [];
  final room = kMaxWeekCookedMarks - week.cooked.stored.length;
  if (room <= 0) return const [];
  return [
    for (final d in ticked)
      if (!d.alreadyCooked &&
          d.entry.recipeOwnerId != null &&
          d.entry.recipeOwnerId != writer)
        d.entry.id,
  ].take(room).toList();
}

/// The dishes [writer] cooked whose household mark is missing: Klart writes the
/// cook event and the mark apart, and the mark can fail alone. They are never
/// in the answer, being cooked already, so without this the dish would not
/// count on its owner's recipe. [marks] is what the answer itself marks.
///
/// An event from another day is left alone when the week already has a mark on
/// that recipe, since the mark may be that very cook's.
List<String> weekReviewMissedMarks(
  WeeklyMenuPlan week,
  List<WeekReviewDinner> dinners, {
  required String writer,
  List<String> marks = const [],
}) {
  if (week.householdId == null) return const [];
  final room = kMaxWeekCookedMarks - week.cooked.stored.length - marks.length;
  if (room <= 0) return const [];
  final marked = {
    for (final e in week.entries)
      if (week.cooked.isCooked(e.id)) e.recipeId,
  };
  bool isOwn(WeekReviewDinner d) =>
      d.entry.recipeOwnerId == null || d.entry.recipeOwnerId == writer;
  return [
    for (final d in dinners)
      if (d.cookedOn case final at?
          when !isOwn(d) &&
              !week.cooked.isCooked(d.entry.id) &&
              (_sameDay(at, d.date) || !marked.contains(d.entry.recipeId)))
        d.entry.id,
  ].take(room).toList();
}
