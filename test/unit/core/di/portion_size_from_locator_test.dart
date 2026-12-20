// The nutrition values' portion size comes from the signed-in profile, read
// at each call; Vanlig until there is a profile to read it from.

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/portion_size_from_locator.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

class _MockProfileReader extends Mock implements OwnProfileReader {}

UserProfile _profile(PortionSize size) => UserProfile(
  uid: 'u1',
  displayName: 'Test',
  email: 't@example.com',
  joinedAt: DateTime.utc(2026, 1, 1),
  lastActiveAt: DateTime.utc(2026, 1, 1),
  portionSize: size,
);

void main() {
  late GetIt container;

  setUp(() => container = GetIt.asNewInstance());
  tearDown(() => container.reset());

  test('is Vanlig when no profile reader is registered', () {
    expect(portionSizeFromProfile(container)(), PortionSize.normal);
  });

  test('is Vanlig while the profile has not loaded', () {
    final reader = _MockProfileReader();
    when(() => reader.currentUserProfile).thenReturn(null);
    container.registerSingleton<OwnProfileReader>(reader);

    expect(portionSizeFromProfile(container)(), PortionSize.normal);
  });

  test('follows the profile, read at each call', () {
    final reader = _MockProfileReader();
    when(
      () => reader.currentUserProfile,
    ).thenReturn(_profile(PortionSize.large));
    container.registerSingleton<OwnProfileReader>(reader);
    final read = portionSizeFromProfile(container);

    expect(read(), PortionSize.large);

    when(
      () => reader.currentUserProfile,
    ).thenReturn(_profile(PortionSize.small));
    expect(read(), PortionSize.small);
  });

  test('a reader registered after the closure was built is still read', () {
    final read = portionSizeFromProfile(container);
    expect(read(), PortionSize.normal);

    final reader = _MockProfileReader();
    when(
      () => reader.currentUserProfile,
    ).thenReturn(_profile(PortionSize.large));
    container.registerSingleton<OwnProfileReader>(reader);

    expect(read(), PortionSize.large);
  });
}
