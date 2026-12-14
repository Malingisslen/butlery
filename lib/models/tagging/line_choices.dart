import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:butlery/core/utils/serialization_utils.dart';

/// The most choice lines one tag result keeps; a recipe's further choice
/// lines are judged as ordinary lines. `firestore.rules` holds the same bound.
const int kMaxChoosableLines = 10;

/// The most alternatives a kept choice line may have; a line offering more is
/// judged as an ordinary line. `firestore.rules` holds the same bound.
const int kMaxLineAlternatives = 4;

/// The most keys any key list here may hold. `firestore.rules` bounds the two
/// top-level lists to this.
const int kMaxChoiceKeys = 50;

const int _maxNameLength = 60;

/// One alternative on a choice line ("margarin" in "smör eller margarin"):
/// the allergen and diet keys it is NOT free from when cooked on its own.
class LineAlternative {
  final String name;

  /// Allergen keys this alternative contains or cannot be shown free of.
  final Set<String> allergens;

  /// Diet keys this alternative breaks or cannot be shown to keep.
  final Set<String> diets;

  /// Every name in the alternative matched a registry row by that row's name
  /// or an alias (`LineChoicesBuilder`). An alternative that is not known is
  /// never picked.
  final bool known;

  /// The registry calls this food free of something some brands still carry
  /// (margarine and milk), so a verdict built on picking it has to say "läs
  /// förpackningen".
  final bool checkPackage;

  const LineAlternative({
    required this.name,
    required this.allergens,
    required this.diets,
    required this.known,
    this.checkPackage = false,
  });

  Map<String, dynamic> toFirestore() => {
    'name': name.length > _maxNameLength
        ? name.substring(0, _maxNameLength)
        : name,
    'allergens': allergens.toList()..sort(),
    'diets': diets.toList()..sort(),
    'known': known,
    if (checkPackage) 'checkPackage': true,
  };

  static LineAlternative? fromFirestore(dynamic data) {
    if (data is! Map) return null;
    final map = Map<String, dynamic>.from(data);
    final name = SerializationUtils.safeNullableString(map, 'name');
    final allergens = _keys(map['allergens']);
    final diets = _keys(map['diets']);
    if (name == null || allergens == null || diets == null) return null;
    return LineAlternative(
      name: name,
      allergens: allergens,
      diets: diets,
      // Anything but a stored `true` reads as unknown, so a damaged entry can
      // only ever take the alternative out of the running.
      known: map['known'] == true,
      checkPackage: map['checkPackage'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LineAlternative &&
      other.name == name &&
      _setEquals(other.allergens, allergens) &&
      _setEquals(other.diets, diets) &&
      other.known == known &&
      other.checkPackage == checkPackage;

  @override
  int get hashCode => Object.hash(
    name,
    Object.hashAllUnordered(allergens),
    Object.hashAllUnordered(diets),
    known,
    checkPackage,
  );
}

/// A recipe line that offers its alternatives in place of one another.
class ChoosableLine {
  /// The line's position in `recipe.core.ingredients`.
  final int index;

  /// [LineChoices.hashOf] of the line as it was tagged. A line whose text
  /// has changed since no longer offers the stored choice.
  final String hash;

  final List<LineAlternative> alternatives;

  const ChoosableLine({
    required this.index,
    required this.hash,
    required this.alternatives,
  });

  Map<String, dynamic> toFirestore() => {
    'index': index,
    'hash': hash,
    'alternatives': [for (final a in alternatives) a.toFirestore()],
  };

  static ChoosableLine? fromFirestore(dynamic data) {
    if (data is! Map) return null;
    final map = Map<String, dynamic>.from(data);
    final index = map['index'];
    final hash = map['hash'];
    final raw = map['alternatives'];
    if (index is! int || index < 0 || hash is! String || raw is! List) {
      return null;
    }
    if (raw.length < 2 || raw.length > kMaxLineAlternatives) return null;
    final alternatives = [
      for (final a in raw) LineAlternative.fromFirestore(a),
    ];
    if (alternatives.contains(null)) return null;
    return ChoosableLine(
      index: index,
      hash: hash,
      alternatives: alternatives.cast<LineAlternative>(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChoosableLine &&
      other.index == index &&
      other.hash == hash &&
      other.alternatives.length == alternatives.length &&
      [
        for (var i = 0; i < alternatives.length; i++)
          other.alternatives[i] == alternatives[i],
      ].every((same) => same);

  @override
  int get hashCode => Object.hash(index, hash, Object.hashAll(alternatives));
}

/// What a recipe's choice lines offer (BUT-2483): each choice line and its
/// alternatives, and the keys the REST of the recipe (every other line) is
/// known free of. It never changes the recipe's own status, which stays the
/// worst case; `AllergenVerdict.forHousehold` is its one reader.
///
/// The two key lists name what is FREE, so a list that is cut short or lost
/// can only take a choice away, never grant one.
class LineChoices {
  final List<ChoosableLine> lines;
  final Set<String> freeAllergens;
  final Set<String> freeDiets;

  const LineChoices({
    required this.lines,
    required this.freeAllergens,
    required this.freeDiets,
  });

  /// The stable fingerprint of one ingredient line, case and spacing aside.
  static String hashOf(String line) => sha256
      .convert(
        utf8.encode(line.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim()),
      )
      .toString()
      .substring(0, 16);

  Map<String, dynamic> toFirestore() => {
    'lines': [for (final l in lines) l.toFirestore()],
    'freeAllergens': freeAllergens.toList()..sort(),
    'freeDiets': freeDiets.toList()..sort(),
  };

  /// Null, meaning "no choice", for anything that is not a well-formed value
  /// within the bounds: a stored value that breaks them was not written by
  /// this app, and nothing in it is trusted.
  static LineChoices? fromFirestore(dynamic data) {
    if (data is! Map) return null;
    final map = Map<String, dynamic>.from(data);
    final raw = map['lines'];
    final freeAllergens = _keys(map['freeAllergens']);
    final freeDiets = _keys(map['freeDiets']);
    if (raw is! List || raw.isEmpty || raw.length > kMaxChoosableLines) {
      return null;
    }
    if (freeAllergens == null || freeDiets == null) return null;
    final lines = [for (final l in raw) ChoosableLine.fromFirestore(l)];
    if (lines.contains(null)) return null;
    final kept = lines.cast<ChoosableLine>();
    // Two entries for one recipe line cannot both describe it.
    if ({for (final l in kept) l.index}.length != kept.length) return null;
    return LineChoices(
      lines: kept,
      freeAllergens: freeAllergens,
      freeDiets: freeDiets,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LineChoices &&
      _setEquals(other.freeAllergens, freeAllergens) &&
      _setEquals(other.freeDiets, freeDiets) &&
      other.lines.length == lines.length &&
      [
        for (var i = 0; i < lines.length; i++) other.lines[i] == lines[i],
      ].every((same) => same);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(lines),
    Object.hashAllUnordered(freeAllergens),
    Object.hashAllUnordered(freeDiets),
  );
}

Set<String>? _keys(dynamic value) {
  if (value is! List || value.length > kMaxChoiceKeys) return null;
  if (value.any((k) => k is! String)) return null;
  return value.cast<String>().toSet();
}

bool _setEquals(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);
