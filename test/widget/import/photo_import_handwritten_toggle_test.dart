// test/widget/import/photo_import_handwritten_toggle_test.dart
//
// BUT-684 (client half): the handwritten-recipe toggle on the photo-import
// screen. Proves the control renders, defaults OFF, and that flipping it flows
// straight into PhotoImportViewModel.setHandwritten — the VM state that the
// import pipeline reads to pass isHandwritten:true to the OCR call. The
// VM→autoImport→ocrRecipeImage half is pinned in
// test/unit/viewmodels/photo_import_viewmodel_test.dart and the LLM/service
// tests; this pins the UI→VM wiring.

library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as app_provider;
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/photo_import/photo_import_ai_offer_mixin.dart';
import 'package:butlery/viewmodels/photo_import_viewmodel.dart';
import 'package:butlery/viewmodels/photo_import/photo_import_draft.dart';
import 'package:butlery/views/photo_import_view.dart';
import 'package:butlery/widgets/common/layout/status_indicators.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/helpers/offline_banner_support.dart';

/// Minimal fake exposing just the surface PhotoImportView reads when there's
/// no image yet, plus a REAL isHandwritten field + setHandwritten so a tap on
/// the switch actually mutates state (the behaviour under test).
class _FakePhotoImportViewModel extends ChangeNotifier
    implements PhotoImportViewModel {
  @override
  int get droppedRecipeCount => 0;

  @override
  bool get canAskAiToRead => false;

  @override
  Future<void> askAiToRead() async {}

  _FakePhotoImportViewModel({
    this.canToggleHandwritten = true,
    this.hasImage = true,
  });

  bool _isHandwritten = false;

  /// Mirrors the real VM: canToggleHandwritten == !isProcessing (false only
  /// while an import is in flight — no capture-lock).
  @override
  final bool canToggleHandwritten;

  @override
  bool get isHandwritten => _isHandwritten;

  @override
  void setHandwritten(bool value) {
    if (_isHandwritten == value || !canToggleHandwritten) return;
    _isHandwritten = value;
    notifyListeners();
  }

  @override
  String? consumeInfoMessage() => null;

  @override
  int pageCount = 0;

  int picks = 0;

  @override
  Future<void> pickImageFromCamera() async => picks++;

  @override
  final bool hasImage;

  @override
  bool get hasOcrResult => false;

  @override
  bool get isProcessing => false;

  @override
  PhotoAiOfferReason? get aiOffer => null;

  @override
  bool get aiConsentAlreadyGiven => false;

  @override
  bool get hasError => false;

  @override
  String? get error => null;

  @override
  bool get canRetryOcr => false;

  @override
  double? get qualityScore => null;

  @override
  double? get confidence => null;

  @override
  bool get hasMultipleRecipes => false;

  @override
  List<Recipe> get parsedRecipes => const <Recipe>[];

  @override
  List<String>? get recommendations => null;

  @override
  String get ocrText => '';

  @override
  Uint8List? get imageBytes => hasImage
      ? base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        )
      : null;

  @override
  List<Uint8List> get pageImages => hasImage ? [imageBytes!] : const [];

  @override
  bool get hasMultiplePages => false;

  @override
  bool get canAddPage => false;

  @override
  bool get hasHeirloomContent => false;

  @override
  bool get isHeirloom => false;

  @override
  String get heirloomWriterName => '';

  @override
  int? get heirloomYear => null;

  @override
  String get heirloomNote => '';

  // Post-frame draft-restore check: no draft in this scenario.
  @override
  Future<PhotoImportDraft?> loadPersistedDraft() async => null;

  // P6-U07 / Q4-04: the view wires the permission resolver and reads the
  // permission notice and the pages waiting for "Läs av".
  @override
  PhotoPermissionResolver? permissionResolver;

  @override
  PhotoPermissionNotice? get permissionNotice => null;

  @override
  int get unreadPageCount => 0;

  @override
  bool get canReadPages => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakePhotoImportViewModel fakeVm;

  void registerFake(_FakePhotoImportViewModel vm) {
    final getIt = GetIt.instance;
    if (getIt.isRegistered<PhotoImportViewModel>()) {
      getIt.unregister<PhotoImportViewModel>();
    }
    getIt.registerFactory<PhotoImportViewModel>(() => vm);
    app_provider.ServiceLocator.reset();
    app_provider.ServiceLocator.initialize(DIContainer());
    ensureOfflineService();
  }

  tearDown(() async {
    app_provider.ServiceLocator.reset();
    final getIt = GetIt.instance;
    if (getIt.isRegistered<PhotoImportViewModel>()) {
      getIt.unregister<PhotoImportViewModel>();
    }
  });

  /// With a picture staged the heirloom switch follows; the handwritten one
  /// is the first.
  Finder handwrittenSwitch() => find.byType(Switch).first;

  Future<AppLocalizations> pumpView(WidgetTester tester) async {
    late AppLocalizations l10n;
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Builder(
          builder: (context) {
            l10n = context.l10n;
            return const PhotoImportView();
          },
        ),
      ),
    );
    await tester.pump(); // render
    await tester.pump(); // post-frame draft check
    return l10n;
  }

  testWidgets('toggle renders, defaults OFF', (tester) async {
    fakeVm = _FakePhotoImportViewModel();
    registerFake(fakeVm);
    final l10n = await pumpView(tester);

    expect(find.text(l10n.importHandwrittenToggle), findsOneWidget);
    final switchWidget = tester.widget<Switch>(
      handwrittenSwitch(),
    );
    expect(switchWidget.value, isFalse);
    expect(fakeVm.isHandwritten, isFalse);
  });

  testWidgets('before a picture is chosen the start offers only the two ways '
      'to pick, no handwritten switch', (tester) async {
    registerFake(_FakePhotoImportViewModel(hasImage: false));
    final l10n = await pumpView(tester);

    expect(find.text(l10n.importPhotoCameraButton), findsOneWidget);
    expect(find.text(l10n.importPhotoLibraryButton), findsOneWidget);
    expect(find.text(l10n.importHandwrittenToggle), findsNothing);
    expect(find.byType(Switch), findsNothing);
  });

  // BUT-2182: the page itself carries the offline banner. The design-state
  // host for this page builds its own copy of the layout, so it cannot see
  // the page lose it.
  testWidgets('the page carries the offline banner', (tester) async {
    fakeVm = _FakePhotoImportViewModel();
    registerFake(fakeVm);
    await pumpView(tester);

    expect(find.byType(OfflineIndicator), findsOneWidget);
  });

  testWidgets('flipping the toggle sets VM.isHandwritten true', (tester) async {
    fakeVm = _FakePhotoImportViewModel();
    registerFake(fakeVm);
    await pumpView(tester);

    await tester.ensureVisible(handwrittenSwitch());
    await tester.pump();
    await tester.tap(handwrittenSwitch());
    await tester.pump();

    expect(
      fakeVm.isHandwritten,
      isTrue,
      reason: 'tapping the toggle must flow through to setHandwritten',
    );
    final switchWidget = tester.widget<Switch>(
      handwrittenSwitch(),
    );
    expect(switchWidget.value, isTrue);
  });

  testWidgets('BUT-1460: toggle is disabled while an import is processing', (
    tester,
  ) async {
    // canToggleHandwritten == !isProcessing. A false value models an import in
    // flight — flipping mid-pipeline would race it, so the switch is disabled.
    // (There is no capture-lock anymore: a completed capture stays switchable.)
    fakeVm = _FakePhotoImportViewModel(canToggleHandwritten: false);
    registerFake(fakeVm);
    await pumpView(tester);

    final switchWidget = tester.widget<Switch>(
      handwrittenSwitch(),
    );
    expect(
      switchWidget.onChanged,
      isNull,
      reason: 'a processing import must not be interruptible via the toggle',
    );
  });

  testWidgets('the camera button asks before dropping staged pages', (
    tester,
  ) async {
    fakeVm = _FakePhotoImportViewModel()..pageCount = 3;
    registerFake(fakeVm);
    await pumpView(tester);

    await tester.tap(find.text('Fota nu'));
    await tester.pumpAndSettle();
    expect(find.text('Börja om?'), findsOneWidget);
    expect(
      find.text('Sidorna du redan tagit tas bort om du väljer en ny bild.'),
      findsOneWidget,
    );
    expect(fakeVm.picks, 0);

    await tester.tap(find.text('Börja om').last);
    await tester.pumpAndSettle();
    expect(fakeVm.picks, 1);
  });

  testWidgets('with no pages staged the camera button starts at once', (
    tester,
  ) async {
    fakeVm = _FakePhotoImportViewModel();
    registerFake(fakeVm);
    await pumpView(tester);

    await tester.tap(find.text('Fota nu'));
    await tester.pumpAndSettle();
    expect(find.text('Börja om?'), findsNothing);
    expect(fakeVm.picks, 1);
  });
}
