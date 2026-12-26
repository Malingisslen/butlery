/// BUT-2539: saved usual weeks reach the profile in memory, its cache and its
/// listeners, and never another account's profile.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/menu/usual_weeks_serialization.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/user_repository.dart';
import 'package:butlery/services/user_service/own_profile_port.dart';
import 'package:butlery/services/user_service/user_settings_writer.dart';

class _Repository extends Mock implements UserRepository {}

void main() {
  test('the profile in memory follows, for its own account only', () {
    UserProfile? profile = UserProfile(
      uid: 'malin',
      displayName: 'Malin',
      email: '',
      joinedAt: DateTime.utc(2026),
      lastActiveAt: DateTime.utc(2026),
    );
    final cached = <String, UserProfile>{};
    var told = 0;
    final writer = UserSettingsWriter(
      port: OwnProfilePort(
        userId: () => 'malin',
        readProfile: () => profile,
        writeProfile: (value) => profile = value,
        cacheProfile: (id, value) => cached[id] = value,
        notifyListeners: () => told++,
        setError: (_) {},
        clearError: () {},
        setLoading: (_) {},
        hasError: () => false,
        setTermsPending: (_) {},
      ),
      repository: _Repository(),
      profileSearchability: () => null,
    );
    final saved = SavedUsualWeeks(
      usual: UsualWeeks(
        weeks: const [
          NamedUsualWeek(id: 'a', name: 'Barnvecka', dinnerDays: {}),
        ],
      ),
      epoch: 3,
    );

    writer.usualWeeksSaved('johan', saved);
    expect(profile!.usualWeeks.usual, isNull);
    expect(told, 0);

    writer.usualWeeksSaved('malin', saved);
    expect(profile!.usualWeeks, saved);
    expect(cached['malin']!.usualWeeks, saved);
    expect(told, 1);
  });
}
