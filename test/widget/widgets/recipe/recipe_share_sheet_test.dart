/// "Dela" on a recipe: friends row only where the caller allows it.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/widgets/recipe/recipe_share_sheet.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

void main() {
  Future<AppLocalizations> openSheet(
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

  testWidgets('without onFriends only the external way to share is offered', (
    tester,
  ) async {
    var external = 0;
    final l10n = await openSheet(
      tester,
      onFriends: null,
      onExternal: () => external++,
    );

    expect(find.text(l10n.recipeShareExternal), findsOneWidget);
    expect(find.text(l10n.recipeShareWithFriends), findsNothing);

    await tester.tap(find.text(l10n.recipeShareExternal));
    await tester.pumpAndSettle();
    expect(external, 1);
  });

  testWidgets(
    'each row closes the sheet and calls only its own callback once',
    (
      tester,
    ) async {
      var friends = 0;
      var external = 0;
      final l10n = await openSheet(
        tester,
        onFriends: () => friends++,
        onExternal: () => external++,
      );

      await tester.tap(find.text(l10n.recipeShareWithFriends));
      await tester.pumpAndSettle();
      expect((friends, external), (1, 0));
      expect(find.text(l10n.recipeShareExternal), findsNothing);

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.recipeShareExternal));
      await tester.pumpAndSettle();
      expect((friends, external), (1, 1));
      expect(find.text(l10n.recipeShareExternal), findsNothing);
    },
  );

  testWidgets('"Kopiera länk" closes the sheet and copies once', (
    tester,
  ) async {
    var copied = 0;
    final l10n = await openSheet(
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
}
