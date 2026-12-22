/// The pantry's place groups and its add button
/// in the dark theme where the phone test found them
/// off: a paper bar on each group band and an ink add button on the dark page.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/widgets/common/buttons/saffron_square_button.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/pantry/pantry_viewmodel.dart';
import 'package:butlery/views/pantry/pantry_view.dart';
import 'package:butlery/widgets/common/list/section_band.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/offline_banner_support.dart';
import '../../../test_support/base_unit_test.dart';

class _MockPantryViewModel extends Mock implements PantryViewModel {}

void main() {
  final salt = PantryItem(
    id: 'p_1',
    ingredientName: 'salt',
    quantity: 1,
    unit: 'kg',
    location: PantryLocation.pantry,
    addedAt: DateTime(2026, 1, 1),
  );
  final milk = PantryItem(
    id: 'p_2',
    ingredientName: 'Mjölk',
    quantity: 1,
    unit: 'l',
    location: PantryLocation.fridge,
    addedAt: DateTime(2026, 1, 1),
  );

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    production.ServiceLocator.initialize(DIContainer());
    ensureOfflineService();
    registerFallbackValue(PantryLocation.fridge);
  });

  late _MockPantryViewModel vm;

  setUp(() async {
    await TestServiceLocator.initialize();
    ensureOfflineService();
    vm = _MockPantryViewModel();
    when(() => vm.ownItemsToMerge).thenReturn(0);
    when(() => vm.ownBoxesToMerge).thenReturn(0);
    when(() => vm.isLoading).thenReturn(false);
    when(() => vm.error).thenReturn(null);
    when(() => vm.hasError).thenReturn(false);
    when(() => vm.items).thenReturn([salt, milk]);
    when(() => vm.expiringItems).thenReturn([milk]);
    when(() => vm.itemsByLocation(any())).thenReturn(const []);
    when(
      () => vm.itemsByLocation(PantryLocation.pantry),
    ).thenReturn([salt]);
    when(() => vm.loadPantry()).thenAnswer((_) async {});
    TestServiceLocator.registerFactory<PantryViewModel>(() => vm);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Future<ColorScheme> pumpDark(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.darkTheme,
        home: const Scaffold(body: PantryView()),
      ),
    );
    await tester.pumpAndSettle();
    return AppTheme.darkTheme.colorScheme;
  }

  SectionBand band(WidgetTester tester, String heading) =>
      tester.widget<SectionBand>(
        find.ancestor(
          of: find.text(heading.toUpperCase()),
          matching: find.byType(SectionBand),
        ),
      );

  Border? barOf(WidgetTester tester, String heading) {
    final plate = tester
        .widgetList<Container>(
          find.descendant(
            of: find.ancestor(
              of: find.text(heading.toUpperCase()),
              matching: find.byType(SectionBand),
            ),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration! as BoxDecoration).border != null,
            ),
          ),
        )
        .first;
    return (plate.decoration! as BoxDecoration).border as Border?;
  }

  testWidgets('a place group is a standard band with no bar and its count', (
    tester,
  ) async {
    await pumpDark(tester);

    expect(band(tester, 'skafferi').tone, SectionBandTone.standard);
    expect(band(tester, 'skafferi').count, '1');
    expect(barOf(tester, 'skafferi')!.left, BorderSide.none);
  });

  testWidgets('"går ut snart" is a box with a saffron edge', (tester) async {
    final cs = await pumpDark(tester);

    final box = tester.widget<ButleryCardSurface>(
      find.ancestor(
        of: find.text('Går ut snart'),
        matching: find.byType(ButleryCardSurface),
      ),
    );
    expect(find.text('Går ut snart'), findsOneWidget);
    expect(box.edgeColor, AppModeColors.actionPrimary(cs.brightness));
  });

  testWidgets('the group heading is the shared capitals overline', (
    tester,
  ) async {
    await pumpDark(tester);

    final heading = tester.widget<Text>(find.text('SKAFFERI'));
    expect(heading.style?.fontSize, AppTextStyles.sectionHeading.fontSize);
  });

  testWidgets('the add button is the saffron square, not the dark page', (
    tester,
  ) async {
    final cs = await pumpDark(tester);

    final fill = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(SaffronSquareButton),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(fill.color, AppModeColors.actionPrimary(cs.brightness));
    expect(fill.color, isNot(cs.surface));
  });
}
