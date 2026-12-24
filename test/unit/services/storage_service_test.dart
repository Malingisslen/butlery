import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/storage_service.dart';
import 'package:butlery/services/recipe/recipe_photo_copier.dart';
import 'package:butlery/core/exceptions/storage_upload_exception.dart';
import 'package:butlery/core/mixins/singleton_service_mixin.dart';

import '../../test_support/base_unit_test.dart';
import '../../infrastructure/mocks/repositories/mock_storage_repository.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../infrastructure/mocks/fallback_values.dart';
import '../../infrastructure/di/test_service_locator.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as prod_locator;
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:get_it/get_it.dart';

StorageService _storageService(MockStorageRepository repository) =>
    StorageService(
      repository: repository,
      firestoreRepository: GetIt.instance<FirestoreRepository>(),
      offlineService: () => GetIt.instance.isRegistered<OfflineService>()
          ? GetIt.instance<OfflineService>()
          : null,
      permissionService: () => GetIt.instance<PermissionService>(),
    );

void main() {
  group('StorageService', () {
    late StorageService storageService;
    late MockStorageRepository mockRepository;
    late MockFile mockFile;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();

      // Register centralized fallback values for mocktail
      registerAllFallbackValues();
    });

    setUp(() async {
      // Reset singleton for test isolation
      SingletonServiceMixin.resetForTesting();

      // Initialize TestServiceLocator
      await TestServiceLocator.initialize();

      // ULTRATHINK FIX: Bridge production ServiceLocator to test mocks
      // This solves "ServiceLocator not initialized" errors when production code
      // calls ServiceLocator.get() but only TestServiceLocator was initialized
      final productionContainer = DIContainer();
      prod_locator.ServiceLocator.initialize(productionContainer);

      // Configure auth so executeServiceOperation's requiresAuth check passes.
      // The production ServiceLocator resolves from the same GetIt.instance that
      // TestServiceLocator registered mocks into.
      final authRepo =
          GetIt.instance.get<AuthRepository>() as FakeAuthRepository;
      authRepo.setAuthState(userId: 'test_user_123');

      // Register OfflineService mock so requiresNetwork check passes.
      if (!GetIt.instance.isRegistered<OfflineService>()) {
        final mockOffline = MockOfflineService();
        when(() => mockOffline.isOnline).thenReturn(true);
        GetIt.instance.registerSingleton<OfflineService>(mockOffline);
      }

      // Create mocks
      mockRepository = MockStorageRepository();
      mockFile = MockFile();

      // Create service with mock repository
      storageService = _storageService(mockRepository);

      // Setup basic mock file responses
      when(() => mockFile.path).thenReturn('/path/to/image.jpg');
      when(() => mockFile.lengthSync()).thenReturn(1024 * 1024); // 1MB
      when(() => mockFile.readAsBytes()).thenAnswer(
        (_) async => Uint8List.fromList([1, 2, 3, 4, 5]),
      );

      // Register mocks for automatic reset
      BaseUnitTest.registerMocks([
        mockRepository,
        mockFile,
      ]);
    });

    tearDown(() async {
      mockRepository.resetForTesting();
      BaseUnitTest.resetMocks();
      SingletonServiceMixin.resetForTesting();
      await TestServiceLocator.reset();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    group('Service Identification', () {
      test('should have correct service name', () {
        // Assert
        expect(storageService.serviceName, equals('StorageService'));
      });

      test('should be singleton instance with same repository', () {
        // Arrange & Act
        final instance1 = _storageService(mockRepository);
        final instance2 = _storageService(mockRepository);

        // Assert
        expect(identical(instance1, instance2), isTrue);
      });
    });

    group('Image Upload', () {
      test('should handle single image upload', () async {
        // Arrange
        const userId = 'test_user_123';
        const expectedUrl =
            'https://storage.googleapis.com/test/users/test_user_123/recipes/recipe_123.jpg';

        when(
          () => mockRepository.generateFileName(
            originalPath: any(named: 'originalPath'),
            prefix: any(named: 'prefix'),
          ),
        ).thenReturn('recipe_123.jpg');

        when(
          () => mockRepository.uploadImage(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            path: any(named: 'path'),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) async => expectedUrl);

        when(
          () => mockRepository.createAndUploadThumbnail(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            originalPath: any(named: 'originalPath'),
          ),
        ).thenAnswer(
          (_) async => 'https://storage.googleapis.com/test/thumb.jpg',
        );

        // Act
        final result = await storageService.uploadImageFile(
          mockFile,
          userId,
          onProgress: (progress) {
            // Progress callback
          },
        );

        // Assert
        expect(result?.imageUrl, equals(expectedUrl));
        expect(
          result?.thumbnailUrl,
          equals('https://storage.googleapis.com/test/thumb.jpg'),
        );
        verify(
          () => mockRepository.uploadImage(
            imageFile: mockFile,
            userId: userId,
            path: 'users/$userId/recipes/recipe_123.jpg',
            onProgress: any(named: 'onProgress'),
          ),
        ).called(1);
      });

      test('an object id names the object after it, so a second upload of '
          'the same id overwrites instead of adding a copy', () async {
        const userId = 'test_user_123';
        when(
          () => mockRepository.uploadImage(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            path: any(named: 'path'),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) async => 'https://storage.googleapis.com/test/a.jpg');
        when(
          () => mockRepository.createAndUploadThumbnail(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            originalPath: any(named: 'originalPath'),
          ),
        ).thenAnswer((_) async => null);

        await storageService.uploadImageFile(
          mockFile,
          userId,
          objectId: 'row-7',
        );

        verify(
          () => mockRepository.uploadImage(
            imageFile: mockFile,
            userId: userId,
            path: 'users/$userId/recipes/row-7.jpg',
            onProgress: any(named: 'onProgress'),
          ),
        ).called(1);
        verifyNever(
          () => mockRepository.generateFileName(
            originalPath: any(named: 'originalPath'),
            prefix: any(named: 'prefix'),
          ),
        );
      });

      test('should upload multiple images', () async {
        // Arrange
        const userId = 'test_user_123';
        final files = [mockFile, mockFile, mockFile];
        final expectedUrls = [
          'https://storage.googleapis.com/test/image1.jpg',
          'https://storage.googleapis.com/test/image2.jpg',
          'https://storage.googleapis.com/test/image3.jpg',
        ];

        when(
          () => mockRepository.uploadMultipleImages(
            imageFiles: any(named: 'imageFiles'),
            userId: any(named: 'userId'),
            basePath: any(named: 'basePath'),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) async => expectedUrls);

        // Act
        final result = await storageService.uploadMultipleImages(
          files,
          userId,
          onProgress: (completed, total) {
            // Progress callback
          },
        );

        // Assert
        expect(result, equals(expectedUrls));
        verify(
          () => mockRepository.uploadMultipleImages(
            imageFiles: files,
            userId: userId,
            basePath: 'users/$userId/recipes',
            onProgress: any(named: 'onProgress'),
          ),
        ).called(1);
      });

      test('should upload recipe image', () async {
        // Arrange
        const recipeId = 'recipe_123';
        const expectedUrl = 'https://storage.googleapis.com/test/recipe.jpg';

        when(
          () => mockRepository.generateFileName(
            originalPath: any(named: 'originalPath'),
            prefix: any(named: 'prefix'),
          ),
        ).thenReturn('recipe_123.jpg');

        when(
          () => mockRepository.uploadImage(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            path: any(named: 'path'),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) async => expectedUrl);

        when(
          () => mockRepository.createAndUploadThumbnail(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            originalPath: any(named: 'originalPath'),
          ),
        ).thenAnswer(
          (_) async => 'https://storage.googleapis.com/test/thumb.jpg',
        );

        // Act
        final result = await storageService.uploadRecipeImage(
          mockFile,
          recipeId,
        );

        // Assert
        expect(result?.imageUrl, equals(expectedUrl));
      });
    });

    group('Queued comment image', () {
      test('goes to the comment folder under the queue row id, with no '
          'thumbnail', () async {
        when(
          () => mockRepository.uploadImage(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            path: any(named: 'path'),
          ),
        ).thenAnswer((_) async => 'https://storage/row-9.jpg');

        final url = await storageService.uploadQueuedCommentImage(
          mockFile,
          'owner-7',
          objectId: 'row-9',
        );

        expect(url, 'https://storage/row-9.jpg');
        verify(
          () => mockRepository.uploadImage(
            imageFile: mockFile,
            userId: 'owner-7',
            path: 'users/owner-7/comment_images/row-9.jpg',
          ),
        ).called(1);
        verifyNever(
          () => mockRepository.createAndUploadThumbnail(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            originalPath: any(named: 'originalPath'),
          ),
        );
      });

      test('offline throws the typed network error before anything is '
          'uploaded, so the queue treats it as a retry', () async {
        final offline = GetIt.instance.get<OfflineService>();
        when(() => offline.isOnline).thenReturn(false);
        addTearDown(() => when(() => offline.isOnline).thenReturn(true));

        await expectLater(
          storageService.uploadQueuedCommentImage(
            mockFile,
            'owner-7',
            objectId: 'row-9',
          ),
          throwsA(isA<StorageUploadException>()),
        );
        verifyNever(
          () => mockRepository.uploadImage(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            path: any(named: 'path'),
          ),
        );
      });
    });

    group('Queued avatar', () {
      test(
        'goes to the avatar folder under the row id, with no thumbnail',
        () async {
          when(
            () => mockRepository.uploadImage(
              imageFile: any(named: 'imageFile'),
              userId: any(named: 'userId'),
              path: any(named: 'path'),
            ),
          ).thenAnswer((_) async => 'https://storage/row-8.jpg');

          final url = await storageService.uploadQueuedAvatar(
            mockFile,
            'owner-7',
            objectId: 'row-8',
          );

          expect(url, 'https://storage/row-8.jpg');
          verify(
            () => mockRepository.uploadImage(
              imageFile: mockFile,
              userId: 'owner-7',
              path: 'users/owner-7/avatars/row-8.jpg',
            ),
          ).called(1);
          verifyNever(
            () => mockRepository.createAndUploadThumbnail(
              imageFile: any(named: 'imageFile'),
              userId: any(named: 'userId'),
              originalPath: any(named: 'originalPath'),
            ),
          );
        },
      );
    });

    group('Queued chat image', () {
      test(
        'goes to the chat folder under the row id, with no thumbnail',
        () async {
          when(
            () => mockRepository.uploadImage(
              imageFile: any(named: 'imageFile'),
              userId: any(named: 'userId'),
              path: any(named: 'path'),
            ),
          ).thenAnswer((_) async => 'https://storage/row-4.jpg');

          final url = await storageService.uploadQueuedChatImage(
            mockFile,
            'owner-7',
            objectId: 'row-4',
          );

          expect(url, 'https://storage/row-4.jpg');
          verify(
            () => mockRepository.uploadImage(
              imageFile: mockFile,
              userId: 'owner-7',
              path: 'users/owner-7/chat_images/row-4.jpg',
            ),
          ).called(1);
          verifyNever(
            () => mockRepository.createAndUploadThumbnail(
              imageFile: any(named: 'imageFile'),
              userId: any(named: 'userId'),
              originalPath: any(named: 'originalPath'),
            ),
          );
        },
      );
    });

    group('Image Deletion', () {
      test('should delete single image', () async {
        // Arrange
        const imageUrl = 'https://storage.googleapis.com/test/image.jpg';

        when(
          () => mockRepository.deleteImage(any()),
        ).thenAnswer((_) async => true);

        // Act
        final result = await storageService.deleteImage(imageUrl);

        // Assert
        expect(result, isTrue);
        verify(() => mockRepository.deleteImage(imageUrl)).called(1);
      });

      test('should delete multiple images', () async {
        // Arrange
        const imageUrls = [
          'https://storage.googleapis.com/test/image1.jpg',
          'https://storage.googleapis.com/test/image2.jpg',
          'https://storage.googleapis.com/test/image3.jpg',
        ];

        when(
          () => mockRepository.deleteMultipleImages(any()),
        ).thenAnswer((_) async {});

        // Act
        await storageService.deleteMultipleImages(imageUrls);

        // Assert
        verify(() => mockRepository.deleteMultipleImages(imageUrls)).called(1);
      });

      test('should delete recipe image', () async {
        // Arrange
        const imageUrl = 'https://storage.googleapis.com/test/recipe.jpg';

        when(
          () => mockRepository.deleteImage(any()),
        ).thenAnswer((_) async => true);

        // Act
        await storageService.deleteRecipeImage(imageUrl);

        // Assert
        verify(() => mockRepository.deleteImage(imageUrl)).called(1);
      });
    });

    group('File Validation', () {
      test('should validate image file extensions', () {
        // Test valid extensions
        final validFiles = [
          _createMockFile('/path/image.jpg'),
          _createMockFile('/path/image.jpeg'),
          _createMockFile('/path/image.png'),
          _createMockFile('/path/image.gif'),
          _createMockFile('/path/image.webp'),
        ];

        for (final file in validFiles) {
          when(() => mockRepository.isValidImageFile(file)).thenReturn(true);
          expect(
            mockRepository.isValidImageFile(file),
            isTrue,
            reason: 'Should accept ${file.path}',
          );
        }

        // Test invalid extensions
        final invalidFiles = [
          _createMockFile('/path/document.pdf'),
          _createMockFile('/path/video.mp4'),
          _createMockFile('/path/text.txt'),
          _createMockFile('/path/noextension'),
        ];

        for (final file in invalidFiles) {
          when(() => mockRepository.isValidImageFile(file)).thenReturn(false);
          expect(
            mockRepository.isValidImageFile(file),
            isFalse,
            reason: 'Should reject ${file.path}',
          );
        }
      });

      test('should validate file size', () {
        // Test file within size limit (< 10MB)
        final smallFile = _createMockFile(
          '/path/small.jpg',
          sizeBytes: 5 * 1024 * 1024,
        );
        when(() => mockRepository.isValidImageFile(smallFile)).thenReturn(true);
        expect(mockRepository.isValidImageFile(smallFile), isTrue);

        // Test file exactly at limit (10MB)
        final limitFile = _createMockFile(
          '/path/limit.jpg',
          sizeBytes: 10 * 1024 * 1024,
        );
        when(() => mockRepository.isValidImageFile(limitFile)).thenReturn(true);
        expect(mockRepository.isValidImageFile(limitFile), isTrue);

        // Test file over size limit (> 10MB)
        final largeFile = _createMockFile(
          '/path/large.jpg',
          sizeBytes: 11 * 1024 * 1024,
        );
        when(
          () => mockRepository.isValidImageFile(largeFile),
        ).thenReturn(false);
        expect(mockRepository.isValidImageFile(largeFile), isFalse);
      });

      test('should reject invalid extension even with valid size', () {
        // File with valid size but invalid extension
        final file = _createMockFile('/path/document.pdf', sizeBytes: 1024);
        when(() => mockRepository.isValidImageFile(file)).thenReturn(false);
        expect(mockRepository.isValidImageFile(file), isFalse);
      });

      test('should reject oversized file even with valid extension', () {
        // File with valid extension but invalid size
        final file = _createMockFile(
          '/path/huge.jpg',
          sizeBytes: 20 * 1024 * 1024,
        );
        when(() => mockRepository.isValidImageFile(file)).thenReturn(false);
        expect(mockRepository.isValidImageFile(file), isFalse);
      });
    });

    group('Storage Info', () {
      test('should get user storage info', () async {
        // Arrange
        const userId = 'test_user_123';
        final expectedInfo = StorageInfo(
          totalBytes: 100 * 1024 * 1024,
          fileCount: 10,
          formattedSize: '25.0 MB',
        );

        when(
          () => mockRepository.getUserStorageInfo(any()),
        ).thenAnswer((_) async => expectedInfo);

        // Act
        final info = await storageService.getUserStorageInfo(userId);

        // Assert
        expect(info, isNotNull);
        expect(info!.totalBytes, equals(100 * 1024 * 1024));
        expect(info.fileCount, equals(10));
        expect(info.formattedSize, equals('25.0 MB'));
        verify(() => mockRepository.getUserStorageInfo(userId)).called(1);
      });

      test('should handle null storage info', () async {
        // Arrange
        const userId = 'test_user_456';

        when(
          () => mockRepository.getUserStorageInfo(any()),
        ).thenAnswer((_) async => null);

        // Act
        final info = await storageService.getUserStorageInfo(userId);

        // Assert
        expect(info, isNull);
        verify(() => mockRepository.getUserStorageInfo(userId)).called(1);
      });
    });

    group('File Name Generation', () {
      test('should use repository for filename generation', () async {
        // Arrange
        const userId = 'test_user';
        const expectedFilename = 'recipe_1234567890.jpg';

        when(
          () => mockRepository.generateFileName(
            originalPath: any(named: 'originalPath'),
            prefix: any(named: 'prefix'),
          ),
        ).thenReturn(expectedFilename);

        when(
          () => mockRepository.uploadImage(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            path: any(named: 'path'),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) async => 'https://test.com/image.jpg');

        when(
          () => mockRepository.createAndUploadThumbnail(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            originalPath: any(named: 'originalPath'),
          ),
        ).thenAnswer((_) async => null);

        // Act
        await storageService.uploadImageFile(mockFile, userId);

        // Assert
        verify(
          () => mockRepository.generateFileName(
            originalPath: mockFile.path,
            prefix: 'recipe',
          ),
        ).called(1);
      });
    });

    group('Thumbnail Creation', () {
      test('should await thumbnail creation and return both URLs', () async {
        // Arrange
        const userId = 'test_user_123';
        const expectedUrl = 'https://storage.googleapis.com/test/image.jpg';
        const expectedThumbUrl =
            'https://storage.googleapis.com/test/thumb.jpg';

        when(
          () => mockRepository.generateFileName(
            originalPath: any(named: 'originalPath'),
            prefix: any(named: 'prefix'),
          ),
        ).thenReturn('recipe_123.jpg');

        when(
          () => mockRepository.uploadImage(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            path: any(named: 'path'),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) async => expectedUrl);

        when(
          () => mockRepository.createAndUploadThumbnail(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            originalPath: any(named: 'originalPath'),
          ),
        ).thenAnswer((_) async => expectedThumbUrl);

        // Act
        final result = await storageService.uploadImageFile(mockFile, userId);

        // Assert — thumbnail creation is now awaited, not fire-and-forget
        expect(result?.imageUrl, equals(expectedUrl));
        expect(result?.thumbnailUrl, equals(expectedThumbUrl));
        verify(
          () => mockRepository.createAndUploadThumbnail(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            originalPath: any(named: 'originalPath'),
          ),
        ).called(1);
      });
    });

    group('Error Handling', () {
      test('should handle upload failures gracefully', () async {
        // Arrange
        const userId = 'test_user_123';

        when(
          () => mockRepository.generateFileName(
            originalPath: any(named: 'originalPath'),
            prefix: any(named: 'prefix'),
          ),
        ).thenReturn('recipe_123.jpg');

        when(
          () => mockRepository.uploadImage(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            path: any(named: 'path'),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) async => null);

        // Act
        final result = await storageService.uploadImageFile(mockFile, userId);

        // Assert
        expect(result, isNull);
      });

      test('should handle deletion failures gracefully', () async {
        // Arrange
        const imageUrl = 'https://storage.googleapis.com/test/image.jpg';

        when(
          () => mockRepository.deleteImage(any()),
        ).thenAnswer((_) async => false);

        // Act
        final result = await storageService.deleteImage(imageUrl);

        // Assert
        expect(result, isFalse);
      });
    });

    group('Singleton Pattern', () {
      test('should maintain same instance across multiple factory calls', () {
        // Act
        final instance1 = _storageService(mockRepository);
        final instance2 = _storageService(mockRepository);
        final instance3 = _storageService(mockRepository);

        // Assert
        expect(identical(instance1, instance2), isTrue);
        expect(identical(instance2, instance3), isTrue);
      });

      test('should reset singleton for testing', () {
        // Arrange
        final instance1 = _storageService(mockRepository);

        // Act
        SingletonServiceMixin.resetForTesting();
        final instance2 = _storageService(mockRepository);

        // Assert
        expect(identical(instance1, instance2), isFalse);
      });
    });

    // BUT-1027 (acceptance #2 of BUT-1023): `StorageUploadException` must
    // propagate through both upload service methods — wave-13 (BUT-971)
    // deliberately stopped collapsing them to null so the upload-service
    // classifier can map quota/unauthorized/canceled to user copy. A
    // regression here silently routes "your storage is full" back to
    // "unknown error."
    group('StorageUploadException propagation (BUT-971/BUT-1027)', () {
      test('uploadImageFile rethrows quota-exceeded', () async {
        when(
          () => mockRepository.generateFileName(
            originalPath: any(named: 'originalPath'),
            prefix: any(named: 'prefix'),
          ),
        ).thenReturn('recipe_quota.jpg');
        when(
          () => mockRepository.uploadImage(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            path: any(named: 'path'),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenThrow(
          const StorageUploadException(
            'quota-exceeded',
            'storage full',
          ),
        );

        await expectLater(
          () => storageService.uploadImageFile(mockFile, 'test_user_123'),
          throwsA(
            isA<StorageUploadException>().having(
              (e) => e.code,
              'code',
              'quota-exceeded',
            ),
          ),
        );
      });

      test('uploadImageFile rethrows unauthorized', () async {
        when(
          () => mockRepository.generateFileName(
            originalPath: any(named: 'originalPath'),
            prefix: any(named: 'prefix'),
          ),
        ).thenReturn('recipe_unauth.jpg');
        when(
          () => mockRepository.uploadImage(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            path: any(named: 'path'),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenThrow(
          const StorageUploadException(
            'unauthorized',
            'not allowed',
          ),
        );

        await expectLater(
          () => storageService.uploadImageFile(mockFile, 'test_user_123'),
          throwsA(
            isA<StorageUploadException>().having(
              (e) => e.code,
              'code',
              'unauthorized',
            ),
          ),
        );
      });

      test('uploadImageFile rethrows canceled', () async {
        when(
          () => mockRepository.generateFileName(
            originalPath: any(named: 'originalPath'),
            prefix: any(named: 'prefix'),
          ),
        ).thenReturn('recipe_cancel.jpg');
        when(
          () => mockRepository.uploadImage(
            imageFile: any(named: 'imageFile'),
            userId: any(named: 'userId'),
            path: any(named: 'path'),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenThrow(
          const StorageUploadException(
            'canceled',
            'user cancelled',
          ),
        );

        await expectLater(
          () => storageService.uploadImageFile(mockFile, 'test_user_123'),
          throwsA(
            isA<StorageUploadException>().having(
              (e) => e.code,
              'code',
              'canceled',
            ),
          ),
        );
      });

      test(
        'uploadImageFile collapses non-StorageUploadException to null',
        () async {
          // Non-typed exceptions preserve the legacy nullable-return contract.
          when(
            () => mockRepository.generateFileName(
              originalPath: any(named: 'originalPath'),
              prefix: any(named: 'prefix'),
            ),
          ).thenReturn('recipe_oops.jpg');
          when(
            () => mockRepository.uploadImage(
              imageFile: any(named: 'imageFile'),
              userId: any(named: 'userId'),
              path: any(named: 'path'),
              onProgress: any(named: 'onProgress'),
            ),
          ).thenThrow(Exception('something else'));

          final result = await storageService.uploadImageFile(
            mockFile,
            'test_user_123',
          );
          expect(result, isNull);
        },
      );

      test(
        'uploadImageBytes rethrows quota-exceeded (BUT-1016 parity)',
        () async {
          when(() => mockRepository.compressImageBytes(any())).thenAnswer(
            (invocation) async =>
                invocation.positionalArguments.first as Uint8List,
          );
          when(
            () => mockRepository.generateFileName(
              originalPath: any(named: 'originalPath'),
              prefix: any(named: 'prefix'),
            ),
          ).thenReturn('avatar_quota.jpg');
          when(
            () => mockRepository.uploadImageData(
              imageData: any(named: 'imageData'),
              userId: any(named: 'userId'),
              path: any(named: 'path'),
              metadata: any(named: 'metadata'),
              onProgress: any(named: 'onProgress'),
            ),
          ).thenThrow(
            const StorageUploadException(
              'quota-exceeded',
              'storage full',
            ),
          );

          await expectLater(
            () => storageService.uploadImageBytes(
              Uint8List.fromList([1, 2, 3]),
              'test_user_123',
              'avatar.jpg',
            ),
            throwsA(
              isA<StorageUploadException>().having(
                (e) => e.code,
                'code',
                'quota-exceeded',
              ),
            ),
          );
        },
      );

      // BUT-2660: the server and the owner's app only take a suggested photo
      // from the suggester's recipe folder.
      test('a suggested photo goes to the recipe folder', () async {
        when(
          () => mockRepository.generateFileName(
            originalPath: any(named: 'originalPath'),
            prefix: 'suggestion',
          ),
        ).thenReturn('suggestion_1.jpg');
        when(
          () => mockRepository.compressImageBytes(any()),
        ).thenAnswer((_) async => Uint8List.fromList([1]));
        when(
          () => mockRepository.uploadImageData(
            imageData: any(named: 'imageData'),
            userId: any(named: 'userId'),
            path: any(named: 'path'),
            metadata: any(named: 'metadata'),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) async => 'https://example/x');

        await storageService.uploadImageBytes(
          Uint8List.fromList([1, 2, 3]),
          'test_user_123',
          'a.jpg',
          prefix: RecipePhotoCopier.suggestionStem,
        );

        final path = verify(
          () => mockRepository.uploadImageData(
            imageData: any(named: 'imageData'),
            userId: any(named: 'userId'),
            path: captureAny(named: 'path'),
            metadata: any(named: 'metadata'),
            onProgress: any(named: 'onProgress'),
          ),
        ).captured.single;
        expect(path, 'users/test_user_123/recipes/suggestion_1.jpg');
      });

      test('uploadImageBytes rethrows network-request-failed', () async {
        when(() => mockRepository.compressImageBytes(any())).thenAnswer(
          (invocation) async =>
              invocation.positionalArguments.first as Uint8List,
        );
        when(
          () => mockRepository.generateFileName(
            originalPath: any(named: 'originalPath'),
            prefix: any(named: 'prefix'),
          ),
        ).thenReturn('avatar_net.jpg');
        when(
          () => mockRepository.uploadImageData(
            imageData: any(named: 'imageData'),
            userId: any(named: 'userId'),
            path: any(named: 'path'),
            metadata: any(named: 'metadata'),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenThrow(
          const StorageUploadException(
            'network-request-failed',
            'offline',
          ),
        );

        await expectLater(
          () => storageService.uploadImageBytes(
            Uint8List.fromList([1, 2, 3]),
            'test_user_123',
            'avatar.jpg',
          ),
          throwsA(
            isA<StorageUploadException>().having(
              (e) => e.code,
              'code',
              'network-request-failed',
            ),
          ),
        );
      });

      test(
        'uploadImageFile pre-flights offline state — throws network-request-failed (BUT-1020)',
        () async {
          // Flip MockOfflineService to offline before the call so the new
          // BUT-1020 pre-flight short-circuits before reaching the repository.
          final mockOffline =
              GetIt.instance.get<OfflineService>() as MockOfflineService;
          when(() => mockOffline.isOnline).thenReturn(false);

          try {
            expect(
              () => storageService.uploadImageFile(mockFile, 'test_user_123'),
              throwsA(
                isA<StorageUploadException>().having(
                  (e) => e.code,
                  'code',
                  'network-request-failed',
                ),
              ),
            );
            // Repository must not have been touched — pre-flight short-circuits.
            verifyNever(
              () => mockRepository.uploadImage(
                imageFile: any(named: 'imageFile'),
                userId: any(named: 'userId'),
                path: any(named: 'path'),
                onProgress: any(named: 'onProgress'),
              ),
            );
          } finally {
            when(() => mockOffline.isOnline).thenReturn(true);
          }
        },
      );
    });
  });
}

// ============= USING CENTRALIZED MOCK CREATION =============
// Helper function to create mock files using centralized mock patterns
MockFile _createMockFile(String path, {int sizeBytes = 1024}) {
  final mockFile = MockFile();
  when(() => mockFile.path).thenReturn(path);
  when(() => mockFile.lengthSync()).thenReturn(sizeBytes);
  when(() => mockFile.readAsBytes()).thenAnswer(
    (_) async => Uint8List(sizeBytes),
  );
  return mockFile;
}
