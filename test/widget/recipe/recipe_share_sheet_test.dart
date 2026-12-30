import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/recipe/recipe_share_sheet.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  Future<AppLocalizations> open(
    WidgetTester tester, {
    required VoidCallback? onFriends,
    required VoidCallback onExternal,
    VoidCallback? onCopyLink,
  }) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showRecipeShareSheet(
              context,
              onFriends: onFriends,
              onExternal: onExternal,
              onCopyLink: onCopyLink ?? () {},
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return AppLocalizations.of(tester.element(find.text('open')));
  }

  testWidgets('without friends sharing only the outside way is offered', (
    tester,
  ) async {
    var external = 0;
    final l10n = await open(
      tester,
      onFriends: null,
      onExternal: () => external++,
    );
    expect(find.text(l10n.recipeShareExternal), findsOneWidget);
    expect(find.text(l10n.recipeShareWithFriends), findsNothing);

    expect(find.byType(ButleryItemRow), findsNWidgets(2));
    await tester.tap(find.byType(ButleryItemRow).first);
    await tester.pumpAndSettle();
    expect(external, 1);
    expect(find.byType(ButleryItemRow), findsNothing);
  });

  testWidgets('with friends sharing both ways run their own callback', (
    tester,
  ) async {
    var friends = 0;
    var external = 0;
    final l10n = await open(
      tester,
      onFriends: () => friends++,
      onExternal: () => external++,
    );

    // U-13: the ways stand in the sheet's white card.
    expect(find.byType(ButlerySheetCard), findsOneWidget);
    expect(find.byType(ButleryItemRow), findsNWidgets(3));
    await tester.tap(find.byType(ButleryItemRow).first);
    await tester.pumpAndSettle();
    expect((friends, external), (1, 0));
    expect(find.text(l10n.recipeShareExternal), findsNothing);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.recipeShareExternal));
    await tester.pumpAndSettle();
    expect((friends, external), (1, 1));
    expect(find.text(l10n.recipeShareExternal), findsNothing);
  });

  testWidgets('"Kopiera länk" closes the sheet and copies once', (
    tester,
  ) async {
    var copied = 0;
    final l10n = await open(
      tester,
      onFriends: null,
      onExternal: () {},
      onCopyLink: () => copied++,
    );

    await tester.tap(find.text(l10n.recipeCopyLink));
    await tester.pumpAndSettle();
    expect(copied, 1);
    expect(find.text(l10n.recipeCopyLink), findsNothing);
  });

  testWidgets('the sheet is as high as its rows, not the screen', (
    tester,
  ) async {
    await open(tester, onFriends: null, onExternal: () {});

    final card = tester.getSize(find.byType(ButlerySheetCard));
    final rows = tester.getSize(find.byType(ButleryItemRow).first).height;
    // Two rows, the line between them and the card's own margin.
    expect(card.height, lessThan(rows * 2 + 16));
    expect(tester.getSize(find.byType(BottomSheet)).height, lessThan(300));
  });
}
