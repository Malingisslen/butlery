/// BUT-2490: the fixed days live on `users/{uid}/settings/preferences`, so the
/// Art. 15 bundle's `preferences` section must carry them as stored, the v1
/// list too while a document still holds it. The erasure side needs no new
/// step: the cascade deletes the whole `settings` collection
/// (functions/src/account/cascade/user-subcollections.ts).
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/firebase_data_export_repository.dart';
import 'package:butlery/services/account/export/preferences_export_manager.dart';

class _FakeExports extends Fake implements FirebaseDataExportRepository {
  _FakeExports(this.preferences);

  final Map<String, dynamic> preferences;

  @override
  Future<Map<String, dynamic>?> exportUserPreferencesDocument(
    String userId,
  ) async => preferences;

  @override
  Future<List<Map<String, dynamic>>> exportUserSettings(
    String userId, {
    int maxDocuments = 50,
  }) async => [
    {'id': 'preferences', 'data': preferences},
  ];
}

Future<Map<String, dynamic>> _export(Map<String, dynamic> stored) async {
  final section = await PreferencesExportManager(
    dataExportRepository: _FakeExports(stored),
  ).exportPreferences('u1');
  expect(section.containsKey('error_code'), isFalse);
  return section['preferences'] as Map<String, dynamic>;
}

void main() {
  test('the preferences section exports the fixed days as stored', () async {
    const rule = RecurringDayRule(
      day: DayOfWeek.mon,
      meal: MealSlot.middag,
      text: 'fisk',
    );
    final preferences = await _export({
      'notificationsEnabled': true,
      RecurringDayRules.field: RecurringDayRules.toFirestoreMap([rule]),
    });

    expect(preferences[RecurringDayRules.field], {
      '1-middag': {'text': 'fisk', 'paused': false},
    });
  });

  test('a document holding both shapes exports both', () async {
    final legacy = [
      {
        'id': '5-middag',
        'weekday': 5,
        'meal': 'middag',
        'kind': 'tag',
        'value': 'taco',
        'quick': false,
        'paused': false,
      },
    ];
    final preferences = await _export({
      RecurringDayRules.field: {
        '1-middag': {'text': 'fisk', 'paused': false},
      },
      RecurringDayRules.legacyField: legacy,
    });

    expect(preferences[RecurringDayRules.field], {
      '1-middag': {'text': 'fisk', 'paused': false},
    });
    expect(preferences[RecurringDayRules.legacyField], legacy);
  });
}
