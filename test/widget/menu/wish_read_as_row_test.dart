// Variant A (Malin 2026-12-24): "Läste snabt som snabbt" under the field.
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/widgets/menu/wish_read_as_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  const snabbt = WishSlip(typed: 'snabt', read: 'snabbt');
  const fredag = WishSlip(typed: 'fredga', read: 'fredag');
  const pasta = WishSlip(typed: 'pasat', read: 'pasta');

  Future<List<WishSlip>> pump(WidgetTester tester, List<WishSlip> slips) async {
    final edited = <WishSlip>[];
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Scaffold(
          body: WishReadAsRow(slips: slips, onEdit: edited.add),
        ),
      ),
    );
    return edited;
  }

  testWidgets('names one word', (tester) async {
    await pump(tester, [snabbt]);
    expect(
      find.text('Läste snabt som snabbt', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('lists several', (tester) async {
    await pump(tester, [snabbt, fredag, pasta]);
    expect(
      find.text(
        'Läste snabt som snabbt, fredga som fredag och pasat som pasta',
        findRichText: true,
      ),
      findsOneWidget,
    );
  });

  testWidgets('"Ändra" is for the first word', (tester) async {
    final edited = await pump(tester, [snabbt, fredag]);
    await tester.tap(find.text('Ändra'));
    expect(edited.single.typed, 'snabt');
  });
}
