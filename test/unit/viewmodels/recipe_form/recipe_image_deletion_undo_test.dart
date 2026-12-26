// BUT-932: deferred Firebase Storage deletion + undo contract for
// RecipeImageManager. Covers the new wave-17 surface area:
//   - removeImageAndCleanup must NOT call StorageService synchronously
//   - restoreLastImageDeletion walks LIFO and cancels the pending delete
//   - commitPendingStorageDeletes drains the queue exactly once and resets
//     undo history
//   - BUT-2640: the app deletes only photos this form uploaded and never
//     saved; beginSave names the other removed photos for the server
//
// These behaviors protect the user's Storage bytes from mis-taps on the
// trash icon and prevent orphaned deletes when the form is abandoned
// without saving.

import 'dart:async';
import 'dart:io';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/services/image_picker_service.dart';
import 'package:butlery/services/storage_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_image_manager.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mocktail/mocktail.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';

class _MockImageUploadService extends Mock implements ImageUploadService {}

class _FakeContext extends Fake implements BuildContext {}

/// The first bytes of a JPEG, enough for the form's content check.
const _jpeg = [0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 0x4A, 0x46, 0x49, 0x46, 0, 1];

String _own(String name) =>
    'https://firebasestorage.googleapis.com/v0/b/'
    'butlery-prod.firebasestorage.app/o/users%2Fu1%2Frecipes%2F$name.jpg'
    '?alt=media&token=t';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecipeImageManager imageManager;
  late StorageService mockStorageService;
  late _MockImageUploadService mockUploadService;
  late ImagePickerService mockPickerService;

  setUpAll(() async {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(File('/tmp/fallback.jpg'));
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(ImageSource.gallery);
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    mockStorageService = MockFactory.createStorageService();
    mockUploadService = _MockImageUploadService();
    mockPickerService = MockFactory.createImagePickerService();
    when(
      () => mockStorageService.deleteRecipeImage(any()),
    ).thenAnswer((_) async {});

    imageManager = RecipeImageManager(
      uploadService: mockUploadService,
      storageService: mockStorageService,
      imagePickerService: mockPickerService,
    );
  });

  tearDown(() async {
    try {
      imageManager.dispose();
    } catch (_) {
      // Already disposed in a test that exercises lifecycle.
    }
    await TestServiceLocator.reset();
  });

  /// A photo picked and uploaded in this form.
  Future<void> upload(String url) async {
    when(
      () => mockUploadService.uploadImage(
        file: any(named: 'file'),
        userId: any(named: 'userId'),
      ),
    ).thenAnswer((_) async => UploadResult.success(url));
    await imageManager.uploadImageFromFile(
      MockFactory.createXFile('/tmp/picked.jpg'),
      'r1',
    );
    expect(imageManager.imageUrls, contains(url), reason: 'premise');
  }

  group('Ångra puts the picture back where it was', () {
    test('a removed cover is the cover again after Ångra', () async {
      const a = 'https://firebase.com/storage/a.jpg';
      const b = 'https://firebase.com/storage/b.jpg';
      const c = 'https://firebase.com/storage/c.jpg';
      imageManager
        ..addUploadedImageUrl(a)
        ..addUploadedImageUrl(b)
        ..addUploadedImageUrl(c);

      await imageManager.removeImageAndCleanup(a);
      expect(imageManager.imageUrls, [b, c]);
      imageManager.restoreLastImageDeletion();
      expect(imageManager.imageUrls, [a, b, c]);

      await imageManager.removeImageAndCleanup(b);
      imageManager.restoreLastImageDeletion();
      expect(imageManager.imageUrls, [a, b, c]);
    });
  });

  group('the upload line speaks only of pictures uploaded here', () {
    test('a picture the recipe came with is not called uploaded', () {
      imageManager.setUploadedImageUrls(['https://www.ica.se/pannkakor.jpg']);

      expect(imageManager.imageUrls, hasLength(1), reason: 'premise');
      expect(imageManager.uploadQueueSummary['statusText'], isEmpty);
    });

    test('a photo picked in the form is, and is counted alone', () async {
      await upload(_own('new'));
      final alone = imageManager.uploadQueueSummary['statusText'];
      expect(alone, isNotEmpty);

      imageManager.addUploadedImageUrl('https://www.ica.se/pannkakor.jpg');

      expect(imageManager.uploadQueueSummary['statusText'], alone);
    });

    test('a photo still waiting is spoken of', () {
      imageManager.addPendingImage(File('/tmp/waiting.jpg'));

      expect(imageManager.uploadQueueSummary['statusText'], isNotEmpty);
    });
  });

  group('removeImageAndCleanup defers Storage deletion (BUT-932)', () {
    test('does not call deleteRecipeImage synchronously', () async {
      const url = 'https://firebase.com/storage/img.jpg';
      imageManager.addUploadedImageUrl(url);

      await imageManager.removeImageAndCleanup(url);

      // The whole point of the wave-17 change — Storage stays intact until
      // commit. A mis-tapped trash icon must not destroy real bytes.
      verifyNever(() => mockStorageService.deleteRecipeImage(any()));
      expect(imageManager.imageUrls, isEmpty); // UI update still immediate
      expect(imageManager.pendingDeleteCount, 1);
    });

    test('local file removals do not enqueue a Storage delete', () async {
      // Pending file paths never reached Storage; nothing to schedule.
      const localPath = '/tmp/pending.jpg';
      imageManager.addPendingImage(File(localPath));

      await imageManager.removeImageAndCleanup(localPath);

      // pendingDeleteCount still increments (the status was snapshotted for
      // undo), but the Storage queue stays empty — commit will be a no-op
      // for this entry.
      expect(imageManager.pendingDeleteCount, 1);
      // Force a commit; nothing should be sent to Storage.
      await imageManager.commitPendingStorageDeletes();
      verifyNever(() => mockStorageService.deleteRecipeImage(any()));
    });
  });

  group('restoreLastImageDeletion LIFO contract (BUT-932)', () {
    test('remove A, remove B, undo → B restored, A still pending', () async {
      const urlA = 'https://firebase.com/storage/a.jpg';
      const urlB = 'https://firebase.com/storage/b.jpg';
      await upload(urlA);
      await upload(urlB);

      await imageManager.removeImageAndCleanup(urlA);
      await imageManager.removeImageAndCleanup(urlB);
      expect(imageManager.pendingDeleteCount, 2);

      final restored = imageManager.restoreLastImageDeletion();
      expect(restored, isTrue);

      // B comes back, A stays gone (and stays queued for delete).
      expect(imageManager.imageUrls, [urlB]);
      expect(imageManager.pendingDeleteCount, 1);

      // Commit must now delete only A, not B.
      await imageManager.commitPendingStorageDeletes();
      verify(() => mockStorageService.deleteRecipeImage(urlA)).called(1);
      verifyNever(() => mockStorageService.deleteRecipeImage(urlB));
    });

    test(
      'undo twice when only one removal: second call returns false',
      () async {
        const urlA = 'https://firebase.com/storage/a.jpg';
        imageManager.addUploadedImageUrl(urlA);

        await imageManager.removeImageAndCleanup(urlA);

        expect(imageManager.restoreLastImageDeletion(), isTrue);
        expect(imageManager.imageUrls, [urlA]);
        expect(imageManager.pendingDeleteCount, 0);

        // Second undo has nothing to walk back — must not throw, must not
        // restore phantom state, must signal "nothing to do" to the UI.
        expect(imageManager.restoreLastImageDeletion(), isFalse);
        expect(imageManager.imageUrls, [urlA]);
      },
    );

    test('restore removes the URL from the pending-delete queue', () async {
      const url = 'https://firebase.com/storage/img.jpg';
      await upload(url);

      await imageManager.removeImageAndCleanup(url);
      imageManager.restoreLastImageDeletion();

      // After restore the URL is no longer queued; a save flow should not
      // accidentally delete the bytes the user just undid.
      await imageManager.commitPendingStorageDeletes();
      verifyNever(() => mockStorageService.deleteRecipeImage(any()));
    });

    test('restore re-emits a listener notification', () async {
      const url = 'https://firebase.com/storage/img.jpg';
      imageManager.addUploadedImageUrl(url);
      await imageManager.removeImageAndCleanup(url);

      var notifications = 0;
      imageManager.addListener(() => notifications++);

      imageManager.restoreLastImageDeletion();
      expect(notifications, greaterThanOrEqualTo(1));
    });
  });

  group('commitPendingStorageDeletes (BUT-932)', () {
    test(
      'drains the queue and calls Storage for each URL exactly once',
      () async {
        const urlA = 'https://firebase.com/storage/a.jpg';
        const urlB = 'https://firebase.com/storage/b.jpg';
        await upload(urlA);
        await upload(urlB);
        await imageManager.removeImageAndCleanup(urlA);
        await imageManager.removeImageAndCleanup(urlB);

        await imageManager.commitPendingStorageDeletes();

        verify(() => mockStorageService.deleteRecipeImage(urlA)).called(1);
        verify(() => mockStorageService.deleteRecipeImage(urlB)).called(1);
        // Undo history reset after commit — no more "undo last delete" once
        // bytes are actually gone.
        expect(imageManager.pendingDeleteCount, 0);

        // A second commit must be a no-op (queue already drained).
        await imageManager.commitPendingStorageDeletes();
        verifyNoMoreInteractions(mockStorageService);
      },
    );

    test('per-URL Storage failures never throw (orphan tolerated)', () async {
      // Contract: save flow must never fail because Storage delete failed.
      // The recipe doc already excludes the URL — worst case is an unused
      // blob in Storage, which is recoverable later.
      const url = 'https://firebase.com/storage/img.jpg';
      await upload(url);
      await imageManager.removeImageAndCleanup(url);
      when(
        () => mockStorageService.deleteRecipeImage(any()),
      ).thenThrow(Exception('Permission denied'));

      // Must not throw.
      await imageManager.commitPendingStorageDeletes();

      verify(() => mockStorageService.deleteRecipeImage(url)).called(1);
      expect(imageManager.pendingDeleteCount, 0);
    });

    test(
      'empty queue commit clears undo history without hitting Storage',
      () async {
        const localPath = '/tmp/pending.jpg';
        imageManager.addPendingImage(File(localPath));
        await imageManager.removeImageAndCleanup(localPath);
        // Local-file removal: undo history present, Storage queue empty.
        expect(imageManager.pendingDeleteCount, 1);

        await imageManager.commitPendingStorageDeletes();

        verifyNever(() => mockStorageService.deleteRecipeImage(any()));
        expect(imageManager.pendingDeleteCount, 0); // undo cleared too
      },
    );
  });

  group('a saved photo is for the server to delete (BUT-2640)', () {
    test('the app names it for the server and never deletes it', () async {
      final kept = _own('kept');
      final removed = _own('removed');
      imageManager.setUploadedImageUrls([kept, removed]);
      await imageManager.removeImageAndCleanup(removed);

      expect(imageManager.beginSave([kept]), [removed]);
      await imageManager.commitPendingStorageDeletes();

      verifyNever(() => mockStorageService.deleteRecipeImage(any()));
      expect(imageManager.pendingDeleteCount, 0);
      expect(imageManager.beginSave([kept]), isEmpty, reason: 'named once');
    });

    test(
      'an own upload never saved is deleted by the app, not named',
      () async {
        final url = _own('new');
        await upload(url);
        await imageManager.removeImageAndCleanup(url);

        expect(imageManager.beginSave(const []), isEmpty);
        await imageManager.commitPendingStorageDeletes();

        verify(() => mockStorageService.deleteRecipeImage(url)).called(1);
      },
    );

    test('an own upload that a save has carried is left to the server, also '
        'when that save reported a failure', () async {
      final url = _own('new');
      await upload(url);
      imageManager.beginSave([url]);

      await imageManager.removeImageAndCleanup(url);
      expect(imageManager.beginSave(const []), [url]);
      await imageManager.commitPendingStorageDeletes();

      verifyNever(() => mockStorageService.deleteRecipeImage(any()));
    });

    test('a failed save names the photo again at the next one', () async {
      final url = _own('a');
      imageManager.setUploadedImageUrls([url]);
      await imageManager.removeImageAndCleanup(url);

      expect(imageManager.beginSave(const []), [url]);
      expect(imageManager.beginSave(const []), [url]);
    });

    test('a photo put back is not named', () async {
      final a = _own('a');
      final b = _own('b');
      imageManager.setUploadedImageUrls([a, b]);
      await imageManager.removeImageAndCleanup(a);
      imageManager.restoreLastImageDeletion();
      await imageManager.removeImageAndCleanup(b);
      imageManager.addUploadedImageUrl(b);

      expect(imageManager.beginSave(imageManager.validImageUrls), isEmpty);
    });

    test('a photo removed while the save is under way waits for the next '
        'save', () async {
      final a = _own('a');
      final b = _own('b');
      imageManager.setUploadedImageUrls([a, b]);
      await imageManager.removeImageAndCleanup(a);
      imageManager.beginSave([b]);
      await imageManager.removeImageAndCleanup(b);

      await imageManager.commitPendingStorageDeletes();

      expect(imageManager.pendingDeleteCount, 1, reason: 'b can be undone');
      expect(imageManager.beginSave(const []), [b]);
    });

    test('a picture from a web page is neither named nor deleted', () async {
      const url = 'https://example.com/picture.jpg';
      imageManager.setUploadedImageUrls([url]);
      await imageManager.removeImageAndCleanup(url);

      expect(imageManager.beginSave(const []), isEmpty);
      await imageManager.commitPendingStorageDeletes();
      verifyNever(() => mockStorageService.deleteRecipeImage(any()));
    });
  });

  group('a photo uploaded in the background is the app\'s to delete until a '
      'save carries it (BUT-2640)', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('recipe_images');
    });

    tearDown(() async {
      await dir.delete(recursive: true);
    });

    /// Completes when the form shows [url] as an uploaded photo.
    Future<void> shown(String url) {
      final done = Completer<void>();
      void check() {
        if (!done.isCompleted && imageManager.validImageUrls.contains(url)) {
          done.complete();
        }
      }

      imageManager.addListener(check);
      check();
      return done.future.timeout(const Duration(seconds: 5));
    }

    Future<void> expectDeletedByTheApp(String url) async {
      await imageManager.removeImageAndCleanup(url);

      expect(imageManager.beginSave(const []), isEmpty);
      await imageManager.commitPendingStorageDeletes();
      verify(() => mockStorageService.deleteRecipeImage(url)).called(1);
    }

    test('a picked file', () async {
      final url = _own('picked');
      final file = await File('${dir.path}/picked.jpg').writeAsBytes(_jpeg);
      when(
        () => mockUploadService.uploadImage(
          file: any(named: 'file'),
          userId: any(named: 'userId'),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((_) async => UploadResult.success(url));

      await imageManager.uploadMultipleImages([XFile(file.path)], 'r1');
      await shown(url);

      await expectDeletedByTheApp(url);
    });

    test('a picture picked in a browser, a blob: address', () async {
      final url = _own('blob');
      final previous = Directory.current;
      // A blob: address is read through XFile; here a file of that name
      // stands in for the browser's data.
      Directory.current = dir;
      addTearDown(() => Directory.current = previous);
      await File('blob:picked').writeAsBytes(_jpeg);
      when(
        () => mockPickerService.pickImageWithOutcome(
          any(),
          rationale: any(named: 'rationale'),
          enableCrop: any(named: 'enableCrop'),
        ),
      ).thenAnswer(
        (_) async => ImagePickOutcome(
          permission: OsPermissionOutcome.granted,
          files: [File('blob:picked')],
        ),
      );
      when(
        () => mockUploadService.uploadImageFromBytes(
          bytes: any(named: 'bytes'),
          userId: any(named: 'userId'),
          fileName: any(named: 'fileName'),
        ),
      ).thenAnswer((_) async => UploadResult.success(url));

      await imageManager.pickImageFromGallery(_FakeContext(), askAgain: true);
      await shown(url);

      await expectDeletedByTheApp(url);
    });

    test('a waiting file sent when the recipe is saved', () async {
      final url = _own('waiting');
      final file = File('${dir.path}/waiting.jpg');
      when(
        () => mockStorageService.uploadRecipeImage(file, 'r1'),
      ).thenAnswer((_) async => ImageUploadResult(imageUrl: url));
      imageManager.addPendingImage(file);

      await imageManager.uploadPendingImagesInBackground('r1');
      expect(imageManager.validImageUrls, [url], reason: 'premise');

      await expectDeletedByTheApp(url);
    });
  });
}
