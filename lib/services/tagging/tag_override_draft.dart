import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/tagging/missing_part_guard.dart';

/// What the person picks for one allergen or diet in "Hantera taggar".
enum StatusChoice {
  /// "Appen avgör": no correction.
  app,

  /// The recipe contains the allergen, or does not suit the diet.
  contains,

  /// The recipe does not contain the allergen, or suits the diet.
  free;

  TriState? get override => switch (this) {
    app => null,
    contains => TriState.contains,
    free => TriState.free,
  };

  static StatusChoice? _of(TriState override) => switch (override) {
    TriState.contains => contains,
    TriState.free => free,
    TriState.unknown => null,
  };
}

/// The changes being made to one recipe's tags, allergens and diets before
/// they are saved: what each choice would show, what has to be confirmed, and
/// the corrections to store (BUT-2483).
class TagOverrideDraft {
  TagOverrideDraft(
    this.recipe, {
    required Set<String> trackedAllergens,
    required Set<String> trackedDiets,
  }) : _before = recipe.tagOverrides ?? const TagOverrides(),
       added = {...?recipe.tagOverrides?.addedTags},
       removed = {...?recipe.tagOverrides?.removedTags} {
    allergens = {
      for (final MapEntry(:key, :value)
          in recipe.tagResult?.allergenStatus.entries ??
              const <MapEntry<String, TriState>>[])
        if (value == TriState.contains) key,
      ..._before.allergenOverrides.keys,
      ...trackedAllergens,
    }.toList()..sort();
    diets = {
      for (final diet in {...trackedDiets, ..._before.dietaryOverrides.keys})
        if (!DietaryConfig.hiddenFromUsers.contains(diet)) diet,
    }.toList();
  }

  final Recipe recipe;
  final TagOverrides _before;

  final Set<String> added;
  final Set<String> removed;

  /// The allergens worth a choice: what the app found, what is corrected and
  /// what the person tracks. Fixed at open, so a row stays when its correction
  /// is taken away.
  late final List<String> allergens;

  /// The diets the person tracks or has corrected.
  late final List<String> diets;

  final Map<String, StatusChoice> _allergenChoices = {};
  final Map<String, StatusChoice> _dietChoices = {};

  Map<String, StatusChoice> _choices(ChoiceKeyKind kind) => switch (kind) {
    ChoiceKeyKind.allergen => _allergenChoices,
    ChoiceKeyKind.diet => _dietChoices,
  };

  AllergenVerdict _verdict(ChoiceKeyKind kind, String key) => switch (kind) {
    ChoiceKeyKind.allergen => AllergenVerdict.forAllergen(recipe, key),
    ChoiceKeyKind.diet => AllergenVerdict.forDietary(recipe, key),
  };

  TriState? _stored(ChoiceKeyKind kind, String key) => switch (kind) {
    ChoiceKeyKind.allergen => _before.allergenOverrides[key],
    ChoiceKeyKind.diet => _before.dietaryOverrides[key],
  };

  /// The choice shown as made, or null when a correction came with the recipe
  /// and does not count: then nothing here has been chosen yet.
  StatusChoice? choice(ChoiceKeyKind kind, String key) {
    if (_choices(kind)[key] case final picked?) return picked;
    final stored = _stored(kind, key);
    if (stored == null) return StatusChoice.app;
    return _verdict(kind, key).overridden ? StatusChoice._of(stored) : null;
  }

  /// Picking what already is stored is a change when the stored one is someone
  /// else's: it makes the correction the person's own (BUT-2607).
  void choose(ChoiceKeyKind kind, String key, StatusChoice picked) {
    if (picked == choice(kind, key)) return;
    _choices(kind)[key] = picked;
  }

  /// What the recipe page would show with the choices as they are.
  TriState status(ChoiceKeyKind kind, String key) {
    final verdict = _verdict(kind, key);
    final picked = _choices(kind)[key];
    if (picked == null) return verdict.effective;
    final own = picked.override;
    return own == null ? verdict.trusted : MissingPartGuard.capOwn(recipe, own);
  }

  /// What the app says by itself.
  TriState app(ChoiceKeyKind kind, String key) => _verdict(kind, key).trusted;

  /// Whether the status is the person's own choice, made now or before.
  bool isOwn(ChoiceKeyKind kind, String key) {
    if (_choices(kind)[key] case final picked?) {
      return picked != StatusChoice.app;
    }
    return _stored(kind, key) != null &&
        switch (kind) {
          ChoiceKeyKind.allergen => CorrectionTrust.madeByViewer(recipe, key),
          ChoiceKeyKind.diet => true,
        };
  }

  /// What someone else has answered and the person has not taken over.
  TriState? othersAnswer(String allergen) =>
      _allergenChoices.containsKey(allergen) ||
          isOwn(ChoiceKeyKind.allergen, allergen)
      ? null
      : _before.allergenOverrides[allergen];

  Iterable<MapEntry<String, StatusChoice>> _changed(ChoiceKeyKind kind) =>
      _choices(kind).entries.where((e) {
        final stored = _stored(kind, e.key);
        return e.value.override != stored ||
            stored != null &&
                kind == ChoiceKeyKind.allergen &&
                !CorrectionTrust.madeByViewer(recipe, e.key);
      });

  /// The allergen corrections made here, for the correction log. A diet
  /// correction is never logged.
  Map<String, TriState> get allergenCorrections => {
    for (final e in _changed(ChoiceKeyKind.allergen)) e.key: ?e.value.override,
  };

  /// The allergens this would stop warning of: each has to be confirmed.
  List<String> get removedWarnings => [
    for (final MapEntry(:key, value: picked) in _changed(
      ChoiceKeyKind.allergen,
    ))
      if (status(ChoiceKeyKind.allergen, key) != TriState.contains &&
          (_verdict(ChoiceKeyKind.allergen, key).effective ==
                  TriState.contains ||
              picked != StatusChoice.app &&
                  _verdict(ChoiceKeyKind.allergen, key).auto ==
                      TriState.contains))
        key,
  ]..sort();

  /// The allergens this would call "Innehåller inte" though the page says
  /// "Ej kontrollerat": each has to be confirmed, and none was found.
  List<String> get uncheckedCleared => [
    for (final MapEntry(:key, value: picked) in _changed(
      ChoiceKeyKind.allergen,
    ))
      if (picked == StatusChoice.free &&
          _verdict(ChoiceKeyKind.allergen, key).effective == TriState.unknown &&
          !removedWarnings.contains(key))
        key,
  ]..sort();

  /// The diets this would call suitable though the app does not: each has to
  /// be confirmed on its own.
  List<String> get unprovenDiets => [
    for (final MapEntry(:key, value: picked) in _changed(ChoiceKeyKind.diet))
      if (picked == StatusChoice.free &&
          app(ChoiceKeyKind.diet, key) != TriState.free)
        key,
  ];

  /// The corrections to store. A key nobody touched keeps what it had, whether
  /// or not it has a row.
  TagOverrides toOverrides(DateTime now) {
    final changedAllergens = {
      for (final e in _changed(ChoiceKeyKind.allergen)) e.key,
    };
    final allergenOverrides = _merged(ChoiceKeyKind.allergen);
    return TagOverrides(
      addedTags: {...added},
      removedTags: {...removed},
      allergenOverrides: allergenOverrides,
      // Only a choice changed here becomes the person's own; one that came
      // with a copy keeps waiting for their yes (BUT-2607).
      allergenEditedAt: {
        for (final key in allergenOverrides.keys)
          key: ?(changedAllergens.contains(key)
              ? now
              : _before.allergenEditedAt[key]),
      },
      dietaryOverrides: _merged(ChoiceKeyKind.diet),
      lastEditedAt: now,
    );
  }

  Map<String, TriState> _merged(ChoiceKeyKind kind) {
    final merged = {
      ...switch (kind) {
        ChoiceKeyKind.allergen => _before.allergenOverrides,
        ChoiceKeyKind.diet => _before.dietaryOverrides,
      },
    };
    for (final MapEntry(:key, value: picked) in _choices(kind).entries) {
      if (picked.override case final override?) {
        merged[key] = override;
      } else {
        merged.remove(key);
      }
    }
    return merged;
  }

  /// The tags on the recipe with the changes made so far.
  List<String> get tags => {
    ...?recipe.tagResult?.tags,
    ...added,
  }.difference(removed).toList()..sort();

  void removeTag(String tag) {
    if (!added.remove(tag)) {
      removed.add(tag);
    } else if (recipe.tagResult?.tags.contains(tag) ?? false) {
      // The app gives the same tag, so taking the own one away is not enough.
      removed.add(tag);
    }
  }

  void restoreTag(String tag) => removed.remove(tag);

  /// False when the recipe has the tag already.
  bool addTag(String tag) {
    if (tags.contains(tag)) return false;
    final wasRemoved = removed.remove(tag);
    final isAuto = recipe.tagResult?.tags.contains(tag) ?? false;
    if (!(wasRemoved && isAuto)) added.add(tag);
    return true;
  }
}
