import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/widgets/menu/dish_wishes/dish_wishes_coming_along_line.dart';
import 'package:butlery/widgets/menu/next_week/next_week_choice_card.dart';
import 'package:butlery/widgets/menu/next_week/next_week_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';

class _MockNextWeek extends Mock implements NextWeekService {}

Recipe _recipe(String title) => Recipe.personal(
  title: title,
  description: '',
  mealType: 'middag',
  ingredients: const [],
  instructions: const [],
);

void main() {
  late _MockNextWeek service;

  setUpAll(() => registerFallbackValue(_recipe('x')));

  setUp(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    service = _MockNextWeek();
    TestServiceLocator.registerSingleton<NextWeekService>(service);
  });
  tearDown(TestServiceLocator.reset);

  Future<void> pumpCard(WidgetTester tester, ValueChanged<bool> onPick) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: NextWeekChoiceCard(recipe: _recipe('Linssoppa'), onPick: onPick),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('an unmarked recipe offers to take it next week', (tester) async {
    when(() => service.canMark(any())).thenAnswer((_) async => true);
    when(() => service.isMarked(any())).thenAnswer((_) async => false);
    bool? picked;
    await pumpCard(tester, (mark) => picked = mark);

    expect(find.text('Appen väljer dag'), findsOneWidget);
    await tester.tap(find.text('Ta med nästa vecka'));
    expect(picked, true);
  });

  testWidgets('a marked recipe offers to take the mark back', (tester) async {
    when(() => service.canMark(any())).thenAnswer((_) async => true);
    when(() => service.isMarked(any())).thenAnswer((_) async => true);
    bool? picked;
    await pumpCard(tester, (mark) => picked = mark);

    await tester.tap(find.text('Tas med nästa vecka'));
    expect(picked, false);
  });

  testWidgets('nothing is drawn where the recipe cannot be asked for', (
    tester,
  ) async {
    when(() => service.canMark(any())).thenAnswer((_) async => false);
    await pumpCard(tester, (_) {});
    expect(find.byKey(NextWeekChoiceCard.rowKey), findsNothing);
  });

  testWidgets('the page without a household lists the marked recipes, and the '
      'cross takes one off', (tester) async {
    var marked = [_recipe('Linssoppa')];
    when(() => service.ownMarked()).thenAnswer((_) => marked);
    when(() => service.unmark(any())).thenAnswer((_) async {
      marked = [];
      return NextWeekUndo.undone;
    });
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: NextWeekPage(service: service),
        wrapInScaffold: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Linssoppa'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Ta bort Linssoppa'));
    await tester.pumpAndSettle();
    expect(find.text('Linssoppa'), findsNothing);
    expect(find.text('Inga önskningar än'), findsOneWidget);
  });

  testWidgets('the line after a suggestion names what did not come along', (
    tester,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: const DishWishesComingAlongLine(
          count: 1,
          waiting: ['Linssoppa'],
          unsuited: ['Räkpasta'],
          weekIsEmpty: false,
        ),
      ),
    );
    expect(
      find.text(
        '1 önskning kommer med\n'
        'Linssoppa fick inte plats och väntar\n'
        'Räkpasta passar inte alla som äter',
      ),
      findsOneWidget,
    );
  });
}
