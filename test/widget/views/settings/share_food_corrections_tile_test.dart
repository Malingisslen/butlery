// BUT-2483: the "send corrections without your name" switch.

import 'package:clock/clock.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/views/settings/widgets/share_food_corrections_tile.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockUserService extends Mock implements UserService {}

class _MockAuthService extends Mock implements AuthService {}

class _MockFirebaseUser extends Mock implements User {}

UserProfile _profile({bool isMinor = false, int? birthYear}) => UserProfile(
  uid: 'u1',
  displayName: 'Test',
  email: 't@example.com',
  joinedAt: DateTime(2024, 1, 1),
  lastActiveAt: DateTime(2024, 1, 1),
  isMinor: isMinor,
  birthYear: birthYear,
);

class _Flags extends Mock implements FeatureFlagService {}

void main() {
  late _Flags flags;
  final sv = AppLocalizationsSv();
  late _MockUserService userService;
  late _MockAuthService authService;

  setUp(() async {
    await GetIt.instance.reset();
    ServiceLocator.reset();

    userService = _MockUserService();
    authService = _MockAuthService();
    when(() => userService.addListener(any())).thenReturn(null);
    when(() => userService.removeListener(any())).thenReturn(null);
    when(() => userService.currentUserProfile).thenReturn(_profile());
    when(
      () => userService.setShareFoodCorrections(any()),
    ).thenAnswer((_) async {});
    final user = _MockFirebaseUser();
    when(() => user.isAnonymous).thenReturn(false);
    when(() => authService.currentUser).thenReturn(user);

    final container = DIContainer();
    flags = _Flags();
    when(
      () => flags.isEnabled(FeatureFlags.enableFoodCorrections),
    ).thenReturn(true);
    container.container.registerSingleton<FeatureFlagService>(flags);
    container.container.registerSingleton<OwnProfileReader>(userService);
    container.container.registerSingleton<OwnProfileEditor>(userService);
    container.container.registerSingleton<AuthService>(authService);
    ServiceLocator.initialize(container);
  });

  tearDown(() async {
    ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  Future<void> pumpTile(WidgetTester tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(child: const ShareFoodCorrectionsTile()),
    );
    await tester.pump();
  }

  testWidgets('no correction control without the server feature', (
    tester,
  ) async {
    when(
      () => flags.isEnabled(FeatureFlags.enableFoodCorrections),
    ).thenReturn(false);
    await pumpTile(tester);
    expect(find.text(sv.shareFoodCorrectionsTitle), findsNothing);
    expect(find.byType(ButleryListRow), findsNothing);
  });

  testWidgets('is on for an adult with nothing stored', (tester) async {
    await pumpTile(tester);

    expect(find.text(sv.shareFoodCorrectionsTitle), findsOneWidget);
    expect(
      tester.widget<ButleryListRow>(find.byType(ButleryListRow)).checked,
      isTrue,
    );
  });

  testWidgets('a tap saves off', (tester) async {
    await pumpTile(tester);

    await tester.tap(find.byType(ButleryListRow));
    await tester.pumpAndSettle();

    verify(() => userService.setShareFoodCorrections(false)).called(1);
  });

  testWidgets('a failed save says so and leaves it on', (tester) async {
    when(
      () => userService.setShareFoodCorrections(any()),
    ).thenAnswer((_) => Future<void>.error(Exception('offline')));
    await pumpTile(tester);

    await tester.tap(find.byType(ButleryListRow));
    await tester.pumpAndSettle();

    expect(find.textContaining(sv.settingsSaveFailed), findsOneWidget);
    expect(
      tester.widget<ButleryListRow>(find.byType(ButleryListRow)).checked,
      isTrue,
    );
  });

  testWidgets('is hidden for a guest', (tester) async {
    final guest = _MockFirebaseUser();
    when(() => guest.isAnonymous).thenReturn(true);
    when(() => authService.currentUser).thenReturn(guest);
    await pumpTile(tester);

    expect(find.byType(ButleryListSection), findsNothing);
  });

  testWidgets('is hidden for a minor', (tester) async {
    when(
      () => userService.currentUserProfile,
    ).thenReturn(_profile(isMinor: true));
    await pumpTile(tester);

    expect(find.byType(ButleryListSection), findsNothing);
  });

  testWidgets('is hidden the year someone turns 18, when nothing is sent yet', (
    tester,
  ) async {
    when(() => userService.currentUserProfile).thenReturn(
      _profile(isMinor: true, birthYear: clock.now().year - 18),
    );
    await pumpTile(tester);

    expect(find.byType(ButleryListSection), findsNothing);
  });
}
