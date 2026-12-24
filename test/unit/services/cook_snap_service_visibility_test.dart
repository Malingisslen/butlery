/// BUT-1214 write-chain pin for the cook-snap visibility override.
///
/// The read side is fully covered (model `fromWire`, repository onlyMe
/// exclusion, Firestore rules) — but rules and read-queries can only act on
/// what the client STORED. The write path is three pass-throughs (dialog →
/// VM → service → `CookSnap.create`), each defaulting to `sameAsRecipe`:
/// dropping any `visibility:` forward compiles clean and every read-side test
/// stays green while "Bara jag" photos get silently shared with the recipe's
/// audience. This suite pins the service-layer link — the real
/// `CookSnapService.addCookSnap` runs end to end (connectivity gate, pick,
/// upload, build, save) over a capturing fake repository, and the assertion
/// is on the persisted snap's visibility.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/cook_snap_repository.dart';
import 'package:butlery/repositories/interfaces/friends_repository.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/moderation/content_filter_service.dart';
import 'package:butlery/services/image_picker_service.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/services/notifications/notification_types.dart';
import 'package:butlery/services/social/activity_feed_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/services/user_service.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/cook_snap_links_from_get_it.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';

/// Records every snap the service asks to persist — the assertion surface.
class _CapturingCookSnapRepository extends Fake implements CookSnapRepository {
  final List<CookSnap> saved = [];

  @override
  Future<CookSnap> addCookSnap(CookSnap snap) async {
    saved.add(snap);
    return snap;
  }
}

/// Never reached by addCookSnap (only the read paths resolve friends).
class _FakeFriendsRepository extends Fake implements FriendsRepository {}

class _MockImageUploadService extends Mock implements ImageUploadService {}

/// Captures the fire-and-forget activity-feed broadcast so the test can assert
/// the feed is handed the full album.
class _CapturingActivityFeedService extends Fake
    implements ActivityFeedService {
  final List<({List<String> photoUrls, DateTime cookedAt, String? caption})>
  emitted = [];

  @override
  Future<void> emitCookedPhotos({
    required String recipeId,
    required String recipeTitle,
    required DateTime cookedAt,
    required List<String> photoUrls,
    String? caption,
  }) async {
    emitted.add((
      photoUrls: photoUrls,
      cookedAt: cookedAt,
      caption: caption,
    ));
  }
}

const _testUserId = 'test-user-123';

void main() {
  late _CapturingCookSnapRepository repository;
  late CookSnapService service;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(ImageSource.gallery);
  });

  setUp(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();

    // executeServiceOperation's auth pre-flight reads AuthRepository
    // directly; the default registration is unauthenticated.
    TestServiceLocator.registerMock<AuthRepository>(
      MockFactory.createAuthRepository(
        isAuthenticated: true,
        userId: _testUserId,
      ),
    );

    final connectivity = MockConnectivityMonitoringService();
    when(() => connectivity.isConnectedToInternet).thenReturn(true);
    TestServiceLocator.registerMock<ConnectivityMonitoringService>(
      connectivity,
    );

    // Non-null file so the flow proceeds past the user-cancelled branch.
    final imagePicker = MockImagePickerService();
    when(
      () => imagePicker.pickImage(any()),
    ).thenAnswer((_) async => File('snap.jpg'));
    TestServiceLocator.registerMock<ImagePickerService>(imagePicker);

    // Successful upload so the flow reaches CookSnap.create + repo save.
    final uploadService = _MockImageUploadService();
    when(
      () => uploadService.uploadImage(
        file: any(named: 'file'),
        userId: any(named: 'userId'),
      ),
    ).thenAnswer(
      (_) async => UploadResult.success('https://example.com/snap.jpg'),
    );
    TestServiceLocator.registerMock<ImageUploadService>(uploadService);

    // Profile lookup for displayName/avatar — null profile is a valid path
    // (falls back to '?'); pin it explicitly rather than rely on mock luck.
    final userService = MockUserService();
    when(() => userService.currentUserProfile).thenReturn(null);
    TestServiceLocator.registerMock<UserService>(userService);

    repository = _CapturingCookSnapRepository();
    service = CookSnapService(
      repository: repository,
      friendsRepository: _FakeFriendsRepository(),
      links: cookSnapLinksFromGetIt(),
    );
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  // recipeAuthorId == current user → the author-notification branch (and its
  // NotificationService resolution) stays out of the flow under test.
  Future<CookSnapAddResult?> addSnap({
    CookSnapVisibility? visibility,
    String? caption,
  }) {
    return service.addCookSnap(
      recipeId: 'recipe-1',
      recipeAuthorId: _testUserId,
      recipeName: 'Köttbullar',
      source: ImageSource.gallery,
      caption: caption,
      visibility: visibility ?? CookSnapVisibility.sameAsRecipe,
    );
  }

  group('CookSnapService — visibility write-chain (BUT-1214)', () {
    test(
      'addCookSnap(visibility: onlyMe) persists onlyMe on the saved snap',
      () async {
        // Proves: the user's "Bara jag" choice survives the service layer into
        // the persisted document — the link that, if dropped, silently shares
        // a private photo with the recipe's audience.
        final snap = await addSnap(visibility: CookSnapVisibility.onlyMe);

        expect(
          snap,
          isNotNull,
          reason: 'sanity: the full add flow must reach the repo save',
        );
        expect(repository.saved, hasLength(1));
        expect(
          repository.saved.single.visibility,
          CookSnapVisibility.onlyMe,
          reason: 'the persisted snap must carry the author-only override',
        );
      },
    );

    test(
      'addCookSnap without an explicit visibility persists sameAsRecipe',
      () async {
        // Proves: the default direction — an ordinary snap inherits the
        // recipe's audience (BUT-901) and is NOT accidentally locked to
        // author-only, which would hide every photo from friends.
        final snap = await service.addCookSnap(
          recipeId: 'recipe-1',
          recipeAuthorId: _testUserId,
          recipeName: 'Köttbullar',
          source: ImageSource.gallery,
        );

        expect(snap, isNotNull);
        expect(repository.saved, hasLength(1));
        expect(
          repository.saved.single.visibility,
          CookSnapVisibility.sameAsRecipe,
          reason: 'omitting the override must keep the inherited audience',
        );
      },
    );
  });

  group('CookSnapService and the friends feed (BUT-2647)', () {
    late _CapturingActivityFeedService activityFeed;

    setUp(() {
      activityFeed = _CapturingActivityFeedService();
      TestServiceLocator.registerMock<ActivityFeedService>(activityFeed);
      TestServiceLocator.registerMock<ContentFilterService>(
        ContentFilterService(),
      );
    });

    test('an onlyMe photo is saved but never put in the feed', () async {
      await addSnap(visibility: CookSnapVisibility.onlyMe);

      expect(repository.saved, hasLength(1));
      expect(activityFeed.emitted, isEmpty);
    });

    test("a photo with the recipe's audience is put in the feed, dated when "
        'the snap was made', () async {
      await addSnap(caption: 'Mums');

      expect(activityFeed.emitted, hasLength(1));
      expect(activityFeed.emitted.single.caption, 'Mums');
      expect(
        activityFeed.emitted.single.cookedAt,
        repository.saved.single.createdAt,
      );
    });
  });

  group("CookSnapService and the note to the recipe's owner", () {
    late MockNotificationService notifications;

    setUpAll(() => registerFallbackValue(NotificationStrategy.cookSnapAdded));

    setUp(() {
      notifications = MockNotificationService();
      when(
        () => notifications.sendImmediateNotification(
          targetUserIds: any(named: 'targetUserIds'),
          strategy: any(named: 'strategy'),
          variables: any(named: 'variables'),
          additionalData: any(named: 'additionalData'),
        ),
      ).thenAnswer((_) async {});
      TestServiceLocator.registerMock<NotificationService>(notifications);
      TestServiceLocator.registerMock<ActivityFeedService>(
        _CapturingActivityFeedService(),
      );
    });

    // Straight to the step both the online path and the offline queue end in.
    void announce(CookSnapVisibility visibility) => service.announceCookSnap(
      CookSnap.create(
        recipeId: 'recipe-1',
        userId: _testUserId,
        userDisplayName: 'Anna',
        photoUrls: const ['https://example.com/snap.jpg'],
        visibility: visibility,
      ),
      recipeAuthorId: 'erik',
      recipeName: 'Köttbullar',
      senderName: 'Anna',
    );

    test('an onlyMe photo is never told to them', () {
      announce(CookSnapVisibility.onlyMe);

      verifyNever(
        () => notifications.sendImmediateNotification(
          targetUserIds: any(named: 'targetUserIds'),
          strategy: any(named: 'strategy'),
          variables: any(named: 'variables'),
          additionalData: any(named: 'additionalData'),
        ),
      );
    });

    test("a photo with the recipe's audience is", () {
      announce(CookSnapVisibility.sameAsRecipe);

      verify(
        () => notifications.sendImmediateNotification(
          targetUserIds: ['erik'],
          strategy: NotificationStrategy.cookSnapAdded,
          variables: any(named: 'variables'),
          additionalData: any(named: 'additionalData'),
        ),
      ).called(1);
    });
  });

  group('CookSnapService — multi-photo album write-chain (BUT-949)', () {
    test(
      'allowMultiple gallery pick uploads every file in cover-first order, '
      'takes the cover thumbnail, and broadcasts the full album to the feed',
      () async {
        // Proves the album path end to end: pickMultipleImages → per-file upload
        // loop preserving pick order → coverThumbnailUrl from the FIRST photo →
        // photoUrls list persisted AND mirrored into activity-feed extraData. A
        // regression (uploading only files.first, losing order, using the last
        // thumbnail, or dropping photoUrls) would otherwise stay green.
        final imagePicker =
            production.ServiceLocator.get<ImagePickerService>()
                as MockImagePickerService;
        when(
          () => imagePicker.pickMultipleImages(
            maxImages: any(named: 'maxImages'),
          ),
        ).thenAnswer(
          (_) async => [
            File('cover.jpg'),
            File('second.jpg'),
            File('third.jpg'),
          ],
        );

        // Distinct url + thumbnail per upload call so order and cover-selection
        // are observable, not coincidentally equal.
        final uploadService =
            production.ServiceLocator.get<ImageUploadService>()
                as _MockImageUploadService;
        var call = 0;
        when(
          () => uploadService.uploadImage(
            file: any(named: 'file'),
            userId: any(named: 'userId'),
          ),
        ).thenAnswer((_) async {
          final i = call++;
          return UploadResult.success(
            'https://example.com/photo-$i.jpg',
            thumbnailUrl: 'https://example.com/thumb-$i.jpg',
          );
        });

        // Capture the activity-feed broadcast (cooked event extraData).
        final activityFeed = _CapturingActivityFeedService();
        TestServiceLocator.registerMock<ActivityFeedService>(activityFeed);

        final snap = await service.addCookSnap(
          recipeId: 'recipe-1',
          recipeAuthorId: _testUserId,
          recipeName: 'Köttbullar',
          source: ImageSource.gallery,
          allowMultiple: true,
        );

        expect(
          snap,
          isNotNull,
          reason: 'sanity: the full album flow must reach the repo save',
        );
        expect(repository.saved, hasLength(1));
        final saved = repository.saved.single;

        expect(
          saved.photoUrls,
          equals([
            'https://example.com/photo-0.jpg',
            'https://example.com/photo-1.jpg',
            'https://example.com/photo-2.jpg',
          ]),
          reason: 'every picked file is uploaded, cover first, in pick order',
        );
        expect(
          saved.thumbnailUrl,
          equals('https://example.com/thumb-0.jpg'),
          reason:
              'the album thumbnail is the COVER (first) photo, not the '
              'last upload',
        );

        expect(
          activityFeed.emitted,
          hasLength(1),
          reason: 'exactly one cooked event is broadcast',
        );
        expect(
          activityFeed.emitted.single.photoUrls,
          equals(saved.photoUrls),
          reason: 'the feed carousel draws these; dropping one blanks it',
        );
      },
    );

    test('allowMultiple with the CAMERA source stays single-shot '
        '(pickImage, not pickMultipleImages)', () async {
      // The album pick is gallery-only by contract; camera is inherently a
      // single frame even when allowMultiple is true.
      final imagePicker =
          production.ServiceLocator.get<ImagePickerService>()
              as MockImagePickerService;

      final snap = await service.addCookSnap(
        recipeId: 'recipe-1',
        recipeAuthorId: _testUserId,
        recipeName: 'Köttbullar',
        source: ImageSource.camera,
        allowMultiple: true,
      );

      expect(snap, isNotNull);
      expect(repository.saved.single.photoUrls, hasLength(1));
      verifyNever(
        () =>
            imagePicker.pickMultipleImages(maxImages: any(named: 'maxImages')),
      );
      verify(() => imagePicker.pickImage(ImageSource.camera)).called(1);
    });
  });

  group('CookSnapService — photo the caller already picked', () {
    test('pickedFile is uploaded as the single photo and the picker is never '
        'opened', () async {
      // Proves: a caller that already has the photo (the recipe-hero camera)
      // does not make the user pick it a second time, and the snap holds
      // exactly that file. allowMultiple + gallery would otherwise reach
      // pickMultipleImages.
      final imagePicker =
          production.ServiceLocator.get<ImagePickerService>()
              as MockImagePickerService;
      final uploadService =
          production.ServiceLocator.get<ImageUploadService>()
              as _MockImageUploadService;
      final picked = File('hero.jpg');
      // Stubbed so that a service that still opens the picker completes the
      // flow and is caught by the upload and picker assertions below.
      when(
        () =>
            imagePicker.pickMultipleImages(maxImages: any(named: 'maxImages')),
      ).thenAnswer((_) async => [File('from-picker.jpg')]);

      final snap = await service.addCookSnap(
        recipeId: 'recipe-1',
        recipeAuthorId: _testUserId,
        recipeName: 'Köttbullar',
        source: ImageSource.gallery,
        allowMultiple: true,
        pickedFile: picked,
      );

      expect(snap, isNotNull);
      expect(repository.saved.single.photoUrls, hasLength(1));
      final uploaded = verify(
        () => uploadService.uploadImage(
          file: captureAny(named: 'file'),
          userId: any(named: 'userId'),
        ),
      ).captured;
      expect(uploaded, [same(picked)]);
      verifyNever(() => imagePicker.pickImage(any()));
      verifyNever(
        () =>
            imagePicker.pickMultipleImages(maxImages: any(named: 'maxImages')),
      );
    });

    test('without pickedFile the picker supplies the uploaded file', () async {
      final imagePicker =
          production.ServiceLocator.get<ImagePickerService>()
              as MockImagePickerService;
      final uploadService =
          production.ServiceLocator.get<ImageUploadService>()
              as _MockImageUploadService;
      final fromPicker = File('from-picker.jpg');
      when(
        () => imagePicker.pickImage(any()),
      ).thenAnswer((_) async => fromPicker);

      final snap = await addSnap();

      expect(snap, isNotNull);
      verify(() => imagePicker.pickImage(ImageSource.gallery)).called(1);
      final uploaded = verify(
        () => uploadService.uploadImage(
          file: captureAny(named: 'file'),
          userId: any(named: 'userId'),
        ),
      ).captured;
      expect(uploaded, [same(fromPicker)]);
    });
  });
}
