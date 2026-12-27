/// Weeks for the household week merge tests (BUT-2561 del 2b).
library;

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

const mergeMe = 'user-me';
const mergeThem = 'user-them';
final _monday = DateTime(2026, 12, 7);
final _at = DateTime.utc(2026, 12, 7, 9);

ChangeStamp stampBy(String uid, [int minutes = 0]) => ChangeStamp(
  by: uid,
  at: _at.add(Duration(minutes: minutes)),
);

WeeklyMenuPlanEntry mergeDish(
  String id,
  DayOfWeek day,
  MealSlot slot,
  String recipeId, {
  ChangeStamp? changed,
}) => WeeklyMenuPlanEntry(
  id: id,
  day: day,
  slot: slot,
  recipeId: recipeId,
  recipeTitle: 'Rätt $recipeId',
  changed: changed,
);

WeeklyMenuPlan mergeWeek(
  List<WeeklyMenuPlanEntry> entries, {
  String rev = 'rev-base',
  String? baseRev,
  Map<DayOfWeek, Map<MealSlot, List<String>>> presence = const {},
  Map<DayOfWeek, Map<MealSlot, List<String>>> away = const {},
  Map<DayOfWeek, Map<MealSlot, int>> counts = const {},
  Map<BoxSlot, Lunchbox> boxes = const {},
  UsualEaters usual = const {},
  List<String> contributors = const [mergeMe, mergeThem],
}) => WeeklyMenuPlan(
  id: 'hh1_2026-W50',
  userId: 'hh1',
  weekStartDate: _monday,
  entries: entries,
  createdAt: _monday,
  updatedAt: _monday,
  revId: rev,
  baseRevId: baseRev,
  presenceBySlot: presence,
  awayBySlot: away,
  eaterCounts: counts,
  lunchboxes: boxes,
  usualEaters: usual,
  householdId: 'hh1',
  contributorUserIds: contributors,
);

Lunchbox mergeBoxOf(String recipeId) => Lunchbox(
  source: LunchboxSource.suggestion,
  recipeId: recipeId,
  recipeTitle: 'Låda $recipeId',
);

String showDish(WeeklyMenuPlanEntry e) =>
    '${e.id}:${e.day.name}/${e.slot.name}/${e.recipeId}';
