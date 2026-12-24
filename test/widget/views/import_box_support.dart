// Shared harness for the import_box_*_test.dart files: the real SmartImportView
// and view model over a mocked ImportManager.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/persistence/auto_save_manager.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/text_import_viewmodel.dart';

import '../../infrastructure/di/test_service_locator.dart';

class MockBoxImportManager extends Mock implements ImportManager {}

class MockTextImportViewModel extends Mock implements TextImportViewModel {}

class _MockUserService extends Mock implements UserService {}

/// The footer's button once the field holds something.
const importButton = ValueKey('test-smart-import-url');

/// The footer's button while the field is empty.
const pasteButton = ValueKey('test-import-box-paste');

/// A text view model that accepts any call and, by default, reads no recipe.
MockTextImportViewModel textImportMock({String inputText = ''}) {
  final vm = MockTextImportViewModel();
  when(() => vm.error).thenReturn(null);
  when(() => vm.hasError).thenReturn(false);
  when(() => vm.inputText).thenReturn(inputText);
  when(() => vm.isParsing).thenReturn(false);
  when(() => vm.parsedRecipe).thenReturn(null);
  when(() => vm.sourceUrl).thenReturn(null);
  when(() => vm.hasMultipleParsedRecipes).thenReturn(false);
  when(() => vm.relatedRecipeNames).thenReturn(const []);
  when(() => vm.parseText()).thenAnswer((_) async => false);
  return vm;
}

/// Registers what the box looks up and returns the import manager mock.
/// [ownerId] is the signed-in account the "Väntar" list is keyed by.
Future<MockBoxImportManager> setUpImportBox({
  String clipboard = '',
  Map<String, Object> prefs = const {},
  String? ownerId,
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  if (ownerId != null) {
    final before = AutoSaveManager.defaultOwnerIdProvider;
    AutoSaveManager.defaultOwnerIdProvider = () => ownerId;
    addTearDown(() => AutoSaveManager.defaultOwnerIdProvider = before);
  }
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') {
          return <String, dynamic>{'text': clipboard};
        }
        return null;
      });
  await TestServiceLocator.initialize();
  production.ServiceLocator.initialize(DIContainer());
  final manager = MockBoxImportManager();
  TestServiceLocator.registerMock<ImportManager>(manager);
  final userService = _MockUserService();
  when(
    () => userService.allergenPreferences,
  ).thenReturn(UserAllergenPreferences.defaults);
  TestServiceLocator.registerMock<UserService>(userService);
  return manager;
}

Future<void> tearDownImportBox() async {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, null);
  await TestServiceLocator.reset();
  production.ServiceLocator.reset();
}

/// Pumps [box] on a tall surface. Every route it pushes is put in [pushed].
Future<void> pumpImportBox(
  WidgetTester tester,
  Widget box, {
  List<RouteSettings>? pushed,
  ThemeData? theme,
  bool settle = true,
}) async {
  tester.view.physicalSize = const Size(900, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.lightTheme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('sv'),
      home: box,
      onGenerateRoute: (settings) {
        pushed?.add(settings);
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const Scaffold(body: Text('next')),
        );
      },
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

/// What the box's one field holds.
String fieldText(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).controller!.text;
