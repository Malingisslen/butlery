// BUT-1464: rendering coverage for the hidden-recipes hint row and the
// "allergener okända" chip in the generated-menu list, including the
// family-vs-neutral wording split (review M2) and the plural forms.
//
// BUT-1685: and the roster-incomplete warning that replaces the family
// attribution when a household member's profile could not be read.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart'
    show MenuPrefSource;
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/menu/menu_content_widgets.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/helpers/base_widget_test.dart';

class _FakeMenuViewModel extends Mock implements MenuViewModel {}

void main() {
  setUpAll(() async {
    await BaseWidgetTest.setupWidget();
  });

  tearDown(() async {
    await BaseWidgetTest.teardownWidget();
  });

  _FakeMenuViewModel vmWith({
    required int hiddenCount,
    required MenuPrefSource prefSource,
    required bool unknownSoft,
    required Recipe recipe,
    bool recencyReadFailed = false,
  }) {
    final vm = _FakeMenuViewModel();
    when(() => vm.hasError).thenReturn(false);
    when(() => vm.hasMenu).thenReturn(true);
    when(() => vm.isGenerating).thenReturn(false);
    when(() => vm.canEditMenu).thenReturn(true);
    when(() => vm.menu).thenReturn({
      'middag': [recipe],
    });
    when(() => vm.totalRecipeCount).thenReturn(1);
    when(() => vm.hiddenByFamilyCount).thenReturn(hiddenCount);
    when(() => vm.hiddenPrefSource).thenReturn(prefSource);
    when(() => vm.isUnknownSoft(any())).thenReturn(unknownSoft);
    when(() => vm.hasUncheckedTrackedAllergen(any())).thenReturn(false);
    when(() => vm.isHouseholdUnsafe(any())).thenReturn(false);
    when(() => vm.mealAllergenScopeOn).thenReturn(false);
    when(() => vm.unmetSoftWishCount).thenReturn(0);
    when(() => vm.canExplainPick(any())).thenReturn(false);
    when(() => vm.swapsOn(any())).thenReturn(const []);
    when(() => vm.recencyReadFailed).thenReturn(recencyReadFailed);
    return vm;
  }

  Future<void> pumpMenuContent(WidgetTester tester, MenuViewModel vm) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) =>
              MenuContentWidgets.buildMenuContent(context, viewModel: vm),
        ),
      ),
    );
  }

  testWidgets(
    'household filtering renders the family hint (plural) and the '
    'unknown-soft chip',
    (tester) async {
      final vm = vmWith(
        hiddenCount: 2,
        prefSource: MenuPrefSource.household,
        unknownSoft: true,
        recipe: RecipeFactory.build(id: 'r1', title: 'Köttbullar'),
      );

      await pumpMenuContent(tester, vm);

      expect(
        find.text('2 recept dolda på grund av hushållets allergier'),
        findsOneWidget,
      );
      expect(find.text('ALLERGENER EJ KONTROLLERADE'), findsOneWidget);
    },
  );

  testWidgets('shows Varför? on an explainable dish and the unmet-wish note', (
    tester,
  ) async {
    final vm = vmWith(
      hiddenCount: 0,
      prefSource: MenuPrefSource.singleUser,
      unknownSoft: false,
      recipe: RecipeFactory.build(id: 'r1', title: 'Köttbullar'),
    );
    when(() => vm.unmetSoftWishCount).thenReturn(1);
    when(() => vm.canExplainPick(any())).thenReturn(true);
    when(() => vm.pickReasonsFor(any())).thenReturn(const []);

    await pumpMenuContent(tester, vm);

    expect(find.text('Varför?'), findsOneWidget);
    expect(
      find.text(
        'Ett önskemål hittade inga recept, så en vanlig rätt valdes i stället.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows neither Varför? nor the note when nothing applies', (
    tester,
  ) async {
    final vm = vmWith(
      hiddenCount: 0,
      prefSource: MenuPrefSource.singleUser,
      unknownSoft: false,
      recipe: RecipeFactory.build(id: 'r1', title: 'Köttbullar'),
    );

    await pumpMenuContent(tester, vm);

    expect(find.text('Varför?'), findsNothing);
    expect(
      find.textContaining('Ett önskemål hittade inga recept'),
      findsNothing,
    );
  });

  group('earlier weeks unreadable', () {
    const hint = 'Kunde inte läsa tidigare veckor, så rätter kan upprepas.';

    testWidgets('says dishes may repeat when the read failed', (tester) async {
      final vm = vmWith(
        hiddenCount: 0,
        prefSource: MenuPrefSource.household,
        unknownSoft: false,
        recipe: RecipeFactory.build(id: 'r1', title: 'Köttbullar'),
        recencyReadFailed: true,
      );

      await pumpMenuContent(tester, vm);

      expect(find.text(hint), findsOneWidget);
      expect(find.text('Köttbullar'), findsOneWidget);
    });

    testWidgets('stays silent when the read worked', (tester) async {
      final vm = vmWith(
        hiddenCount: 0,
        prefSource: MenuPrefSource.household,
        unknownSoft: false,
        recipe: RecipeFactory.build(id: 'r1', title: 'Köttbullar'),
      );

      await pumpMenuContent(tester, vm);

      expect(find.text(hint), findsNothing);
      expect(find.text('Köttbullar'), findsOneWidget);
    });
  });

  testWidgets(
    'family hint uses the singular plural form at count 1',
    (tester) async {
      final vm = vmWith(
        hiddenCount: 1,
        prefSource: MenuPrefSource.present,
        unknownSoft: false,
        recipe: RecipeFactory.build(id: 'r1', title: 'Köttbullar'),
      );

      await pumpMenuContent(tester, vm);

      expect(
        find.text('1 recept dolt på grund av hushållets allergier'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'solo-user filtering gets the neutral wording, no family attribution, '
    'and no chip when nothing is unknown-soft',
    (tester) async {
      final vm = vmWith(
        hiddenCount: 2,
        prefSource: MenuPrefSource.singleUser,
        unknownSoft: false,
        recipe: RecipeFactory.build(id: 'r1', title: 'Köttbullar'),
      );

      await pumpMenuContent(tester, vm);

      expect(
        find.text('2 recept dolda på grund av dina allergival'),
        findsOneWidget,
      );
      expect(find.textContaining('hushållets allergier'), findsNothing);
      expect(find.text('ALLERGENER EJ KONTROLLERADE'), findsNothing);
    },
  );

  testWidgets(
    'an incomplete household roster warns instead of attributing the '
    'shrink to the family allergies',
    (tester) async {
      final vm = vmWith(
        hiddenCount: 2,
        prefSource: MenuPrefSource.householdIncomplete,
        unknownSoft: false,
        recipe: RecipeFactory.build(id: 'r1', title: 'Köttbullar'),
      );

      await pumpMenuContent(tester, vm);

      expect(
        find.text(
          'Vi kunde inte läsa alla i hushållet just nu, så listan över '
          'allergier kan vara ofullständig.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('hushållets allergier'), findsNothing);

      // Pins the two design-system tokens, because six green tests once
      // shipped this row's icon in the hard-error rust and its text in muted
      // grey: the gold is icon-only, and small text on cream needs
      // onWarningContainer for WCAG AA.
      final icon = tester.widget<Icon>(find.byIcon(ButleryIcons.triangleAlert));
      expect(icon.color, ModeColors.light.warning);
      final warningText = tester.widget<Text>(
        find.textContaining('listan över allergier kan vara ofullständig'),
      );
      expect(
        warningText.style?.color,
        ModeColors.light.onWarningContainer,
      );
    },
  );

  testWidgets(
    'the roster warning is keyed to the roster, not the hidden count — it '
    'shows even when nothing was hidden',
    (tester) async {
      final vm = vmWith(
        hiddenCount: 0,
        prefSource: MenuPrefSource.householdIncomplete,
        unknownSoft: false,
        recipe: RecipeFactory.build(id: 'r1', title: 'Köttbullar'),
      );

      await pumpMenuContent(tester, vm);

      expect(
        find.textContaining('listan över allergier kan vara ofullständig'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    "an incomplete who's-eating union shows the same roster warning "
    '(BUT-2076)',
    (tester) async {
      final vm = vmWith(
        hiddenCount: 2,
        prefSource: MenuPrefSource.presentIncomplete,
        unknownSoft: false,
        recipe: RecipeFactory.build(id: 'r1', title: 'Köttbullar'),
      );

      await pumpMenuContent(tester, vm);

      expect(
        find.textContaining('listan över allergier kan vara ofullständig'),
        findsOneWidget,
      );
      expect(find.textContaining('hushållets allergier'), findsNothing);
    },
  );

  testWidgets(
    'no hint row at all when nothing was hidden',
    (tester) async {
      final vm = vmWith(
        hiddenCount: 0,
        prefSource: MenuPrefSource.household,
        unknownSoft: false,
        recipe: RecipeFactory.build(id: 'r1', title: 'Köttbullar'),
      );

      await pumpMenuContent(tester, vm);

      expect(find.textContaining('dolda'), findsNothing);
      expect(find.textContaining('dolt'), findsNothing);
    },
  );

  group('BUT-1820: the generation error', () {
    _FakeMenuViewModel errorVm(MenuPrefSource prefSource) {
      final vm = _FakeMenuViewModel();
      when(() => vm.hasError).thenReturn(true);
      when(() => vm.error).thenReturn(
        'Inga recept tillgängliga. Lägg till recept först.',
      );
      when(() => vm.hiddenPrefSource).thenReturn(prefSource);
      return vm;
    }

    testWidgets(
      'names the unreadable household member when the roster was incomplete',
      (tester) async {
        await pumpMenuContent(
          tester,
          errorVm(MenuPrefSource.householdIncomplete),
        );

        expect(
          find.textContaining('Lägg till recept först.'),
          findsOneWidget,
        );
        expect(
          find.textContaining('listan över allergier kan vara ofullständig'),
          findsOneWidget,
        );
      },
    );

    testWidgets('stays as it was for a complete household', (tester) async {
      await pumpMenuContent(tester, errorVm(MenuPrefSource.household));

      expect(find.textContaining('Lägg till recept först.'), findsOneWidget);
      expect(
        find.textContaining('listan över allergier kan vara ofullständig'),
        findsNothing,
      );
    });
  });
}
