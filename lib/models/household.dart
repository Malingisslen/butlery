/// Shared household entity — the symmetric, multi-user container both parents
/// (and any other adult members) belong to equally.
///
/// Distinct from the per-user "household" [FriendCategory] (isHousehold flag),
/// which is an owner-scoped allergen-aggregation list and is NOT symmetric.
/// This entity is a top-level `households/{id}` document modelled on
/// `GroupWeeklyMenuPlan` — a structured [members] list plus denormalised
/// [memberUserIds] / [memberPermissions] projections so Firestore rules can do
/// per-user membership and permission lookups (the rules language cannot filter
/// a list of maps).
///
/// It is the shared identity that scopes [DinerProfile]s and [FamilyRating]s:
/// a diner profile created by either parent carries this household's [id], so
/// both members see and edit it.
library;

import 'package:clock/clock.dart';
import 'package:butlery/core/types/app_timestamp.dart';
import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/ingredient_meanings.dart';
import 'package:butlery/models/menu/usual_weeks_serialization.dart';
import 'package:butlery/models/nutrition/nutrition_amount_choice.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart'
    show SharedListPermission;
import 'package:uuid/uuid.dart';

export 'package:butlery/models/unified/unified_shopping_list.dart'
    show SharedListPermission;

/// The "Mitt hem" household id a person chose, or null for none
/// ([Household.pickActive]'s `homeHouseholdId`).
typedef HomeHouseholdLookup = String? Function(String userId);

/// One member of a [Household].
///
/// Permission semantics (mirrors `SharedListPermission`):
/// - `view`  — read-only
/// - `edit`  — full read/write of household-scoped data (the default for adults)
/// - `admin` — edit + manage members + delete the household
class HouseholdMember {
  final String userId;
  final SharedListPermission permission;
  final DateTime addedAt;

  const HouseholdMember({
    required this.userId,
    required this.permission,
    required this.addedAt,
  });

  /// Whether this member can write household-scoped data (editor or admin).
  bool get canEdit =>
      permission == SharedListPermission.edit ||
      permission == SharedListPermission.admin;

  /// Whether this member can manage members / delete the household.
  bool get canAdmin => permission == SharedListPermission.admin;

  HouseholdMember copyWith({SharedListPermission? permission}) {
    return HouseholdMember(
      userId: userId,
      permission: permission ?? this.permission,
      addedAt: addedAt,
    );
  }

  Map<String, dynamic> toMap() => {
    'userId': userId,
    'permission': permission.name,
    'addedAt': AppTimestamp.fromDateTime(addedAt).toFirestore(),
  };

  factory HouseholdMember.fromMap(Map<String, dynamic> data) {
    return HouseholdMember(
      userId: SerializationUtils.safeString(data, 'userId'),
      // Least-privilege fallback (matches GroupMenuParticipant): a missing or
      // unrecognised permission must NEVER silently grant write access.
      permission: SerializationUtils.safeEnumByName(
        SharedListPermission.values,
        SerializationUtils.safeString(
          data,
          'permission',
          defaultValue: SharedListPermission.view.name,
        ),
        SharedListPermission.view,
      ),
      addedAt: SerializationUtils.safeRequiredDateTime(data, 'addedAt'),
    );
  }

  // Deliberately excludes addedAt (mirrors GroupMenuParticipant): two records
  // for the same (userId, permission) are equal regardless of when added.
  // Safe because members are only ever held in a List, never a Set/map key.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HouseholdMember &&
          other.userId == userId &&
          other.permission == permission;

  @override
  int get hashCode => Object.hash(userId, permission);
}

/// How the household's menu treats someone who does not eat the same as the
/// others (BUT-2488 del 5): every dish fits everyone, or that person gets a
/// swap on their own portion where the dish can be cooked apart.
enum MealFit {
  allFit,
  personSwap;

  /// Anything not understood is the cautious one.
  static MealFit read(Object? raw) =>
      raw == personSwap.name ? personSwap : allFit;
}

/// A shared household — a top-level document scoping the family's diner
/// profiles and family ratings.
class Household {
  final String id;
  final String name;
  final List<HouseholdMember> members;
  final String createdBy;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int schemaVersion;

  /// The friend group marked as household that this household belongs to
  /// (BUT-2267), as `users/{sourceGroupOwnerId}/friend_categories/
  /// {sourceGroupId}`. Written only by Cloud Functions; null for a household
  /// no group member has joined.
  final String? sourceGroupId;
  final String? sourceGroupOwnerId;

  /// The household's own picks for nutrition values (BUT-643): ingredient
  /// storage key (`NutritionKey.storageKey`) → Livsmedelsverket food id.
  /// Read here but never written by [toFirestore]; the household repository
  /// changes one key at a time, as `firestore.rules` requires.
  final Map<String, int> nutritionFoodChoices;

  /// The household's own amounts for nutrition values: an ingredient key
  /// (every recipe) or `r_<recipeId>_<key>` (one recipe) → amount and unit.
  /// Read-only here for the same reason as [nutritionFoodChoices].
  final Map<String, NutritionAmountChoice> nutritionAmountChoices;

  /// What the household says its unknown ingredients are ([IngredientMeanings]).
  /// Read-only here for the same reason as [nutritionFoodChoices].
  final Map<String, String> ingredientMeanings;

  /// Read-only here for the same reason as [nutritionFoodChoices]; any adult
  /// member changes it.
  final MealFit mealFit;

  /// The household's shared usual weeks (BUT-2539). Read-only here for the
  /// same reason as [nutritionFoodChoices], and from [Household.fromMap] only:
  /// a copy from the device's cache may be older than what a save must name.
  final SavedUsualWeeks usualWeeks;

  /// When `startHouseholdWeek` moved the group's coming weeks into the
  /// household's week (BUT-2561), or null before it has. Written only by that
  /// callable; read here, never written by [toFirestore].
  final DateTime? householdWeekStartedAt;

  /// The adults who share their recipe collection with this household
  /// (BUT-2561 del 3b). Written only by `setHouseholdRecipeShare`; read here,
  /// never written by [toFirestore] (`firestore.rules` refuses the field).
  final List<String> recipeSharerIds;

  const Household({
    required this.id,
    required this.name,
    required this.members,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    this.schemaVersion = 1,
    this.sourceGroupId,
    this.sourceGroupOwnerId,
    this.nutritionFoodChoices = const {},
    this.nutritionAmountChoices = const {},
    this.ingredientMeanings = const {},
    this.mealFit = MealFit.allFit,
    this.usualWeeks = SavedUsualWeeks.none,
    this.householdWeekStartedAt,
    this.recipeSharerIds = const [],
  });

  /// Linked to a group by its owner. Only a household the group's owner
  /// created counts: `createdBy` cannot be changed by a client, so a household
  /// someone else made cannot borrow a stranger's group by naming it.
  bool get isLinkedToGroup =>
      sourceGroupId != null && sourceGroupOwnerId == createdBy;

  /// The household [userId]'s menu, settings and family views use when they
  /// belong to several. Every reader picks through here, so they all agree.
  ///
  /// The household named by [homeHouseholdId] ("Mitt hem") wins while the
  /// user is a member of it. Otherwise, in order: a household linked to the
  /// user's own household-marked group; then one linked to a group they
  /// joined; then an unlinked one. Ties go to the oldest, then the lowest id,
  /// so the answer does not depend on the order a query returned them in.
  /// `pickActiveHousehold` in functions/src/family/active-household.ts picks
  /// the same way.
  static Household? pickActive(
    Iterable<Household> households,
    String userId, {
    String? homeHouseholdId,
  }) {
    if (homeHouseholdId != null) {
      for (final h in households) {
        if (h.id == homeHouseholdId && h.isMember(userId)) return h;
      }
    }
    int rank(Household h) {
      if (h.isLinkedToGroup && h.createdBy == userId) return 0;
      if (h.isLinkedToGroup) return 1;
      return 2;
    }

    Household? best;
    for (final h in households) {
      if (!h.isMember(userId)) continue;
      if (best == null) {
        best = h;
        continue;
      }
      final byRank = rank(h).compareTo(rank(best));
      final byAge = h.createdAt.compareTo(best.createdAt);
      if (byRank < 0 ||
          (byRank == 0 &&
              (byAge < 0 || (byAge == 0 && h.id.compareTo(best.id) < 0)))) {
        best = h;
      }
    }
    return best;
  }

  /// Whether this household's week can apply to [userId]: a member, two or
  /// more members, linked to a group and its week started.
  /// Its server twin is `householdWeekCanApply` in
  /// functions/src/family/household-week-handover.ts.
  bool weekCanApplyFor(String userId) =>
      memberUserIds.contains(userId) &&
      memberUserIds.length >= 2 &&
      isLinkedToGroup &&
      householdWeekStartedAt != null;

  /// Default Swedish household name.
  static const String defaultName = 'Vårt hushåll';

  /// Creates a new household with [creatorId] as the first admin member.
  factory Household.create({
    required String creatorId,
    String? name,
    List<HouseholdMember>? initialMembers,
  }) {
    final now = clock.now();
    assert(
      initialMembers == null ||
          initialMembers.any((m) => m.userId == creatorId),
      'createdBy must be among initialMembers',
    );
    final members =
        initialMembers ??
        [
          HouseholdMember(
            userId: creatorId,
            permission: SharedListPermission.admin,
            addedAt: now,
          ),
        ];
    return Household(
      id: const Uuid().v4(),
      name: name ?? defaultName,
      members: members,
      createdBy: creatorId,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// Member lookup — null if [userId] is not a member.
  HouseholdMember? memberFor(String userId) {
    for (final m in members) {
      if (m.userId == userId) return m;
    }
    return null;
  }

  /// Whether [userId] has at least read access (i.e. is a member).
  bool isMember(String userId) => memberFor(userId) != null;

  /// Whether [userId] can write household-scoped data (editor or admin).
  bool canEdit(String userId) => memberFor(userId)?.canEdit ?? false;

  /// Whether [userId] can manage members / delete the household.
  bool canAdmin(String userId) => memberFor(userId)?.canAdmin ?? false;

  /// IDs-only mirror of [members] for Firestore `arrayContains` queries
  /// ("which household am I in?").
  List<String> get memberUserIds =>
      members.map((m) => m.userId).toList(growable: false);

  /// `{userId: permissionName}` map so Firestore rules can do per-user
  /// permission lookup via map-key access.
  Map<String, String> get memberPermissions => {
    for (final m in members) m.userId: m.permission.name,
  };

  /// Returns a copy with [userId] added as an [permission] member (no-op on
  /// the structured list if already present — caller should check first for
  /// permission upgrades).
  Household addMember(
    String userId, {
    SharedListPermission permission = SharedListPermission.edit,
  }) {
    if (isMember(userId)) return this;
    return copyWith(
      members: [
        ...members,
        HouseholdMember(
          userId: userId,
          permission: permission,
          addedAt: clock.now(),
        ),
      ],
      updatedAt: clock.now(),
    );
  }

  /// Returns a copy with [userId] removed from the member list.
  Household removeMember(String userId) {
    if (!isMember(userId)) return this;
    return copyWith(
      members: members.where((m) => m.userId != userId).toList(),
      updatedAt: clock.now(),
    );
  }

  /// [updatedAt] defaults to the existing value — pass an explicit
  /// `clock.now()` (as the mutation helpers do) to bump it.
  Household copyWith({
    String? name,
    List<HouseholdMember>? members,
    DateTime? updatedAt,
  }) {
    return Household(
      id: id,
      name: name ?? this.name,
      members: members ?? this.members,
      createdBy: createdBy,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      schemaVersion: schemaVersion,
      sourceGroupId: sourceGroupId,
      sourceGroupOwnerId: sourceGroupOwnerId,
      nutritionFoodChoices: nutritionFoodChoices,
      nutritionAmountChoices: nutritionAmountChoices,
      ingredientMeanings: ingredientMeanings,
      mealFit: mealFit,
      usualWeeks: usualWeeks,
      householdWeekStartedAt: householdWeekStartedAt,
      recipeSharerIds: recipeSharerIds,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'name': name,
    'members': members.map((m) => m.toMap()).toList(),
    // Denormalised projections for Firestore rules + membership queries.
    'memberUserIds': memberUserIds,
    'memberPermissions': memberPermissions,
    'createdBy': createdBy,
    'createdAt': AppTimestamp.fromDateTime(createdAt).toFirestore(),
    'updatedAt': AppTimestamp.fromDateTime(updatedAt).toFirestore(),
    'schemaVersion': schemaVersion,
    'sourceGroupId': ?sourceGroupId,
    'sourceGroupOwnerId': ?sourceGroupOwnerId,
  };

  factory Household.fromMap(String id, Map<String, dynamic> data) {
    return Household(
      id: id,
      name: SerializationUtils.safeString(
        data,
        'name',
        defaultValue: defaultName,
      ),
      members: SerializationUtils.safeObjectList<HouseholdMember>(
        data,
        'members',
        HouseholdMember.fromMap,
      ),
      createdBy: SerializationUtils.safeString(data, 'createdBy'),
      createdAt: SerializationUtils.safeRequiredDateTime(data, 'createdAt'),
      updatedAt: SerializationUtils.safeRequiredDateTime(data, 'updatedAt'),
      schemaVersion: SerializationUtils.safeInt(
        data,
        'schemaVersion',
        defaultValue: 1,
      ),
      sourceGroupId: SerializationUtils.safeNullableString(
        data,
        'sourceGroupId',
      ),
      sourceGroupOwnerId: SerializationUtils.safeNullableString(
        data,
        'sourceGroupOwnerId',
      ),
      nutritionFoodChoices: _readChoices(data['nutritionFoodChoices']),
      nutritionAmountChoices: _readAmounts(data['nutritionAmountChoices']),
      ingredientMeanings: IngredientMeanings.read(data['ingredientMeanings']),
      mealFit: MealFit.read(data['mealFit']),
      usualWeeks: SavedUsualWeeks.of(data),
      householdWeekStartedAt: SerializationUtils.safeDateTime(
        data,
        'householdWeekStartedAt',
      ),
      recipeSharerIds: SerializationUtils.safeStringList(
        data,
        'recipeSharerIds',
      ),
    );
  }

  // A value that is not a whole number is dropped rather than failing the
  // whole household read.
  static Map<String, int> _readChoices(Object? raw) {
    if (raw is! Map) return const {};
    return {
      for (final e in raw.entries)
        if (e.key is String &&
            e.value is num &&
            e.value == (e.value as num).toInt())
          e.key as String: (e.value as num).toInt(),
    };
  }

  // An entry the rules would not have accepted is dropped rather than failing
  // the whole household read.
  static Map<String, NutritionAmountChoice> _readAmounts(Object? raw) {
    if (raw is! Map) return const {};
    return {
      for (final e in raw.entries)
        if (e.key case final String key
            when NutritionAmountChoice.keyShape.hasMatch(key))
          key: ?NutritionAmountChoice.fromMap(e.value),
    };
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'members': members.map((m) => m.toMap()).toList(),
    'createdBy': createdBy,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'schemaVersion': schemaVersion,
    'sourceGroupId': ?sourceGroupId,
    'sourceGroupOwnerId': ?sourceGroupOwnerId,
    if (nutritionFoodChoices.isNotEmpty)
      'nutritionFoodChoices': nutritionFoodChoices,
    if (nutritionAmountChoices.isNotEmpty)
      'nutritionAmountChoices': {
        for (final e in nutritionAmountChoices.entries) e.key: e.value.toMap(),
      },
    if (ingredientMeanings.isNotEmpty) 'ingredientMeanings': ingredientMeanings,
    if (mealFit != MealFit.allFit) 'mealFit': mealFit.name,
  };

  factory Household.fromJson(Map<String, dynamic> json) {
    return Household(
      id: SerializationUtils.safeString(json, 'id'),
      name: SerializationUtils.safeString(
        json,
        'name',
        defaultValue: defaultName,
      ),
      members: SerializationUtils.safeObjectList<HouseholdMember>(
        json,
        'members',
        HouseholdMember.fromMap,
      ),
      createdBy: SerializationUtils.safeString(json, 'createdBy'),
      createdAt:
          SerializationUtils.safeDateTime(json, 'createdAt') ?? clock.now(),
      updatedAt:
          SerializationUtils.safeDateTime(json, 'updatedAt') ?? clock.now(),
      schemaVersion: SerializationUtils.safeInt(
        json,
        'schemaVersion',
        defaultValue: 1,
      ),
      sourceGroupId: SerializationUtils.safeNullableString(
        json,
        'sourceGroupId',
      ),
      sourceGroupOwnerId: SerializationUtils.safeNullableString(
        json,
        'sourceGroupOwnerId',
      ),
      nutritionFoodChoices: _readChoices(json['nutritionFoodChoices']),
      nutritionAmountChoices: _readAmounts(json['nutritionAmountChoices']),
      ingredientMeanings: IngredientMeanings.read(json['ingredientMeanings']),
      mealFit: MealFit.read(json['mealFit']),
    );
  }

  @override
  String toString() =>
      'Household(id: $id, name: $name, members: ${members.length})';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Household && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
