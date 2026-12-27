import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// One dish of a saved week template (BUT-2522): where it sat in the week and
/// which recipe it was. The title is kept so a recipe deleted since can still
/// be named; a recipe that still exists is shown by its current title.
class WeekTemplateEntry {
  final DayOfWeek day;
  final MealSlot slot;
  final String recipeId;
  final String recipeTitle;

  /// The later evening this middag was leftovers on (BUT-2540), null when
  /// there was none. Kept in the owner's own template only; a shared week is
  /// written without it.
  final DayOfWeek? leftoverDay;

  const WeekTemplateEntry({
    required this.day,
    required this.slot,
    required this.recipeId,
    required this.recipeTitle,
    this.leftoverDay,
  });

  /// The `menus` rules bound nothing on this field, so a stored list is read
  /// as untrusted: these caps decide what a template may hold.
  static const int maxEntries = 60;
  static const int maxRecipeIdLength = 128;
  static const int maxTitleLength = 200;

  static WeekTemplateEntry fromPlanEntry(
    WeeklyMenuPlanEntry entry, {
    DayOfWeek? leftoverDay,
  }) => WeekTemplateEntry(
    day: entry.day,
    slot: entry.slot,
    recipeId: entry.recipeId,
    recipeTitle: _capTitle(entry.recipeTitle),
    leftoverDay: leftoverDay,
  );

  /// How far after the middag an evening of leftovers may be.
  static const int maxLeftoverGap = 3;

  static DayOfWeek? _leftoverDayOf(
    WeeklyMenuPlan plan,
    WeeklyMenuPlanEntry entry,
  ) {
    if (entry.slot != MealSlot.middag ||
        plan.entryAt(entry.day, MealSlot.middag)?.id != entry.id) {
      return null;
    }
    return plan.leftoverEvenings.entries
        .where((e) => e.value.fromDay == entry.day)
        .firstOrNull
        ?.key;
  }

  /// The entries of [plan] in week order, as a template stores them. Entries
  /// whose recipe id could not be stored are left out, and so are a party's
  /// dishes beside its main one: a party is not a week that comes back.
  static List<WeekTemplateEntry> fromPlan(WeeklyMenuPlan plan) {
    final entries = [
      for (final e in plan.entries)
        if (e.course == null && isStorableRecipeId(e.recipeId))
          fromPlanEntry(e, leftoverDay: _leftoverDayOf(plan, e)),
    ]..sort(_byPlace);
    return entries.take(maxEntries).toList();
  }

  /// Where the dishes of a shared menu sit in [plan]: the placements whose
  /// recipe is one of [sharedRecipeIds], in week order. The title is left
  /// empty because the recipient names each dish from the share itself, so a
  /// dish a moderator removed from the share leaves no name behind here.
  static List<WeekTemplateEntry> placementsFor(
    WeeklyMenuPlan plan,
    Set<String> sharedRecipeIds,
  ) {
    final entries = [
      for (final e in plan.entries)
        if (sharedRecipeIds.contains(e.recipeId) &&
            isStorableRecipeId(e.recipeId))
          WeekTemplateEntry(
            day: e.day,
            slot: e.slot,
            recipeId: e.recipeId,
            recipeTitle: '',
          ),
    ]..sort(_byPlace);
    return entries.take(maxEntries).toList();
  }

  static int _byPlace(WeekTemplateEntry a, WeekTemplateEntry b) {
    final byDay = a.day.index.compareTo(b.day.index);
    return byDay != 0 ? byDay : a.slot.index.compareTo(b.slot.index);
  }

  /// A recipe id is later used as a document id, so a separator or an empty
  /// id would name some other path.
  static bool isStorableRecipeId(String id) =>
      id.isNotEmpty &&
      id.length <= maxRecipeIdLength &&
      !id.contains('/') &&
      id != '.' &&
      id != '..';

  static String _capTitle(String title) => title.length > maxTitleLength
      ? title.substring(0, maxTitleLength)
      : title;

  Map<String, dynamic> toMap() => {
    'day': day.name,
    'slot': slot.name,
    'recipeId': recipeId,
    'recipeTitle': recipeTitle,
    if (leftoverDay != null) 'leftoverDay': leftoverDay!.name,
  };

  /// Null for anything that is not a well-formed entry; the caller drops it.
  static WeekTemplateEntry? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final day = DayOfWeek.values.where((d) => d.name == raw['day']).firstOrNull;
    final slot = MealSlot.values
        .where((s) => s.name == raw['slot'])
        .firstOrNull;
    final recipeId = raw['recipeId'];
    final title = raw['recipeTitle'];
    if (day == null || slot == null) return null;
    if (recipeId is! String || !isStorableRecipeId(recipeId)) return null;
    return WeekTemplateEntry(
      day: day,
      slot: slot,
      recipeId: recipeId,
      recipeTitle: _capTitle(title is String ? title : ''),
      leftoverDay: _parseLeftoverDay(raw['leftoverDay'], day, slot),
    );
  }

  static DayOfWeek? _parseLeftoverDay(
    Object? raw,
    DayOfWeek day,
    MealSlot slot,
  ) {
    if (slot != MealSlot.middag) return null;
    final to = DayOfWeek.values.where((d) => d.name == raw).firstOrNull;
    final gap = to == null ? 0 : to.index - day.index;
    return gap >= 1 && gap <= maxLeftoverGap ? to : null;
  }

  static List<WeekTemplateEntry> listFrom(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw.take(maxEntries)) ?tryParse(item),
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is WeekTemplateEntry &&
      other.day == day &&
      other.slot == slot &&
      other.recipeId == recipeId &&
      other.recipeTitle == recipeTitle &&
      other.leftoverDay == leftoverDay;

  @override
  int get hashCode =>
      Object.hash(day, slot, recipeId, recipeTitle, leftoverDay);
}
