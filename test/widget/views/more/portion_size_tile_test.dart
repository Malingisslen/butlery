// Portionsstorlek in Appinställningar (Malin 2026-12-20): the row under
// Recept says it steers only the nutrition values and shows the chosen size;
// its sheet offers Liten, Vanlig and Stor with an example each, and a pick
// is saved through UserService and confirmed.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/service_roles_registration.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/providers/locale_provider.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/theme_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/views/more/app_settings_view.dart';
import 'package:butlery/widgets/settings/portion_size_tile.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockUserService extends Mock implements UserService {}

void main() {
  final sv = AppLocalizationsSv();
  late _MockUserService users;

  UserProfile profile(PortionSize size) => UserProfile(
    uid: 'u1',
    displayName: 'Alice',
    email: 'a@example.com',
    joinedAt: DateTime.utc(2026, 1, 1),
    lastActiveAt: DateTime.utc(2026, 1, 1),
    portionSize: size,
  );

  setUpAll(() => registerFallbackValue(PortionSize.normal));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await GetIt.instance.reset();
    ServiceLocator.reset();

    users = _MockUserService();
    when(
      () => users.currentUserProfile,
    ).thenReturn(profile(PortionSize.normal));
    when(() => users.addListener(any())).thenReturn(null);
    when(() => users.removeListener(any())).thenReturn(null);
    when(() => users.setPortionSize(any())).thenAnswer((_) async {});

    final container = DIContainer();
    container.container.registerSingleton<UserService>(users);
    if (!container.container.isRegistered<OwnProfileReader>()) {
      registerUserServiceRoles(container.container);
    }
    container.container.registerSingleton<LocaleProvider>(LocaleProvider());
    container.container.registerSingleton<ThemeService>(ThemeService());
    ServiceLocator.initialize(container);
  });

  tearDown(() async {
    ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const AppSettingsView(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inSheet(String text) =>
      find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

  test('the example grams come from pasta\'s serving in the bundled table', () {
    final matching =
        jsonDecode(File('assets/data/naring_matchning.json').readAsStringSync())
            as Map<String, dynamic>;
    final pasta =
        (matching['ingredients'] as Map<String, dynamic>)['pasta']
            as Map<String, dynamic>;
    expect((pasta['units'] as Map<String, dynamic>)['port'], pastaServingGrams);
  });

  testWidgets('the row under Recept says it steers only the nutrition values '
      'and shows Vanlig by default', (tester) async {
    await pump(tester);

    final row = find.ancestor(
      of: find.text(sv.settingsPortionSizeTitle),
      matching: find.byType(InkWell),
    );
    expect(row, findsOneWidget);
    expect(
      find.text(
        'Styr bara näringsvärdena: hur stor portion appen räknar med för '
        'pasta, ris och bröd när receptet saknar mängd',
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('Vanlig')),
      findsOneWidget,
    );
  });

  testWidgets('the sheet offers Liten, Vanlig and Stor with an example each, '
      'and Stor is saved and confirmed', (tester) async {
    await pump(tester);

    await tester.tap(find.text(sv.settingsPortionSizeTitle));
    await tester.pumpAndSettle();

    expect(inSheet('Liten'), findsOneWidget);
    expect(inSheet('Vanlig'), findsOneWidget);
    expect(inSheet('Stor'), findsOneWidget);
    expect(inSheet('Till exempel 56 g torr pasta per person'), findsOneWidget);
    expect(inSheet('Till exempel 75 g torr pasta per person'), findsOneWidget);
    expect(inSheet('Till exempel 98 g torr pasta per person'), findsOneWidget);

    await tester.tap(inSheet('Stor'));
    await tester.pumpAndSettle();

    verify(() => users.setPortionSize(PortionSize.large)).called(1);
    expect(find.text(sv.settingsPortionSizeChangedTo('Stor')), findsOneWidget);
  });

  testWidgets('picking the size already chosen writes nothing', (tester) async {
    await pump(tester);

    await tester.tap(find.text(sv.settingsPortionSizeTitle));
    await tester.pumpAndSettle();
    await tester.tap(inSheet('Vanlig'));
    await tester.pumpAndSettle();

    verifyNever(() => users.setPortionSize(any()));
  });

  testWidgets('a refused save says it did not save', (tester) async {
    when(
      () => users.setPortionSize(any()),
    ).thenThrow(Exception('permission-denied'));
    await pump(tester);

    await tester.tap(find.text(sv.settingsPortionSizeTitle));
    await tester.pumpAndSettle();
    await tester.tap(inSheet('Liten'));
    await tester.pumpAndSettle();

    expect(find.textContaining(sv.settingsSaveFailed), findsOneWidget);
    expect(find.text(sv.settingsPortionSizeChangedTo('Liten')), findsNothing);
  });
}
