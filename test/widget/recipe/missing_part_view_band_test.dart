/// BUT-2518/2519 del 5: the owner's recipe view names the part that is
/// missing and opens the editor from it.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/widgets/recipe/missing_part_view_band.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  const missing = EmbeddedPart(
    heading: 'Vaniljkräm',
    sourceTitle: 'vaniljkräm',
    status: EmbeddedPartStatus.missing,
  );
  const ready = EmbeddedPart(
    heading: 'Tårtbotten',
    sourceTitle: 'Tårtbotten',
    status: EmbeddedPartStatus.ready,
  );

  Future<void> pump(
    WidgetTester tester,
    List<EmbeddedPart> parts,
    VoidCallback onAdd, {
    double scale = 1,
    VoidCallback? onManageTags,
  }) => tester.pumpWidget(
    createLocalizedTestApp(
      child: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: MissingPartViewBand(
              parts: parts,
              onAddNow: onAdd,
              onManageTags: onManageTags,
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('names the missing part and opens the editor on tap', (
    tester,
  ) async {
    var opened = 0;
    await pump(tester, [ready, missing], () => opened++);
    expect(
      find.text('Vaniljkräm saknas, så allergierna kan inte kontrolleras.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Lägg in nu'));
    expect(opened, 1);
  });

  testWidgets('an unread food is told and leads to Hantera taggar', (
    tester,
  ) async {
    var added = 0;
    var managed = 0;
    await pump(
      tester,
      [EmbeddedPart.unreadFood],
      () => added++,
      onManageTags: () => managed++,
    );
    expect(
      find.text(
        'Vi kan ha missat en ingrediens, så du behöver kontrollera '
        'allergierna själv.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Hantera taggar'));
    expect((added, managed), (0, 1));
  });

  testWidgets('a missing part goes before an unread food', (tester) async {
    await pump(tester, [EmbeddedPart.unreadFood, missing], () {});
    expect(find.text('Lägg in nu'), findsOneWidget);
    expect(find.text('Hantera taggar'), findsNothing);
  });

  testWidgets('says nothing when no part is missing', (tester) async {
    await pump(tester, [ready], () {});
    expect(find.text('Lägg in nu'), findsNothing);
  });

  testWidgets('fits at text scale 2.0 with a 48 dp tap target', (tester) async {
    await pump(tester, [missing], () {}, scale: 2);
    expect(tester.takeException(), isNull);
    expect(
      tester
          .getSize(find.byKey(const ValueKey('missing_part_view_action')))
          .height,
      greaterThanOrEqualTo(48),
    );
  });
}
