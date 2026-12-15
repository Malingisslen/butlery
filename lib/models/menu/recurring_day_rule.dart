/// A saved weekly rule ("fast dag"): "måndag middag = fisk" steers which of
/// the user's own recipes generation picks for that day every week. The rule
/// is the text the person wrote; reading it into a recipe requirement is the
/// service layer's job (`FixedDayReader`), never the model's.
library;

import 'package:flutter/foundation.dart';

import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

@immutable
class RecurringDayRule {
  const RecurringDayRule({
    required this.day,
    required this.meal,
    required this.text,
    this.paused = false,
    this.need = const [],
  });

  /// One rule per day and meal, so the slot itself is a stable id.
  static String idFor(DayOfWeek day, MealSlot meal) =>
      '${day.isoWeekday}-${meal.name}';

  final DayOfWeek day;
  final MealSlot meal;
  final String text;
  final bool paused;

  /// Allergen keys a group cell requires (sorted, unique). Personal cells
  /// carry none: the allergy lives in the text and is read per cell.
  final List<String> need;

  String get id => idFor(day, meal);

  bool get isActive => !paused;

  RecurringDayRule copyWith({String? text, bool? paused, List<String>? need}) =>
      RecurringDayRule(
        day: day,
        meal: meal,
        text: text ?? this.text,
        paused: paused ?? this.paused,
        need: need ?? this.need,
      );

  /// The stored value for this rule's key: `{text, paused}`.
  Map<String, dynamic> toFirestore() => {
    'text': text,
    'paused': paused,
    if (need.isNotEmpty) 'need': need,
  };

  /// Null for a key or value this version cannot use, so one bad cell never
  /// hides the others.
  static RecurringDayRule? fromFirestoreEntry(String id, Object? raw) {
    if (raw is! Map) return null;
    final parts = id.split('-');
    if (parts.length != 2) return null;
    final weekday = int.tryParse(parts[0]);
    if (weekday == null || weekday < 1 || weekday > 7) return null;
    final meal = MealSlot.values.where((m) => m.name == parts[1]).firstOrNull;
    if (meal == null) return null;
    final data = Map<String, dynamic>.from(raw);
    final text = SerializationUtils.safeString(data, 'text');
    if (text.isEmpty) return null;
    return RecurringDayRule(
      day: DayOfWeek.values[weekday - 1],
      meal: meal,
      text: text,
      paused: SerializationUtils.safeBool(data, 'paused'),
      need: _readNeed(data['need']),
    );
  }

  static List<String> _readNeed(Object? raw) {
    if (raw is! List) return const [];
    return List.unmodifiable(
      <String>{
        for (final k in raw)
          if (k is String && k.isNotEmpty) k,
      }.toList()..sort(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RecurringDayRule &&
      other.day == day &&
      other.meal == meal &&
      other.text == text &&
      other.paused == paused &&
      listEquals(other.need, need);

  @override
  int get hashCode =>
      Object.hash(day, meal, text, paused, Object.hashAll(need));
}

/// The rule list: at most one rule per day and meal, at most [maxRules] in all.
abstract final class RecurringDayRules {
  /// Seven days times lunch, middag and övrigt.
  static const int maxRules = 21;

  static const String field = 'fixedDays';

  /// The v1 field, a list of rows, still read when [field] is absent.
  static const String legacyField = 'recurringDayRules';

  /// The v1 "snabbt" bound, kept so a translated row reads as before.
  static const String _quickText = 'Snabbt';

  static const Map<String, String> _legacyFoodText = {
    'fish': 'Fisk',
    'taco': 'Tacos',
    'vegetarisk': 'Vegetariskt',
    'pasta-dish': 'Pasta',
    'soppa': 'Soppa',
    'poultry': 'Kyckling',
  };

  /// Reads the stored map; a bad cell is skipped and the map is cut at
  /// [maxRules], so a hand-written document cannot break the engine.
  static List<RecurringDayRule> fromFirestoreMap(Object? raw) {
    if (raw is! Map) return const [];
    final rules = <RecurringDayRule>[];
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String) continue;
      final rule = RecurringDayRule.fromFirestoreEntry(key, entry.value);
      if (rule == null || key != rule.id) continue;
      rules.add(rule);
    }
    return List.unmodifiable(_sorted(rules).take(maxRules).toList());
  }

  static Map<String, dynamic> toFirestoreMap(List<RecurringDayRule> rules) => {
    for (final r in rules) r.id: r.toFirestore(),
  };

  /// Translates a v1 list. A row this version cannot read is skipped.
  static List<RecurringDayRule> fromLegacyList(Object? raw) {
    if (raw is! List) return const [];
    final rules = <RecurringDayRule>[];
    final seen = <String>{};
    for (final row in raw) {
      if (row is! Map) continue;
      final rule = _legacyRow(Map<String, dynamic>.from(row));
      if (rule == null || !seen.add(rule.id)) continue;
      rules.add(rule);
    }
    return List.unmodifiable(_sorted(rules).take(maxRules).toList());
  }

  /// [field] wins whenever the key exists, even when empty; otherwise the v1
  /// list is translated.
  static List<RecurringDayRule> fromDocument(Map<String, dynamic> data) =>
      data.containsKey(field)
      ? fromFirestoreMap(data[field])
      : fromLegacyList(data[legacyField]);

  static RecurringDayRule? _legacyRow(Map<String, dynamic> data) {
    final weekday = SerializationUtils.safeNullableInt(data, 'weekday');
    if (weekday == null || weekday < 1 || weekday > 7) return null;
    final meal = switch (SerializationUtils.safeNullableString(data, 'meal')) {
      'lunch' => MealSlot.lunch,
      'middag' => MealSlot.middag,
      _ => null,
    };
    if (meal == null) return null;
    final kind = SerializationUtils.safeNullableString(data, 'kind');
    final value = SerializationUtils.safeString(data, 'value');
    final food = kind == 'quick' ? null : _legacyFoodText[value];
    final quick = kind == 'quick' || SerializationUtils.safeBool(data, 'quick');
    if (food == null && !quick) return null;
    final text = switch ((food, quick)) {
      (final f?, true) => '$f, ${_quickText.toLowerCase()}',
      (final f?, false) => f,
      _ => _quickText,
    };
    return RecurringDayRule(
      day: DayOfWeek.values[weekday - 1],
      meal: meal,
      text: text,
      paused: SerializationUtils.safeBool(data, 'paused'),
    );
  }

  /// [rules] with [rule] saved: it replaces the rule on the same day and
  /// meal. Null when that would go past [maxRules].
  static List<RecurringDayRule>? upsert(
    List<RecurringDayRule> rules,
    RecurringDayRule rule,
  ) {
    final index = rules.indexWhere((r) => r.id == rule.id);
    if (index >= 0) {
      return List.unmodifiable([...rules]..[index] = rule);
    }
    if (rules.length >= maxRules) return null;
    return List.unmodifiable(_sorted([...rules, rule]));
  }

  static List<RecurringDayRule> remove(
    List<RecurringDayRule> rules,
    String id,
  ) => List.unmodifiable(rules.where((r) => r.id != id));

  /// The active rule on [day] and [meal], or null.
  static RecurringDayRule? activeAt(
    List<RecurringDayRule> rules,
    DayOfWeek day,
    MealSlot meal,
  ) {
    for (final r in rules) {
      if (r.isActive && r.day == day && r.meal == meal) return r;
    }
    return null;
  }

  static List<RecurringDayRule> _sorted(List<RecurringDayRule> rules) =>
      rules..sort((a, b) {
        final byDay = a.day.index.compareTo(b.day.index);
        return byDay != 0 ? byDay : a.meal.index.compareTo(b.meal.index);
      });
}
