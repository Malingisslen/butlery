/// BUT-2530: the week menu's bottom row. The main button follows the week on
/// screen, the cart always stands in the same corner, and nothing clips at
/// 320 dp and 200 % text.
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_footer_row.dart';
import 'package:butlery/widgets/common/buttons/butlery_cart_fab.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/menu/menu_placement_footer.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

const _generateKey = ValueKey('test-veckomeny-generate');
const _cartKey = ValueKey('cart');

class _Offline extends ChangeNotifier implements OfflineService {
  @override
  bool get isOnline => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<void> pump(
    WidgetTester tester,
    WeekFillState state, {
    double width = 412,
    double textScale = 1,
    bool unplaced = false,
    VoidCallback? onMain,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: VeckomenyFooterRow(
              cart: ButleryCartFab(
                key: _cartKey,
                semanticLabel: 'Till inköpslistan',
                onPressed: () {},
              ),
              weekState: state,
              onMainAction: onMain ?? () {},
              unplaced: unplaced,
              onPlaceAuto: () {},
              onPlaceManual: () {},
            ),
          ),
        ),
      ),
    );
  }

  final generateButton = find.descendant(
    of: find.byKey(_generateKey),
    matching: find.byType(FilledButton),
  );

  group('which button the week gets', () {
    testWidgets('an empty week: Föreslå veckomeny and the cart', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await pump(tester, WeekFillState.empty, onMain: () => taps++);
      try {
        expect(
          tester
              .getSemantics(generateButton)
              .getSemanticsData()
              .hasAction(SemanticsAction.tap),
          isTrue,
          reason: 'online the button is offered as tappable',
        );
      } finally {
        handle.dispose();
      }

      expect(find.text('Föreslå veckomeny'), findsOneWidget);
      expect(find.byType(HeroButton), findsOneWidget);
      expect(find.byKey(_cartKey), findsOneWidget);
      await tester.tap(find.byKey(_generateKey));
      expect(taps, 1);
    });

    testWidgets('a partly filled week: Fyll i resten av veckan', (
      tester,
    ) async {
      await pump(tester, WeekFillState.partial);

      expect(find.text('Fyll i resten av veckan'), findsOneWidget);
      expect(find.text('Föreslå veckomeny'), findsNothing);
    });

    for (final state in [
      WeekFillState.full,
      WeekFillState.past,
      WeekFillState.unknown,
    ]) {
      testWidgets('a $state week: the cart alone', (tester) async {
        await pump(tester, state);

        expect(find.byType(HeroButton), findsNothing);
        expect(find.byKey(_cartKey), findsOneWidget);
      });
    }

    testWidgets('an unplaced suggestion: the placement choice, not the main '
        'button', (tester) async {
      await pump(tester, WeekFillState.partial, unplaced: true);

      expect(find.byType(MenuPlacementChoiceFooter), findsOneWidget);
      expect(find.byKey(_generateKey), findsNothing);
      expect(find.byKey(_cartKey), findsOneWidget);
    });
  });

  testWidgets('the cart reads after the button', (tester) async {
    await pump(tester, WeekFillState.partial);

    final button = tester.getTopLeft(find.byKey(_generateKey));
    final cart = tester.getTopLeft(find.byKey(_cartKey));
    expect(cart.dx, greaterThan(button.dx));
  });

  testWidgets('the cart keeps its right edge in every state', (tester) async {
    final edges = <double>{};
    for (final state in [
      WeekFillState.empty,
      WeekFillState.partial,
      WeekFillState.full,
    ]) {
      await pump(tester, state);
      edges.add(tester.getRect(find.byKey(_cartKey)).right);
    }
    expect(edges, hasLength(1));
  });

  testWidgets('320 dp and 200 % text: the name wraps, nothing clips', (
    tester,
  ) async {
    await pump(tester, WeekFillState.partial, width: 320, textScale: 2);

    expect(tester.takeException(), isNull);
    final text = tester.widget<Text>(
      find.descendant(
        of: find.byKey(_generateKey),
        matching: find.text('Fyll i resten av veckan'),
      ),
    );
    expect(text.overflow, isNot(TextOverflow.ellipsis));
    final button = tester.getRect(find.byType(HeroButton));
    final cart = tester.getRect(find.byKey(_cartKey));
    expect(button.right, lessThanOrEqualTo(cart.left));
    expect(cart.right, lessThanOrEqualTo(320));
    expect(cart.size, const Size(48, 48));
    // Two lines at least: the button grew taller than at 1x.
    expect(button.height, greaterThan(48));
  });

  group('offline', () {
    setUp(() async {
      await GetIt.instance.reset();
      GetIt.instance.registerSingleton<OfflineService>(_Offline());
      prod.ServiceLocator.initialize(DIContainer());
    });

    tearDown(() async {
      prod.ServiceLocator.reset();
      await GetIt.instance.reset();
    });

    testWidgets('the main button is off and a tap starts nothing', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await pump(tester, WeekFillState.partial, onMain: () => taps++);

      try {
        expect(
          tester
              .getSemantics(generateButton)
              .getSemanticsData()
              .hasAction(SemanticsAction.tap),
          isFalse,
          reason: 'a screen reader is not offered a tap while offline',
        );
      } finally {
        handle.dispose();
      }
      await tester.tap(find.byKey(_generateKey), warnIfMissed: false);
      expect(taps, 0);
    });
  });
}
