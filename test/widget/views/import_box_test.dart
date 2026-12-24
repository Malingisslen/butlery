/// BUT-2484: the import screen is one box. What an empty box offers, the
/// "Väntar" list of links saved without a network, and which way the field's
/// content goes.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/waiting_links_store.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/viewmodels/text_import_viewmodel.dart';
import 'package:butlery/views/smart_import_view.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../test_support/base_unit_test.dart';
import 'import_box_support.dart';

/// A network the test can switch off and on.
class _FakeConnectivity extends ChangeNotifier
    implements ConnectivityMonitoringService {
  _FakeConnectivity({bool online = true}) : _online = online;

  bool _online;

  @override
  bool get isConnectedToInternet => _online;

  void setOnline(bool value) {
    _online = value;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _uid = 'uid-1';
const _first = 'https://www.ica.se/recept/pannkakor-1/';
const _second = 'https://www.arla.se/recept/kladdkaka/';
const _recipeWithLink =
    'Pannkakor\n3 dl mjöl\n6 dl mjölk\nVispa och stek.\nKälla: $_first';

void main() {
  late MockBoxImportManager importManager;
  late _FakeConnectivity connectivity;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Future<void> setUpBox({
    bool online = true,
    String clipboard = '',
    Map<String, Object> prefs = const {},
  }) async {
    importManager = await setUpImportBox(
      clipboard: clipboard,
      prefs: prefs,
      ownerId: _uid,
    );
    connectivity = _FakeConnectivity(online: online);
    TestServiceLocator.registerMock<ConnectivityMonitoringService>(
      connectivity,
    );
  }

  tearDown(tearDownImportBox);

  Future<List<String>> waiting() async => [
    for (final link in await WaitingLinksStore().load()) link.url,
  ];

  Future<void> save(List<String> links) async {
    for (final link in links) {
      await WaitingLinksStore().add(link);
    }
  }

  void answer(ImportManagerResult Function() result) {
    when(
      () => importManager.autoImport(
        any(),
        onProgress: any(named: 'onProgress'),
      ),
    ).thenAnswer((_) async => result());
  }

  List<Object?> fetched() => verify(
    () => importManager.autoImport(
      captureAny(),
      onProgress: any(named: 'onProgress'),
    ),
  ).captured;

  void verifyNothingFetched() => verifyNever(
    () => importManager.autoImport(any(), onProgress: any(named: 'onProgress')),
  );

  group('an empty box', () {
    testWidgets('offers Foto, Tala in, Fler sätt and Klistra in', (
      tester,
    ) async {
      await setUpBox();
      final pushed = <RouteSettings>[];
      await pumpImportBox(tester, const SmartImportView(), pushed: pushed);

      expect(find.text('Klistra in'), findsOneWidget);
      expect(find.byKey(importButton), findsNothing);
      expect(find.text('Väntar'), findsNothing);

      for (final label in ['Foto', 'Tala in', 'Butlerys recept', 'Från fil']) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.text('next'))).pop();
        await tester.pumpAndSettle();
      }

      expect(pushed.map((r) => r.name), [
        Routes.photoImport,
        Routes.voiceImport,
        Routes.importFromArchive,
        Routes.fileImport,
      ]);
    });

    testWidgets('Klistra in fills the field and turns into Importera, and the '
        'other ways step aside', (tester) async {
      await setUpBox(clipboard: 'Pannkakor med sylt');
      await pumpImportBox(tester, const SmartImportView());

      await tester.tap(find.byKey(pasteButton));
      await tester.pumpAndSettle();

      expect(fieldText(tester), 'Pannkakor med sylt');
      expect(find.byKey(importButton), findsOneWidget);
      expect(find.text('Klistra in'), findsNothing);
      expect(find.text('Foto'), findsNothing);
      expect(find.text('Tala in'), findsNothing);
      expect(find.text('Från fil'), findsNothing);
      verifyNothingFetched();
    });
  });

  group('Väntar', () {
    testWidgets('lists a saved link without fetching it offline, and it can be '
        'removed', (tester) async {
      await setUpBox(online: false);
      await save([_first]);
      await pumpImportBox(tester, const SmartImportView());

      expect(find.text('Väntar'.toUpperCase()), findsOneWidget);
      expect(find.text('ica.se'), findsOneWidget);
      expect(find.text('Hämtas när du har nät igen'), findsOneWidget);
      verifyNothingFetched();

      await tester.tap(find.byTooltip('Ta bort länken från ica.se'));
      await tester.pumpAndSettle();

      expect(find.text('ica.se'), findsNothing);
      expect(await waiting(), isEmpty);
    });

    testWidgets('the oldest link is fetched by itself when the box opens '
        'online, and stays in the list when it gives nothing', (tester) async {
      await setUpBox();
      await save([_first, _second]);
      answer(() => ImportManagerResult.failure('nej'));

      await pumpImportBox(tester, const SmartImportView());

      expect(fetched(), [_first]);
      expect(await waiting(), [_first, _second]);
    });

    testWidgets('a link is tried by itself once per opening', (tester) async {
      await setUpBox();
      await save([_first]);
      // A throw gives the link no answer, so it stays in the list.
      answer(() => throw Exception('boom'));
      await pumpImportBox(tester, const SmartImportView());
      await tester.tap(find.byTooltip('Rensa'));
      await tester.pumpAndSettle();

      connectivity.setOnline(false);
      connectivity.setOnline(true);
      await tester.pumpAndSettle();

      expect(fetched(), [_first]);
      expect(await waiting(), [_first]);
      expect(fieldText(tester), isEmpty);
    });

    testWidgets('a waiting row is the way to try the link again', (
      tester,
    ) async {
      await setUpBox();
      await save([_first]);
      answer(() => throw Exception('boom'));
      await pumpImportBox(tester, const SmartImportView());
      await tester.tap(find.byTooltip('Rensa'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('ica.se'));
      await tester.pumpAndSettle();

      expect(fetched(), [_first, _first]);
      expect(fieldText(tester), _first);
    });

    testWidgets('is fetched when the network comes back to an idle box', (
      tester,
    ) async {
      await setUpBox(online: false);
      await save([_first]);
      answer(() => ImportManagerResult.failure('nej'));
      await pumpImportBox(tester, const SmartImportView());
      verifyNothingFetched();

      connectivity.setOnline(true);
      await tester.pumpAndSettle();

      expect(fetched(), [_first]);
    });

    testWidgets('is left waiting while the field holds a draft', (
      tester,
    ) async {
      await setUpBox(
        prefs: {
          'text_import_draft_v1': 'Gamla bullar',
          // A draft with no owner is deleted unread.
          'text_import_draft_v1.owner': _uid,
        },
      );
      await save([_first]);

      await pumpImportBox(tester, const SmartImportView());
      connectivity.setOnline(false);
      connectivity.setOnline(true);
      await tester.pumpAndSettle();

      verifyNothingFetched();
      expect(fieldText(tester), 'Gamla bullar');
      expect(await waiting(), [_first]);
    });

    testWidgets('an offline link is saved, said so, and the field cleared', (
      tester,
    ) async {
      await setUpBox(online: false);
      await pumpImportBox(tester, const SmartImportView());
      await tester.enterText(find.byType(TextField), _first);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(importButton));
      await tester.pumpAndSettle();

      expect(find.text('Inget nät. Länken är sparad.'), findsOneWidget);
      expect(fieldText(tester), isEmpty);
      expect(await waiting(), [_first]);
      expect(find.text('ica.se'), findsOneWidget);
      verifyNothingFetched();
    });
  });

  group('which way the field goes', () {
    late MockTextImportViewModel textVm;

    Future<void> importPasted(WidgetTester tester, String text) async {
      await setUpBox();
      textVm = textImportMock(inputText: text);
      TestServiceLocator.registerMock<TextImportViewModel>(textVm);
      answer(() => ImportManagerResult.failure('nej'));
      await pumpImportBox(tester, const SmartImportView());
      await tester.enterText(find.byType(TextField), text);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(importButton));
      await tester.pumpAndSettle();
    }

    testWidgets('a link with a short blurb is imported as the link alone', (
      tester,
    ) async {
      await importPasted(tester, 'Kolla in det här! $_first');

      expect(fetched(), [_first]);
      expect(fieldText(tester), _first);
      verifyNever(() => textVm.parseText());
    });

    testWidgets('recipe text with a link is read as text and keeps the link as '
        'its source', (tester) async {
      await importPasted(tester, _recipeWithLink);

      verifyNothingFetched();
      verify(
        () => textVm.updateTextAndSource(_recipeWithLink, sourceUrl: _first),
      ).called(1);
      verify(() => textVm.parseText()).called(1);
    });

    testWidgets('a recipe whose first line is a link is read as text', (
      tester,
    ) async {
      const text = '$_first\nPannkakor\n3 dl mjöl\n6 dl mjölk\nVispa och stek.';

      await importPasted(tester, text);

      verifyNothingFetched();
      verify(
        () => textVm.updateTextAndSource(text, sourceUrl: _first),
      ).called(1);
      verify(() => textVm.parseText()).called(1);
    });

    testWidgets('a recipe without a link does not get the source of the one '
        'before it', (tester) async {
      const other = 'Våfflor\n3 dl mjöl\n4 dl mjölk\nVispa och grädda.';
      await setUpBox();
      textVm = textImportMock(inputText: _recipeWithLink);
      // Like the real view model, a null source leaves the old one in place.
      String? source;
      when(
        () => textVm.updateTextAndSource(
          any(),
          sourceUrl: any(named: 'sourceUrl'),
        ),
      ).thenAnswer((call) {
        source = call.namedArguments[#sourceUrl] as String? ?? source;
      });
      when(() => textVm.setSourceUrl(any())).thenAnswer((call) {
        source = call.positionalArguments.single as String?;
      });
      TestServiceLocator.registerMock<TextImportViewModel>(textVm);
      await pumpImportBox(tester, const SmartImportView());

      Future<void> import(String text) async {
        await tester.enterText(find.byType(TextField), text);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(importButton));
        await tester.pumpAndSettle();
      }

      await import(_recipeWithLink);
      expect(source, _first);
      await tester.tap(find.byTooltip('Rensa'));
      await tester.pumpAndSettle();
      when(() => textVm.inputText).thenReturn(other);
      await import(other);

      verify(() => textVm.parseText()).called(2);
      expect(source, isNull);
    });
  });

  group('opened from a photo that read no text', () {
    const box = SmartImportView(initialText: '', continuesImport: true);

    testWidgets('a typed link goes to the link import', (tester) async {
      await setUpBox();
      answer(() => ImportManagerResult.failure('nej'));
      await pumpImportBox(tester, box);

      await tester.enterText(find.byType(TextField), _first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(importButton));
      await tester.pumpAndSettle();

      expect(fetched(), [_first]);
    });

    testWidgets('a waiting link goes to the link import', (tester) async {
      await setUpBox();
      await save([_first]);
      answer(() => ImportManagerResult.failure('nej'));

      await pumpImportBox(tester, box);

      expect(fetched(), [_first]);
    });
  });
}
