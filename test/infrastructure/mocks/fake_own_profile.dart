import 'package:flutter/foundation.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

import '../factories/mock_factory.dart';

/// The signed-in person's own profile, as an adult, a teenager or not loaded.
class FakeOwnProfile extends Fake
    with ChangeNotifier
    implements OwnProfileReader {
  FakeOwnProfile.adult() : _profile = _person(isMinor: false);
  FakeOwnProfile.teen() : _profile = _person(isMinor: true);
  FakeOwnProfile.notLoaded() : _profile = null;

  UserProfile? _profile;

  static UserProfile _person({required bool isMinor}) =>
      MockFactory.createUserProfile(userId: 'me').copyWith(isMinor: isMinor);

  @override
  UserProfile? get currentUserProfile => _profile;

  void loadAdult() {
    _profile = _person(isMinor: false);
    notifyListeners();
  }
}
