/// Handing a photographed page's recipe back to the dish: one recipe is
/// returned as it is, a title matching the part wins, anything else asks
/// which recipe it is, and cancelling the question keeps the photo screen open.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/photo_import_viewmodel.dart';
import 'package:butlery/widgets/import/photo_part_handback.dart';

class _FakeViewModel extends ChangeNotifier implements PhotoImportViewModel {
  _FakeViewModel(this.recipes);

  final List<Recipe> recipes;

  @override
  List<Recipe> get parsedRecipes => recipes;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Recipe _recipe(String title) => Recipe(
  core: RecipeCore(
    id: 'id_$title',
    title: title,
    description: '',
    ingredients: const ['1 dl mjölk'],
    instructions: const ['Rör.'],
    mealType: 'Dessert',
  ),
  type: RecipeType.personal,
);

const _args = PhotoPartRouteArgs(name: 'Vaniljkräm', dish: 'Prinsesstårta');

void main() {
  late AppLocalizations sv;
  Object? result;
  var closed = false;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sv = await AppLocalizations.delegate.load(const Locale('sv'));
  });

  Future<void> pumpFinish(
    WidgetTester tester,
    List<Recipe> recipes, {
    double textScale = 1,
  }) async {
    result = null;
    closed = false;
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final vm = _FakeViewModel(recipes);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.push<Object?>(
                context,
                MaterialPageRoute(
                  builder: (_) => Builder(
                    builder: (inner) => TextButton(
                      onPressed: () =>
                          PhotoPartHandback.finish(inner, vm, _args),
                      child: const Text('klar'),
                    ),
                  ),
                ),
              );
              closed = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('klar'));
    await tester.pumpAndSettle();
  }

  testWidgets('one recipe is handed back without a question', (tester) async {
    final only = _recipe('Något helt annat');
    await pumpFinish(tester, [only]);

    expect(find.text(sv.missingPartPhotoWhich('Vaniljkräm')), findsNothing);
    expect((result! as PhotoPartRead).recipe, same(only));
  });

  testWidgets('a page that gave no recipe hands back write-it-in and asks '
      'nothing', (tester) async {
    await pumpFinish(tester, const []);

    expect(result, isA<PhotoPartWriteIn>());
    expect(closed, isTrue);
    expect(find.text(sv.missingPartPhotoWhich('Vaniljkräm')), findsNothing);
  });

  testWidgets('with several recipes the one named like the part is chosen', (
    tester,
  ) async {
    final cream = _recipe('Vaniljkräm');
    await pumpFinish(tester, [_recipe('Kladdkaka'), cream, _recipe('Våfflor')]);

    expect(find.text(sv.missingPartPhotoWhich('Vaniljkräm')), findsNothing);
    expect((result! as PhotoPartRead).recipe, same(cream));
  });

  testWidgets('with no title matching the part the user is asked, and the '
      'chosen recipe is handed back', (tester) async {
    final second = _recipe('Våfflor');
    await pumpFinish(tester, [_recipe('Kladdkaka'), second]);

    expect(find.text(sv.missingPartPhotoWhich('Vaniljkräm')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('photo_part_choice_1')));
    await tester.pumpAndSettle();

    expect((result! as PhotoPartRead).recipe, same(second));
  });

  testWidgets('cancelling the question leaves the photo screen open', (
    tester,
  ) async {
    await pumpFinish(tester, [_recipe('Kladdkaka'), _recipe('Våfflor')]);

    await tester.tap(find.byKey(const ValueKey('photo_part_choice_cancel')));
    await tester.pumpAndSettle();

    expect(find.text(sv.missingPartPhotoWhich('Vaniljkräm')), findsNothing);
    expect(find.text('klar'), findsOneWidget);
    expect(closed, isFalse);
  });

  testWidgets('the question holds at text scale 2.0 and its rows are tall '
      'enough to tap', (tester) async {
    await pumpFinish(tester, [
      _recipe('Kladdkaka'),
      _recipe('Våfflor'),
    ], textScale: 2);

    expect(tester.takeException(), isNull);
    final row = tester.getSize(
      find.byKey(const ValueKey('photo_part_choice_0')),
    );
    expect(row.height, greaterThanOrEqualTo(48));
  });
}
