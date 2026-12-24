/// Hosts for the import views the register had not compared.
library;

import 'dart:typed_data';

import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/archive_import_viewmodel.dart';
import 'package:butlery/viewmodels/photo_import_viewmodel.dart';
import 'package:butlery/views/file_import_view.dart';
import 'package:butlery/views/importera_fran_arkiv_view.dart';
import 'package:butlery/views/photo_import_view.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/service_mocks.dart'
    show MockSearchService;
import '../state_host.dart';

class _MockUser extends Mock implements UserService {}

final reviewImportHosts = <String, StateHost>{
  'FileImportView': StateHost(
    build: (ctx) async {
      TestServiceLocator.registerMock<ImportManager>(MockImportManager());
      return const FileImportView();
    },
  ),
  'ImporteraFranArkivView': StateHost(
    build: (ctx) async {
      final recipes = MockUnifiedRecipeService();
      final search = MockSearchService();
      TestServiceLocator.registerFactory<ArchiveImportViewModel>(
        () => ArchiveImportViewModel(
          recipeService: recipes,
          searchService: search,
        ),
      );
      return const ImporteraFranArkivView();
    },
  ),
  'PhotoImportView': StateHost(
    build: (ctx) async {
      final vm = MockPhotoImportViewModel()..setPhotoImportState();
      when(vm.loadPersistedDraft).thenAnswer((_) async => null);
      when(() => vm.isHeirloom).thenReturn(false);
      when(() => vm.heirloomWriterName).thenReturn('');
      when(() => vm.heirloomNote).thenReturn('');
      when(() => vm.heirloomYear).thenReturn(null);
      when(() => vm.isOfflineQueued).thenReturn(false);
      when(() => vm.qualityScore).thenReturn(null);
      when(() => vm.recommendations).thenReturn(null);
      when(() => vm.canRetryOcr).thenReturn(false);
      when(() => vm.canAddPage).thenReturn(false);
      when(() => vm.hasMultiplePages).thenReturn(false);
      when(() => vm.pageImages).thenReturn(<Uint8List>[]);
      when(() => vm.permissionNotice).thenReturn(null);
      when(() => vm.dispose()).thenReturn(null);
      TestServiceLocator.registerMock<PhotoImportViewModel>(vm);
      final user = _MockUser();
      when(
        () => user.allergenPreferences,
      ).thenReturn(UserAllergenPreferences.defaults);
      TestServiceLocator.registerMock<UserService>(user);
      return const PhotoImportView();
    },
  ),
};
