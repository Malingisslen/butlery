// lib/viewmodels/menu/meal_eater_allergen_reader.dart

import 'package:flutter/foundation.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/family/active_household.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/viewmodels/menu/meal_eater_allergens.dart';

/// The dish a meal points at, from the menu's in-memory recipes (pass
/// `vm.resolveForNavigation`). Null when there is no id or the recipe is not
/// loaded, and then [MealEaterAllergens.check] judges no one clear.
Recipe? mealRecipe(String? recipeId, Recipe? Function(String id) resolve) {
  return recipeId == null ? null : resolve(recipeId);
}

/// What "Vilka äter?" may say about each person on the roster's allergies.
///
/// Named per person, never guessed: a child (diner profile) from the roster,
/// the signed-in user from their own settings, another adult only from a
/// share whose consent wording lets the household see which allergy is
/// theirs. Everyone else is [EaterAllergenSource.unknown]. Read-only; one
/// instance reads the household at most once, so build one per sheet opening.
class MealEaterAllergenReader {
  MealEaterAllergenReader({
    required HouseholdLinks links,
    required UserProfile? Function() ownProfile,
  }) : this._(links, ownProfile, namedShareConsentVersions);

  @visibleForTesting
  MealEaterAllergenReader.withShareConsentVersions({
    required HouseholdLinks links,
    required UserProfile? Function() ownProfile,
    required Set<String> shareConsentVersions,
  }) : this._(links, ownProfile, shareConsentVersions);

  MealEaterAllergenReader._(
    this._links,
    this._ownProfile,
    this._shareConsentVersions,
  );

  /// The share consent wordings under which another adult's allergies may be
  /// shown under their name. Empty: `v1` and `v2` both tell the member
  /// "Ingen ser vilken allergi som är vems", and the DPIA for household
  /// sharing records a combined-list display only. A wording that says
  /// otherwise goes in here; until then no share is read for this view.
  static const Set<String> namedShareConsentVersions = {};

  static const String _logTag = 'MealEaterAllergenReader';

  final HouseholdLinks _links;
  final UserProfile? Function() _ownProfile;
  final Set<String> _shareConsentVersions;

  Future<Map<String, HouseholdAllergenShare>?>? _shares;

  /// One source per member of [roster], in roster order.
  Future<List<EaterAllergenSource>> sourcesFor(
    List<HouseholdRosterMember> roster,
  ) async {
    final uid = _links.currentUserId();
    final needsShares =
        _shareConsentVersions.isNotEmpty &&
        uid != null &&
        roster.any((m) => m.isUser && m.memberId != uid);
    final shares = needsShares ? await (_shares ??= _readShares()) : null;
    return [
      for (final member in roster)
        if (!member.isUser)
          EaterAllergenSource.known(
            member.memberId,
            member.allergenPreferences,
          )
        else if (uid != null && member.memberId == uid)
          _ownSource(uid)
        else if (shares?[member.memberId] case final share?)
          EaterAllergenSource.known(member.memberId, share.toPreferences())
        else
          EaterAllergenSource.unknown(member.memberId),
    ];
  }

  /// Never from a share: the user's own settings are the truth, and only a
  /// profile whose settings were read can say they declared none.
  EaterAllergenSource _ownSource(String uid) {
    final profile = _ownProfile();
    if (profile == null || profile.uid != uid || !profile.settingsMerged) {
      return EaterAllergenSource.unknown(uid);
    }
    return EaterAllergenSource.known(uid, profile.allergenPreferences);
  }

  /// Shares by member, under a consent wording that names them. Null when
  /// the read failed or could not run.
  Future<Map<String, HouseholdAllergenShare>?> _readShares() async {
    final active = await ActiveHousehold.resolve(_logTag, _links);
    final household = active.household;
    final repository = _links.allergenShares();
    if (household == null || repository == null) return null;
    try {
      final shares = await repository.getByHousehold(household.id);
      return {
        for (final share in shares)
          if (share.isValidConsent &&
              _shareConsentVersions.contains(share.consentVersion))
            share.userId: share,
      };
    } catch (e) {
      AppLogger.warning(
        'Could not read shared allergen lists (${e.runtimeType})',
        _logTag,
      );
      return null;
    }
  }
}
