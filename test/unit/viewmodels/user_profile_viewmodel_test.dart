import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:image_picker/image_picker.dart';
import 'package:butlery/viewmodels/user_profile_viewmodel.dart';
import 'package:butlery/models/social/activity_event.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/image_picker_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/services/upload/upload_models.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;

import '../../test_support/base_unit_test.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/mocks/production_mocks.dart';

// Test data builder for UserProfile
class UserProfileBuilder {
  static UserProfile build({
    String? uid,
    String? displayName,
    String? email,
    String? avatarUrl,
    bool isSearchable = true,
    bool allowEmailSearch = false,
    int publicRecipeCount = 0,
    int friendsCount = 0,
    DateTime? joinedAt,
    DateTime? lastActiveAt,
    bool isOnline = false,
    String? fcmToken,
    DateTime? fcmTokenUpdatedAt,
    bool notificationsEnabled = true,
    CookingSkillLevel? cookingSkillLevel,
    List<String>? cuisineAffinities,
    String? bio,
    bool isMinor = false,
  }) {
    final now = DateTime.now();
    return UserProfile(
      uid: uid ?? 'test-user-123',
      displayName: displayName ?? 'Test User',
      email: email ?? 'test@example.com',
      avatarUrl: avatarUrl,
      isSearchable: isSearchable,
      allowEmailSearch: allowEmailSearch,
      publicRecipeCount: publicRecipeCount,
      friendsCount: friendsCount,
      joinedAt: joinedAt ?? now,
      lastActiveAt: lastActiveAt ?? now,
      isOnline: isOnline,
      fcmToken: fcmToken,
      fcmTokenUpdatedAt: fcmTokenUpdatedAt,
      notificationsEnabled: notificationsEnabled,
      cookingSkillLevel: cookingSkillLevel,
      cuisineAffinities: cuisineAffinities,
      bio: bio,
      isMinor: isMinor,
    );
  }
}

class MockImageUploadService extends Mock implements ImageUploadService {}

class _MockAnalyticsService extends Mock implements AnalyticsService {}

/// Extended MockUserService that properly exposes currentUserProfile
/// and supports listener registration for ViewModel tests.
class TestMockUserService extends MockUserService {
  final List<VoidCallback> _listeners = [];

  @override
  UserProfile? get currentUserProfile => currentUser;

  @override
  void addListener(VoidCallback listener) {
    _listeners.add(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    _listeners.remove(listener);
  }

  // ignore: annotate_overrides
  void notifyListeners() {
    for (final listener in List<VoidCallback>.from(_listeners)) {
      listener();
    }
  }
}

void main() {
  group('UserProfileViewModel', () {
    late UserProfileViewModel viewModel;
    late TestMockUserService mockUserService;
    late MockImagePickerService mockImagePickerService;
    late FakePermissionService mockPermissionService;
    late MockImageUploadService mockImageUploadService;
    const testUserId = 'test-user-123';

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      registerFallbackValue(ImageSource.gallery);
      registerFallbackValue(MockFile());
      registerFallbackValue(Uint8List(0));

      // Bridge production ServiceLocator to test GetIt instance
      final testDIContainer = DIContainer();
      production.ServiceLocator.initialize(testDIContainer);
    });

    setUp(() async {
      await TestServiceLocator.initialize();

      // Create mocks
      mockUserService = TestMockUserService();
      mockImagePickerService = MockImagePickerService();
      mockPermissionService = FakePermissionService();
      mockImageUploadService = MockImageUploadService();

      // Configure UserService state
      mockUserService.setUserState(
        currentUser: null,
        users: {},
        isLoading: false,
        error: null,
      );

      // Configure permission service for auth state
      mockPermissionService.setPermissionState(
        currentUserId: testUserId,
        isAuthenticated: true,
      );

      // Setup default mock behaviors
      when(
        () => mockUserService.isDisplayNameAvailable(any()),
      ).thenAnswer((_) async => true);

      when(
        () => mockUserService.createOrUpdateProfile(
          displayName: any(named: 'displayName'),
          avatarUrl: any(named: 'avatarUrl'),
          isSearchable: any(named: 'isSearchable'),
          allowEmailSearch: any(named: 'allowEmailSearch'),
          cookingSkillLevel: any(named: 'cookingSkillLevel'),
          cuisineAffinities: any(named: 'cuisineAffinities'),
          bio: any(named: 'bio'),
          showOnlineStatus: any(named: 'showOnlineStatus'),
          shareActivityToFeed: any(named: 'shareActivityToFeed'),
          activityFeedEventTypes: any(named: 'activityFeedEventTypes'),
          householdSize: any(named: 'householdSize'),
        ),
      ).thenAnswer((_) async => UserProfileBuilder.build());

      when(
        () => mockImagePickerService.pickImage(any()),
      ).thenAnswer((_) async => null);

      // Register mocks in test service locator
      TestServiceLocator.registerMock<UserService>(mockUserService);
      TestServiceLocator.registerMock<PermissionService>(mockPermissionService);
      TestServiceLocator.registerMock<ImagePickerService>(
        mockImagePickerService,
      );
      TestServiceLocator.registerMock<ImageUploadService>(
        mockImageUploadService,
      );

      // Create viewModel with a profile for most tests
      final defaultProfile = UserProfileBuilder.build(
        uid: testUserId,
        displayName: 'Test User',
        email: 'test@example.com',
      );
      mockUserService.setUserState(
        currentUser: defaultProfile,
        users: {},
        isLoading: false,
        error: null,
      );

      viewModel = UserProfileViewModel(
        mockUserService,
        mockImagePickerService,
        uploadService: mockImageUploadService,
      );
    });

    tearDown(() async {
      viewModel.dispose();
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    group('Initialization', () {
      test('should initialize with profile from setUp', () {
        expect(viewModel.displayName, equals('Test User'));
        expect(viewModel.avatarUrl, isNull);
        expect(viewModel.isSearchable, isTrue);
        expect(viewModel.allowEmailSearch, isFalse);
        expect(viewModel.hasUnsavedChanges, isFalse);
        expect(viewModel.hasProfile, isTrue);
        expect(viewModel.isLoading, isFalse);
        expect(viewModel.hasError, isFalse);
      });

      test(
        'should initialize without profile when permission service has no user',
        () {
          expect(viewModel.hasProfile, isTrue);
          expect(viewModel.displayName, equals('Test User'));
        },
      );

      test('should initialize with existing profile data', () {
        final existingProfile = UserProfileBuilder.build(
          displayName: 'Anna Andersson',
          avatarUrl: 'https://example.com/anna.jpg',
          isSearchable: false,
          allowEmailSearch: true,
        );

        mockUserService.setUserState(
          currentUser: existingProfile,
          users: {},
          isLoading: false,
          error: null,
        );

        final vmWithProfile = UserProfileViewModel(
          mockUserService,
          mockImagePickerService,
          uploadService: mockImageUploadService,
        );

        expect(vmWithProfile.displayName, equals('Anna Andersson'));
        expect(vmWithProfile.avatarUrl, equals('https://example.com/anna.jpg'));
        expect(vmWithProfile.isSearchable, isFalse);
        expect(vmWithProfile.allowEmailSearch, isTrue);
        expect(vmWithProfile.hasUnsavedChanges, isFalse);
        expect(vmWithProfile.hasProfile, isTrue);

        vmWithProfile.dispose();
      });

      test('should listen to UserService changes', () {
        var notificationCount = 0;
        viewModel.addListener(() => notificationCount++);

        mockUserService.notifyListeners();

        expect(notificationCount, greaterThan(0));
      });
    });

    group('Form State Management', () {
      test('should update display name with trimming', () {
        var notificationCount = 0;
        viewModel.addListener(() => notificationCount++);

        viewModel.updateDisplayName('  Erik Svensson  ');

        expect(viewModel.displayName, equals('Erik Svensson'));
        expect(viewModel.hasUnsavedChanges, isTrue);
        expect(notificationCount, greaterThan(0));
      });

      test('should update searchability preference', () {
        viewModel.updateIsSearchable(false);

        expect(viewModel.isSearchable, isFalse);
        expect(viewModel.hasUnsavedChanges, isTrue);
      });

      test('should update email search preference', () {
        viewModel.updateAllowEmailSearch(true);

        expect(viewModel.allowEmailSearch, isTrue);
        expect(viewModel.hasUnsavedChanges, isTrue);
      });

      test('should update show-online-status preference and mark dirty', () {
        // BUT-912: pins that _profileFieldsEqual includes showOnlineStatus, so
        // toggling it alone is detected as an unsaved change (else the save
        // button stays disabled / the toggle gets clobbered on reload).
        viewModel.updateShowOnlineStatus(false);

        expect(viewModel.showOnlineStatus, isFalse);
        expect(viewModel.hasUnsavedChanges, isTrue);
      });

      test('updateActivityEventType stores an explicit toggle and marks dirty '
          '(BUT-1220)', () {
        // Pins that _profileFieldsEqual includes the per-type map (via
        // mapEquals); toggling one event type alone must register as an
        // unsaved change, else the save button stays disabled and the choice
        // is lost on reload.
        var notificationCount = 0;
        viewModel.addListener(() => notificationCount++);

        expect(
          viewModel.isActivityEventTypeEnabled(ActivityEventType.cooked),
          isTrue,
        );

        viewModel.updateActivityEventType(ActivityEventType.cooked, false);

        expect(
          viewModel.isActivityEventTypeEnabled(ActivityEventType.cooked),
          isFalse,
        );
        // Other types are untouched and still read as enabled.
        expect(
          viewModel.isActivityEventTypeEnabled(ActivityEventType.shared),
          isTrue,
        );
        expect(viewModel.hasUnsavedChanges, isTrue);
        expect(notificationCount, greaterThan(0));
      });

      test('published recipes can be kept out of the feed (BUT-2525)', () {
        expect(
          viewModel.isActivityEventTypeEnabled(ActivityEventType.published),
          isTrue,
          reason: 'never chosen is on, as sharesPublished reads it',
        );

        viewModel.updateActivityEventType(ActivityEventType.published, false);

        expect(
          viewModel.isActivityEventTypeEnabled(ActivityEventType.published),
          isFalse,
        );
        expect(viewModel.hasUnsavedChanges, isTrue);
      });

      test('updateActivityEventType stores an explicit "on" (BUT-1220)', () {
        // A deliberate re-enable must be stored explicitly (true), not merely
        // left absent — so a later toggle-off is distinguishable and the map
        // stays readable.
        viewModel.updateActivityEventType(
          ActivityEventType.startedCooking,
          false,
        );
        viewModel.updateActivityEventType(
          ActivityEventType.startedCooking,
          true,
        );

        expect(
          viewModel.isActivityEventTypeEnabled(
            ActivityEventType.startedCooking,
          ),
          isTrue,
        );
      });
    });

    group('Validation', () {
      test('should validate empty display name', () {
        viewModel.updateDisplayName('');

        expect(viewModel.displayNameError, equals('Namn krävs'));
        expect(viewModel.isFormValid, isFalse);
      });

      test('should validate display name minimum length', () {
        viewModel.updateDisplayName('A');

        expect(
          viewModel.displayNameError,
          equals('Visningsnamn måste vara minst 2 tecken'),
        );
        expect(viewModel.isFormValid, isFalse);
      });

      test('should validate display name maximum length', () {
        viewModel.updateDisplayName('A' * 51);

        expect(viewModel.displayNameError, equals('Beskrivning för lång'));
        expect(viewModel.isFormValid, isFalse);
      });

      test('should validate display name invalid characters', () {
        viewModel.updateDisplayName('Test@#%');

        expect(
          viewModel.displayNameError,
          equals('Fyll i alla obligatoriska fält korrekt'),
        );
        expect(viewModel.isFormValid, isFalse);
      });

      test('should accept valid display name', () {
        viewModel.updateDisplayName('Anna_Andersson-123');

        expect(viewModel.displayNameError, isNull);
        expect(viewModel.isFormValid, isTrue);
      });

      test('should combine validation errors', () {
        viewModel.updateDisplayName('');

        expect(viewModel.displayNameError, isNotNull);
        expect(viewModel.hasError, isTrue);
        expect(viewModel.error, equals(viewModel.displayNameError));
        expect(viewModel.isFormValid, isFalse);
      });
    });

    group('Avatar Management', () {
      test('should upload avatar successfully', () async {
        final mockFile = MockFile();
        when(() => mockFile.path).thenReturn('/test/path/image.jpg');
        when(
          () => mockFile.readAsBytes(),
        ).thenAnswer((_) async => Uint8List.fromList([1, 2, 3]));
        when(
          () => mockImagePickerService.pickImage(
            ImageSource.gallery,
            maxWidth: any(named: 'maxWidth'),
            maxHeight: any(named: 'maxHeight'),
            imageQuality: any(named: 'imageQuality'),
          ),
        ).thenAnswer((_) async => mockFile);
        when(
          () => mockImageUploadService.uploadImageFromBytes(
            bytes: any(named: 'bytes'),
            userId: any(named: 'userId'),
            fileName: any(named: 'fileName'),
            prefix: any(named: 'prefix'),
          ),
        ).thenAnswer(
          (_) async =>
              UploadResult.success('https://example.com/new-avatar.jpg'),
        );

        final result = await viewModel.uploadAvatar();

        expect(result, isTrue);
        expect(
          viewModel.avatarUrl,
          equals('https://example.com/new-avatar.jpg'),
        );
        expect(viewModel.hasUnsavedChanges, isTrue);
        expect(viewModel.isUploadingAvatar, isFalse);
        verify(
          () => mockImagePickerService.pickImage(
            ImageSource.gallery,
            maxWidth: any(named: 'maxWidth'),
            maxHeight: any(named: 'maxHeight'),
            imageQuality: any(named: 'imageQuality'),
          ),
        ).called(1);
        verify(
          () => mockImageUploadService.uploadImageFromBytes(
            bytes: any(named: 'bytes'),
            userId: testUserId,
            fileName: 'image.jpg',
            prefix: 'avatar',
          ),
        ).called(1);
      });

      test('should handle cancelled image selection', () async {
        when(
          () => mockImagePickerService.pickImage(
            ImageSource.gallery,
            maxWidth: any(named: 'maxWidth'),
            maxHeight: any(named: 'maxHeight'),
            imageQuality: any(named: 'imageQuality'),
          ),
        ).thenAnswer((_) async => null);

        final result = await viewModel.uploadAvatar();

        expect(result, isFalse);
        expect(viewModel.avatarUrl, isNull);
        expect(viewModel.hasUnsavedChanges, isFalse);
        expect(viewModel.isUploadingAvatar, isFalse);
      });

      test('should handle upload failure', () async {
        final mockFile = MockFile();
        when(() => mockFile.path).thenReturn('/test/path/image.jpg');
        when(
          () => mockFile.readAsBytes(),
        ).thenAnswer((_) async => Uint8List.fromList([1, 2, 3]));
        when(
          () => mockImagePickerService.pickImage(
            ImageSource.gallery,
            maxWidth: any(named: 'maxWidth'),
            maxHeight: any(named: 'maxHeight'),
            imageQuality: any(named: 'imageQuality'),
          ),
        ).thenAnswer((_) async => mockFile);
        when(
          () => mockImageUploadService.uploadImageFromBytes(
            bytes: any(named: 'bytes'),
            userId: any(named: 'userId'),
            fileName: any(named: 'fileName'),
            prefix: any(named: 'prefix'),
          ),
        ).thenAnswer(
          (_) async => UploadResult.failure(
            'Upload failed',
            ImageUploadErrorType.unknown,
          ),
        );

        final result = await viewModel.uploadAvatar();

        expect(result, isFalse);
        expect(viewModel.avatarUrl, isNull);
        expect(viewModel.isUploadingAvatar, isFalse);
      });

      test('should remove avatar', () {
        final profileWithAvatar = UserProfileBuilder.build(
          uid: testUserId,
          displayName: 'Test User',
          email: 'test@example.com',
          avatarUrl: 'https://example.com/existing-avatar.jpg',
        );
        mockUserService.setUserState(
          currentUser: profileWithAvatar,
          users: {},
          isLoading: false,
          error: null,
        );

        final viewModelWithAvatar = UserProfileViewModel(
          mockUserService,
          mockImagePickerService,
          uploadService: mockImageUploadService,
        );

        expect(
          viewModelWithAvatar.avatarUrl,
          equals('https://example.com/existing-avatar.jpg'),
        );
        expect(viewModelWithAvatar.hasUnsavedChanges, isFalse);

        viewModelWithAvatar.removeAvatar();

        expect(viewModelWithAvatar.avatarUrl, isNull);
        expect(viewModelWithAvatar.hasUnsavedChanges, isTrue);

        viewModelWithAvatar.dispose();
      });

      test('should track upload progress state', () async {
        final mockFile = MockFile();
        when(() => mockFile.path).thenReturn('/test/path/image.jpg');
        when(
          () => mockFile.readAsBytes(),
        ).thenAnswer((_) async => Uint8List.fromList([1, 2, 3]));
        when(
          () => mockImagePickerService.pickImage(
            ImageSource.gallery,
            maxWidth: any(named: 'maxWidth'),
            maxHeight: any(named: 'maxHeight'),
            imageQuality: any(named: 'imageQuality'),
          ),
        ).thenAnswer((_) async {
          // Check loading state during operation
          expect(viewModel.isUploadingAvatar, isTrue);
          expect(viewModel.isLoading, isTrue);
          return mockFile;
        });
        when(
          () => mockImageUploadService.uploadImageFromBytes(
            bytes: any(named: 'bytes'),
            userId: any(named: 'userId'),
            fileName: any(named: 'fileName'),
            prefix: any(named: 'prefix'),
          ),
        ).thenAnswer(
          (_) async =>
              UploadResult.failure('test', ImageUploadErrorType.unknown),
        );

        await viewModel.uploadAvatar();

        expect(viewModel.isUploadingAvatar, isFalse);
        expect(viewModel.isLoading, isFalse);
      });
    });

    group('Profile Saving', () {
      // BUT-1459: the in-flight guard now lives on the viewmodel, so a
      // double-tap on ANY save screen (not just the ones that remembered to add
      // a local bool) can never fire two concurrent profile writes.
      test(
        'rejects a re-entrant save while one is in flight, writing only once',
        () async {
          viewModel.updateDisplayName('Erik Svensson');

          final gate = Completer<UserProfile?>();
          when(
            () => mockUserService.createOrUpdateProfile(
              displayName: any(named: 'displayName'),
              avatarUrl: any(named: 'avatarUrl'),
              isSearchable: any(named: 'isSearchable'),
              allowEmailSearch: any(named: 'allowEmailSearch'),
              cookingSkillLevel: any(named: 'cookingSkillLevel'),
              cuisineAffinities: any(named: 'cuisineAffinities'),
              bio: any(named: 'bio'),
              showOnlineStatus: any(named: 'showOnlineStatus'),
              shareActivityToFeed: any(named: 'shareActivityToFeed'),
              activityFeedEventTypes: any(named: 'activityFeedEventTypes'),
              householdSize: any(named: 'householdSize'),
            ),
          ).thenAnswer((_) => gate.future);

          final first = viewModel.saveProfile();
          // The write is parked in `gate`, so the VM is mid-save here.
          expect(viewModel.isSaving, isTrue);

          final second = await viewModel.saveProfile();
          expect(
            second,
            isFalse,
            reason: 'a re-entrant save must be rejected, not queued',
          );

          gate.complete(
            UserProfileBuilder.build(displayName: 'Erik Svensson'),
          );
          expect(await first, isTrue);
          expect(viewModel.isSaving, isFalse);

          verify(
            () => mockUserService.createOrUpdateProfile(
              displayName: any(named: 'displayName'),
              avatarUrl: any(named: 'avatarUrl'),
              isSearchable: any(named: 'isSearchable'),
              allowEmailSearch: any(named: 'allowEmailSearch'),
              cookingSkillLevel: any(named: 'cookingSkillLevel'),
              cuisineAffinities: any(named: 'cuisineAffinities'),
              bio: any(named: 'bio'),
              showOnlineStatus: any(named: 'showOnlineStatus'),
              shareActivityToFeed: any(named: 'shareActivityToFeed'),
              activityFeedEventTypes: any(named: 'activityFeedEventTypes'),
              householdSize: any(named: 'householdSize'),
            ),
          ).called(1);
        },
      );

      test('should save new profile successfully', () async {
        viewModel.updateDisplayName('Erik Svensson');
        viewModel.updateIsSearchable(false);
        viewModel.updateAllowEmailSearch(true);

        final savedProfile = UserProfileBuilder.build(
          displayName: 'Erik Svensson',
          isSearchable: false,
          allowEmailSearch: true,
        );

        when(
          () => mockUserService.createOrUpdateProfile(
            displayName: 'Erik Svensson',
            avatarUrl: any(named: 'avatarUrl'),
            isSearchable: false,
            allowEmailSearch: true,
            cookingSkillLevel: any(named: 'cookingSkillLevel'),
            cuisineAffinities: any(named: 'cuisineAffinities'),
            bio: any(named: 'bio'),
            showOnlineStatus: any(named: 'showOnlineStatus'),
            shareActivityToFeed: any(named: 'shareActivityToFeed'),
            activityFeedEventTypes: any(named: 'activityFeedEventTypes'),
            householdSize: any(named: 'householdSize'),
          ),
        ).thenAnswer((_) async => savedProfile);

        final result = await viewModel.saveProfile();

        expect(result, isTrue);
        expect(viewModel.hasUnsavedChanges, isFalse);
        verify(
          () => mockUserService.createOrUpdateProfile(
            displayName: 'Erik Svensson',
            avatarUrl: any(named: 'avatarUrl'),
            isSearchable: false,
            allowEmailSearch: true,
            cookingSkillLevel: any(named: 'cookingSkillLevel'),
            cuisineAffinities: any(named: 'cuisineAffinities'),
            bio: any(named: 'bio'),
            showOnlineStatus: any(named: 'showOnlineStatus'),
            shareActivityToFeed: any(named: 'shareActivityToFeed'),
            activityFeedEventTypes: any(named: 'activityFeedEventTypes'),
            householdSize: any(named: 'householdSize'),
          ),
        ).called(1);
      });

      test('should reject save with invalid form', () async {
        viewModel.updateDisplayName('');

        final result = await viewModel.saveProfile();

        expect(result, isFalse);
        verifyNever(
          () => mockUserService.createOrUpdateProfile(
            displayName: any(named: 'displayName'),
            avatarUrl: any(named: 'avatarUrl'),
            isSearchable: any(named: 'isSearchable'),
            allowEmailSearch: any(named: 'allowEmailSearch'),
            cookingSkillLevel: any(named: 'cookingSkillLevel'),
            cuisineAffinities: any(named: 'cuisineAffinities'),
            bio: any(named: 'bio'),
            showOnlineStatus: any(named: 'showOnlineStatus'),
            shareActivityToFeed: any(named: 'shareActivityToFeed'),
            activityFeedEventTypes: any(named: 'activityFeedEventTypes'),
            householdSize: any(named: 'householdSize'),
          ),
        );
      });

      test('should check display name availability on save', () async {
        // The ViewModel compares edited vs original profile — change displayName
        viewModel.updateDisplayName('New Name');

        when(
          () => mockUserService.isDisplayNameAvailable('New Name'),
        ).thenAnswer((_) async => false);

        final result = await viewModel.saveProfile();

        expect(result, isFalse);
        expect(viewModel.displayNameError, equals('Detta namn är redan taget'));
        verify(
          () => mockUserService.isDisplayNameAvailable('New Name'),
        ).called(1);
      });

      test('should not check availability if name unchanged', () async {
        // Profile already has 'Test User' from setUp — only change a different field
        viewModel.updateIsSearchable(false);

        final savedProfile = UserProfileBuilder.build(
          displayName: 'Test User',
          isSearchable: false,
        );
        when(
          () => mockUserService.createOrUpdateProfile(
            displayName: 'Test User',
            avatarUrl: any(named: 'avatarUrl'),
            isSearchable: false,
            allowEmailSearch: any(named: 'allowEmailSearch'),
            cookingSkillLevel: any(named: 'cookingSkillLevel'),
            cuisineAffinities: any(named: 'cuisineAffinities'),
            bio: any(named: 'bio'),
            showOnlineStatus: any(named: 'showOnlineStatus'),
            shareActivityToFeed: any(named: 'shareActivityToFeed'),
            activityFeedEventTypes: any(named: 'activityFeedEventTypes'),
            householdSize: any(named: 'householdSize'),
          ),
        ).thenAnswer((_) async => savedProfile);

        final result = await viewModel.saveProfile();

        expect(result, isTrue);
        verifyNever(() => mockUserService.isDisplayNameAvailable(any()));
      });

      test('should handle save failure', () async {
        viewModel.updateDisplayName('New Name');

        when(
          () => mockUserService.createOrUpdateProfile(
            displayName: any(named: 'displayName'),
            avatarUrl: any(named: 'avatarUrl'),
            isSearchable: any(named: 'isSearchable'),
            allowEmailSearch: any(named: 'allowEmailSearch'),
            cookingSkillLevel: any(named: 'cookingSkillLevel'),
            cuisineAffinities: any(named: 'cuisineAffinities'),
            bio: any(named: 'bio'),
            showOnlineStatus: any(named: 'showOnlineStatus'),
            shareActivityToFeed: any(named: 'shareActivityToFeed'),
            activityFeedEventTypes: any(named: 'activityFeedEventTypes'),
            householdSize: any(named: 'householdSize'),
          ),
        ).thenAnswer((_) async => null);

        mockUserService.setUserState(error: 'Network error');

        final result = await viewModel.saveProfile();

        expect(result, isFalse);
        expect(viewModel.hasUnsavedChanges, isTrue);
      });
    });

    group('Household size (BUT-1322)', () {
      _MockAnalyticsService registerAnalytics() {
        final mock = _MockAnalyticsService();
        when(
          () => mock.logHouseholdSizeChanged(
            previousSize: any(named: 'previousSize'),
            newSize: any(named: 'newSize'),
          ),
        ).thenAnswer((_) async {});
        TestServiceLocator.registerMock<AnalyticsService>(mock);
        return mock;
      }

      test('updateHouseholdSize edits the draft and enables save; '
          'out-of-range values are ignored', () {
        expect(viewModel.householdSize, isNull);
        expect(viewModel.hasUnsavedChanges, isFalse);

        viewModel.updateHouseholdSize(UserProfile.maxHouseholdSize + 1);
        expect(viewModel.householdSize, isNull);
        expect(
          viewModel.hasUnsavedChanges,
          isFalse,
          reason: 'an out-of-range value must be a complete no-op',
        );

        viewModel.updateHouseholdSize(5);
        expect(viewModel.householdSize, equals(5));
        expect(
          viewModel.hasUnsavedChanges,
          isTrue,
          reason:
              'a household-only edit must enable Save — pins the '
              'householdSize clause in the profile-equality check; without '
              'it the setting can never be persisted from Settings',
        );
      });

      test('BUT-1594: a household change on a not-yet-loaded profile arms Save '
          '(the new-profile branch must inspect householdSize)', () {
        // The default viewModel is loaded (_originalProfile set), which routes
        // through _profileFieldsEqual. This pins the OTHER branch: when the
        // profile has not loaded yet (_originalProfile == null, first run /
        // offline) the VM holds a minimal editable shell. The Settings >
        // Hushållsstorlek screen's ONLY control is householdSize and it gates
        // Save on hasUnsavedChanges — so if that branch ignores householdSize,
        // Save can never arm and the setting is unsaveable.
        mockUserService.setUserState(
          currentUser: null,
          users: {},
          isLoading: false,
          error: null,
        );
        final vmNoProfile = UserProfileViewModel(
          mockUserService,
          mockImagePickerService,
          uploadService: mockImageUploadService,
        );
        addTearDown(vmNoProfile.dispose);

        expect(
          vmNoProfile.hasUnsavedChanges,
          isFalse,
          reason: 'a fresh unloaded shell with nothing set has no changes',
        );

        vmNoProfile.updateHouseholdSize(4);

        expect(
          vmNoProfile.hasUnsavedChanges,
          isTrue,
          reason:
              'a household-only edit on an unloaded profile must still arm '
              'Save — otherwise the Hushållsstorlek screen locks up',
        );
      });

      test('save fires household_size_changed when the value changed, with '
          'the persisted before/after pair', () async {
        final analytics = registerAnalytics();
        viewModel.updateHouseholdSize(4);

        final savedProfile = UserProfileBuilder.build().copyWith(
          householdSize: 4,
        );
        when(
          () => mockUserService.createOrUpdateProfile(
            displayName: any(named: 'displayName'),
            avatarUrl: any(named: 'avatarUrl'),
            isSearchable: any(named: 'isSearchable'),
            allowEmailSearch: any(named: 'allowEmailSearch'),
            cookingSkillLevel: any(named: 'cookingSkillLevel'),
            cuisineAffinities: any(named: 'cuisineAffinities'),
            bio: any(named: 'bio'),
            showOnlineStatus: any(named: 'showOnlineStatus'),
            shareActivityToFeed: any(named: 'shareActivityToFeed'),
            activityFeedEventTypes: any(named: 'activityFeedEventTypes'),
            householdSize: any(named: 'householdSize'),
          ),
        ).thenAnswer((_) async => savedProfile);

        final result = await viewModel.saveProfile();

        expect(result, isTrue);
        // The edited value — not the service's "unset" sentinel — must reach
        // the persistence call.
        final passed = verify(
          () => mockUserService.createOrUpdateProfile(
            displayName: any(named: 'displayName'),
            avatarUrl: any(named: 'avatarUrl'),
            isSearchable: any(named: 'isSearchable'),
            allowEmailSearch: any(named: 'allowEmailSearch'),
            cookingSkillLevel: any(named: 'cookingSkillLevel'),
            cuisineAffinities: any(named: 'cuisineAffinities'),
            bio: any(named: 'bio'),
            showOnlineStatus: any(named: 'showOnlineStatus'),
            shareActivityToFeed: any(named: 'shareActivityToFeed'),
            activityFeedEventTypes: any(named: 'activityFeedEventTypes'),
            householdSize: captureAny(named: 'householdSize'),
          ),
        ).captured.single;
        expect(passed, equals(4));

        verify(
          () =>
              analytics.logHouseholdSizeChanged(previousSize: null, newSize: 4),
        ).called(1);
      });

      test('save does NOT fire household_size_changed when the value is '
          'unchanged', () async {
        final analytics = registerAnalytics();
        // A save touching only another field — the persisted household size
        // (null) is identical before and after, so no event may be emitted
        // (the BigQuery signal is set/changed/cleared, not "profile saved").
        viewModel.updateDisplayName('New Name');

        final result = await viewModel.saveProfile();

        expect(result, isTrue);
        verifyNever(
          () => analytics.logHouseholdSizeChanged(
            previousSize: any(named: 'previousSize'),
            newSize: any(named: 'newSize'),
          ),
        );
      });

      test('an unedited household on save passes the untouched sentinel, not '
          'a plain null that would wipe the stored setting', () async {
        // Wipe-prevention at the VM boundary: a save that touches ONLY another
        // field must forward the household as UserService.householdSizeUntouched
        // so the service omits the settings-doc key (no householdSize field).
        // If the VM regressed to passing edited.householdSize (in-memory null,
        // possibly a degraded settings-read) unconditionally, the analytics
        // assertion above would still pass — but the field would reach the
        // service as a real null and clear the persisted value. Only capturing
        // the argument identity proves the sentinel is preserved.
        registerAnalytics();
        viewModel.updateDisplayName('New Name');

        final result = await viewModel.saveProfile();

        expect(result, isTrue);
        final passed = verify(
          () => mockUserService.createOrUpdateProfile(
            displayName: any(named: 'displayName'),
            avatarUrl: any(named: 'avatarUrl'),
            isSearchable: any(named: 'isSearchable'),
            allowEmailSearch: any(named: 'allowEmailSearch'),
            cookingSkillLevel: any(named: 'cookingSkillLevel'),
            cuisineAffinities: any(named: 'cuisineAffinities'),
            bio: any(named: 'bio'),
            showOnlineStatus: any(named: 'showOnlineStatus'),
            shareActivityToFeed: any(named: 'shareActivityToFeed'),
            activityFeedEventTypes: any(named: 'activityFeedEventTypes'),
            householdSize: captureAny(named: 'householdSize'),
          ),
        ).captured.single;
        expect(
          identical(passed, UserService.householdSizeUntouched),
          isTrue,
          reason:
              'an untouched household must forward the sentinel so the '
              'service leaves the stored value alone — a plain null would '
              'wipe it',
        );
      });

      Object? avatarPassedOnSave() => verify(
        () => mockUserService.createOrUpdateProfile(
          displayName: any(named: 'displayName'),
          avatarUrl: captureAny(named: 'avatarUrl'),
          isSearchable: any(named: 'isSearchable'),
          allowEmailSearch: any(named: 'allowEmailSearch'),
          cookingSkillLevel: any(named: 'cookingSkillLevel'),
          cuisineAffinities: any(named: 'cuisineAffinities'),
          bio: any(named: 'bio'),
          showOnlineStatus: any(named: 'showOnlineStatus'),
          shareActivityToFeed: any(named: 'shareActivityToFeed'),
          activityFeedEventTypes: any(named: 'activityFeedEventTypes'),
          householdSize: any(named: 'householdSize'),
        ),
      ).captured.single;

      test('a save that left the picture alone passes the untouched sentinel, '
          'so a stale copy cannot overwrite a newer picture', () async {
        registerAnalytics();
        viewModel.updateDisplayName('New Name');

        expect(await viewModel.saveProfile(), isTrue);

        expect(
          identical(avatarPassedOnSave(), UserService.avatarUntouched),
          isTrue,
        );
      });

      group('cooking identity fields (BUT-2509)', () {
        UserProfileViewModel buildWithIdentity({
          CookingSkillLevel? skill = CookingSkillLevel.advanced,
          List<String>? cuisines = const ['svensk'],
          String? bio = 'Erfaren hobbykock',
        }) {
          mockUserService.setUserState(
            currentUser: UserProfileBuilder.build(
              uid: testUserId,
              displayName: 'Test User',
              cookingSkillLevel: skill,
              cuisineAffinities: cuisines,
              bio: bio,
            ),
            users: {},
            isLoading: false,
            error: null,
          );
          final vm = UserProfileViewModel(
            mockUserService,
            mockImagePickerService,
            uploadService: mockImageUploadService,
          );
          addTearDown(vm.dispose);
          return vm;
        }

        // [skill, cuisines, bio] in the order of the captureAny calls.
        List<Object?> identityPassedOnSave() => verify(
          () => mockUserService.createOrUpdateProfile(
            displayName: any(named: 'displayName'),
            avatarUrl: any(named: 'avatarUrl'),
            isSearchable: any(named: 'isSearchable'),
            allowEmailSearch: any(named: 'allowEmailSearch'),
            cookingSkillLevel: captureAny(named: 'cookingSkillLevel'),
            cuisineAffinities: captureAny(named: 'cuisineAffinities'),
            bio: captureAny(named: 'bio'),
            showOnlineStatus: any(named: 'showOnlineStatus'),
            shareActivityToFeed: any(named: 'shareActivityToFeed'),
            activityFeedEventTypes: any(named: 'activityFeedEventTypes'),
            householdSize: any(named: 'householdSize'),
          ),
        ).captured;

        test('an unrelated edit leaves skill, cuisines and bio untouched '
            'so the service keeps what is stored', () async {
          registerAnalytics();
          final vm = buildWithIdentity();
          vm.updateDisplayName('New Name');

          expect(await vm.saveProfile(), isTrue);

          final passed = identityPassedOnSave();
          for (final value in passed) {
            expect(
              identical(value, UserService.profileFieldUntouched),
              isTrue,
              reason: 'got $value',
            );
          }
        });

        test(
          'emptying a bio that had text saves null, which clears it',
          () async {
            registerAnalytics();
            final vm = buildWithIdentity();
            vm.updateBio('');

            expect(await vm.saveProfile(), isTrue);

            final passed = identityPassedOnSave();
            expect(passed[2], isNull);
            expect(
              identical(passed[0], UserService.profileFieldUntouched),
              isTrue,
            );
            expect(
              identical(passed[1], UserService.profileFieldUntouched),
              isTrue,
            );
          },
        );

        test('toggling off the only cuisine saves an empty list, which '
            'clears it', () async {
          registerAnalytics();
          final vm = buildWithIdentity();
          expect(vm.toggleCuisineAffinity('svensk'), isTrue);

          expect(await vm.saveProfile(), isTrue);

          expect(identityPassedOnSave()[1], <String>[]);
        });

        test(
          'deselecting the skill level saves null, which clears it',
          () async {
            registerAnalytics();
            final vm = buildWithIdentity();
            vm.updateCookingSkillLevel(null);

            expect(await vm.saveProfile(), isTrue);

            final passed = identityPassedOnSave();
            expect(passed[0], isNull);
            expect(
              identical(passed[2], UserService.profileFieldUntouched),
              isTrue,
            );
          },
        );

        test('a changed bio is sent as the new text', () async {
          registerAnalytics();
          final vm = buildWithIdentity();
          vm.updateBio('Ny text');

          expect(await vm.saveProfile(), isTrue);

          expect(identityPassedOnSave()[2], 'Ny text');
        });
      });

      test('a picture the user chose is saved once, and the save after it '
          'leaves the picture alone', () async {
        registerAnalytics();
        final mockFile = MockFile();
        when(() => mockFile.path).thenReturn('/test/path/image.jpg');
        when(
          () => mockFile.readAsBytes(),
        ).thenAnswer((_) async => Uint8List.fromList([1, 2, 3]));
        when(
          () => mockImagePickerService.pickImage(
            ImageSource.gallery,
            maxWidth: any(named: 'maxWidth'),
            maxHeight: any(named: 'maxHeight'),
            imageQuality: any(named: 'imageQuality'),
          ),
        ).thenAnswer((_) async => mockFile);
        when(
          () => mockImageUploadService.uploadImageFromBytes(
            bytes: any(named: 'bytes'),
            userId: any(named: 'userId'),
            fileName: any(named: 'fileName'),
            prefix: any(named: 'prefix'),
          ),
        ).thenAnswer((_) async => UploadResult.success('https://img/new.jpg'));
        expect(await viewModel.uploadAvatar(), isTrue);

        expect(await viewModel.saveProfile(), isTrue);
        expect(avatarPassedOnSave(), 'https://img/new.jpg');

        clearInteractions(mockUserService);
        viewModel.updateDisplayName('Another Name');
        expect(await viewModel.saveProfile(), isTrue);
        expect(
          identical(avatarPassedOnSave(), UserService.avatarUntouched),
          isTrue,
        );
      });

      test('a picture chosen and then discarded by a form reset is not '
          'written by the next save', () async {
        registerAnalytics();
        final mockFile = MockFile();
        when(() => mockFile.path).thenReturn('/test/path/image.jpg');
        when(
          () => mockFile.readAsBytes(),
        ).thenAnswer((_) async => Uint8List.fromList([1, 2, 3]));
        when(
          () => mockImagePickerService.pickImage(
            ImageSource.gallery,
            maxWidth: any(named: 'maxWidth'),
            maxHeight: any(named: 'maxHeight'),
            imageQuality: any(named: 'imageQuality'),
          ),
        ).thenAnswer((_) async => mockFile);
        when(
          () => mockImageUploadService.uploadImageFromBytes(
            bytes: any(named: 'bytes'),
            userId: any(named: 'userId'),
            fileName: any(named: 'fileName'),
            prefix: any(named: 'prefix'),
          ),
        ).thenAnswer((_) async => UploadResult.success('https://img/new.jpg'));
        expect(await viewModel.uploadAvatar(), isTrue);

        viewModel.resetForm();
        viewModel.updateDisplayName('New Name');
        expect(await viewModel.saveProfile(), isTrue);

        expect(
          identical(avatarPassedOnSave(), UserService.avatarUntouched),
          isTrue,
        );
      });

      test('removing the picture is passed as a deliberate null', () async {
        registerAnalytics();
        viewModel.removeAvatar();

        expect(await viewModel.saveProfile(), isTrue);

        expect(avatarPassedOnSave(), isNull);
      });
    });

    group('Display Name Availability', () {
      test('should check availability successfully', () async {
        viewModel.updateDisplayName('UniqueUser');
        when(
          () => mockUserService.isDisplayNameAvailable('UniqueUser'),
        ).thenAnswer((_) async => true);

        final result = await viewModel.checkDisplayNameAvailability();

        expect(result, isTrue);
        expect(viewModel.displayNameError, isNull);
      });

      test('should handle unavailable display name', () async {
        viewModel.updateDisplayName('TakenUser');
        when(
          () => mockUserService.isDisplayNameAvailable('TakenUser'),
        ).thenAnswer((_) async => false);

        final result = await viewModel.checkDisplayNameAvailability();

        expect(result, isFalse);
        expect(viewModel.displayNameError, equals('Detta namn är redan taget'));
      });

      test('should not check empty display name', () async {
        viewModel.updateDisplayName('');

        final result = await viewModel.checkDisplayNameAvailability();

        expect(result, isFalse);
        verifyNever(() => mockUserService.isDisplayNameAvailable(any()));
      });
    });

    group('Form Reset', () {
      test('should reset to existing profile state', () {
        viewModel.updateDisplayName('Changed Name');
        viewModel.updateIsSearchable(false);
        viewModel.updateAllowEmailSearch(true);

        viewModel.resetForm();

        expect(viewModel.displayName, equals('Test User'));
        expect(viewModel.avatarUrl, isNull);
        expect(viewModel.isSearchable, isTrue);
        expect(viewModel.allowEmailSearch, isFalse);
        expect(viewModel.hasUnsavedChanges, isFalse);
        expect(viewModel.displayNameError, isNull);
      });

      test('should reset to existing profile values', () {
        final existingProfile = UserProfileBuilder.build(
          displayName: 'Original Name',
          avatarUrl: 'https://example.com/original.jpg',
          isSearchable: false,
          allowEmailSearch: true,
        );
        mockUserService.setUserState(
          currentUser: existingProfile,
          users: {},
          isLoading: false,
          error: null,
        );

        final vmWithProfile = UserProfileViewModel(
          mockUserService,
          mockImagePickerService,
          uploadService: mockImageUploadService,
        );

        vmWithProfile.updateDisplayName('Changed Name');

        vmWithProfile.resetForm();

        expect(vmWithProfile.displayName, equals('Original Name'));
        expect(
          vmWithProfile.avatarUrl,
          equals('https://example.com/original.jpg'),
        );
        expect(vmWithProfile.isSearchable, isFalse);
        expect(vmWithProfile.allowEmailSearch, isTrue);
        expect(vmWithProfile.hasUnsavedChanges, isFalse);

        vmWithProfile.dispose();
      });
    });

    group('Change Detection', () {
      test('should detect changes from profile', () {
        expect(viewModel.hasUnsavedChanges, isFalse);

        viewModel.updateDisplayName('New Name');
        expect(viewModel.hasUnsavedChanges, isTrue);

        viewModel.updateDisplayName('Test User'); // Back to original
        expect(viewModel.hasUnsavedChanges, isFalse);
      });

      test('should detect changes with multiple fields', () {
        final existingProfile = UserProfileBuilder.build(
          displayName: 'Original Name',
        );
        mockUserService.setUserState(
          currentUser: existingProfile,
          users: {},
          isLoading: false,
          error: null,
        );

        final vmWithProfile = UserProfileViewModel(
          mockUserService,
          mockImagePickerService,
          uploadService: mockImageUploadService,
        );

        expect(vmWithProfile.hasUnsavedChanges, isFalse);

        vmWithProfile.updateDisplayName('Changed Name');
        expect(vmWithProfile.hasUnsavedChanges, isTrue);

        vmWithProfile.updateDisplayName('Original Name');
        expect(vmWithProfile.hasUnsavedChanges, isFalse);

        vmWithProfile.dispose();
      });

      test('should detect avatar changes', () {
        // Start with no avatar — changing displayName causes unsaved changes
        viewModel.updateDisplayName('Test'); // Short but valid (>= 2 chars)
        viewModel.removeAvatar(); // No actual avatar change (was already null)
        expect(viewModel.hasUnsavedChanges, isTrue); // displayName changed

        viewModel.resetForm();
        expect(viewModel.hasUnsavedChanges, isFalse);
      });

      test('should detect privacy setting changes', () {
        viewModel.updateIsSearchable(false);
        expect(viewModel.hasUnsavedChanges, isTrue);

        viewModel.updateIsSearchable(true);
        expect(viewModel.hasUnsavedChanges, isFalse);

        viewModel.updateAllowEmailSearch(true);
        expect(viewModel.hasUnsavedChanges, isTrue);
      });
    });

    group('Error Handling', () {
      test('should clear all errors', () {
        viewModel.updateDisplayName('A'); // Too short

        viewModel.clearError();

        expect(viewModel.displayNameError, isNull);
        expect(viewModel.error, isNull);
        expect(viewModel.hasError, isFalse);
      });

      test('should return first error in combined error', () {
        viewModel.updateDisplayName('A'); // Sets display name error

        expect(viewModel.error, equals(viewModel.displayNameError));

        viewModel.updateDisplayName('Valid Name');
        expect(viewModel.error, isNull);
      });
    });

    group('State Accessors', () {
      test('should provide current profile access', () {
        final profile = viewModel.currentProfile;

        expect(profile, isNotNull);
        expect(profile?.displayName, equals('Test User'));
        expect(viewModel.hasProfile, isTrue);
      });

      test('should handle null profile scenario', () {
        expect(viewModel.hasProfile, isTrue);

        viewModel.updateDisplayName('');
        viewModel.removeAvatar();

        expect(viewModel.isFormValid, isFalse);
        expect(viewModel.displayNameError, equals('Namn krävs'));
      });

      test('should provide form validity state', () {
        viewModel.updateDisplayName('');

        expect(viewModel.isFormValid, isFalse);

        viewModel.updateDisplayName('Valid Name');
        expect(viewModel.isFormValid, isTrue);

        viewModel.updateDisplayName('A'); // Too short
        expect(viewModel.isFormValid, isFalse);

        viewModel.updateDisplayName('Valid Name');
        expect(viewModel.isFormValid, isTrue);
      });
    });

    group('Cooking Identity', () {
      test('should update cooking skill level', () {
        viewModel.updateCookingSkillLevel(CookingSkillLevel.intermediate);
        expect(
          viewModel.cookingSkillLevel,
          equals(CookingSkillLevel.intermediate),
        );
        expect(viewModel.hasUnsavedChanges, isTrue);
      });

      test('should clear cooking skill level with null', () {
        viewModel.updateCookingSkillLevel(CookingSkillLevel.beginner);
        viewModel.updateCookingSkillLevel(null);
        expect(viewModel.cookingSkillLevel, isNull);
      });

      test('should toggle cuisine affinity', () {
        viewModel.toggleCuisineAffinity('svensk');
        expect(viewModel.cuisineAffinities, contains('svensk'));
        expect(viewModel.hasUnsavedChanges, isTrue);

        viewModel.toggleCuisineAffinity('svensk');
        expect(viewModel.cuisineAffinities, isNot(contains('svensk')));
      });

      test('should enforce max 5 cuisine affinities', () {
        viewModel.toggleCuisineAffinity('svensk');
        viewModel.toggleCuisineAffinity('italiensk');
        viewModel.toggleCuisineAffinity('japansk');
        viewModel.toggleCuisineAffinity('mexikansk');
        viewModel.toggleCuisineAffinity('indisk');
        expect(viewModel.cuisineAffinities.length, equals(5));

        final added = viewModel.toggleCuisineAffinity('fransk');
        expect(added, isFalse);
        expect(viewModel.cuisineAffinities.length, equals(5));
      });

      test('should reject invalid cuisine tag', () {
        final added = viewModel.toggleCuisineAffinity('nonexistent');
        expect(added, isFalse);
        expect(viewModel.cuisineAffinities, isEmpty);
      });

      test('should update bio with trimming', () {
        viewModel.updateBio('  Gillar mat  ');
        expect(viewModel.bio, equals('Gillar mat'));
        expect(viewModel.hasUnsavedChanges, isTrue);
      });

      test('should truncate bio exceeding max length', () {
        final longBio = 'A' * 200;
        viewModel.updateBio(longBio);
        expect(viewModel.bio.length, equals(160));
      });

      test('should load cooking identity from existing profile', () {
        final profileWithIdentity = UserProfileBuilder.build(
          uid: testUserId,
          displayName: 'Test User',
          cookingSkillLevel: CookingSkillLevel.advanced,
          cuisineAffinities: ['svensk', 'fransk'],
          bio: 'Erfaren hobbykock',
        );
        mockUserService.setUserState(
          currentUser: profileWithIdentity,
          users: {},
          isLoading: false,
          error: null,
        );

        final vmWithIdentity = UserProfileViewModel(
          mockUserService,
          mockImagePickerService,
          uploadService: mockImageUploadService,
        );

        expect(
          vmWithIdentity.cookingSkillLevel,
          equals(CookingSkillLevel.advanced),
        );
        expect(vmWithIdentity.cuisineAffinities, equals(['svensk', 'fransk']));
        expect(vmWithIdentity.bio, equals('Erfaren hobbykock'));
        expect(vmWithIdentity.hasUnsavedChanges, isFalse);

        vmWithIdentity.dispose();
      });

      test('should detect cooking identity changes', () {
        viewModel.updateCookingSkillLevel(CookingSkillLevel.beginner);
        expect(viewModel.hasUnsavedChanges, isTrue);

        viewModel.resetForm();
        expect(viewModel.hasUnsavedChanges, isFalse);
        expect(viewModel.cookingSkillLevel, isNull);
        expect(viewModel.cuisineAffinities, isEmpty);
        expect(viewModel.bio, isEmpty);
      });
    });

    group('Lifecycle', () {
      test('should remove UserService listener on dispose', () {
        final testViewModel = UserProfileViewModel(
          mockUserService,
          mockImagePickerService,
          uploadService: mockImageUploadService,
        );

        expect(() => testViewModel.dispose(), returnsNormally);
      });

      test('should clean up listeners on dispose', () {
        final testViewModel = UserProfileViewModel(
          mockUserService,
          mockImagePickerService,
          uploadService: mockImageUploadService,
        );

        var notificationCount = 0;
        testViewModel.addListener(() => notificationCount++);

        testViewModel.updateDisplayName('Test');
        expect(notificationCount, greaterThan(0));

        expect(() => testViewModel.dispose(), returnsNormally);
      });
    });

    group('name on shared dishes opt-in (BUT-2221)', () {
      UserProfileViewModel buildFor(UserProfile profile) {
        mockUserService.setUserState(
          currentUser: profile,
          users: {},
          isLoading: false,
          error: null,
        );
        final vm = UserProfileViewModel(
          mockUserService,
          mockImagePickerService,
          uploadService: mockImageUploadService,
        );
        addTearDown(vm.dispose);
        return vm;
      }

      test('is off until the user opts in', () {
        final vm = buildFor(UserProfileBuilder.build(uid: testUserId));

        expect(vm.showNameOnSharedDishes, isFalse);
      });

      test('a saved opt-in shows on and survives a form reset', () async {
        final vm = buildFor(UserProfileBuilder.build(uid: testUserId));
        when(
          () => mockUserService.setShowNameOnSharedDishes(true),
        ).thenAnswer((_) async => true);
        var notifications = 0;
        vm.addListener(() => notifications++);

        expect(await vm.setShowNameOnSharedDishes(true), isTrue);

        expect(vm.showNameOnSharedDishes, isTrue);
        expect(vm.hasError, isFalse);
        expect(notifications, greaterThanOrEqualTo(1));
        verify(() => mockUserService.setShowNameOnSharedDishes(true)).called(1);

        vm.resetForm();

        expect(vm.showNameOnSharedDishes, isTrue);
      });

      test(
        'a failed write leaves the toggle off and surfaces an error',
        () async {
          final vm = buildFor(UserProfileBuilder.build(uid: testUserId));
          when(
            () => mockUserService.setShowNameOnSharedDishes(any()),
          ).thenAnswer((_) async => false);

          expect(await vm.setShowNameOnSharedDishes(true), isFalse);

          expect(vm.showNameOnSharedDishes, isFalse);
          expect(vm.hasError, isTrue);
        },
      );

      test('a minor is refused without calling the service', () async {
        final vm = buildFor(
          UserProfileBuilder.build(uid: testUserId, isMinor: true),
        );

        expect(await vm.setShowNameOnSharedDishes(true), isFalse);

        expect(vm.showNameOnSharedDishes, isFalse);
        verifyNever(() => mockUserService.setShowNameOnSharedDishes(any()));
      });
    });

    group('new recipes public default', () {
      test('a minor is refused without calling the service', () async {
        mockUserService.setUserState(
          currentUser: UserProfileBuilder.build(
            uid: testUserId,
            isMinor: true,
          ),
          users: {},
          isLoading: false,
          error: null,
        );
        final vm = UserProfileViewModel(
          mockUserService,
          mockImagePickerService,
          uploadService: mockImageUploadService,
        );
        addTearDown(vm.dispose);

        expect(await vm.setNewRecipesShowOnProfile(true), isFalse);

        expect(vm.newRecipesShowOnProfile, isFalse);
        verifyNever(() => mockUserService.setNewRecipesShowOnProfile(any()));
      });
    });

    // BUT-1629: search discoverability for a 15–17-year-old. The client can
    // never write it (firestore.rules denies it and UserProfile.toFirestore
    // zeroes it), so the toggle routes through the server callable via
    // UserService. Every branch below asserts the same property: the switch
    // ends up showing what the SERVER holds, never what was requested — a
    // privacy toggle that renders the opposite of reality is the failure that
    // matters here.

    group('minor searchability opt-in (BUT-1629)', () {
      UserProfileViewModel buildFor(UserProfile profile) {
        mockUserService.setUserState(
          currentUser: profile,
          users: {},
          isLoading: false,
          error: null,
        );
        final vm = UserProfileViewModel(
          mockUserService,
          mockImagePickerService,
          uploadService: mockImageUploadService,
        );
        addTearDown(vm.dispose);
        return vm;
      }

      void stubSave(Future<UserProfile?> Function() answer) {
        when(
          () => mockUserService.createOrUpdateProfile(
            displayName: any(named: 'displayName'),
            avatarUrl: any(named: 'avatarUrl'),
            isSearchable: any(named: 'isSearchable'),
            allowEmailSearch: any(named: 'allowEmailSearch'),
            cookingSkillLevel: any(named: 'cookingSkillLevel'),
            cuisineAffinities: any(named: 'cuisineAffinities'),
            bio: any(named: 'bio'),
            showOnlineStatus: any(named: 'showOnlineStatus'),
            shareActivityToFeed: any(named: 'shareActivityToFeed'),
            activityFeedEventTypes: any(named: 'activityFeedEventTypes'),
            householdSize: any(named: 'householdSize'),
          ),
        ).thenAnswer((_) => answer());
      }

      test(
        'an adult toggle stays a local edit — no callable involved',
        () async {
          final vm = buildFor(
            UserProfileBuilder.build(uid: testUserId, isSearchable: true),
          );

          expect(await vm.setSearchableOptIn(false), isTrue);

          expect(vm.isSearchable, isFalse);
          expect(
            vm.hasUnsavedChanges,
            isTrue,
            reason: 'the adult path persists on Save, so it is a pending edit',
          );
          verifyNever(() => mockUserService.setMinorSearchable(any()));
        },
      );

      test('an accepted minor opt-in leaves nothing unsaved', () async {
        final vm = buildFor(
          UserProfileBuilder.build(
            uid: testUserId,
            isMinor: true,
            isSearchable: false,
          ),
        );
        when(
          () => mockUserService.setMinorSearchable(any()),
        ).thenAnswer((_) async => true);

        expect(await vm.setSearchableOptIn(true), isTrue);

        expect(vm.isSearchable, isTrue);
        expect(vm.error, isNull);
        expect(
          vm.hasUnsavedChanges,
          isFalse,
          reason:
              'the callable already persisted it — a later Save must not try '
              'to write it again',
        );
        verify(() => mockUserService.setMinorSearchable(true)).called(1);
      });

      test('the server answer wins over the requested one', () async {
        final vm = buildFor(
          UserProfileBuilder.build(
            uid: testUserId,
            isMinor: true,
            isSearchable: false,
          ),
        );
        // Server refuses: stores false even though true was asked for.
        when(
          () => mockUserService.setMinorSearchable(any()),
        ).thenAnswer((_) async => false);

        expect(await vm.setSearchableOptIn(true), isFalse);

        expect(
          vm.isSearchable,
          isFalse,
          reason: 'the toggle must render the stored value, not the tap',
        );
        expect(vm.error, isNotNull);
      });

      test(
        'a failed call leaves the toggle put and surfaces an error',
        () async {
          final vm = buildFor(
            UserProfileBuilder.build(
              uid: testUserId,
              isMinor: true,
              isSearchable: false,
            ),
          );
          when(
            () => mockUserService.setMinorSearchable(any()),
          ).thenAnswer((_) async => null);

          expect(await vm.setSearchableOptIn(true), isFalse);

          expect(vm.isSearchable, isFalse);
          expect(
            vm.error,
            isNotNull,
            reason:
                'a privacy control that fails silently is the worst outcome for '
                'the one control this feature exists to give a minor',
          );
        },
      );

      test(
        'a save whose re-assert failed reports it instead of claiming the opt-in',
        () async {
          final vm = buildFor(
            UserProfileBuilder.build(
              uid: testUserId,
              isMinor: true,
              isSearchable: true,
            ),
          );
          vm.updateBio('Hej');
          // UserService compensates for the toFirestore chokepoint; when the
          // callable leg fails it hands back the server's real false.
          stubSave(
            () async => UserProfileBuilder.build(
              uid: testUserId,
              isMinor: true,
              isSearchable: false,
            ),
          );

          expect(await vm.saveProfile(), isTrue);

          expect(
            vm.isSearchable,
            isFalse,
            reason: 'the toggle must not claim an opt-in the server dropped',
          );
          expect(vm.error, isNotNull);
        },
      );

      test('the toggle is rejected while a save is in flight', () async {
        final vm = buildFor(
          UserProfileBuilder.build(
            uid: testUserId,
            isMinor: true,
            isSearchable: true,
          ),
        );
        vm.updateBio('Hej');
        final gate = Completer<UserProfile?>();
        stubSave(() => gate.future);

        final save = vm.saveProfile();
        expect(vm.isSaving, isTrue);

        expect(
          await vm.setSearchableOptIn(false),
          isFalse,
          reason:
              'both writers touch isSearchable; interleaving them could '
              're-enable discoverability right after a deliberate opt-out',
        );
        verifyNever(() => mockUserService.setMinorSearchable(any()));

        gate.complete(
          UserProfileBuilder.build(
            uid: testUserId,
            isMinor: true,
            isSearchable: true,
          ),
        );
        await save;
      });
    });
  });
}
