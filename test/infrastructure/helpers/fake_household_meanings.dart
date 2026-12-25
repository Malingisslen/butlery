import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/tagging/household_answers.dart';
import 'package:butlery/services/tagging/household_meaning_key.dart';
import 'package:butlery/services/tagging/household_meaning_service.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

IngredientData food(
  String swedish, {
  Set<String> properties = const {},
  String? id,
  String status = 'verified',
}) => IngredientData(
  id: id ?? swedish,
  swedish: swedish,
  english: swedish,
  group: 'other',
  properties: properties,
  status: status,
);

/// The household's answers in memory. Only a line named in [unknown] may have
/// one, as the real service refuses what the registry knows.
class FakeHouseholdMeanings extends Fake
    implements HouseholdMeaningService, HouseholdAnswerReader {
  FakeHouseholdMeanings({required this.unknown, this.foods = const []});

  final Set<String> unknown;
  final List<IngredientData> foods;

  /// What the app already found on a line, by line key.
  final holds = <String, List<IngredientData>>{};
  final answers = <String, IngredientData>{};

  /// Every change asked for: the line's key and the food's id, or null.
  final writes = <(String, String?)>[];
  HouseholdMeaningFailure? failure;

  /// Awaited before an answer is stored, for a test that looks meanwhile.
  Future<void> Function()? onWrite;

  @override
  Future<HouseholdLineState> lineState(String rawLine) async {
    final name = HouseholdMeaningKey.nameIn(rawLine);
    final key = HouseholdMeaningKey.of(rawLine);
    if (key == null || !unknown.contains(name)) return HouseholdLineState.none;
    return HouseholdLineState(
      key: key,
      name: name,
      holds: holds[key] ?? const [],
      current: answers[key],
    );
  }

  @override
  Future<int> saveAnswer({
    required String rawLine,
    required String ingredientId,
  }) => _store(rawLine, foods.singleWhere((f) => f.id == ingredientId));

  @override
  Future<int> removeAnswer(String rawLine) => _store(rawLine, null);

  Future<int> _store(String rawLine, IngredientData? food) async {
    await onWrite?.call();
    if (failure case final failure?) throw HouseholdMeaningException(failure);
    final key = HouseholdMeaningKey.of(rawLine)!;
    writes.add((key, food?.id));
    if (food == null) {
      answers.remove(key);
    } else {
      answers[key] = food;
    }
    CorrectionTrust.notifyChanged();
    return 1;
  }

  @override
  String? currentStamp(String key) => switch (answers[key]) {
    final given? => HouseholdMeaningKey.stamp(given),
    null => null,
  };
}

class _MockLookup extends Mock implements IngredientLookupService {}

class _MockProfile extends Mock implements OwnProfileReader {}

/// The services "Säg vad varan är" asks, for the rest of the test. [adult] is
/// what the signed-in person's profile says.
Future<void> registerHouseholdMeanings(
  FakeHouseholdMeanings meanings, {
  bool adult = true,
}) async {
  await GetIt.instance.reset();
  ServiceLocator.reset();
  final lookup = _MockLookup();
  when(
    () => lookup.search(any(), limit: any(named: 'limit')),
  ).thenAnswer((call) async {
    final query = (call.positionalArguments.single as String).toLowerCase();
    return [
      for (final food in meanings.foods)
        if (food.swedish.contains(query)) food,
    ];
  });
  final profile = _MockProfile();
  when(() => profile.currentUserProfile).thenReturn(
    UserProfile(
      uid: 'viewer',
      displayName: 'Test',
      email: 't@example.com',
      joinedAt: DateTime(2024),
      lastActiveAt: DateTime(2024),
      isMinor: !adult,
    ),
  );
  final container = DIContainer();
  container.container
    ..registerSingleton<HouseholdMeaningService>(meanings)
    ..registerSingleton<IngredientLookupService>(lookup)
    ..registerSingleton<OwnProfileReader>(profile);
  ServiceLocator.initialize(container);
  HouseholdAnswers.readAs(meanings);
  addTearDown(() async {
    HouseholdAnswers.readAs(null);
    ServiceLocator.reset();
    await GetIt.instance.reset();
  });
}
