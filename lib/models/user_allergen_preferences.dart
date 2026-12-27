import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:collection/collection.dart' show SetEquality;

/// User preferences for allergen and dietary tracking in recipes.
///
/// Controls which allergens and dietary restrictions are displayed
/// on recipe cards and detail views.
class UserAllergenPreferences {
  /// Allergen keys the user wants to track and filter.
  final Set<String> trackedAllergens;

  /// Dietary preferences to display.
  final Set<String> trackedDietary;

  /// Show allergen badges on detail view.
  final bool showOnDetail;

  /// Show coverage percentage.
  final bool showCoverage;

  /// The user's own answer to "show recipes with UNKNOWN allergen status in
  /// menu suggestions", or null when they never touched the switch.
  final bool? _includeUnknownInMenu;

  const UserAllergenPreferences({
    required this.trackedAllergens,
    required this.trackedDietary,
    this.showOnDetail = true,
    this.showCoverage = true,
    bool? includeUnknownInMenu,
    this.consentVersion,
    this.consentGrantedAt,
  }) : _includeUnknownInMenu = includeUnknownInMenu;

  /// The wording of the question behind [consentVersion]. A new wording that
  /// asks for more gets a new version; a save never re-stamps an old one.
  static const currentConsentVersion = 'v1';

  /// The user's explicit consent to storing their own list (GDPR Art. 9(2)(a),
  /// BUT-2569), kept in the same map as the list so neither can be erased or
  /// exported without the other. Always null on a diner profile, whose consent
  /// is the guardian's and lives on that profile.
  final String? consentVersion;
  final DateTime? consentGrantedAt;

  bool get hasOwnConsent => consentVersion != null && consentGrantedAt != null;

  /// Whether both lists stand on the same yes, or both on none.
  bool hasSameConsentAs(UserAllergenPreferences other) =>
      consentVersion == other.consentVersion &&
      consentGrantedAt?.microsecondsSinceEpoch ==
          other.consentGrantedAt?.microsecondsSinceEpoch;

  /// Whether both hold the same allergens and diets on the same consent. How
  /// they are shown is left out: losing that costs nobody an allergy.
  bool isSameListAs(UserAllergenPreferences other) =>
      hasSameConsentAs(other) &&
      const SetEquality<String>().equals(
        trackedAllergens,
        other.trackedAllergens,
      ) &&
      const SetEquality<String>().equals(trackedDietary, other.trackedDietary);

  /// Something is tracked that the user has not consented to storing.
  bool get needsOwnConsent => hasAnyPreferences && !hasOwnConsent;

  /// Whether recipes with UNKNOWN status pass the menu's allergen and dietary
  /// filters. Until the user decides, the switch is ON, and the menu marks
  /// such recipes as unchecked (Malin, 2026-10-30, superseding 2026-10-05's
  /// "an allergy means only recipes proven free reach the menu").
  bool get includeUnknownInMenu => _includeUnknownInMenu ?? true;

  /// The stored answer behind [includeUnknownInMenu]; null means undecided.
  bool? get includeUnknownInMenuChoice => _includeUnknownInMenu;

  /// Nothing tracked and nothing decided: what a read-and-empty profile
  /// filters by, and the base every union starts from.
  static const none = UserAllergenPreferences(
    trackedAllergens: {},
    trackedDietary: {},
  );

  /// Default preferences with common allergens.
  static const defaults = UserAllergenPreferences(
    trackedAllergens: {
      'gluten',
      'mjölk',
      'nötter',
      'jordnötter',
    },
    trackedDietary: {
      'vegetarisk',
      'vegansk',
    },
    showOnDetail: true,
    showCoverage: true,
  );

  /// Creates from Firestore map.
  ///
  /// `includeUnknownInMenu` is read raw rather than through `safeBool`: an
  /// absent or null value is "undecided", which [includeUnknownInMenu]
  /// resolves from the tracked allergens, not a stored true.
  factory UserAllergenPreferences.fromFirestore(Map<String, dynamic>? data) {
    if (data == null) return defaults;

    final migrated = migrateLegacyDietary(
      allergens:
          _parseStringSet(data['trackedAllergens']) ??
          defaults.trackedAllergens,
      dietary:
          _parseStringSet(data['trackedDietary']) ?? defaults.trackedDietary,
    );

    return UserAllergenPreferences(
      trackedAllergens: migrated.allergens,
      trackedDietary: migrated.dietary,
      showOnDetail: SerializationUtils.safeBool(
        data,
        'showOnDetail',
        defaultValue: true,
      ),
      showCoverage: SerializationUtils.safeBool(
        data,
        'showCoverage',
        defaultValue: true,
      ),
      includeUnknownInMenu: data['includeUnknownInMenu'] is bool
          ? data['includeUnknownInMenu'] as bool
          : null,
      consentVersion: data['consentVersion'] is String
          ? data['consentVersion'] as String
          : null,
      consentGrantedAt: data['consentGrantedAt'] is String
          ? DateTime.tryParse(data['consentGrantedAt'] as String)
          : null,
    );
  }

  /// Reads the user's own settings. A list without a consent record reads as
  /// nothing chosen, so it steers nothing until its owner chooses again and
  /// answers the question (BUT-2569).
  factory UserAllergenPreferences.fromOwnSettings(Map<String, dynamic> data) {
    final read = UserAllergenPreferences.fromFirestore(data);
    return read.needsOwnConsent ? read.withoutChoices() : read;
  }

  /// Converts to Firestore map. The consent keys are written only when set,
  /// so a diner profile, which shares this map, never carries them.
  Map<String, dynamic> toFirestore() {
    return {
      'trackedAllergens': trackedAllergens.toList(),
      'trackedDietary': trackedDietary.toList(),
      'showOnDetail': showOnDetail,
      'showCoverage': showCoverage,
      // Written even when null: the settings doc is saved with merge, so an
      // omitted key would leave an earlier explicit answer standing.
      'includeUnknownInMenu': _includeUnknownInMenu,
      // An ISO string, not a Timestamp: the same map is the JSON profile cache.
      'consentVersion': ?consentVersion,
      'consentGrantedAt': ?consentGrantedAt?.toUtc().toIso8601String(),
    };
  }

  /// The map for the user's own settings document. That document is saved with
  /// merge, so a withdrawn consent has to be written as null: an omitted key
  /// would leave it standing.
  Map<String, dynamic> toOwnSettings() => {
    'consentVersion': null,
    'consentGrantedAt': null,
    ...toFirestore(),
  };

  /// This list with the user's consent to storing it, given [at].
  UserAllergenPreferences withOwnConsent(DateTime at) =>
      _copy(consentVersion: currentConsentVersion, consentGrantedAt: at);

  /// Nothing tracked and no consent; how things are displayed is kept.
  UserAllergenPreferences withoutChoices() => UserAllergenPreferences(
    trackedAllergens: const {},
    trackedDietary: const {},
    showOnDetail: showOnDetail,
    showCoverage: showCoverage,
    includeUnknownInMenu: _includeUnknownInMenu,
  );

  /// Creates a copy with updated values.
  UserAllergenPreferences copyWith({
    Set<String>? trackedAllergens,
    Set<String>? trackedDietary,
    bool? showOnDetail,
    bool? showCoverage,
    bool? includeUnknownInMenu,
  }) => _copy(
    trackedAllergens: trackedAllergens,
    trackedDietary: trackedDietary,
    showOnDetail: showOnDetail,
    showCoverage: showCoverage,
    includeUnknownInMenu: includeUnknownInMenu,
  );

  UserAllergenPreferences _copy({
    Set<String>? trackedAllergens,
    Set<String>? trackedDietary,
    bool? showOnDetail,
    bool? showCoverage,
    bool? includeUnknownInMenu,
    String? consentVersion,
    DateTime? consentGrantedAt,
  }) {
    return UserAllergenPreferences(
      trackedAllergens: trackedAllergens ?? this.trackedAllergens,
      trackedDietary: trackedDietary ?? this.trackedDietary,
      showOnDetail: showOnDetail ?? this.showOnDetail,
      showCoverage: showCoverage ?? this.showCoverage,
      includeUnknownInMenu: includeUnknownInMenu ?? _includeUnknownInMenu,
      consentVersion: consentVersion ?? this.consentVersion,
      consentGrantedAt: consentGrantedAt ?? this.consentGrantedAt,
    );
  }

  /// Adds an allergen to tracked list.
  UserAllergenPreferences trackAllergen(String allergen) {
    return copyWith(
      trackedAllergens: {...trackedAllergens, allergen},
    );
  }

  /// Removes an allergen from tracked list.
  UserAllergenPreferences untrackAllergen(String allergen) {
    return copyWith(
      trackedAllergens: trackedAllergens.where((a) => a != allergen).toSet(),
    );
  }

  /// Adds a dietary preference.
  UserAllergenPreferences trackDietary(String diet) {
    return copyWith(
      trackedDietary: {...trackedDietary, diet},
    );
  }

  /// Removes a dietary preference.
  UserAllergenPreferences untrackDietary(String diet) {
    return copyWith(
      trackedDietary: trackedDietary.where((d) => d != diet).toSet(),
    );
  }

  /// Whether user is tracking any allergens.
  bool get hasTrackedAllergens => trackedAllergens.isNotEmpty;

  /// Whether user is tracking any dietary preferences.
  bool get hasTrackedDietary => trackedDietary.isNotEmpty;

  /// Whether any preferences are active.
  bool get hasAnyPreferences => hasTrackedAllergens || hasTrackedDietary;

  /// Old onboarding offered "Glutenfri" and "Laktosfri" as diets, but tagging
  /// has no such diet: they matched nothing. They mean the allergens `gluten`
  /// and `laktos`, so a stored diet of that name is moved there on every read
  /// (no migration script; the next save writes the new shape). A diet
  /// hidden from users ([DietaryConfig.hiddenFromUsers]) is dropped on read
  /// the same way, so it neither filters nor shows.
  static const _legacyDietaryToAllergen = {
    'glutenfri': 'gluten',
    'laktosfri': 'laktos',
  };

  static ({Set<String> allergens, Set<String> dietary}) migrateLegacyDietary({
    required Set<String> allergens,
    required Set<String> dietary,
  }) {
    if (dietary.any(DietaryConfig.hiddenFromUsers.contains)) {
      dietary = dietary
          .where((d) => !DietaryConfig.hiddenFromUsers.contains(d))
          .toSet();
    }
    if (!dietary.any(_legacyDietaryToAllergen.containsKey)) {
      return (allergens: allergens, dietary: dietary);
    }
    return (
      allergens: {
        ...allergens,
        for (final d in dietary) ?_legacyDietaryToAllergen[d],
      },
      dietary: dietary
          .where((d) => !_legacyDietaryToAllergen.containsKey(d))
          .toSet(),
    );
  }

  static Set<String>? _parseStringSet(dynamic value) {
    if (value == null) return null;
    if (value is List) {
      return value.map((e) => _normalizeAllergenKey(e.toString())).toSet();
    }
    return null;
  }

  /// Normalizes ASCII allergen keys to proper Swedish characters.
  /// Firestore data may contain ASCII-only keys from older clients or imports.
  static const _asciiToSwedish = {
    'mjolk': 'mjölk',
    'notter': 'nötter',
    'agg': 'ägg',
    'tradnotter': 'trädnötter',
    'kraftdjur': 'kräftdjur',
    'blotdjur': 'blötdjur',
    'kott': 'kött',
    'flask': 'fläsk',
    'notkott': 'nötkött',
  };

  static String _normalizeAllergenKey(String key) {
    return _asciiToSwedish[key] ?? key;
  }

  /// The same ASCII→Swedish mapping, for models that parse allergen keys
  /// without going through [fromFirestore] — `HouseholdAllergenShare` (BUT-1693)
  /// cannot use that factory, because it returns [defaults] for an absent map
  /// and would turn "no allergies" into four. Every allergen key that reaches a
  /// comparison must pass through here, or a legacy `mjolk` silently
  /// contributes nothing to the household union.
  static String normalizeAllergenKey(String key) => _normalizeAllergenKey(key);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserAllergenPreferences &&
          runtimeType == other.runtimeType &&
          _setEquals(trackedAllergens, other.trackedAllergens) &&
          _setEquals(trackedDietary, other.trackedDietary) &&
          showOnDetail == other.showOnDetail &&
          showCoverage == other.showCoverage &&
          _includeUnknownInMenu == other._includeUnknownInMenu &&
          consentVersion == other.consentVersion &&
          consentGrantedAt == other.consentGrantedAt;

  static bool _setEquals<T>(Set<T> a, Set<T> b) =>
      a.length == b.length && a.containsAll(b);

  @override
  int get hashCode => Object.hash(
    // `==` compares set CONTENTS; a Set's own hashCode is identity.
    Object.hashAllUnordered(trackedAllergens),
    Object.hashAllUnordered(trackedDietary),
    showOnDetail,
    showCoverage,
    _includeUnknownInMenu,
    consentVersion,
    consentGrantedAt,
  );

  @override
  String toString() =>
      'UserAllergenPreferences(${trackedAllergens.length} allergens, ${trackedDietary.length} dietary)';
}

/// Available allergens for user preferences UI.
class AllergenPreferenceOptions {
  AllergenPreferenceOptions._();

  /// The most common allergens: the ones onboarding shows before "visa alla".
  /// A subset of [allergens], so the two screens cannot drift apart.
  static const List<String> primaryAllergenKeys = [
    'gluten',
    'mjölk',
    'nötter',
    'ägg',
    'soja',
    'fisk',
    'skaldjur',
    'sesam',
  ];

  /// Every allergen key outside [primaryAllergenKeys], in [allergens] order.
  static List<String> get extendedAllergenKeys => [
    for (final key in allergens.keys)
      if (!primaryAllergenKeys.contains(key)) key,
  ];

  /// All allergens users can track. Onboarding and Settings both read this
  /// list ("En lista", Malin 2026-10-09).
  static const Map<String, String> allergens = {
    'gluten': 'Gluten',
    'mjölk': 'Mjölk',
    'laktos': 'Laktos',
    'ägg': 'Ägg',
    'nötter': 'Nötter',
    'jordnötter': 'Jordnötter',
    'trädnötter': 'Trädnötter',
    'fisk': 'Fisk',
    'skaldjur': 'Skaldjur',
    'soja': 'Soja',
    'sesam': 'Sesam',
    'selleri': 'Selleri',
    'senap': 'Senap',
    'lupin': 'Lupin',
    'sulfiter': 'Sulfiter',
    'kräftdjur': 'Kräftdjur',
    'blötdjur': 'Blötdjur',
    'kött': 'Kött',
    'fläsk': 'Fläsk',
    'nötkött': 'Nötkött',
    'alkohol': 'Alkohol',
  };

  /// All dietary preferences users can track.
  static const Map<String, String> dietary = {
    'vegetarisk': 'Vegetarisk',
    'vegansk': 'Vegansk',
    'pescetarian': 'Pescetarian',
    'halalanpassad': 'Halalanpassad',
    'kosheranpassad': 'Kosheranpassad',
    'graviditetssäker': 'Graviditetssäker',
    'barnvänlig': 'Barnvänlig',
    'nötkötsfri': 'Nötköttsfri',
  };

  /// Gets Swedish label for an allergen key.
  static String getAllergenLabel(String key) => allergens[key] ?? key;

  /// Gets Swedish label for a dietary key.
  static String getDietaryLabel(String key) => dietary[key] ?? key;
}
