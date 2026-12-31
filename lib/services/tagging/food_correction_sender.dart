import 'package:cloud_functions/cloud_functions.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/services/tagging/household_meaning_key.dart';
import 'package:butlery/services/tagging/sent_food_corrections_store.dart';

/// Sends what someone corrects about a food, without who they are, so the
/// ingredient list can be put right for everyone (BUT-2483, N-61, N-62, N-64).
///
/// Only the food's name and the correction leave the device: never the recipe,
/// the raw line, or that the person avoids anything. The balancing test is
/// `docs/legal/food-corrections-lia.md`.
///
/// Never throws and says nothing on screen: the person's own correction is
/// already saved when this runs. With no connection it is dropped, not queued
/// (N-66). The server checks the setting, the age and the guest account again.
class FoodCorrectionSender extends BaseService {
  FoodCorrectionSender({
    required FirebaseFunctions Function() functions,
    required UserProfile? Function() profile,
    required bool Function() isEnabled,
    required bool Function() isGuest,
    required bool Function() isOnline,
    required Future<TagResult?> Function(Recipe recipe) judge,
    SentFoodCorrectionsStore sent = const SentFoodCorrectionsStore(),
  }) : _functions = functions,
       _profile = profile,
       _isEnabled = isEnabled,
       _isGuest = isGuest,
       _isOnline = isOnline,
       _judge = judge,
       _sent = sent;

  static const String callableName = 'submitFoodCorrection';

  /// Never sent: a correction of these can say something about the sender's
  /// religion, and AIP is hidden from users.
  static const Set<String> dietsKeptPrivate = {
    'halalanpassad',
    'kosheranpassad',
    ...DietaryConfig.hiddenFromUsers,
  };

  static List<String> get allergensSent => AllergenConfig.allKeys;

  static List<String> get dietsSent => [
    for (final key in DietaryConfig.allKeys)
      if (!dietsKeptPrivate.contains(key)) key,
  ];

  /// Above this a recipe is not read line by line to find the food.
  static const int _maxLines = 60;

  final FirebaseFunctions Function() _functions;
  final UserProfile? Function() _profile;
  final bool Function() _isEnabled;
  final bool Function() _isGuest;
  final bool Function() _isOnline;
  final Future<TagResult?> Function(Recipe recipe) _judge;
  final SentFoodCorrectionsStore _sent;

  @override
  String get serviceName => 'FoodCorrectionSender';

  /// [name] is the registry's [ingredientId].
  Future<void> ingredientSaid(String name, String ingredientId) => _quietly(
    () => _send({'name': name, 'kind': 'ingredient', 'target': ingredientId}),
  );

  /// The food called [name] is counted as [foodId] in the nutrition table.
  /// [name] can be the whole row when no food was found in it, so it goes
  /// through the same reading as the others.
  Future<void> foodPicked(String name, int foodId) => _quietly(() async {
    final food = HouseholdMeaningKey.nameIn(name);
    if (food == null) return;
    await _send({'name': food, 'kind': 'food', 'target': '$foodId'});
  });

  /// The allergens and diets [after] corrects that [before] did not, each sent
  /// only when one single line of [recipe] explains what the app had said.
  Future<void> tagsCorrected(
    Recipe recipe, {
    required TagOverrides before,
    required TagOverrides after,
  }) => _quietly(() async {
    final account = _sender;
    if (account == null) return;
    final result = recipe.tagResult;
    if (result == null) return;
    final changed =
        [
              for (final MapEntry(:key, :value)
                  in after.allergenOverrides.entries)
                if (before.allergenOverrides[key] != value &&
                    allergensSent.contains(key))
                  (
                    kind: 'allergen',
                    key: key,
                    from: result.getAllergenStatus(key),
                    to: value,
                  ),
              for (final MapEntry(:key, :value)
                  in after.dietaryOverrides.entries)
                if (before.dietaryOverrides[key] != value &&
                    dietsSent.contains(key))
                  (
                    kind: 'diet',
                    key: key,
                    from: result.getDietaryStatus(key),
                    to: value,
                  ),
            ]
            .where((c) => c.from != c.to)
            // A missing part, not a line, is what leaves such a dish unknown.
            .where((c) => c.from != TriState.unknown || !recipe.hasMissingParts)
            .toList();
    if (changed.isEmpty) return;

    final lines = await _linesJudged(recipe);
    if (lines == null) return;
    for (final c in changed) {
      final behind = [
        for (final (:line, :result) in lines)
          if ((c.kind == 'allergen'
                  ? result.getAllergenStatus(c.key)
                  : result.getDietaryStatus(c.key)) ==
              c.from)
            line,
      ];
      if (behind.length != 1) continue;
      final name = HouseholdMeaningKey.nameIn(behind.single);
      if (name == null) continue;
      // Another account can have signed in while the lines were read.
      if (_sender != account) return;
      await _send({
        'name': name,
        'kind': c.kind,
        'target': c.key,
        'direction': '${c.from.name}->${c.to.name}',
      });
    }
  });

  /// Every line read on its own by the tagger; null when one could not be, as
  /// that line might have been the one behind the verdict.
  Future<List<({String line, TagResult result})>?> _linesJudged(
    Recipe recipe,
  ) async {
    final lines = recipe.core.ingredients;
    if (lines.isEmpty || lines.length > _maxLines) return null;
    final judged = <({String line, TagResult result})>[];
    for (final line in lines) {
      final result = await _judge(
        recipe.copyWith(ingredients: [line]),
      );
      if (result == null) return null;
      judged.add((line: line, result: result));
    }
    return judged;
  }

  /// The account corrections may be sent for right now, null when none.
  String? get _sender {
    if (!_isEnabled()) return null;
    final profile = _profile();
    if (profile == null ||
        // Until the settings are read, "on" is only the default.
        !profile.settingsMerged ||
        !profile.shareFoodCorrections ||
        profile.isMinor ||
        !profile.isAccountAdult ||
        _isGuest() ||
        !_isOnline()) {
      return null;
    }
    return profile.uid;
  }

  Future<void> _send(Map<String, String> correction) async {
    final account = _sender;
    if (account == null) return;
    // The server counts "Mjöl" and "mjöl" as one.
    final counted = {...correction, 'name': correction['name']!.toLowerCase()};
    if (await _sent.contains(account, counted)) return;
    // The setting can have been turned off while the line was looked up.
    if (_sender != account) return;
    final answer = await _functions()
        .httpsCallable(callableName)
        .call<Map<dynamic, dynamic>>(correction);
    if (answer.data['counted'] == true) await _sent.add(account, counted);
  }

  Future<void> _quietly(Future<void> Function() work) async {
    try {
      await work();
    } catch (e) {
      // The type only: the message can hold what was sent.
      AppLogger.info('Food correction not sent (${e.runtimeType})');
    }
  }
}
