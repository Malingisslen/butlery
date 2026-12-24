import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';

/// The most answers one recipe keeps. A recipe whose lines have more is stored
/// without a household reading. `firestore.rules` holds the same bound.
const int kMaxHouseholdAnswers = 50;

/// A recipe read with the household's own answers to "what is this
/// ingredient" (BUT-2483): the lines the household has explained count as
/// known. It stands beside the recipe's ordinary result, which keeps those
/// lines unknown, and says something only to a reader whose household gives
/// the same [answers] now (`HouseholdAnswers.allCurrent`).
///
/// Every copy made for someone else goes through `TagResult.withoutHousehold`
/// or its server twin. Whoever may open the recipe itself can still read it, so
/// what keeps it from counting for them is that check, not where it is stored.
class HouseholdTagResult {
  /// The answers the statuses rest on: the line's key
  /// (`HouseholdMeaningKey.of`) to the ingredient and a fingerprint of its
  /// properties (`HouseholdMeaningKey.stamp`). Never empty.
  final Map<String, String> answers;

  /// Share of the recipe's names that are known once the answers count.
  final double coverage;

  final Map<String, TriState> allergenStatus;
  final Map<String, TriState> dietaryStatus;

  const HouseholdTagResult({
    required this.answers,
    required this.coverage,
    required this.allergenStatus,
    required this.dietaryStatus,
  });

  HouseholdTagResult copyWith({
    Map<String, TriState>? allergenStatus,
    Map<String, TriState>? dietaryStatus,
  }) => HouseholdTagResult(
    answers: answers,
    coverage: coverage,
    allergenStatus: allergenStatus ?? this.allergenStatus,
    dietaryStatus: dietaryStatus ?? this.dietaryStatus,
  );

  Map<String, dynamic> toFirestore() => {
    'answers': answers,
    'coverage': coverage,
    'allergenStatus': {
      for (final e in allergenStatus.entries) e.key: e.value.toFirestore(),
    },
    'dietaryStatus': {
      for (final e in dietaryStatus.entries) e.key: e.value.toFirestore(),
    },
  };

  /// Null for anything that is not a whole, well-formed reading: a damaged one
  /// must fall back to the ordinary result, never to a partial answer.
  static HouseholdTagResult? fromFirestore(dynamic data) {
    if (data is! Map) return null;
    final answers = data['answers'];
    final coverage = data['coverage'];
    if (answers is! Map ||
        answers.isEmpty ||
        answers.length > kMaxHouseholdAnswers ||
        answers.entries.any((e) => e.key is! String || e.value is! String)) {
      return null;
    }
    if (coverage is! num || !(coverage >= 0 && coverage <= 1)) return null;
    final allergens = _statuses(data['allergenStatus'], AllergenConfig.allKeys);
    final diets = _statuses(data['dietaryStatus'], DietaryConfig.allKeys);
    if (allergens == null || diets == null) return null;
    return HouseholdTagResult(
      answers: answers.cast<String, String>().map(MapEntry.new),
      coverage: coverage.toDouble(),
      allergenStatus: allergens,
      dietaryStatus: diets,
    );
  }

  static Map<String, TriState>? _statuses(
    dynamic value,
    Iterable<String> known,
  ) {
    if (value is! Map) return null;
    return {
      for (final e in value.entries)
        if (known.contains(e.key))
          e.key as String: TriStateExtension.fromFirestore(e.value?.toString()),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is HouseholdTagResult &&
      other.coverage == coverage &&
      _same(other.answers, answers) &&
      _same(other.allergenStatus, allergenStatus) &&
      _same(other.dietaryStatus, dietaryStatus);

  static bool _same<K, V>(Map<K, V> a, Map<K, V> b) =>
      a.length == b.length &&
      a.entries.every((e) => b.containsKey(e.key) && b[e.key] == e.value);

  static int _hash(Map<String, Object> map) => Object.hashAllUnordered([
    for (final e in map.entries) Object.hash(e.key, e.value),
  ]);

  @override
  int get hashCode => Object.hash(
    coverage,
    _hash(answers),
    _hash(allergenStatus),
    _hash(dietaryStatus),
  );
}
