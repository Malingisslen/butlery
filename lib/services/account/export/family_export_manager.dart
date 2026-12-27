// lib/services/account/export/family_export_manager.dart

import 'package:butlery/core/utils/logger.dart' as app_logger;
import 'package:butlery/models/household.dart';
import 'package:butlery/models/menu/usual_weeks_serialization.dart';
import 'package:butlery/repositories/firebase/firebase_data_export_repository.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/family_rating_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/account/export/export_pagination_helper.dart'
    show
        CappedExport,
        ExportPaginationHelper,
        normalizeTimestampPaths,
        projectExportFields,
        sanitizeForJson;

/// Exports the household family-rating data for GDPR Article 15/20 (BUT family
/// Phase 5 item 14): the non-account diner profiles the user manages, plus the
/// family verdicts that concern the user.
///
/// Scoping note: a household's creator gets all of its diner profiles, and a
/// member who joined gets the ones they entered. Family ratings are scoped to
/// THIS user — verdicts that are theirs (`memberId`) or that they physically
/// entered (`enteredByUid`). A sole remaining member gets every profile and
/// every rating instead, because account deletion removes all of them
/// (BUT-2414, Malin 2026-10-20).
///
/// DPIA note: this export legitimately carries a child's special-category
/// (Art. 9 allergen) data and the guardian-consent record (incl. guardian UID)
/// into a co-controlling adult's self-service export. That third-party-special-
/// category disclosure is a documented condition the family-rating DPIA must
/// cover — not a new consent flow (it only exposes already-consented stored
/// data).
class FamilyExportManager {
  // Read at each call, never kept: these three are user-scoped and replaced at
  // sign-in, while this manager lives in the app-scoped DataExportService.
  final HouseholdRepository Function() _householdsLink;
  final DinerProfileRepository Function() _dinersLink;
  final FamilyRatingRepository Function() _familyRatingsLink;
  final FirebaseDataExportRepository _exports;

  static const String _logTag = 'FamilyExportManager';

  FamilyExportManager({
    required HouseholdRepository Function() households,
    required DinerProfileRepository Function() dinerProfiles,
    required FamilyRatingRepository Function() familyRatings,
    required FirebaseDataExportRepository dataExportRepository,
  }) : _householdsLink = households,
       _dinersLink = dinerProfiles,
       _familyRatingsLink = familyRatings,
       _exports = dataExportRepository;

  HouseholdRepository get _households => _householdsLink();
  DinerProfileRepository get _diners => _dinersLink();
  FamilyRatingRepository get _familyRatings => _familyRatingsLink();

  /// The fields of a share this section carries. An allowlist, so a field
  /// nobody has decided about is withheld rather than exported. `userId` is
  /// left out: it is the requester's own uid and the query's filter.
  static const householdAllergenShareFields = <String>[
    'householdId',
    'trackedAllergens',
    'trackedDietary',
    'includeUnknownInMenu',
    'noAllergies',
    'consentGranted',
    'consentVersion',
    'consentGrantedAt',
    'updatedAt',
  ];

  /// BUT-1693: the user's OWN shared allergen lists, under every household
  /// id (DPIA §9 decision 5). Other members' shares are never read here.
  Future<Map<String, dynamic>> exportHouseholdAllergenShares(
    String userId,
  ) async {
    try {
      final entries = await ExportPaginationHelper.fetchCapped(
        type: 'household_allergen_shares',
        fetch: (max) =>
            _exports.exportHouseholdAllergenShares(userId, maxDocuments: max),
      );
      return {
        'total_count': entries.items.length,
        'household_allergen_shares': entries.items
            .map(
              (entry) => {
                'share_id': entry['id'],
                'data': sanitizeForJson(
                  projectExportFields(
                    entry['data'],
                    householdAllergenShareFields,
                  ),
                ),
              },
            )
            .toList(),
        if (entries.truncated) 'truncated': true,
        'data_minimisation':
            'Only allergen lists you shared yourself are included, not those '
            'other household members shared. This section carries only the '
            'fields it recognises, so a field added later may be missing.',
      };
    } catch (e) {
      app_logger.AppLogger.error(
        '[$_logTag] Failed to export household allergen shares',
        e,
      );
      return {
        'error': 'Shared allergen lists could not be exported.',
        'error_code': 'household-allergen-shares-export-failed',
      };
    }
  }

  Future<Map<String, dynamic>> exportFamily(String userId) async {
    try {
      // READ-ONLY: never `ensureForUser` here — an Article 15 access request
      // must not create a household as a side effect. No household → empty
      // section. getForUser is caller-scoped, so passing another uid yields
      // nothing rather than leaking that user's household.
      final households = await _households.getForUser(userId);
      if (households.isEmpty) {
        return _empty(null);
      }
      // The query matched on `memberUserIds`; `pickActive` reads `members`.
      // A row where the two disagree is still data about this user, so it is
      // exported rather than dropped by the choice of which one leads.
      final byId = [...households]..sort((a, b) => a.id.compareTo(b.id));
      final active = Household.pickActive(households, userId) ?? byId.first;
      // A member who joined a group's household is in it AND their own
      // (BUT-2267). Each one holds data about them, so each one is exported:
      // the active household at the top level as before, the rest beside it.
      final others = byId.where((h) => h.id != active.id).toList();
      final top = await _householdSection(active, userId);
      final rest = [for (final h in others) await _householdSection(h, userId)];
      // A bare `error_code` (no `error`) is how the bundle's warnings learn
      // that a section is incomplete rather than missing; the failed read's
      // own keys sit inside the section.
      final partial = [top, ...rest].any(_hasFailedRead);
      return {
        ...top,
        if (rest.isNotEmpty) 'other_households': rest,
        if (partial) 'error_code': 'family-export-partial',
      };
    } catch (e) {
      // Log the full error, but return a generic stable token + error_code so
      // a raw Firestore/permission string (which can carry uids / doc paths)
      // never lands in the GDPR export artifact. error_code joins the bundle's
      // top-level warnings roll-up (BUT-864).
      app_logger.AppLogger.error('[$_logTag] Failed to export family data', e);
      return {
        'error': 'Family data could not be exported.',
        'error_code': 'family-export-failed',
      };
    }
  }

  Future<Map<String, dynamic>> _householdSection(
    Household household,
    String userId,
  ) async {
    final householdId = household.id;
    final sole = isSoleMember(household, userId);
    // The children of a household the requester JOINED are the host's family,
    // not data about the requester; only the ones they entered themselves are.
    final diners = [
      for (final d in await _diners.getByHousehold(householdId))
        if (sole || household.createdBy == userId || d.createdBy == userId) d,
    ];

    // Only the caller's own / caller-entered verdicts — never another
    // member's private rating while another member remains.
    final all = await _familyRatings.getForHousehold(householdId);
    final mine = all
        .where(
          (r) => sole || r.memberId == userId || r.enteredByUid == userId,
        )
        .toList();

    return {
      'household_id': householdId,
      'diner_profiles_count': diners.length,
      'family_ratings_count': mine.length,
      // Both sections serialise MODELS, not raw documents, and `toJson()`
      // emits `toIso8601String()` on a `DateTime` that
      // `SerializationUtils.parseDateTimeValue` built from
      // `Timestamp.toDate()` — which is LOCAL, so the string carries neither
      // `Z` nor an offset and passes through `sanitizeForJson` as a plain
      // primitive. Normalised at this boundary rather than in the models:
      // `toJson()` is also the local-cache and Firestore write format, so
      // changing it there would be a migration.
      'diner_profiles': [
        for (final d in diners)
          _utcStamps(d.toJson(), const [
            'createdAt',
            'updatedAt',
            'guardianConsent.at',
          ]),
      ],
      'family_ratings': [
        for (final r in mine)
          _utcStamps(r.toJson(), const ['createdAt', 'lastUpdatedAt']),
      ],
      // BUT-643: the household's food picks for nutrition values. They carry
      // no author, so every member gets the whole map.
      'nutrition_food_choices': household.nutritionFoodChoices,
      'nutrition_amount_choices': {
        for (final e in household.nutritionAmountChoices.entries)
          e.key: e.value.toMap(),
      },
      // BUT-2483: what the household says its unknown ingredients are, the
      // whole map for the same reason.
      'ingredient_meanings': household.ingredientMeanings,
      // BUT-2488: whether one person may get a swap on their portion.
      'meal_fit': household.mealFit.name,
      // BUT-2539: the usual weeks the household shares, whole. They carry no
      // author; the ids of those who are away stay, as in the weeks below.
      if (household.usualWeeks.usual case final usual?) ...{
        'usual_weeks_note':
            'away and people are the ids of those in the household who are '
            'away in a usual week, others than the requester included.',
        'usual_weeks': usualWeeksToFirestore(
          usual,
          epoch: household.usualWeeks.epoch,
        ),
      },
      // Hushållet del 1: the household's shared weeks, every one. Other
      // members' names on dishes, who eats and who is away stay, as the
      // household sees them in the app; `contributorUserIds` is withheld as
      // on the group's weeks (BUT-1971, ADR-0021). Del 2: who last changed a
      // dish or the week stays too, as stored (Malin "Ja, som i appen").
      // Del 3a: a dish's `recipeOwnerId` is left out, as everywhere the
      // export would show where a uid sits on a shared document (BUT-2414).
      'weeks_note': weeksNote,
      'weeks': [
        for (final w in await _households.exportWeeks(householdId))
          {
            'week_key': w.weekKey,
            ..._utcStamps(
              _withoutRecipeOwners(
                Map.of(w.data)..remove('contributorUserIds'),
              ),
              const [
                'weekStartDate',
                'createdAt',
                'updatedAt',
                'lastChangedAt',
              ],
            ),
          },
      ],
      // Hushållet del 4: the household's list, pantry and meal boxes. Other
      // members' names and uids on the rows stay, as the household sees them
      // in the app (BUT-2561).
      'household_list_note': householdListNote,
      ...await _sharedRows(
        'household_list_items',
        (max) => _households.exportListItems(householdId, maxDocuments: max),
      ),
      ...await _sharedRows(
        'household_pantry',
        (max) => _households.exportPantry(householdId, maxDocuments: max),
      ),
      ...await _sharedRows(
        'household_meal_boxes',
        (max) => _households.exportMealBoxes(householdId, maxDocuments: max),
      ),
      ...await _dishWishes(householdId),
      ...await _ownAway(householdId),
    };
  }

  /// Hushållet del 5b: the requester's own trip in the household, `from` and
  /// `to` only. Other members' trips are their data, not the requester's,
  /// and are never read here.
  Future<Map<String, dynamic>> _ownAway(String householdId) async {
    const type = 'household_away';
    final Map<String, dynamic>? trip;
    try {
      trip = await _households.exportOwnAway(householdId);
    } catch (e) {
      app_logger.AppLogger.error('[$_logTag] Failed to export $type', e);
      return {
        '${type}_error': 'This part could not be exported.',
        '${type}_error_code': 'household-away-export-failed',
      };
    }
    return {
      type: [
        if (trip != null)
          sanitizeForJson({'from': trip['from'], 'to': trip['to']})
              as Map<String, dynamic>,
      ],
    };
  }

  /// Hushållet del 6: the household's dish wishes, through an allowlist.
  /// Left out: the document id, which carries the recipe owner's uid,
  /// `recipeOwnerId`, as on the weeks' dishes (BUT-2414), and
  /// `contributorUserIds`, as on the weeks.
  Future<Map<String, dynamic>> _dishWishes(String householdId) async {
    const type = 'dish_wishes';
    final CappedExport<({String id, Map<String, dynamic> data})> rows;
    try {
      rows = await ExportPaginationHelper.fetchCapped(
        type: type,
        fetch: (max) =>
            _households.exportDishWishes(householdId, maxDocuments: max),
      );
    } catch (e) {
      app_logger.AppLogger.error('[$_logTag] Failed to export $type', e);
      return {
        '${type}_error': 'This part could not be exported.',
        '${type}_error_code': 'dish-wishes-export-failed',
      };
    }
    return {
      type: [
        for (final r in rows.items)
          sanitizeForJson({
                'recipe_title': r.data['recipeTitle'],
                'recipe_id': r.data['recipeId'],
                'proposed_by': r.data['proposedBy'],
                'voted_in_by': r.data['votedInBy'],
                'for_profile_ids': r.data['forProfileIds'],
                'created_at': r.data['createdAt'],
              })
              as Map<String, dynamic>,
      ],
      if (rows.truncated) '${type}_truncated': true,
    };
  }

  /// One household's rows of [type], under the key [type], with
  /// `<type>_truncated` when more rows exist than the export's cap.
  Future<Map<String, dynamic>> _sharedRows(
    String type,
    Future<List<({String id, Map<String, dynamic> data})>> Function(int max)
    fetch,
  ) async {
    // A failed read reports itself under its own keys and keeps the rest of
    // the family section, rather than replacing it with one failure.
    final CappedExport<({String id, Map<String, dynamic> data})> rows;
    try {
      rows = await ExportPaginationHelper.fetchCapped(type: type, fetch: fetch);
    } catch (e) {
      app_logger.AppLogger.error('[$_logTag] Failed to export $type', e);
      return {
        '${type}_error': 'This part could not be exported.',
        '${type}_error_code': '${type.replaceAll('_', '-')}-export-failed',
      };
    }
    return {
      type: [
        for (final r in rows.items)
          {'row_id': r.id, ...sanitizeForJson(r.data) as Map<String, dynamic>},
      ],
      if (rows.truncated) '${type}_truncated': true,
    };
  }

  static bool _hasFailedRead(Map<String, dynamic> section) =>
      section.containsKey('household_list_items_error_code') ||
      section.containsKey('household_pantry_error_code') ||
      section.containsKey('household_meal_boxes_error_code') ||
      section.containsKey('dish_wishes_error_code') ||
      section.containsKey('household_away_error_code');

  static const String householdListNote =
      'household_list_items, household_pantry and household_meal_boxes are '
      'the shared list, pantry and fridge and freezer boxes of a household you '
      'are a member of now. Names and ids of other members on the rows are '
      'shown as stored. A household you have left is not included.';

  static Map<String, dynamic> _withoutRecipeOwners(Map<String, dynamic> week) {
    final entries = week['entries'];
    if (entries is! List) return week;
    return week
      ..['entries'] = [
        for (final e in entries)
          if (e is Map)
            (Map<String, dynamic>.from(e)..remove('recipeOwnerId'))
          else
            e,
      ];
  }

  /// `changedAt` and `lastChangedAt` come from the saving phone, not the
  /// server, so the bundle says so beside them (BUT-2561).
  static const String weeksNote =
      'changedAt and lastChangedAt are the clock of the phone that saved '
      'the change, not the server\'s, written here in UTC. changedBy and '
      'lastChangedBy are written by the app and are not a record of who did '
      'what.';

  /// The condition `deleteFamilyData` (`functions/src/account/cascade/
  /// family.ts`) tears a household down on when no one else remains.
  static bool isSoleMember(Household household, String userId) {
    final ids = household.memberUserIds;
    return ids.length == 1 && ids.single == userId;
  }

  Map<String, dynamic> _utcStamps(
    Map<String, dynamic> json,
    List<String> paths,
  ) {
    final row = sanitizeForJson(json) as Map<String, dynamic>;
    normalizeTimestampPaths(row, paths);
    return row;
  }

  Map<String, dynamic> _empty(String? householdId) => {
    'household_id': householdId,
    'diner_profiles_count': 0,
    'family_ratings_count': 0,
    'diner_profiles': const [],
    'family_ratings': const [],
    'weeks_note': weeksNote,
    'weeks': const [],
    'household_list_note': householdListNote,
    'household_list_items': const [],
    'household_pantry': const [],
    'household_meal_boxes': const [],
    'dish_wishes': const [],
    'household_away': const [],
  };
}
