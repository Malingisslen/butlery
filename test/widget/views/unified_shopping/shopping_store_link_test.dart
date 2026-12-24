/// The store choice under the list header is one underlined link, not a chip.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/shopping_store.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/views/unified_shopping/widgets/store_bar.dart';

class _MockVm extends Mock implements UnifiedShoppingViewModel {}

class _FakeList extends Fake implements UnifiedShoppingList {
  @override
  String get id => 'list';
}

void main() {
  late _MockVm vm;
  final l10n = AppLocalizationsSv();
  const link = ValueKey('shopping-store-link');

  setUp(() {
    vm = _MockVm();
    when(() => vm.activeList).thenReturn(_FakeList());
    when(() => vm.shoppingStores).thenReturn(const []);
  });

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      locale: const Locale('sv'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: AppTheme.lightTheme,
      home: Scaffold(body: ShoppingStoreBar(viewModel: vm)),
    ),
  );

  Text label(WidgetTester tester) => tester.widget<Text>(
    find.descendant(of: find.byKey(link), matching: find.byType(Text)),
  );

  testWidgets('with no store the link says Välj butik, underlined, and '
      'opens the picker', (tester) async {
    when(() => vm.activeStore).thenReturn(null);
    await pump(tester);

    expect(label(tester).data, l10n.shoppingStoreChipNone);
    expect(label(tester).data, 'Välj butik');
    expect(label(tester).style?.decoration, TextDecoration.underline);

    await tester.tap(find.byKey(link));
    await tester.pumpAndSettle();

    expect(find.text(l10n.shoppingStorePickerTitle), findsOneWidget);
  });

  testWidgets('a store that could not be saved says so and keeps the picker', (
    tester,
  ) async {
    when(() => vm.activeStore).thenReturn(null);
    when(
      () => vm.addStoreAndSelect(any(), listId: any(named: 'listId')),
    ).thenAnswer((_) async => false);
    await pump(tester);

    await tester.tap(find.byKey(link));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.shoppingStoreAdd));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Willys');
    await tester.tap(find.text(l10n.commonCreate));
    await tester.pumpAndSettle();

    expect(find.text(l10n.shoppingStoreCouldNotAdd), findsOneWidget);
    expect(find.text(l10n.shoppingStorePickerTitle), findsOneWidget);
  });

  group('a change that was not saved says so and keeps the picker', () {
    const ica = ShoppingStore(id: 's1', name: 'Ica');

    Future<void> openPicker(WidgetTester tester) async {
      when(() => vm.activeStore).thenReturn(ica);
      when(() => vm.storeFor(any())).thenReturn(ica);
      when(() => vm.shoppingStores).thenReturn(const [ica]);
      await pump(tester);
      await tester.tap(find.byKey(link));
      await tester.pumpAndSettle();
    }

    void expectToldAndOpen() {
      expect(find.text(l10n.settingsSaveFailed), findsOneWidget);
      expect(find.text(l10n.shoppingStoreAdd), findsOneWidget);
    }

    for (final (row, id) in [('Ica', 's1'), (l10n.shoppingStoreNone, null)]) {
      testWidgets('picking $row', (tester) async {
        when(
          () => vm.selectStore(id, listId: 'list'),
        ).thenAnswer((_) async => false);
        await openPicker(tester);
        await tester.tap(find.text(row));
        await tester.pumpAndSettle();
        expectToldAndOpen();
      });
    }

    testWidgets('removing a store', (tester) async {
      when(() => vm.deleteStore('s1')).thenAnswer((_) async => false);
      await openPicker(tester);
      await tester.tap(
        find.bySemanticsLabel(l10n.shoppingStoreDeleteConfirm),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.shoppingStoreDeleteConfirm));
      await tester.pumpAndSettle();
      expectToldAndOpen();
    });

    testWidgets('a saved pick closes the picker', (tester) async {
      when(
        () => vm.selectStore('s1', listId: 'list'),
      ).thenAnswer((_) async => true);
      await openPicker(tester);
      await tester.tap(find.text('Ica'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.shoppingStoreAdd), findsNothing);
      expect(find.text(l10n.settingsSaveFailed), findsNothing);
    });
  });

  testWidgets('with a store the link names it', (tester) async {
    when(
      () => vm.activeStore,
    ).thenReturn(const ShoppingStore(id: 's1', name: 'Ica'));
    when(() => vm.shoppingStores).thenReturn(const [
      ShoppingStore(id: 's1', name: 'Ica'),
    ]);
    await pump(tester);

    expect(label(tester).data, l10n.shoppingStoreChip('Ica'));
    expect(label(tester).style?.decoration, TextDecoration.underline);
  });
}
