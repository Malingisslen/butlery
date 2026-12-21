import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/recipe/recipe_share_sheet.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  Future<void> open(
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
  }

  testWidgets('without friends sharing only the outside way is offered', (
    tester,
  ) async {
    var external = 0;
    await open(tester, onFriends: null, onExternal: () => external++);

    expect(find.byType(OutlinedButton), findsNWidgets(2));
    await tester.tap(find.byType(OutlinedButton).first);
    await tester.pumpAndSettle();
    expect(external, 1);
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets('with friends sharing both ways run their own callback', (
    tester,
  ) async {
    var friends = 0;
    var external = 0;
    await open(
      tester,
      onFriends: () => friends++,
      onExternal: () => external++,
    );

    expect(find.byType(OutlinedButton), findsNWidgets(3));
    await tester.tap(find.byType(OutlinedButton).first);
    await tester.pumpAndSettle();
    expect((friends, external), (1, 0));
  });
}
