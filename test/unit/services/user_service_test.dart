import 'dart:async';

import 'package:butlery/models/menu/menu_wish.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/models/profile_field.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart' as firebase_mocks;

import 'package:butlery/services/guest/new_profile_defaults.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/family/own_allergen_share_mirror.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/social/profile_searchability_service.dart';
import 'package:butlery/models/search/search_result.dart';
import 'package:butlery/models/avatar_write_outcome.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/models/profile_lookup.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/di/di_container.dart';

import '../../test_support/base_unit_test.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../infrastructure/di/test_service_locator.dart';

/// Local mocktail subclass — the production [FakeAuthRepository] extends
/// [Fake] (BUT-1074) and cannot be used with `when(...)`.
class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockHouseholdRepository extends Mock implements HouseholdRepository {}

class _MockShareRepository extends Mock
    implements HouseholdAllergenShareRepository {}

class _MockProfileSearchabilityService extends Mock
    implements ProfileSearchabilityService {}

/// Convenience translator that maps the old `setAuthState(...)` API onto
/// the new local mocktail-based [_MockAuthRepository]. Stubs the
/// `currentUser` / `currentUserId` / `getCurrentUser` getters directly via
/// `when(...)` so test code can keep its existing call sites.
extension _AuthStateHelper on _MockAuthRepository {
  void setAuthState({
    User? user,
    String? userId,
    bool isAuthenticated = false,
  }) {
    final effectiveUserId = userId ?? user?.uid;
    when(() => currentUser).thenReturn(user);
    when(() => currentUserId).thenReturn(effectiveUserId);
    when(() => getCurrentUser()).thenReturn(user);
  }
}

void main() {
  group('UserService', () {
    late UserService userService;
    // BUT-1508: what the allergen-share mirror reads. Null until a test wires
    // it, so the save has nothing to mirror unless the test says so.
    HouseholdRepository? linkedHouseholds;
    HouseholdAllergenShareRepository? linkedShares;
    ProfileSearchabilityService? searchability;
    late MockUserRepository mockUserRepository;
    late _MockAuthRepository mockAuthRepository;
    late User mockUser;
    late UserProfile testProfile;

    setUpAll(() async {
      production.ServiceLocator.initialize(DIContainer());

      await BaseUnitTest.setupUnit();

      // Register fallback values for mocktail
      registerFallbackValue(
        UserProfile(
          uid: 'test',
          displayName: 'Test',
          email: 'test@example.com',
          isOnline: false,
          joinedAt: DateTime.now(),
          lastActiveAt: DateTime.now(),
        ),
      );
    });

    setUp(() async {
      // Initialize test service locator FIRST
      await TestServiceLocator.initialize();

      // Create mock dependencies
      mockUserRepository = MockFactory.createUserRepository();
      mockAuthRepository = _MockAuthRepository();

      // Create mock user
      mockUser = MockFactory.createMockUser(
        uid: 'test_user_123',
        email: 'test@example.com',
        displayName: 'Test User',
      );

      // Create test profile
      testProfile = MockFactory.createUserProfile(
        userId: 'test_user_123',
        displayName: 'Test User',
        email: 'test@example.com',
      );

      // Reset and create a fresh PermissionService with mock auth repository
      PermissionService.resetForTesting();
      final permissionService = PermissionService(
        authRepository: mockAuthRepository,
        recipeService: () => throw StateError('not wired in this suite'),
        shoppingService: () => throw StateError('not wired in this suite'),
        friendsService: () => throw StateError('not wired in this suite'),
        userService: () => userService,
      );

      // Register PermissionService with TestServiceLocator
      TestServiceLocator.registerMock<PermissionService>(permissionService);

      // TestServiceLocator already handles production ServiceLocator initialization

      // Create service with mock dependencies
      searchability = null;
      linkedHouseholds = null;
      linkedShares = null;
      userService = UserService(
        repository: mockUserRepository,
        authRepository: mockAuthRepository,
        firestoreRepository: MockFactory.createFirestoreRepository(),
        permissionService: () => permissionService,
        profileSearchability: () => searchability,
        allergenShareMirror: OwnAllergenShareMirror(
          HouseholdLinks(
            featureFlags: () => null,
            households: () => linkedHouseholds,
            dinerProfiles: () => null,
            roster: () => null,
            householdService: () => null,
            allergenShares: () => linkedShares,
            currentUserId: () => null,
          ),
        ),
      );

      when(
        () => mockUserRepository.settingsDocumentExists(any()),
      ).thenAnswer((_) async => false);

      // Register mocks for automatic reset
      BaseUnitTest.registerMocks([mockUserRepository, mockAuthRepository]);
    });

    tearDown(() async {
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
      PermissionService.resetForTesting();
      // Don't dispose userService here as it's already tested in the lifecycle test
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    group('Initialization', () {
      test('should initialize successfully with authenticated user', () async {
        // Arrange
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );

        when(() => mockAuthRepository.authStateChanges()).thenAnswer(
          (_) => Stream.value(mockUser),
        );

        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async => testProfile,
        );

        // Act
        await userService.initialize();

        // Assert
        expect(userService.currentUserProfile, isNotNull);
        expect(userService.currentUserProfile?.uid, equals('test_user_123'));
        expect(
          userService.currentUserProfile?.displayName,
          equals('Test User'),
        );
      });

      // BUT-2264: the public document carries no address, so the signed-in
      // user's own address comes from Auth.
      test('own profile takes its address from Auth', () async {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => Stream.value(mockUser));
        when(
          () => mockUserRepository.fetchProfile('test_user_123'),
        ).thenAnswer((_) async => testProfile.copyWith(email: ''));

        await userService.initialize();

        expect(userService.currentUserProfile?.email, 'test@example.com');
      });

      test('should initialize without user when not authenticated', () async {
        // Arrange
        mockAuthRepository.setAuthState(
          isAuthenticated: false,
          user: null,
          userId: null,
        );

        when(() => mockAuthRepository.authStateChanges()).thenAnswer(
          (_) => Stream.value(null),
        );

        // Act
        await userService.initialize();

        // Assert
        expect(userService.currentUserProfile, isNull);
      });

      test('should handle initialization errors gracefully', () async {
        // Arrange
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );

        when(() => mockAuthRepository.authStateChanges()).thenAnswer(
          (_) => Stream.value(mockUser),
        );

        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async => throw Exception('Failed to load profile'),
        );

        // Act
        await userService.initialize();

        // Assert
        expect(userService.currentUserProfile, isNull);
        expect(userService.hasError, isTrue);
      });

      test('BUG-13: retryLoadProfile clears the error and recovers a transient '
          'profile-load failure', () async {
        // Arrange — first load fails (e.g. permission-denied / App Check),
        // leaving the user on a retryable error state instead of a profile.
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => Stream.value(mockUser));
        when(
          () => mockUserRepository.ensureBaseUserDocument(any()),
        ).thenAnswer((_) async {});

        var attempt = 0;
        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async {
            attempt++;
            if (attempt == 1) throw Exception('permission-denied');
            return testProfile;
          },
        );

        await userService.initialize();
        expect(
          userService.hasError,
          isTrue,
          reason: 'first load failed → error is observable',
        );
        expect(userService.currentUserProfile, isNull);

        // Act — the "Försök igen" button calls retryLoadProfile().
        await userService.retryLoadProfile();

        // Assert — error cleared and the profile is now loaded.
        expect(userService.hasError, isFalse);
        expect(userService.currentUserProfile, isNotNull);
        expect(userService.currentUserProfile?.uid, equals('test_user_123'));
      });

      // createUser signs in before updateDisplayName runs, so the Auth user
      // still has no display name when the profile is auto-created. The name
      // is held for test1@example.com.
      Future<String?> autoCreatedName({
        required String email,
        String? authDisplayName,
      }) async {
        final freshUser = MockFactory.createMockUser(
          uid: 'test_user_123',
          email: email,
          displayName: authDisplayName,
        );
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: freshUser,
          userId: 'test_user_123',
        );
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => const Stream.empty());
        when(
          () => mockAuthRepository.registrationDisplayNameFor(any()),
        ).thenAnswer(
          (inv) => inv.positionalArguments.first == 'test1@example.com'
              ? 'Testperson Ett'
              : null,
        );
        when(
          () => mockUserRepository.ensureBaseUserDocument(any()),
        ).thenAnswer((_) async {});
        when(
          () => mockUserRepository.fetchProfile('test_user_123'),
        ).thenAnswer((_) async => null);
        final saved = <UserProfile>[];
        when(
          () => mockUserRepository.saveProfile(
            any(),
            fields: any(named: 'fields'),
          ),
        ).thenAnswer((inv) async {
          saved.add(inv.positionalArguments.first as UserProfile);
        });
        when(
          () => mockUserRepository.recordTermsAcceptance(any(), any()),
        ).thenAnswer((_) async {});

        await userService.initialize();

        expect(saved, isNotEmpty, reason: 'premise: the profile was created');
        return saved.first.displayName;
      }

      test('a profile created on the registration sign-in takes the name typed '
          'at registration, not the e-mail prefix', () async {
        expect(
          await autoCreatedName(email: 'test1@example.com'),
          'Testperson Ett',
        );
      });

      test('another account never takes a name held for a different '
          'address', () async {
        expect(await autoCreatedName(email: 'other@example.com'), 'other');
      });

      test('a display name already on the Auth user wins over a held '
          'name', () async {
        expect(
          await autoCreatedName(
            email: 'test1@example.com',
            authDisplayName: 'Auth Namn',
          ),
          'Auth Namn',
        );
      });
    });

    // BUT-920: a guest has no e-mail, and its profile is created anyway.
    group('Guest profile', () {
      late List<UserProfile> saved;
      late List<String> termsRecorded;

      Future<void> signIn(User user) async {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: user,
          userId: user.uid,
        );
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => const Stream.empty());
        when(
          () => mockAuthRepository.registrationDisplayNameFor(any()),
        ).thenReturn(null);
        when(
          () => mockUserRepository.ensureBaseUserDocument(any()),
        ).thenAnswer((_) async {});
        when(
          () => mockUserRepository.fetchProfile(any()),
        ).thenAnswer((_) async => null);
        saved = [];
        when(
          () => mockUserRepository.saveProfile(
            any(),
            fields: any(named: 'fields'),
          ),
        ).thenAnswer((inv) async {
          saved.add(inv.positionalArguments.first as UserProfile);
        });
        termsRecorded = [];
        when(
          () => mockUserRepository.recordTermsAcceptance(any(), any()),
        ).thenAnswer((inv) async {
          termsRecorded.add(inv.positionalArguments.first as String);
        });
        await userService.initialize();
      }

      test('an anonymous user gets a profile: named Gäst, not searchable, '
          'onboarding done, terms recorded', () async {
        await signIn(
          firebase_mocks.MockUser(uid: 'guest-1', isAnonymous: true),
        );

        expect(saved, hasLength(1));
        final profile = saved.single;
        expect(profile.displayName, NewProfileDefaults.guestDisplayName);
        expect(profile.isSearchable, isFalse);
        expect(profile.hasCompletedOnboarding, isTrue);
        expect(termsRecorded, ['guest-1']);
        expect(userService.currentUserProfile?.uid, 'guest-1');
      });

      test('an e-mail account starts with onboarding to do and out of '
          'search until the age is known (BUT-2600)', () async {
        await signIn(
          firebase_mocks.MockUser(uid: 'u-1', email: 'ny@exempel.se'),
        );

        expect(saved.single.hasCompletedOnboarding, isFalse);
        expect(saved.single.isSearchable, isFalse);
      });

      group('when the age check wrote the settings first (BUT-2677)', () {
        late List<Set<ProfileField>> written;

        /// Signs in with a missing profile.
        Future<void> signInBesideSettings(
          User user, {
          required Future<bool> Function() settingsExist,
          UserProfile Function(UserProfile saved)? readBack,
        }) async {
          mockAuthRepository.setAuthState(
            isAuthenticated: true,
            user: user,
            userId: user.uid,
          );
          when(
            () => mockAuthRepository.authStateChanges(),
          ).thenAnswer((_) => const Stream.empty());
          when(
            () => mockAuthRepository.registrationDisplayNameFor(any()),
          ).thenReturn(null);
          when(
            () => mockUserRepository.ensureBaseUserDocument(any()),
          ).thenAnswer((_) async {});
          when(
            () => mockUserRepository.recordTermsAcceptance(any(), any()),
          ).thenAnswer((_) async {});
          when(
            () => mockUserRepository.settingsDocumentExists(any()),
          ).thenAnswer((_) => settingsExist());
          UserProfile? stored;
          written = [];
          when(
            () => mockUserRepository.saveProfile(
              any(),
              fields: any(named: 'fields'),
            ),
          ).thenAnswer((inv) async {
            stored = inv.positionalArguments.first as UserProfile;
            written.add(inv.namedArguments[#fields] as Set<ProfileField>);
          });
          when(() => mockUserRepository.fetchProfile(any())).thenAnswer((
            _,
          ) async {
            final saved = stored;
            if (saved == null) return null;
            if (readBack == null) throw Exception('offline');
            return readBack(saved);
          });
          await userService.initialize();
        }

        // The settings document as the repository merges it: the flag is what
        // was written to it, not what the profile object holds.
        UserProfile fromSettings(UserProfile saved) => saved.copyWith(
          hasCompletedOnboarding: written.single.contains(
            ProfileField.hasCompletedOnboarding,
          ),
          settingsMerged: true,
        );

        test('a guest still skips the introduction, and no other setting is '
            'written', () async {
          await signInBesideSettings(
            firebase_mocks.MockUser(uid: 'guest-1', isAnonymous: true),
            settingsExist: () async => true,
            readBack: fromSettings,
          );

          expect(written.single, {
            ...ProfileField.publicOnly,
            ProfileField.hasCompletedOnboarding,
          });
          expect(
            userService.currentUserProfile?.hasCompletedOnboarding,
            isTrue,
          );
        });

        test('an e-mail account keeps its saved settings untouched', () async {
          await signInBesideSettings(
            firebase_mocks.MockUser(uid: 'u-1', email: 'ny@exempel.se'),
            settingsExist: () async => true,
            readBack: fromSettings,
          );

          expect(written.single, ProfileField.publicOnly);
        });

        test('settings that could not be read stay unread for a guest, so the '
            'allergen floor applies', () async {
          await signInBesideSettings(
            firebase_mocks.MockUser(uid: 'guest-1', isAnonymous: true),
            settingsExist: () async => throw Exception('offline'),
          );

          expect(
            written.single,
            contains(ProfileField.hasCompletedOnboarding),
          );
          final profile = userService.currentUserProfile;
          expect(profile?.hasCompletedOnboarding, isTrue);
          expect(profile?.settingsMerged, isFalse);
        });

        test(
          'settings that exist but fail to read back stay unread too',
          () async {
            await signInBesideSettings(
              firebase_mocks.MockUser(uid: 'guest-1', isAnonymous: true),
              settingsExist: () async => true,
            );

            expect(userService.currentUserProfile, isNotNull);
            expect(userService.currentUserProfile?.settingsMerged, isFalse);
          },
        );
      });

      test(
        'a guest who passed the age step finishes the introduction without '
        'joining search, and joins it after registering (BUT-2677)',
        () async {
          final guest = firebase_mocks.MockUser(
            uid: 'guest-1',
            isAnonymous: true,
          );
          await signIn(guest);
          final written = <Set<ProfileField>>[];
          when(
            () => mockUserRepository.saveProfile(
              any(),
              fields: any(named: 'fields'),
            ),
          ).thenAnswer((inv) async {
            final fields = inv.namedArguments[#fields] as Set<ProfileField>;
            final profile = inv.positionalArguments.first as UserProfile;
            // As firestore.rules answers a guest.
            if (mockAuthRepository.currentUser!.isAnonymous &&
                fields.contains(ProfileField.isSearchable) &&
                profile.isSearchable) {
              throw Exception('permission-denied');
            }
            written.add(fields);
          });

          await userService.completeOnboardingWithPreferences(
            null,
            onboardingSkippedAt: DateTime.utc(2026, 12, 24),
            isVerifiedAdult: true,
          );

          expect(written.single, {
            ProfileField.hasCompletedOnboarding,
            ProfileField.onboardingSkippedAt,
          });
          expect(
            userService.currentUserProfile!.hasCompletedOnboarding,
            isTrue,
          );
          expect(userService.currentUserProfile!.isSearchable, isFalse);

          mockAuthRepository.setAuthState(
            isAuthenticated: true,
            user: firebase_mocks.MockUser(
              uid: 'guest-1',
              email: 'ny@exempel.se',
            ),
            userId: 'guest-1',
          );
          // What guest_upgrade_view.dart sends for an adult.
          await userService.createOrUpdateProfile(
            displayName: 'Anna',
            isSearchable: true,
          );

          expect(written.last, contains(ProfileField.isSearchable));
          expect(userService.currentUserProfile!.isSearchable, isTrue);
        },
      );
    });

    group('Profile Management', () {
      setUp(() {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
      });

      test('should create or update user profile', () async {
        // Arrange
        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async => testProfile,
        );

        when(
          () => mockUserRepository.saveProfile(
            any(),
            fields: any(named: 'fields'),
          ),
        ).thenAnswer(
          (_) async {},
        );

        // Act
        final result = await userService.createOrUpdateProfile(
          displayName: 'Updated Name',
          isSearchable: true,
        );

        // Assert
        expect(result, isNotNull);
        expect(result?.displayName, equals('Updated Name'));
        expect(result?.isSearchable, isTrue);
        verify(
          () => mockUserRepository.saveProfile(
            any(),
            fields: any(named: 'fields'),
          ),
        ).called(1);
      });

      group('only the changed fields are written (BUT-2513)', () {
        late List<Set<ProfileField>> written;

        setUp(() {
          written = [];
          when(
            () => mockUserRepository.fetchProfile('test_user_123'),
          ).thenAnswer((_) async => testProfile);
          when(
            () => mockUserRepository.saveProfile(
              any(),
              fields: any(named: 'fields'),
            ),
          ).thenAnswer((invocation) async {
            written.add(
              invocation.namedArguments[#fields] as Set<ProfileField>,
            );
          });
        });

        test('the profile form re-sending every switch unchanged writes '
            'only the field the user changed', () async {
          await userService.createOrUpdateProfile(
            displayName: testProfile.displayName,
            isSearchable: testProfile.isSearchable,
            allowEmailSearch: testProfile.allowEmailSearch,
            showOnlineStatus: testProfile.showOnlineStatus,
            shareActivityToFeed: testProfile.shareActivityToFeed,
            activityFeedEventTypes: Map.of(testProfile.activityFeedEventTypes),
            bio: 'Ny text',
          );

          expect(written.single, {ProfileField.bio});
        });

        test('a changed switch and name are written', () async {
          await userService.createOrUpdateProfile(
            displayName: 'Nytt namn',
            isSearchable: !testProfile.isSearchable,
            showOnlineStatus: !testProfile.showOnlineStatus,
          );

          expect(written.single, {
            ProfileField.displayName,
            ProfileField.isSearchable,
            ProfileField.showOnlineStatus,
          });
        });

        test('finishing the introduction writes only that, and allergens '
            'only when the user chose some', () async {
          // Puts the profile in memory, as a load does.
          await userService.createOrUpdateProfile(displayName: 'Test User');
          written.clear();
          when(
            () => mockUserRepository.logOwnAllergenConsent(
              any(),
              granted: any(named: 'granted'),
              version: any(named: 'version'),
            ),
          ).thenAnswer((_) async {});

          await userService.markOnboardingComplete();
          await userService.completeOnboardingWithPreferences(null);
          await userService.completeOnboardingWithPreferences(
            const UserAllergenPreferences(
              trackedAllergens: {'milk'},
              trackedDietary: {},
            ).withOwnConsent(DateTime.utc(2026, 12, 21)),
          );

          expect(written, [
            {ProfileField.hasCompletedOnboarding},
            {ProfileField.hasCompletedOnboarding},
            {
              ProfileField.hasCompletedOnboarding,
              ProfileField.allergenPreferences,
            },
          ]);
          // Only the call that stored a list recorded a grant.
          verify(
            () => mockUserRepository.logOwnAllergenConsent(
              any(),
              granted: true,
              version: UserAllergenPreferences.currentConsentVersion,
            ),
          ).called(1);
        });

        test(
          'a completion whose write fails logs no grant (BUT-2569)',
          () async {
            await userService.createOrUpdateProfile(displayName: 'Test User');
            when(
              () => mockUserRepository.saveProfile(
                any(),
                fields: any(named: 'fields'),
              ),
            ).thenThrow(StateError('offline'));
            when(
              () => mockUserRepository.logOwnAllergenConsent(
                any(),
                granted: any(named: 'granted'),
                version: any(named: 'version'),
              ),
            ).thenAnswer((_) async {});

            await expectLater(
              userService.completeOnboardingWithPreferences(
                const UserAllergenPreferences(
                  trackedAllergens: {'milk'},
                  trackedDietary: {},
                ).withOwnConsent(DateTime.utc(2026, 12, 21)),
              ),
              throwsStateError,
            );

            verifyNever(
              () => mockUserRepository.logOwnAllergenConsent(
                any(),
                granted: any(named: 'granted'),
                version: any(named: 'version'),
              ),
            );
          },
        );

        test('finishing the introduction with allergens but no consent '
            'record writes nothing (BUT-2569)', () async {
          await userService.createOrUpdateProfile(displayName: 'Test User');
          written.clear();

          await expectLater(
            userService.completeOnboardingWithPreferences(
              const UserAllergenPreferences(
                trackedAllergens: {'milk'},
                trackedDietary: {},
              ),
            ),
            throwsStateError,
          );

          expect(written, isEmpty);
        });

        // Each passed or changed field reaches the write on its own, so a
        // field the loader forgot to name would be an edit silently unsaved.
        final singleFieldSaves =
            <ProfileField, Future<UserProfile?> Function(UserService)>{
              ProfileField.allowEmailSearch: (u) => u.createOrUpdateProfile(
                displayName: 'Test User',
                allowEmailSearch: !testProfile.allowEmailSearch,
              ),
              ProfileField.shareActivityToFeed: (u) => u.createOrUpdateProfile(
                displayName: 'Test User',
                shareActivityToFeed: !testProfile.shareActivityToFeed,
              ),
              ProfileField.activityFeedEventTypes: (u) =>
                  u.createOrUpdateProfile(
                    displayName: 'Test User',
                    activityFeedEventTypes: const {'recipeCreated': false},
                  ),
              ProfileField.householdSize: (u) => u.createOrUpdateProfile(
                displayName: 'Test User',
                householdSize: 4,
              ),
              ProfileField.cookingSkillLevel: (u) => u.createOrUpdateProfile(
                displayName: 'Test User',
                cookingSkillLevel: CookingSkillLevel.advanced,
              ),
              ProfileField.cuisineAffinities: (u) => u.createOrUpdateProfile(
                displayName: 'Test User',
                cuisineAffinities: const <String>[],
              ),
            };
        for (final entry in singleFieldSaves.entries) {
          test(
            'a save of ${entry.key.name} writes exactly that field',
            () async {
              await entry.value(userService);
              expect(written.single, {entry.key});
            },
          );
        }

        test('clearing the household size is written too', () async {
          await userService.createOrUpdateProfile(
            displayName: 'Test User',
            householdSize: null,
          );
          expect(written.single, {ProfileField.householdSize});
        });

        test('a skipped introduction writes when it was skipped', () async {
          await userService.createOrUpdateProfile(displayName: 'Test User');
          written.clear();

          await userService.completeOnboardingWithPreferences(
            null,
            onboardingSkippedAt: DateTime.utc(2026, 11, 21),
          );

          expect(written.single, {
            ProfileField.hasCompletedOnboarding,
            ProfileField.onboardingSkippedAt,
          });
        });

        test('an adult checked in this session joins search when the '
            'introduction ends, a minor never does (BUT-2600)', () async {
          await userService.createOrUpdateProfile(
            displayName: 'Test User',
            isSearchable: false,
          );
          expect(userService.currentUserProfile!.isSearchable, isFalse);
          written.clear();

          await userService.completeOnboardingWithPreferences(
            null,
            isVerifiedAdult: true,
          );

          expect(written.single, {
            ProfileField.hasCompletedOnboarding,
            ProfileField.isSearchable,
          });
          expect(userService.currentUserProfile!.isSearchable, isTrue);

          await userService.createOrUpdateProfile(
            displayName: 'Test User',
            isSearchable: false,
          );
          await userService.completeOnboardingWithPreferences(
            null,
            isMinor: true,
            isVerifiedAdult: true,
          );
          expect(userService.currentUserProfile!.isSearchable, isFalse);

          expect(userService.currentUserProfile!.isMinor, isTrue);
          await userService.completeOnboardingWithPreferences(
            null,
            isVerifiedAdult: true,
          );
          expect(
            userService.currentUserProfile!.isSearchable,
            isFalse,
            reason: 'the stored minor flag wins',
          );
        });

        test('a minor finishing the introduction writes searchability, so '
            'the profile starts out of search (BUT-1454)', () async {
          await userService.createOrUpdateProfile(displayName: 'Test User');
          written.clear();

          await userService.completeOnboardingWithPreferences(
            null,
            isMinor: true,
          );

          expect(written.single, {
            ProfileField.hasCompletedOnboarding,
            ProfileField.isSearchable,
          });
        });

        test(
          'the first save of a missing profile writes every field',
          () async {
            when(
              () => mockUserRepository.fetchProfile('test_user_123'),
            ).thenAnswer((_) async => null);
            when(
              () => mockUserRepository.settingsDocumentExists('test_user_123'),
            ).thenAnswer((_) async => false);

            await userService.createOrUpdateProfile(displayName: 'Ny');

            expect(written.single, ProfileField.all);
            expect(
              userService.currentUserProfile!.isSearchable,
              isFalse,
              reason: 'nobody said whether the account may be found (BUT-2600)',
            );
          },
        );

        test('a missing profile beside saved settings is made without '
            'touching the settings (BUT-2515)', () async {
          when(
            () => mockUserRepository.fetchProfile('test_user_123'),
          ).thenAnswer((_) async => null);
          when(
            () => mockUserRepository.settingsDocumentExists('test_user_123'),
          ).thenAnswer((_) async => true);

          await userService.createOrUpdateProfile(displayName: 'Ny');

          expect(written.single, ProfileField.publicOnly);
          expect(
            written.single.any((f) => f.settingsKeys.isNotEmpty),
            isFalse,
            reason: 'allergies and other saved settings must stay as they are',
          );
        });

        test('when it cannot be told whether settings exist, they are left '
            'alone (BUT-2515)', () async {
          when(
            () => mockUserRepository.fetchProfile('test_user_123'),
          ).thenAnswer((_) async => null);
          when(
            () => mockUserRepository.settingsDocumentExists('test_user_123'),
          ).thenThrow(Exception('unavailable'));

          await userService.createOrUpdateProfile(displayName: 'Ny');

          expect(written.single, ProfileField.publicOnly);
        });
      });

      test('a save that never mentions the picture keeps it and does not write '
          'it, so a stale copy cannot revert a newer one', () async {
        final withPicture = testProfile.copyWith(
          avatarUrl: 'https://img/old.jpg',
        );
        when(
          () => mockUserRepository.fetchProfile('test_user_123'),
        ).thenAnswer((_) async => withPicture);
        when(
          () => mockUserRepository.saveProfile(
            any(),
            fields: any(named: 'fields'),
          ),
        ).thenAnswer((_) async {});

        final result = await userService.createOrUpdateProfile(
          displayName: 'Updated Name',
        );

        expect(result?.avatarUrl, 'https://img/old.jpg');
        verify(
          () => mockUserRepository.saveProfile(
            any(that: isA<UserProfile>()),
            fields: any(
              named: 'fields',
              that: isNot(contains(ProfileField.avatarUrl)),
            ),
          ),
        ).called(1);
      });

      group('cooking identity fields (BUT-2509)', () {
        late List<UserProfile> saved;

        setUp(() {
          saved = [];
          when(
            () => mockUserRepository.fetchProfile('test_user_123'),
          ).thenAnswer(
            (_) async => testProfile.copyWith(
              bio: 'Hej',
              cuisineAffinities: ['svensk'],
              cookingSkillLevel: CookingSkillLevel.advanced,
            ),
          );
          when(
            () => mockUserRepository.saveProfile(
              any(),
              fields: any(named: 'fields'),
            ),
          ).thenAnswer((inv) async {
            saved.add(inv.positionalArguments.first as UserProfile);
          });
        });

        test('a save that does not mention them keeps all three', () async {
          await userService.createOrUpdateProfile(displayName: 'Updated Name');

          expect(saved.single.displayName, 'Updated Name');
          expect(saved.single.bio, 'Hej');
          expect(saved.single.cuisineAffinities, ['svensk']);
          expect(saved.single.cookingSkillLevel, CookingSkillLevel.advanced);
        });

        test(
          'passing null, or an empty list for cuisines, clears them',
          () async {
            await userService.createOrUpdateProfile(
              displayName: 'Updated Name',
              bio: null,
              cuisineAffinities: const <String>[],
              cookingSkillLevel: null,
            );

            expect(saved.single.bio, isNull);
            expect(saved.single.cuisineAffinities, isEmpty);
            expect(saved.single.cookingSkillLevel, isNull);
          },
        );

        test('naming a new value replaces the stored one', () async {
          await userService.createOrUpdateProfile(
            displayName: 'Updated Name',
            bio: 'Ny',
            cookingSkillLevel: CookingSkillLevel.beginner,
          );

          expect(saved.single.bio, 'Ny');
          expect(saved.single.cookingSkillLevel, CookingSkillLevel.beginner);
          expect(saved.single.cuisineAffinities, ['svensk']);
        });
      });

      test(
        'a save that names the picture writes it, and null clears it',
        () async {
          final withPicture = testProfile.copyWith(
            avatarUrl: 'https://img/old.jpg',
          );
          when(
            () => mockUserRepository.fetchProfile('test_user_123'),
          ).thenAnswer((_) async => withPicture);
          when(
            () => mockUserRepository.saveProfile(
              any(),
              fields: any(named: 'fields'),
            ),
          ).thenAnswer((_) async {});

          final cleared = await userService.createOrUpdateProfile(
            displayName: 'Updated Name',
            avatarUrl: null,
          );

          expect(cleared?.avatarUrl, isNull);
          verify(
            () => mockUserRepository.saveProfile(
              any(that: isA<UserProfile>()),
              fields: any(
                named: 'fields',
                that: contains(ProfileField.avatarUrl),
              ),
            ),
          ).called(1);
        },
      );

      test('a profile the service CREATES is settings-merged: it wrote the '
          'first settings doc itself, so the menu must not floor the first '
          'session as a failed read', () async {
        when(
          () => mockUserRepository.saveProfile(
            any(),
            fields: any(named: 'fields'),
          ),
        ).thenAnswer((_) async {});
        when(
          () => mockUserRepository.fetchProfile('test_user_123'),
        ).thenAnswer((_) async => null);
        expect(userService.currentUserProfile, isNull);

        final result = await userService.createOrUpdateProfile(
          displayName: 'Ny användare',
        );

        expect(result?.settingsMerged, isTrue);
        expect(result?.allergenPreferences, isNull);
        expect(userService.currentUserProfile?.settingsMerged, isTrue);
      });

      test('a profile made beside saved settings reads them back, so the menu '
          'filters on the stored allergens (BUT-2515)', () async {
        // The public document holds no address; Auth does (BUT-2264).
        final stored = testProfile.copyWith(
          email: '',
          settingsMerged: true,
          allergenPreferences: const UserAllergenPreferences(
            trackedAllergens: {'gluten'},
            trackedDietary: {},
          ),
        );
        var saved = false;
        when(
          () => mockUserRepository.settingsDocumentExists('test_user_123'),
        ).thenAnswer((_) async => true);
        when(
          () => mockUserRepository.saveProfile(
            any(),
            fields: any(named: 'fields'),
          ),
        ).thenAnswer((_) async => saved = true);
        when(
          () => mockUserRepository.fetchProfile('test_user_123'),
        ).thenAnswer((_) async => saved ? stored : null);

        final result = await userService.createOrUpdateProfile(
          displayName: 'Ny användare',
        );

        expect(result?.allergenPreferences?.trackedAllergens, {'gluten'});
        expect(
          userService.currentUserProfile?.allergenPreferences?.trackedAllergens,
          {'gluten'},
        );
        final authEmail = mockAuthRepository.currentUser!.email;
        expect(authEmail, isNotEmpty);
        expect(result?.email, authEmail);
        expect(userService.currentUserProfile?.email, authEmail);
      });

      test('a profile made beside settings it could not read back is not '
          'marked settings-merged, so the allergen floor applies '
          '(BUT-2515)', () async {
        var saved = false;
        when(
          () => mockUserRepository.settingsDocumentExists('test_user_123'),
        ).thenThrow(Exception('offline'));
        when(
          () => mockUserRepository.saveProfile(
            any(),
            fields: any(named: 'fields'),
          ),
        ).thenAnswer((_) async => saved = true);
        // Offline, production answers from the cache: the settings document
        // the save just created is empty, which reads as merged and none.
        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async =>
              saved ? testProfile.copyWith(settingsMerged: true) : null,
        );

        final result = await userService.createOrUpdateProfile(
          displayName: 'Ny användare',
        );

        expect(result, isNotNull);
        expect(result?.settingsMerged, isFalse);
        expect(userService.currentUserProfile?.settingsMerged, isFalse);
      });

      test('should not update profile when not authenticated', () async {
        // Arrange
        mockAuthRepository.setAuthState(
          isAuthenticated: false,
          user: null,
          userId: null,
        );

        // Act
        final result = await userService.createOrUpdateProfile(
          displayName: 'Updated Name',
        );

        // Assert
        expect(result, isNull);
        verifyNever(
          () => mockUserRepository.saveProfile(
            any(),
            fields: any(named: 'fields'),
          ),
        );
      });
    });

    group('householdSize sentinel (BUT-1322)', () {
      setUp(() {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(
          () => mockUserRepository.saveProfile(
            any(),
            fields: any(named: 'fields'),
          ),
        ).thenAnswer((_) async {});
      });

      test(
        'a caller that omits householdSize cannot wipe the saved value',
        () async {
          // The auto-creation / social-handler callers pass displayName only.
          // If the sentinel default regressed to plain null (+ unconditional
          // copyWith), every such call would silently clear the user's saved
          // household size back to "recipe default".
          when(
            () => mockUserRepository.fetchProfile('test_user_123'),
          ).thenAnswer(
            (_) async => testProfile.copyWith(householdSize: 4),
          );

          await userService.createOrUpdateProfile(displayName: 'Test User');

          final saved =
              verify(
                    () => mockUserRepository.saveProfile(
                      captureAny(),
                      fields: any(named: 'fields'),
                    ),
                  ).captured.single
                  as UserProfile;
          expect(
            saved.householdSize,
            equals(4),
            reason:
                'omitting the parameter must preserve the persisted household '
                'size — only an explicit null clears it',
          );
        },
      );

      test('a set value persists and an explicit null clears it', () async {
        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async => testProfile,
        );

        // Set: the value must reach the repository write.
        await userService.createOrUpdateProfile(
          displayName: 'Test User',
          householdSize: 6,
        );
        var saved =
            verify(
                  () => mockUserRepository.saveProfile(
                    captureAny(),
                    fields: any(named: 'fields'),
                  ),
                ).captured.single
                as UserProfile;
        expect(saved.householdSize, equals(6));
        expect(userService.currentUserProfile?.householdSize, equals(6));

        // Clear: explicit null (the Settings "use recipe default" affordance)
        // must genuinely null the field on the next write — distinct from the
        // omitted-parameter case above.
        await userService.createOrUpdateProfile(
          displayName: 'Test User',
          householdSize: null,
        );
        saved =
            verify(
                  () => mockUserRepository.saveProfile(
                    captureAny(),
                    fields: any(named: 'fields'),
                  ),
                ).captured.single
                as UserProfile;
        expect(saved.householdSize, isNull);
        expect(userService.currentUserProfile?.householdSize, isNull);
      });
    });

    group('setQueuedAvatar (BUT-2294)', () {
      const url = 'https://img/new.jpg';

      Future<void> signInWithPicture() async {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async => testProfile.copyWith(avatarUrl: 'https://img/old.jpg'),
        );
        await userService.retryLoadProfile();
      }

      for (final outcome in [
        AvatarWriteOutcome.set,
        AvatarWriteOutcome.alreadySet,
      ]) {
        test('$outcome brings the in-memory profile along', () async {
          await signInWithPicture();
          when(
            () => mockUserRepository.setAvatarIfUnchanged(
              'test_user_123',
              expected: 'https://img/old.jpg',
              url: url,
            ),
          ).thenAnswer((_) async => outcome);

          var notified = 0;
          userService.addListener(() => notified++);

          final result = await userService.setQueuedAvatar(
            expected: 'https://img/old.jpg',
            url: url,
          );

          expect(result, outcome);
          expect(userService.currentUserProfile?.avatarUrl, url);
          expect(notified, 1);
          expect(
            (await userService.getUserProfile('test_user_123'))?.avatarUrl,
            url,
          );
        });
      }

      test('a different account signed in meanwhile keeps its own profile and '
          'cache', () async {
        await signInWithPicture();
        when(
          () => mockUserRepository.setAvatarIfUnchanged(
            'test_user_123',
            expected: 'https://img/old.jpg',
            url: url,
          ),
        ).thenAnswer((_) async {
          when(
            () => mockUserRepository.fetchProfile('test_user_123'),
          ).thenAnswer(
            (_) async => UserProfile(
              uid: 'someone-else',
              displayName: 'Other',
              email: 'other@example.com',
              joinedAt: DateTime(2026),
              lastActiveAt: DateTime(2026),
            ),
          );
          await userService.retryLoadProfile();
          return AvatarWriteOutcome.set;
        });

        await userService.setQueuedAvatar(
          expected: 'https://img/old.jpg',
          url: url,
        );

        expect(userService.currentUserProfile?.uid, 'someone-else');
        expect(userService.currentUserProfile?.avatarUrl, isNull);
      });

      for (final outcome in [
        AvatarWriteOutcome.superseded,
        AvatarWriteOutcome.accountGone,
      ]) {
        test('$outcome leaves the in-memory profile alone', () async {
          await signInWithPicture();
          when(
            () => mockUserRepository.setAvatarIfUnchanged(
              'test_user_123',
              expected: 'https://img/old.jpg',
              url: url,
            ),
          ).thenAnswer((_) async => outcome);

          await userService.setQueuedAvatar(
            expected: 'https://img/old.jpg',
            url: url,
          );

          expect(
            userService.currentUserProfile?.avatarUrl,
            'https://img/old.jpg',
          );
        });
      }
    });

    group('Activity-feed hint flag (BUT-1220)', () {
      setUp(() {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(
          () => mockUserRepository.saveProfile(
            any(),
            fields: any(named: 'fields'),
          ),
        ).thenAnswer((_) async {});
        when(
          () => mockUserRepository.markActivityFeedHintSeen(any()),
        ).thenAnswer((_) async {});
      });

      // Loads a profile into the service so currentUserProfile (i.e.
      // _currentUserProfile) is set — the precondition markActivityFeedHintSeen
      // guards on. createOrUpdateProfile is the path that populates it; we clear
      // the recorded writes from that setup so the assertions below only see the
      // write (if any) made by markActivityFeedHintSeen itself.
      Future<void> loadProfile({required bool hasSeenHint}) async {
        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async =>
              testProfile.copyWith(hasSeenActivityFeedHint: hasSeenHint),
        );
        await userService.createOrUpdateProfile(displayName: 'Test User');
        clearInteractions(mockUserRepository);
        when(
          () => mockUserRepository.saveProfile(
            any(),
            fields: any(named: 'fields'),
          ),
        ).thenAnswer((_) async {});
        when(
          () => mockUserRepository.markActivityFeedHintSeen(any()),
        ).thenAnswer((_) async {});
      }

      test('persists via a targeted single-field write, NOT a full-profile '
          'saveProfile, and updates the in-memory profile', () async {
        await loadProfile(hasSeenHint: false);
        expect(
          userService.currentUserProfile?.hasSeenActivityFeedHint,
          isFalse,
        );

        await userService.markActivityFeedHintSeen();

        expect(userService.currentUserProfile?.hasSeenActivityFeedHint, isTrue);
        // The flag must round-trip via the targeted update, never a full set:
        // a full-profile set built from the in-memory copy could clobber
        // friendsCount (mutated by friend-creation transactions) or moderator
        // fields. This fires automatically on the first activity broadcast.
        verify(
          () => mockUserRepository.markActivityFeedHintSeen('test_user_123'),
        ).called(1);
        verifyNever(
          () => mockUserRepository.saveProfile(
            any(),
            fields: any(named: 'fields'),
          ),
        );
      });

      test(
        'is a no-op when the flag is already set (idempotent, no write)',
        () async {
          await loadProfile(hasSeenHint: true);

          await userService.markActivityFeedHintSeen();

          verifyNever(() => mockUserRepository.markActivityFeedHintSeen(any()));
          verifyNever(
            () => mockUserRepository.saveProfile(
              any(),
              fields: any(named: 'fields'),
            ),
          );
        },
      );

      test('a failing write is swallowed and does not throw', () async {
        await loadProfile(hasSeenHint: false);
        when(
          () => mockUserRepository.markActivityFeedHintSeen(any()),
        ).thenThrow(Exception('write failed'));

        await expectLater(userService.markActivityFeedHintSeen(), completes);
      });
    });

    group('setAutoAddToPantry (H-39)', () {
      Future<void> loadProfile({required bool prompted}) async {
        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async => testProfile.copyWith(
            autoAddBoughtToPantry: false,
            pantryAutoAddPrompted: prompted,
          ),
        );
        await userService.createOrUpdateProfile(displayName: 'Test User');
      }

      setUp(() {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(
          () => mockUserRepository.saveProfile(
            any(),
            fields: any(named: 'fields'),
          ),
        ).thenAnswer((_) async {});
        when(
          () => mockUserRepository.setAutoAddBoughtToPantry(any(), any()),
        ).thenAnswer((_) async {});
        when(
          () => mockUserRepository.markPantryAutoAddPrompted(any()),
        ).thenAnswer((_) async {});
      });

      test('switching off records the person\'s own answer before the '
          'setting, so it stays off', () async {
        await loadProfile(prompted: false);
        expect(userService.currentUserProfile?.addsBoughtToPantry, isTrue);

        await userService.setAutoAddToPantry(false);

        verifyInOrder([
          () => mockUserRepository.markPantryAutoAddPrompted('test_user_123'),
          () => mockUserRepository.setAutoAddBoughtToPantry(
            'test_user_123',
            false,
          ),
        ]);
        expect(userService.currentUserProfile?.addsBoughtToPantry, isFalse);
      });

      test('when the answer cannot be recorded the switch fails and the '
          'setting is not written', () async {
        await loadProfile(prompted: false);
        when(
          () => mockUserRepository.markPantryAutoAddPrompted(any()),
        ).thenAnswer((_) async => throw StateError('refused'));

        await expectLater(
          userService.setAutoAddToPantry(false),
          throwsStateError,
        );

        verifyNever(
          () => mockUserRepository.setAutoAddBoughtToPantry(any(), any()),
        );
        expect(userService.currentUserProfile?.pantryAutoAddPrompted, isFalse);
        expect(userService.currentUserProfile?.addsBoughtToPantry, isTrue);
      });

      test('a failed setting write leaves the profile in memory as it '
          'was', () async {
        await loadProfile(prompted: false);
        when(
          () => mockUserRepository.setAutoAddBoughtToPantry(any(), any()),
        ).thenAnswer((_) async => throw StateError('refused'));

        await expectLater(
          userService.setAutoAddToPantry(false),
          throwsStateError,
        );

        expect(userService.currentUserProfile?.pantryAutoAddPrompted, isFalse);
        expect(userService.currentUserProfile?.addsBoughtToPantry, isTrue);
      });

      test('a person who already answered gets only the setting '
          'written', () async {
        await loadProfile(prompted: true);

        await userService.setAutoAddToPantry(true);

        verifyNever(
          () => mockUserRepository.markPantryAutoAddPrompted(any()),
        );
        verify(
          () => mockUserRepository.setAutoAddBoughtToPantry(
            'test_user_123',
            true,
          ),
        ).called(1);
        expect(userService.currentUserProfile?.addsBoughtToPantry, isTrue);
      });
    });

    group('User Search', () {
      test('should search users successfully', () async {
        // Arrange
        final searchResults = [
          MockFactory.createUserProfile(
            userId: 'user1',
            displayName: 'John Doe',
            email: 'john@example.com',
          ),
          MockFactory.createUserProfile(
            userId: 'user2',
            displayName: 'Jane Doe',
            email: 'jane@example.com',
          ),
        ];

        when(() => mockUserRepository.searchProfilesResult('Doe')).thenAnswer(
          (_) async => SearchResult<UserProfile>(
            hits: searchResults,
            totalHits: searchResults.length,
            page: 0,
            totalPages: 1,
            processingTimeMs: 0,
          ),
        );

        // Act
        final results = await userService.searchUsers('Doe');

        // Assert
        expect(results, hasLength(2));
        expect(results[0].displayName, equals('John Doe'));
        expect(results[1].displayName, equals('Jane Doe'));
        verify(() => mockUserRepository.searchProfilesResult('Doe')).called(1);
      });

      test('should return empty list for empty search query', () async {
        // Act
        final results = await userService.searchUsers('');

        // Assert
        expect(results, isEmpty);
        verifyNever(() => mockUserRepository.searchProfilesResult(any()));
      });

      test('should handle search errors gracefully', () async {
        // Arrange — the repository throws on every backend level, which the
        // service catch path must turn into an empty result + error state.
        when(() => mockUserRepository.searchProfilesResult('error')).thenAnswer(
          (_) async => throw Exception('Search failed'),
        );

        // Act
        final results = await userService.searchUsers('error');

        // Assert
        expect(results, isEmpty);
        expect(userService.hasError, isTrue);
      });

      test('searchUsersResult carries failed == true when the repository '
          'reports a backend outage (not a legitimate zero-match)', () async {
        // Arrange — repo ran but every level threw, so it returns a failure
        // result (BUT-1442). The service must propagate the flag, not flatten
        // it into a neutral empty.
        when(
          () => mockUserRepository.searchProfilesResult('Doe'),
        ).thenAnswer((_) async => const SearchResult<UserProfile>.failure());

        // Act
        final result = await userService.searchUsersResult('Doe');

        // Assert
        expect(result.failed, isTrue);
        expect(result.hits, isEmpty);
      });

      test('searchUsersResult returns failed == true when the repository call '
          'itself throws', () async {
        // Arrange — the service\'s own catch block returns SearchResult.failure.
        when(
          () => mockUserRepository.searchProfilesResult('error'),
        ).thenAnswer((_) async => throw Exception('Search failed'));

        // Act
        final result = await userService.searchUsersResult('error');

        // Assert
        expect(result.failed, isTrue);
        expect(result.hits, isEmpty);
        expect(userService.hasError, isTrue);
      });

      test('searchUsersResult returns the hits with failed == false on a '
          'successful search', () async {
        // Arrange
        final hits = [
          MockFactory.createUserProfile(
            userId: 'user1',
            displayName: 'John Doe',
            email: 'john@example.com',
          ),
        ];
        when(() => mockUserRepository.searchProfilesResult('Doe')).thenAnswer(
          (_) async => SearchResult<UserProfile>(
            hits: hits,
            totalHits: 1,
            page: 0,
            totalPages: 1,
            processingTimeMs: 0,
          ),
        );

        // Act
        final result = await userService.searchUsersResult('Doe');

        // Assert
        expect(result.failed, isFalse);
        expect(result.hits, hasLength(1));
        expect(result.hits.first.displayName, equals('John Doe'));
      });

      test('searchUsersResult returns a successful empty (failed == false) for '
          'a legitimate zero-match — distinct from an outage', () async {
        // Arrange — a query that ran fine but matched nobody.
        when(
          () => mockUserRepository.searchProfilesResult('nobody'),
        ).thenAnswer(
          (_) async => const SearchResult<UserProfile>(
            hits: [],
            totalHits: 0,
            page: 0,
            totalPages: 1,
            processingTimeMs: 0,
          ),
        );

        // Act
        final result = await userService.searchUsersResult('nobody');

        // Assert — empty, but NOT degraded: the UI must show "no users found",
        // not the outage notice.
        expect(result.hits, isEmpty);
        expect(result.failed, isFalse);
      });
    });

    group('Profile Retrieval', () {
      test('should get user profile by ID', () async {
        // Arrange
        final profile = MockFactory.createUserProfile(
          userId: 'other_user',
          displayName: 'Other User',
          email: 'other@example.com',
        );

        when(() => mockUserRepository.fetchProfile('other_user')).thenAnswer(
          (_) async => profile,
        );

        // Act
        final result = await userService.getUserProfile('other_user');

        // Assert
        expect(result, isNotNull);
        expect(result?.uid, equals('other_user'));
        expect(result?.displayName, equals('Other User'));
        verify(() => mockUserRepository.fetchProfile('other_user')).called(1);
      });

      test('should use cache for subsequent profile requests', () async {
        // Arrange
        final profile = MockFactory.createUserProfile(
          userId: 'cached_user',
          displayName: 'Cached User',
          email: 'cached@example.com',
        );

        when(() => mockUserRepository.fetchProfile('cached_user')).thenAnswer(
          (_) async => profile,
        );

        // Act
        final result1 = await userService.getUserProfile('cached_user');
        final result2 = await userService.getUserProfile('cached_user');

        // Assert
        expect(result1, equals(result2));
        verify(() => mockUserRepository.fetchProfile('cached_user')).called(1);
      });

      test('logout empties the profile cache', () async {
        when(() => mockUserRepository.fetchProfile('other_user')).thenAnswer(
          (_) async => MockFactory.createUserProfile(userId: 'other_user'),
        );

        await userService.getUserProfile('other_user');
        userService.resetForLogout();
        await userService.getUserProfile('other_user');

        verify(() => mockUserRepository.fetchProfile('other_user')).called(2);
      });

      test('should get multiple user profiles', () async {
        // Arrange
        final profiles = [
          MockFactory.createUserProfile(
            userId: 'user1',
            displayName: 'User 1',
            email: 'user1@example.com',
          ),
          MockFactory.createUserProfile(
            userId: 'user2',
            displayName: 'User 2',
            email: 'user2@example.com',
          ),
        ];

        when(
          () => mockUserRepository.fetchProfiles(['user1', 'user2']),
        ).thenAnswer(
          (_) async => profiles,
        );

        // Act
        final result = await userService.getUserProfiles(['user1', 'user2']);

        // Assert
        expect(result.profiles, hasLength(2));
        expect(result.profiles[0].uid, equals('user1'));
        expect(result.profiles[1].uid, equals('user2'));
        expect(result.missingIds, isEmpty);
        expect(result.unavailableIds, isEmpty);
        verify(
          () => mockUserRepository.fetchProfiles(['user1', 'user2']),
        ).called(1);
      });

      test(
        'a fetch that throws marks every uncached id UNAVAILABLE, not '
        'missing — whether they exist is unknown, not confirmed absent '
        '(BUT-2027)',
        () async {
          when(
            () => mockUserRepository.fetchProfiles(['user1', 'user2']),
          ).thenThrow(Exception('network down'));

          final result = await userService.getUserProfiles([
            'user1',
            'user2',
          ]);

          expect(result.profiles, isEmpty);
          expect(result.missingIds, isEmpty);
          expect(result.unavailableIds, {'user1', 'user2'});
          expect(result.isComplete, isFalse);
        },
      );

      test(
        'a fetch that returns only SOME ids reports the rest as MISSING, '
        'not unavailable — the read succeeded, so their absence is '
        'confirmed (BUT-2027)',
        () async {
          when(
            () => mockUserRepository.fetchProfiles(['user1', 'user2']),
          ).thenAnswer(
            (_) async => [
              MockFactory.createUserProfile(
                userId: 'user1',
                displayName: 'User 1',
                email: 'user1@example.com',
              ),
            ],
          );

          final result = await userService.getUserProfiles([
            'user1',
            'user2',
          ]);

          expect(result.profiles.map((p) => p.uid), ['user1']);
          expect(result.missingIds, {'user2'});
          expect(result.unavailableIds, isEmpty);
          expect(result.isComplete, isTrue);
        },
      );

      test(
        'a cache hit plus a failed fetch for the rest keeps the cached '
        'profile and reports only the failed ids as unavailable — a '
        'partial failure must not silently drop the whole batch '
        '(BUT-2027)',
        () async {
          when(
            () => mockUserRepository.fetchProfiles(['user1']),
          ).thenAnswer(
            (_) async => [
              MockFactory.createUserProfile(
                userId: 'user1',
                displayName: 'User 1',
                email: 'user1@example.com',
              ),
            ],
          );
          await userService.getUserProfiles(['user1']); // warms the cache

          when(
            () => mockUserRepository.fetchProfiles(['user2']),
          ).thenThrow(Exception('network down'));

          final result = await userService.getUserProfiles([
            'user1',
            'user2',
          ]);

          expect(result.profiles.map((p) => p.uid), ['user1']);
          expect(result.unavailableIds, {'user2'});
        },
      );
    });

    group('setShowNameOnSharedDishes (BUT-2221)', () {
      setUp(() {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => Stream.value(mockUser));
        when(
          () => mockUserRepository.fetchProfile('test_user_123'),
        ).thenAnswer((_) async => testProfile);
      });

      test('writes through the repository and updates the profile', () async {
        await userService.initialize();
        expect(userService.currentUserProfile!.showNameOnSharedDishes, isFalse);
        when(
          () => mockUserRepository.setShowNameOnSharedDishes(any(), any()),
        ).thenAnswer((_) async {});

        final ok = await userService.setShowNameOnSharedDishes(true);

        expect(ok, isTrue);
        verify(
          () => mockUserRepository.setShowNameOnSharedDishes(
            'test_user_123',
            true,
          ),
        ).called(1);
        final profile = userService.currentUserProfile!;
        expect(profile.showNameOnSharedDishes, isTrue);
        expect(profile.showNameOnSharedDishesChangedAt, isNotNull);
      });

      test(
        'a later profile lookup is served the new value from the cache',
        () async {
          await userService.initialize();
          when(
            () => mockUserRepository.setShowNameOnSharedDishes(any(), any()),
          ).thenAnswer((_) async {});
          // A fetch would return the stale flag, so only the cache can say true.
          when(
            () => mockUserRepository.fetchProfiles(any()),
          ).thenAnswer((_) async => [testProfile]);

          await userService.setShowNameOnSharedDishes(true);
          final lookup = await userService.getUserProfiles(['test_user_123']);

          expect(lookup.profiles.single.showNameOnSharedDishes, isTrue);
          verifyNever(() => mockUserRepository.fetchProfiles(any()));
        },
      );

      test('a refused write returns false and keeps the old value', () async {
        await userService.initialize();
        when(
          () => mockUserRepository.setShowNameOnSharedDishes(any(), any()),
        ).thenThrow(Exception('permission-denied'));

        final ok = await userService.setShowNameOnSharedDishes(true);

        expect(ok, isFalse);
        expect(userService.currentUserProfile!.showNameOnSharedDishes, isFalse);
        expect(userService.error, isNotNull);
      });

      test('returns false without a write when nobody is signed in', () async {
        final ok = await userService.setShowNameOnSharedDishes(true);

        expect(ok, isFalse);
        verifyNever(
          () => mockUserRepository.setShowNameOnSharedDishes(any(), any()),
        );
      });
    });

    group('Online Status', () {
      setUp(() {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
      });

      test('should update online status when authenticated', () async {
        // Arrange
        when(() => mockAuthRepository.authStateChanges()).thenAnswer(
          (_) => Stream.value(mockUser),
        );
        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async => testProfile,
        );
        when(
          () => mockUserRepository.updateOnlineStatus('test_user_123', true),
        ).thenAnswer(
          (_) async {},
        );

        // Initialize service to set current user profile
        await userService.initialize();

        // Act
        await userService.updateOnlineStatus(true);

        // Assert
        verify(
          () => mockUserRepository.updateOnlineStatus('test_user_123', true),
        ).called(1);
      });

      test('should not update online status when not authenticated', () async {
        // Arrange
        mockAuthRepository.setAuthState(
          isAuthenticated: false,
          user: null,
          userId: null,
        );

        // Act
        await userService.updateOnlineStatus(true);

        // Assert
        verifyNever(() => mockUserRepository.updateOnlineStatus(any(), any()));
      });

      test('writes NO presence at all when the user opted out of online-status '
          'visibility (BUT-912)', () async {
        // Arrange — profile with the privacy opt-out set.
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => Stream.value(mockUser));
        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async => testProfile.copyWith(showOnlineStatus: false),
        );

        await userService.initialize();

        // Act — report active, but the opt-out must suppress the write entirely
        // so lastActiveAt doesn't advance and leak a "last seen" signal.
        await userService.updateOnlineStatus(true);

        // Assert — no presence write happened, in either direction.
        verifyNever(() => mockUserRepository.updateOnlineStatus(any(), any()));
      });
    });

    group('Profile Statistics', () {
      setUp(() async {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );

        // Setup required stubs for initialization
        when(() => mockAuthRepository.authStateChanges()).thenAnswer(
          (_) => Stream.value(mockUser),
        );
        when(
          () => mockUserRepository.ensureBaseUserDocument('test_user_123'),
        ).thenAnswer(
          (_) async {},
        );
        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async => testProfile,
        );

        // Initialize service to load the profile
        await userService.initialize();
      });

      test('should update profile statistics', () async {
        // Arrange
        when(
          () => mockUserRepository.updateProfileStats(
            'test_user_123',
            friendsCount: any(named: 'friendsCount'),
          ),
        ).thenAnswer((_) async {});

        // Act
        await userService.updateProfileStats(friendsCount: 5);

        // Assert
        verify(
          () => mockUserRepository.updateProfileStats(
            'test_user_123',
            friendsCount: 5,
          ),
        ).called(1);
      });
    });

    group('Display Name Validation', () {
      test('should check display name availability', () async {
        // Arrange
        when(
          () => mockUserRepository.isDisplayNameAvailable('UniqueName'),
        ).thenAnswer(
          (_) async => true,
        );

        when(
          () => mockUserRepository.isDisplayNameAvailable('TakenName'),
        ).thenAnswer(
          (_) async => false,
        );

        // Act
        final isAvailable = await userService.isDisplayNameAvailable(
          'UniqueName',
        );
        final isTaken = await userService.isDisplayNameAvailable('TakenName');

        // Assert
        expect(isAvailable, isTrue);
        expect(isTaken, isFalse);
      });
    });

    // BUT-1705: the getter that decides which name is PERSISTED as attribution
    // on documents other people read. `currentDisplayName` falls back to the
    // Firebase Auth handle — the legal name on the user's Google/Apple account,
    // never chosen for display, invisible to `on-profile-updated.ts` and not
    // scrubbed by account deletion. `profileDisplayName` must not have that
    // fallback. Without a discriminating test, respelling the new getter's body
    // back to the old one is green across the whole suite.
    group('profileDisplayName vs currentDisplayName (BUT-1705)', () {
      Future<void> signInWithProfile(UserProfile? profile) async {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(() => mockAuthRepository.authStateChanges()).thenAnswer(
          (_) => Stream.value(mockUser),
        );
        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async => profile,
        );
        await userService.initialize();
      }

      test(
        'an empty profile name never falls back to the auth handle',
        () async {
          // The auth handle here is the real name the OAuth provider supplied.
          await signInWithProfile(
            MockFactory.createUserProfile(
              userId: 'test_user_123',
              displayName: '',
              email: 'test@example.com',
            ),
          );

          expect(
            userService.currentDisplayName,
            equals('Test User'),
            reason: 'display may still fall back — that is its whole purpose',
          );
          expect(
            userService.profileDisplayName,
            isNull,
            reason:
                'persisting the auth handle stamps an unconsented, un-erasable '
                'real name onto a document other users read',
          );
        },
      );

      test(
        'no profile at all still yields null, not the auth handle',
        () async {
          await signInWithProfile(null);

          expect(userService.currentDisplayName, equals('Test User'));
          expect(userService.profileDisplayName, isNull);
        },
      );

      // Positive control: the test above cannot pass merely because the
      // profile fixture is broken.
      test('a real profile name is returned by BOTH getters', () async {
        await signInWithProfile(
          MockFactory.createUserProfile(
            userId: 'test_user_123',
            displayName: 'Malin M',
            email: 'test@example.com',
          ),
        );

        expect(userService.profileDisplayName, equals('Malin M'));
        expect(userService.currentDisplayName, equals('Malin M'));
      });
    });

    // BUT-2009: what a writer stamps on a document other people read. The
    // Auth account here has a DIFFERENT name and a photo of its own, so a
    // getter that reached for Auth returns something these cases can see.
    group('attribution getters (BUT-2009)', () {
      Future<void> signInWithProfile(UserProfile? profile) async {
        final authUser = MockFactory.createMockUser(
          uid: 'test_user_123',
          email: 'test@example.com',
          displayName: 'Google Anna',
          photoURL: 'https://example.com/google-photo.jpg',
        );
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: authUser,
          userId: 'test_user_123',
        );
        when(() => mockAuthRepository.authStateChanges()).thenAnswer(
          (_) => Stream.value(authUser),
        );
        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async => profile,
        );
        await userService.initialize();
      }

      test('attributionDisplayName is the profile name', () async {
        await signInWithProfile(
          MockFactory.createUserProfile(
            userId: 'test_user_123',
            displayName: 'Profil Anna',
          ),
        );

        expect(userService.attributionDisplayName, 'Profil Anna');
      });

      for (final entry in <String, UserProfile?>{
        'an empty profile name': MockFactory.createUserProfile(
          userId: 'test_user_123',
          displayName: '',
        ),
        'no profile at all': null,
      }.entries) {
        test(
          'with ${entry.key} attributionDisplayName is empty, '
          'never the Auth name',
          () async {
            await signInWithProfile(entry.value);

            expect(
              userService.attributionDisplayName,
              isEmpty,
            );
            expect(
              userService.attributionDisplayName,
              isNot('Google Anna'),
            );
          },
        );
      }

      test('profileAvatarUrl is the profile picture', () async {
        await signInWithProfile(
          MockFactory.createUserProfile(
            userId: 'test_user_123',
            displayName: 'Profil Anna',
            avatarUrl: 'https://example.com/profile.jpg',
          ),
        );

        expect(userService.profileAvatarUrl, 'https://example.com/profile.jpg');
      });

      for (final entry in <String, String?>{
        'null': null,
        'empty': '',
      }.entries) {
        test(
          'profileAvatarUrl is null for a ${entry.key} profile picture even '
          'though Auth has a photo',
          () async {
            await signInWithProfile(
              MockFactory.createUserProfile(
                userId: 'test_user_123',
                displayName: 'Profil Anna',
                avatarUrl: entry.value,
              ),
            );

            expect(userService.profileAvatarUrl, isNull);
          },
        );
      }

      test(
        'profileAvatarUrl is null with no profile, not the Auth photo',
        () async {
          await signInWithProfile(null);

          expect(userService.profileAvatarUrl, isNull);
        },
      );
    });

    group('FCM Token Management', () {
      setUp(() async {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );

        // Setup required stubs for initialization
        when(() => mockAuthRepository.authStateChanges()).thenAnswer(
          (_) => Stream.value(mockUser),
        );
        when(
          () => mockUserRepository.ensureBaseUserDocument('test_user_123'),
        ).thenAnswer(
          (_) async {},
        );
        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async => testProfile,
        );

        // Initialize service to load the profile
        await userService.initialize();
      });

      test('should update FCM token when authenticated', () async {
        // Arrange
        when(
          () => mockUserRepository.updateFCMToken(
            'test_user_123',
            'fcm_token_123',
          ),
        ).thenAnswer(
          (_) async {},
        );

        // Act
        await userService.updateFCMToken('fcm_token_123');

        // Assert
        verify(
          () => mockUserRepository.updateFCMToken(
            'test_user_123',
            'fcm_token_123',
          ),
        ).called(1);
      });

      test('should not update FCM token when not authenticated', () async {
        // Arrange
        mockAuthRepository.setAuthState(
          isAuthenticated: false,
          user: null,
          userId: null,
        );

        // Act
        await userService.updateFCMToken('fcm_token_123');

        // Assert
        verifyNever(() => mockUserRepository.updateFCMToken(any(), any()));
      });

      test('should clear FCM token', () async {
        // Arrange
        when(
          () => mockUserRepository.clearFCMToken('test_user_123'),
        ).thenAnswer(
          (_) async {},
        );

        // Act
        await userService.clearFCMToken();

        // Assert
        verify(
          () => mockUserRepository.clearFCMToken('test_user_123'),
        ).called(1);
      });
    });

    group('Notification Settings', () {
      setUp(() async {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );

        // Setup required stubs for initialization
        when(() => mockAuthRepository.authStateChanges()).thenAnswer(
          (_) => Stream.value(mockUser),
        );
        when(
          () => mockUserRepository.ensureBaseUserDocument('test_user_123'),
        ).thenAnswer(
          (_) async {},
        );
        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async => testProfile,
        );

        // Initialize service to load the profile
        await userService.initialize();
      });

      test('should update notification settings', () async {
        // Arrange
        when(
          () => mockUserRepository.updateNotificationSettings(
            'test_user_123',
            true,
          ),
        ).thenAnswer(
          (_) async {},
        );

        // Act
        await userService.updateNotificationSettings(true);

        // Assert
        verify(
          () => mockUserRepository.updateNotificationSettings(
            'test_user_123',
            true,
          ),
        ).called(1);
      });
    });

    group('Preferred language (BUT-2385)', () {
      setUp(() async {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(() => mockAuthRepository.authStateChanges()).thenAnswer(
          (_) => Stream.value(mockUser),
        );
        when(
          () => mockUserRepository.ensureBaseUserDocument('test_user_123'),
        ).thenAnswer((_) async {});
        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async => testProfile,
        );
        await userService.initialize();
      });

      test(
        'stores a changed language once, and keeps it on the profile',
        () async {
          when(
            () => mockUserRepository.updatePreferredLocale(
              'test_user_123',
              'en',
            ),
          ).thenAnswer((_) async {});

          await userService.updatePreferredLocale('en');
          await userService.updatePreferredLocale('en');

          verify(
            () => mockUserRepository.updatePreferredLocale(
              'test_user_123',
              'en',
            ),
          ).called(1);
          expect(userService.currentUserProfile!.preferredLocale, 'en');
        },
      );

      test('loading the profile writes no language by itself', () async {
        verifyNever(
          () => mockUserRepository.updatePreferredLocale(any(), any()),
        );
      });

      test('fill-only never replaces a language the account has', () async {
        when(
          () => mockUserRepository.updatePreferredLocale(
            'test_user_123',
            any(),
          ),
        ).thenAnswer((_) async {});

        await userService.updatePreferredLocale('sv');
        await userService.updatePreferredLocale('en', onlyIfUnset: true);

        verifyNever(
          () => mockUserRepository.updatePreferredLocale(
            'test_user_123',
            'en',
          ),
        );
        expect(userService.currentUserProfile!.preferredLocale, 'sv');
      });

      test('fill-only fills an account that has none', () async {
        when(
          () => mockUserRepository.updatePreferredLocale(
            'test_user_123',
            'en',
          ),
        ).thenAnswer((_) async {});

        await userService.updatePreferredLocale('en', onlyIfUnset: true);

        verify(
          () => mockUserRepository.updatePreferredLocale(
            'test_user_123',
            'en',
          ),
        ).called(1);
        expect(userService.currentUserProfile!.preferredLocale, 'en');
      });

      test(
        'a failed write is logged, not shown, and leaves the profile',
        () async {
          when(
            () => mockUserRepository.updatePreferredLocale(
              'test_user_123',
              'en',
            ),
          ).thenThrow(Exception('offline'));

          await userService.updatePreferredLocale('en');

          expect(userService.hasError, isFalse);
          expect(userService.currentUserProfile!.preferredLocale, isNull);
        },
      );
    });

    group('Allergen settings and the household share (BUT-2267, DPIA R4)', () {
      final share = HouseholdAllergenShare(
        householdId: 'hh-1',
        userId: 'test_user_123',
        trackedAllergens: const {'ägg'},
        trackedDietary: const {},
        includeUnknownInMenu: true,
        consentGranted: true,
        consentVersion: HouseholdAllergenShare.currentConsentVersion,
        consentGrantedAt: DateTime.utc(2026, 8, 12),
        updatedAt: DateTime.utc(2026, 8, 12),
      );
      const prefs = UserAllergenPreferences(
        trackedAllergens: {'jordnötter'},
        trackedDietary: {},
      );
      late _MockShareRepository shares;

      setUp(() async {
        registerFallbackValue(<HouseholdAllergenShare>[]);
        registerFallbackValue(prefs);
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => Stream.value(mockUser));
        when(
          () => mockUserRepository.ensureBaseUserDocument('test_user_123'),
        ).thenAnswer((_) async {});
        when(
          () => mockUserRepository.fetchProfile('test_user_123'),
        ).thenAnswer(
          (_) async => testProfile.copyWith(settingsMerged: true),
        );
        await userService.initialize();

        final households = _MockHouseholdRepository();
        when(() => households.getForUser('test_user_123')).thenAnswer(
          (_) async => [Household.create(creatorId: 'test_user_123')],
        );
        shares = _MockShareRepository();
        when(() => shares.getOwn(any())).thenAnswer((_) async => share);
        linkedHouseholds = households;
        linkedShares = shares;
        // Unstubbed decoys: a mirror that read the locator would find no
        // household and no share, and the save would carry nothing.
        TestServiceLocator.registerMock<HouseholdRepository>(
          _MockHouseholdRepository(),
        );
        TestServiceLocator.registerMock<HouseholdAllergenShareRepository>(
          _MockShareRepository(),
        );
        when(
          () => mockUserRepository.updateAllergenPreferences(
            any(),
            prefs,
            replaces: any(named: 'replaces'),
            sharedCopies: any(named: 'sharedCopies'),
          ),
        ).thenAnswer((_) async {});
      });

      test(
        'the save hands the repository the share with the new list',
        () async {
          expect(await userService.updateAllergenPreferences(prefs), isTrue);

          final captured =
              verify(
                    () => mockUserRepository.updateAllergenPreferences(
                      'test_user_123',
                      prefs,
                      replaces: UserAllergenPreferences.none,
                      sharedCopies: captureAny(named: 'sharedCopies'),
                    ),
                  ).captured.single
                  as List<HouseholdAllergenShare>;
          expect(captured.single.trackedAllergens, {'jordnötter'});
          expect(captured.single.id, share.id);
        },
      );

      test('a share that cannot be read stops the save', () async {
        when(() => shares.getOwn(any())).thenThrow(StateError('offline'));

        expect(await userService.updateAllergenPreferences(prefs), isFalse);
        verifyNever(
          () => mockUserRepository.updateAllergenPreferences(
            any(),
            any(),
            replaces: any(named: 'replaces'),
            sharedCopies: any(named: 'sharedCopies'),
          ),
        );
      });
    });

    group('setNewRecipesShowOnProfile', () {
      setUp(() {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => Stream.value(mockUser));
        when(
          () => mockUserRepository.fetchProfile('test_user_123'),
        ).thenAnswer((_) async => testProfile);
      });

      test('writes through the repository, updates the profile and notifies '
          'listeners', () async {
        await userService.initialize();
        expect(
          userService.currentUserProfile!.newRecipesShowOnProfile,
          isFalse,
        );
        when(
          () => mockUserRepository.setNewRecipesShowOnProfile(any(), any()),
        ).thenAnswer((_) async {});
        await pumpEventQueue();
        var notifications = 0;
        userService.addListener(() => notifications++);

        final ok = await userService.setNewRecipesShowOnProfile(true);

        expect(ok, isTrue);
        verify(
          () => mockUserRepository.setNewRecipesShowOnProfile(
            'test_user_123',
            true,
          ),
        ).called(1);
        expect(userService.currentUserProfile!.newRecipesShowOnProfile, isTrue);
        expect(notifications, 1);
      });

      test('a refused write returns false, sets the error and keeps the old '
          'value', () async {
        await userService.initialize();
        when(
          () => mockUserRepository.setNewRecipesShowOnProfile(any(), any()),
        ).thenThrow(Exception('permission-denied'));

        final ok = await userService.setNewRecipesShowOnProfile(true);

        expect(ok, isFalse);
        expect(
          userService.currentUserProfile!.newRecipesShowOnProfile,
          isFalse,
        );
        expect(userService.error, isNotNull);
      });

      test('with no profile loaded it returns false without a write', () async {
        final ok = await userService.setNewRecipesShowOnProfile(true);

        expect(ok, isFalse);
        verifyNever(
          () => mockUserRepository.setNewRecipesShowOnProfile(any(), any()),
        );
      });
    });

    group('setRecurringDayRules (BUT-2490)', () {
      final rules = [
        const RecurringDayRule(
          day: DayOfWeek.mon,
          meal: MealSlot.middag,
          text: 'Fisk',
        ),
      ];

      setUp(() {
        registerFallbackValue(<RecurringDayRule>[]);
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => Stream.value(mockUser));
        when(
          () => mockUserRepository.fetchProfile('test_user_123'),
        ).thenAnswer((_) async => testProfile.copyWith(settingsMerged: true));
      });

      test('a profile whose settings were not read returns false without a '
          'write, so a default list cannot replace the stored rules', () async {
        when(
          () => mockUserRepository.fetchProfile('test_user_123'),
        ).thenAnswer((_) async => testProfile);
        await userService.initialize();
        expect(userService.currentUserProfile!.settingsMerged, isFalse);
        when(
          () => mockUserRepository.setRecurringDayRules(any(), any()),
        ).thenAnswer((_) async {});

        final ok = await userService.setRecurringDayRules(rules);

        expect(ok, isFalse);
        verifyNever(
          () => mockUserRepository.setRecurringDayRules(any(), any()),
        );
        expect(userService.currentUserProfile!.recurringDayRules, isEmpty);
      });

      test(
        'saves, puts the rules on the profile and notifies listeners',
        () async {
          await userService.initialize();
          expect(userService.currentUserProfile!.recurringDayRules, isEmpty);
          when(
            () => mockUserRepository.setRecurringDayRules(any(), any()),
          ).thenAnswer((_) async {});
          await pumpEventQueue();
          var notifications = 0;
          userService.addListener(() => notifications++);

          final ok = await userService.setRecurringDayRules(rules);

          expect(ok, isTrue);
          verify(
            () => mockUserRepository.setRecurringDayRules(
              'test_user_123',
              rules,
            ),
          ).called(1);
          expect(userService.currentUserProfile!.recurringDayRules, rules);
          expect(notifications, 1);
        },
      );

      test('a refused write returns false and the profile keeps its old '
          'rules', () async {
        await userService.initialize();
        when(
          () => mockUserRepository.setRecurringDayRules(any(), any()),
        ).thenThrow(Exception('permission-denied'));

        final ok = await userService.setRecurringDayRules(rules);

        expect(ok, isFalse);
        expect(userService.currentUserProfile!.recurringDayRules, isEmpty);
      });

      test('with no profile loaded it returns false without a write', () async {
        final ok = await userService.setRecurringDayRules(rules);

        expect(ok, isFalse);
        verifyNever(
          () => mockUserRepository.setRecurringDayRules(any(), any()),
        );
      });

      test('a profile cleared during the write is not patched', () async {
        await userService.initialize();
        when(
          () => mockUserRepository.setRecurringDayRules(any(), any()),
        ).thenAnswer((_) async {
          userService.resetForLogout();
        });

        final ok = await userService.setRecurringDayRules(rules);

        expect(ok, isTrue);
        expect(userService.currentUserProfile, isNull);
      });
    });

    group('setSavedMenuWishes and rememberLastMenuWish (BUT-2529)', () {
      const wishes = [MenuWish(id: 'a', name: 'Barn', text: 'Barnvänliga')];
      const last = LastMenuWish(text: '7 middagar', pantryFocus: true);

      setUp(() {
        registerFallbackValue(<MenuWish>[]);
        registerFallbackValue(const LastMenuWish(text: 'x'));
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => Stream.value(mockUser));
        when(
          () => mockUserRepository.fetchProfile('test_user_123'),
        ).thenAnswer((_) async => testProfile.copyWith(settingsMerged: true));
      });

      test('a profile whose settings were not read returns false without a '
          'write, so an empty list cannot replace the stored wishes', () async {
        when(
          () => mockUserRepository.fetchProfile('test_user_123'),
        ).thenAnswer((_) async => testProfile);
        await userService.initialize();
        expect(userService.currentUserProfile!.settingsMerged, isFalse);

        final ok = await userService.setSavedMenuWishes(wishes);

        expect(ok, isFalse);
        verifyNever(() => mockUserRepository.setSavedMenuWishes(any(), any()));
      });

      test('saves, puts the wishes on the profile and notifies', () async {
        await userService.initialize();
        when(
          () => mockUserRepository.setSavedMenuWishes(any(), any()),
        ).thenAnswer((_) async {});
        await pumpEventQueue();
        var notifications = 0;
        userService.addListener(() => notifications++);

        final ok = await userService.setSavedMenuWishes(wishes);

        expect(ok, isTrue);
        verify(
          () => mockUserRepository.setSavedMenuWishes('test_user_123', wishes),
        ).called(1);
        expect(userService.currentUserProfile!.savedMenuWishes, wishes);
        expect(notifications, 1);
      });

      test('a refused write returns false and keeps the old wishes', () async {
        await userService.initialize();
        when(
          () => mockUserRepository.setSavedMenuWishes(any(), any()),
        ).thenThrow(Exception('permission-denied'));

        final ok = await userService.setSavedMenuWishes(wishes);

        expect(ok, isFalse);
        expect(userService.currentUserProfile!.savedMenuWishes, isEmpty);
      });

      test(
        'the last wish is written once and a repeat writes nothing',
        () async {
          await userService.initialize();
          when(
            () => mockUserRepository.setLastMenuWish(any(), any()),
          ).thenAnswer((_) async {});

          await userService.rememberLastMenuWish(last);
          await userService.rememberLastMenuWish(last);

          verify(
            () => mockUserRepository.setLastMenuWish('test_user_123', last),
          ).called(1);
          expect(userService.currentUserProfile!.lastMenuWish, last);
        },
      );

      test(
        'a refused last-wish write leaves the profile without one',
        () async {
          await userService.initialize();
          when(
            () => mockUserRepository.setLastMenuWish(any(), any()),
          ).thenThrow(Exception('permission-denied'));

          await userService.rememberLastMenuWish(last);

          expect(userService.currentUserProfile!.lastMenuWish, isNull);
        },
      );
    });

    group('setShowNutritionStrip (BUT-643)', () {
      setUp(() {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => Stream.value(mockUser));
        when(
          () => mockUserRepository.fetchProfile('test_user_123'),
        ).thenAnswer((_) async => testProfile);
      });

      test('writes through the repository, updates the profile and notifies '
          'listeners', () async {
        await userService.initialize();
        expect(userService.currentUserProfile!.showNutritionStrip, isFalse);
        when(
          () => mockUserRepository.setShowNutritionStrip(any(), any()),
        ).thenAnswer((_) async {});
        // Let the auth-stream emission settle so it is not counted below.
        await pumpEventQueue();
        var notifications = 0;
        userService.addListener(() => notifications++);

        await userService.setShowNutritionStrip(true);

        verify(
          () => mockUserRepository.setShowNutritionStrip('test_user_123', true),
        ).called(1);
        expect(userService.currentUserProfile!.showNutritionStrip, isTrue);
        expect(notifications, 1);
      });

      test('a later profile lookup is served the new value from the '
          'cache', () async {
        await userService.initialize();
        when(
          () => mockUserRepository.setShowNutritionStrip(any(), any()),
        ).thenAnswer((_) async {});
        // A fetch would return the stale flag, so only the cache can say true.
        when(
          () => mockUserRepository.fetchProfiles(any()),
        ).thenAnswer((_) async => [testProfile]);

        await userService.setShowNutritionStrip(true);
        final lookup = await userService.getUserProfiles(['test_user_123']);

        expect(lookup.profiles.single.showNutritionStrip, isTrue);
        verifyNever(() => mockUserRepository.fetchProfiles(any()));
      });

      test('a refused write rethrows and keeps the old value, without '
          'notifying', () async {
        await userService.initialize();
        when(
          () => mockUserRepository.setShowNutritionStrip(any(), any()),
        ).thenThrow(Exception('permission-denied'));
        // Let the auth-stream emission settle so it is not counted below.
        await pumpEventQueue();
        var notifications = 0;
        userService.addListener(() => notifications++);

        await expectLater(
          userService.setShowNutritionStrip(true),
          throwsA(isA<Exception>()),
        );

        expect(userService.currentUserProfile!.showNutritionStrip, isFalse);
        expect(notifications, 0);
      });

      test('with no profile loaded it returns without a write', () async {
        // initialize() was never called, so there is no current profile.
        await userService.setShowNutritionStrip(true);

        expect(userService.currentUserProfile, isNull);
        verifyNever(
          () => mockUserRepository.setShowNutritionStrip(any(), any()),
        );
      });
    });

    group('setPortionSize (portionsstorlek)', () {
      setUp(() {
        registerFallbackValue(PortionSize.normal);
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => Stream.value(mockUser));
        when(
          () => mockUserRepository.fetchProfile('test_user_123'),
        ).thenAnswer((_) async => testProfile);
      });

      test('writes a changed size, updates the profile and notifies', () async {
        await userService.initialize();
        expect(userService.currentUserProfile!.portionSize, PortionSize.normal);
        when(
          () => mockUserRepository.setPortionSize(any(), any()),
        ).thenAnswer((_) async {});
        await pumpEventQueue();
        var notifications = 0;
        userService.addListener(() => notifications++);

        await userService.setPortionSize(PortionSize.large);

        verify(
          () => mockUserRepository.setPortionSize(
            'test_user_123',
            PortionSize.large,
          ),
        ).called(1);
        expect(userService.currentUserProfile!.portionSize, PortionSize.large);
        expect(notifications, 1);
      });

      test('the size it already has writes nothing (BUT-2513)', () async {
        await userService.initialize();
        await pumpEventQueue();
        var notifications = 0;
        userService.addListener(() => notifications++);

        await userService.setPortionSize(PortionSize.normal);

        verifyNever(() => mockUserRepository.setPortionSize(any(), any()));
        expect(notifications, 0);
      });

      test('a refused write rethrows and keeps the old size', () async {
        await userService.initialize();
        when(
          () => mockUserRepository.setPortionSize(any(), any()),
        ).thenThrow(Exception('permission-denied'));

        await expectLater(
          userService.setPortionSize(PortionSize.small),
          throwsA(isA<Exception>()),
        );

        expect(userService.currentUserProfile!.portionSize, PortionSize.normal);
      });

      test('another account signed in while the write was out keeps its own '
          'profile', () async {
        await userService.initialize();
        await pumpEventQueue();
        final write = Completer<void>();
        when(
          () => mockUserRepository.setPortionSize(any(), any()),
        ).thenAnswer((_) => write.future);

        final pending = userService.setPortionSize(PortionSize.large);

        // Sign-out, then another account signs in before the write answers.
        userService.resetForLogout();
        final otherUser = MockFactory.createMockUser(
          uid: 'other_user',
          email: 'other@example.com',
          displayName: 'Other User',
        );
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: otherUser,
          userId: 'other_user',
        );
        when(() => mockUserRepository.fetchProfile('other_user')).thenAnswer(
          (_) async => MockFactory.createUserProfile(
            userId: 'other_user',
            displayName: 'Other User',
            email: 'other@example.com',
          ),
        );
        await userService.initialize();
        await pumpEventQueue();
        expect(userService.currentUserProfile!.uid, 'other_user');

        write.complete();
        await pending;

        final profile = userService.currentUserProfile!;
        expect(profile.uid, 'other_user');
        expect(profile.portionSize, PortionSize.normal);
        verify(
          () => mockUserRepository.setPortionSize(
            'test_user_123',
            PortionSize.large,
          ),
        ).called(1);
      });

      test('a sign-out while the write was out leaves no profile', () async {
        await userService.initialize();
        await pumpEventQueue();
        final write = Completer<void>();
        when(
          () => mockUserRepository.setPortionSize(any(), any()),
        ).thenAnswer((_) => write.future);

        final pending = userService.setPortionSize(PortionSize.large);
        userService.resetForLogout();
        write.complete();
        await pending;

        expect(userService.currentUserProfile, isNull);
      });

      test(
        'a nutrition-strip change made while the write was out is kept',
        () async {
          await userService.initialize();
          await pumpEventQueue();
          expect(userService.currentUserProfile!.showNutritionStrip, isFalse);
          final write = Completer<void>();
          when(
            () => mockUserRepository.setPortionSize(any(), any()),
          ).thenAnswer((_) => write.future);
          when(
            () => mockUserRepository.setShowNutritionStrip(any(), any()),
          ).thenAnswer((_) async {});

          final pending = userService.setPortionSize(PortionSize.large);
          await userService.setShowNutritionStrip(true);
          expect(userService.currentUserProfile!.showNutritionStrip, isTrue);

          write.complete();
          await pending;

          final profile = userService.currentUserProfile!;
          expect(profile.portionSize, PortionSize.large);
          expect(profile.showNutritionStrip, isTrue);
        },
      );
    });

    group('Cache Management', () {
      test('should clear cache', () {
        // Arrange
        userService.clearCache();

        // Assert
        // Cache should be cleared
        expect(userService.currentUserProfile, isNull);
      });
    });

    group('State Management', () {
      test('should manage loading state', () {
        // Assert initial state
        expect(userService.isLoading, isFalse);

        // This would be set internally during operations
        // We can't directly test private methods
      });

      test('should manage error state', () {
        // Assert initial state
        expect(userService.hasError, isFalse);

        // Clear error
        userService.clearError();
        expect(userService.hasError, isFalse);
      });
    });

    // BUT-1637: a minor's profile save that writes isSearchable clobbers
    // public_profiles.isSearchable to false (the toFirestore chokepoint), so
    // UserService re-asserts a genuine opt-in through the Admin-SDK callable.
    // The re-assert must read the AUTHORITATIVE server value, never the
    // possibly-stale in-memory profile. Every test pins the same invariant: a save can never
    // make a minor MORE discoverable than the server currently says they are.
    group('minor searchability cross-device safety (BUT-1637)', () {
      late _MockProfileSearchabilityService mockSearchability;

      UserProfile minor({required bool isSearchable}) => UserProfile(
        uid: 'test_user_123',
        displayName: 'Anna',
        email: 'anna@example.com',
        isSearchable: isSearchable,
        isMinor: true,
        isOnline: false,
        joinedAt: DateTime.now(),
        lastActiveAt: DateTime.now(),
      );

      setUp(() {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(
          () => mockUserRepository.saveProfile(
            any(),
            fields: any(named: 'fields'),
          ),
        ).thenAnswer((_) async {});

        mockSearchability = _MockProfileSearchabilityService();
        when(
          () => mockSearchability.setSearchable(any()),
        ).thenAnswer((_) async => true);
        searchability = mockSearchability;
        // Decoy: the service must use its link, never the locator.
        TestServiceLocator.registerMock<ProfileSearchabilityService>(
          _MockProfileSearchabilityService(),
        );
      });

      test(
        'an unrelated save writes no searchability, reads nothing and calls '
        'nothing, so it cannot revoke or re-grant (BUT-2513)',
        () async {
          // The stale copy says searchable; the server may say otherwise.
          when(
            () => mockUserRepository.fetchProfile('test_user_123'),
          ).thenAnswer((_) async => minor(isSearchable: true));

          await userService.createOrUpdateProfile(
            displayName: 'Anna',
            bio: 'Hej',
          );

          verify(
            () => mockUserRepository.saveProfile(
              any(),
              fields: any(
                named: 'fields',
                that: isNot(contains(ProfileField.isSearchable)),
              ),
            ),
          ).called(1);
          verifyNever(
            () => mockUserRepository.fetchPersistedSearchable(any()),
          );
          verifyNever(() => mockSearchability.setSearchable(any()));
          expect(userService.hasError, isFalse);
        },
      );

      test(
        'a save that writes searchability does NOT re-grant a minor who '
        'opted out on another device: the server value wins',
        () async {
          when(
            () => mockUserRepository.fetchProfile('test_user_123'),
          ).thenAnswer((_) async => minor(isSearchable: false));
          when(
            () => mockUserRepository.fetchPersistedSearchable('test_user_123'),
          ).thenAnswer((_) async => false);

          final result = await userService.createOrUpdateProfile(
            displayName: 'Anna',
            isSearchable: true,
          );

          expect(result?.isSearchable, isFalse);
          verifyNever(() => mockSearchability.setSearchable(any()));
        },
      );

      test(
        'an explicit isSearchable:false never re-grants and skips the server '
        'read',
        () async {
          when(
            () => mockUserRepository.fetchProfile('test_user_123'),
          ).thenAnswer((_) async => minor(isSearchable: true));

          final result = await userService.createOrUpdateProfile(
            displayName: 'Anna',
            isSearchable: false,
          );

          expect(result?.isSearchable, isFalse);
          verifyNever(
            () => mockUserRepository.fetchPersistedSearchable(any()),
          );
          verifyNever(() => mockSearchability.setSearchable(any()));
        },
      );

      test(
        'an opt-in the server holds is restored after a save writes '
        'searchability',
        () async {
          when(
            () => mockUserRepository.fetchProfile('test_user_123'),
          ).thenAnswer((_) async => minor(isSearchable: false));
          when(
            () => mockUserRepository.fetchPersistedSearchable('test_user_123'),
          ).thenAnswer((_) async => true);

          final result = await userService.createOrUpdateProfile(
            displayName: 'Anna',
            isSearchable: true,
          );

          expect(result?.isSearchable, isTrue);
          expect(userService.hasError, isFalse);
          verify(() => mockSearchability.setSearchable(true)).called(1);
        },
      );

      test(
        'a failed re-assert surfaces an error instead of claiming the opt-in',
        () async {
          when(
            () => mockUserRepository.fetchProfile('test_user_123'),
          ).thenAnswer((_) async => minor(isSearchable: false));
          when(
            () => mockUserRepository.fetchPersistedSearchable('test_user_123'),
          ).thenAnswer((_) async => true);
          when(
            () => mockSearchability.setSearchable(any()),
          ).thenAnswer((_) async => false);

          final result = await userService.createOrUpdateProfile(
            displayName: 'Anna',
            isSearchable: true,
          );

          expect(
            result?.isSearchable,
            isFalse,
            reason: 'the toggle must not claim an opt-in the server dropped',
          );
          expect(userService.hasError, isTrue);
        },
      );

      test(
        'a server-read failure fails closed and never re-grants',
        () async {
          when(
            () => mockUserRepository.fetchProfile('test_user_123'),
          ).thenAnswer((_) async => minor(isSearchable: false));
          when(
            () => mockUserRepository.fetchPersistedSearchable('test_user_123'),
          ).thenThrow(Exception('offline'));

          final result = await userService.createOrUpdateProfile(
            displayName: 'Anna',
            isSearchable: true,
          );

          expect(result?.isSearchable, isFalse);
          verifyNever(() => mockSearchability.setSearchable(any()));
          expect(userService.hasError, isFalse);
        },
      );
    });

    // BUT-1644 (follow-up to BUT-1637): direct service-layer coverage for the
    // setMinorSearchable writer itself — the audited-callable path a minor's
    // discoverability toggle goes through. Two branches matter: the callable
    // failed (stored == null → error, cache left untouched) and the callable
    // stored a value (cache advanced to the SERVER value + listeners notified).
    group('setMinorSearchable writer (BUT-1644)', () {
      late _MockProfileSearchabilityService mockSearchability;

      setUp(() async {
        mockAuthRepository.setAuthState(
          isAuthenticated: true,
          user: mockUser,
          userId: 'test_user_123',
        );
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => Stream.value(mockUser));
        when(
          () => mockUserRepository.ensureBaseUserDocument('test_user_123'),
        ).thenAnswer((_) async {});
        // Seed a NOT-searchable cached profile so a successful opt-in is an
        // observable change, and a failed call leaving it false is too.
        when(() => mockUserRepository.fetchProfile('test_user_123')).thenAnswer(
          (_) async => testProfile.copyWith(isSearchable: false),
        );
        await userService.initialize();

        mockSearchability = _MockProfileSearchabilityService();
        searchability = mockSearchability;
        // Decoy: the service must use its link, never the locator.
        TestServiceLocator.registerMock<ProfileSearchabilityService>(
          _MockProfileSearchabilityService(),
        );
      });

      test(
        'a failed callable (stored == null) surfaces an error, leaves the '
        'cached profile untouched, and returns null',
        () async {
          // The audited callable could not reach the server (offline / App
          // Check / rate-limited); the writer maps that thrown failure to a
          // null "stored" value, distinct from "server said false".
          when(
            () => mockSearchability.setSearchable(any()),
          ).thenThrow(Exception('offline'));

          final result = await userService.setMinorSearchable(true);

          expect(result, isNull);
          expect(userService.hasError, isTrue);
          expect(
            userService.currentUserProfile?.isSearchable,
            isFalse,
            reason:
                'a failed write must not advance the cached searchability flag',
          );
          verify(() => mockSearchability.setSearchable(true)).called(1);
        },
      );

      test(
        'a stored value advances the cached profile to the server value and '
        'notifies listeners',
        () async {
          // The server accepted and stored the opt-in.
          when(
            () => mockSearchability.setSearchable(any()),
          ).thenAnswer((_) async => true);

          var notified = false;
          userService.addListener(() => notified = true);

          final result = await userService.setMinorSearchable(true);

          expect(result, isTrue);
          expect(
            userService.currentUserProfile?.isSearchable,
            isTrue,
            reason: 'the cache must track the value the server actually stored',
          );
          expect(userService.hasError, isFalse);
          expect(
            notified,
            isTrue,
            reason: 'the toggle change must rebuild any listening UI',
          );
        },
      );
    });

    group('Lifecycle Management', () {
      test('should dispose properly', () async {
        // Act
        await userService.dispose();

        // Assert — test passes if dispose() completes without throwing
      });
    });

    /// BUT-1663: `getUserProfile` collapses every outcome into a nullable
    /// profile, so a deleted account, a dropped connection and a user who
    /// declared nothing are the same `null`. The household allergen union
    /// cannot be built on that. These pin the producer side — the household
    /// suite proves what is done with each status, this proves each status is
    /// actually produced.
    group('lookupUserProfile (BUT-1663)', () {
      const self = 'test_user_123';
      const other = 'partner_456';

      UserProfile profileFor(
        String uid, {
        bool settingsMerged = false,
        UserAllergenPreferences? prefs,
      }) => UserProfile(
        uid: uid,
        displayName: uid,
        email: '$uid@example.com',
        joinedAt: DateTime(2026, 1, 1),
        lastActiveAt: DateTime(2026, 1, 1),
        allergenPreferences: prefs,
        settingsMerged: settingsMerged,
      );

      setUp(() {
        mockAuthRepository.setAuthState(user: mockUser, userId: self);
      });

      test('a missing document is `missing`, never `unavailable`', () async {
        when(
          () => mockUserRepository.fetchProfile(other),
        ).thenAnswer((_) async => null);

        final result = await userService.lookupUserProfile(other);

        expect(result.status, ProfileLookupStatus.missing);
        expect(result.profile, isNull);
      });

      test(
        'SELF with no profile document is `unavailable`, not `missing` — the '
        'signed-in user is definitionally at the table',
        () async {
          // A half-completed save can leave the settings sub-doc with real
          // allergens and no public profile doc. Reporting that as `missing`
          // would drop the owner from the union with no safety floor and a
          // healthy-looking roster.
          when(
            () => mockUserRepository.fetchProfile(self),
          ).thenAnswer((_) async => null);

          final result = await userService.lookupUserProfile(self);

          expect(result.status, ProfileLookupStatus.unavailable);
        },
      );

      test('a thrown read is `unavailable`, never `missing`', () async {
        when(
          () => mockUserRepository.fetchProfile(other),
        ).thenThrow(Exception('offline'));

        final result = await userService.lookupUserProfile(other);

        expect(result.status, ProfileLookupStatus.unavailable);
      });

      test('another member is `found` even without merged settings — their '
          'preferences are unreadable by design, not missing', () async {
        when(
          () => mockUserRepository.fetchProfile(other),
        ).thenAnswer((_) async => profileFor(other));

        final result = await userService.lookupUserProfile(other);

        expect(result.status, ProfileLookupStatus.found);
      });

      test('SELF without merged settings is `foundSettingsUnavailable` — the '
          'read succeeded but the preferences did not', () async {
        when(
          () => mockUserRepository.fetchProfile(self),
        ).thenAnswer((_) async => profileFor(self));

        final result = await userService.lookupUserProfile(self);

        expect(result.status, ProfileLookupStatus.foundSettingsUnavailable);
      });

      test('SELF with merged settings is `found`', () async {
        when(() => mockUserRepository.fetchProfile(self)).thenAnswer(
          (_) async => profileFor(self, settingsMerged: true),
        );

        final result = await userService.lookupUserProfile(self);

        expect(result.status, ProfileLookupStatus.found);
        expect(result.profile!.uid, self);
      });

      test(
        'a self profile whose settings were never merged is NOT written to the '
        'shared cache — it must not leak to other consumers for 30 minutes',
        () async {
          // Asserting via getUserProfile deliberately: a `called(2)` on
          // lookupUserProfile alone would still pass if the write happened,
          // because the READ guard rejects the degraded entry and refetches
          // anyway. The harm this rule prevents lands on everyone ELSE reading
          // the cache, so that is where it has to be observed.
          when(
            () => mockUserRepository.fetchProfile(self),
          ).thenAnswer((_) async => profileFor(self));

          await userService.lookupUserProfile(self);

          // If the degraded profile had been cached, this would be served from
          // it without touching the repository again.
          when(() => mockUserRepository.fetchProfile(self)).thenAnswer(
            (_) async => profileFor(
              self,
              settingsMerged: true,
              prefs: const UserAllergenPreferences(
                trackedAllergens: {'ägg'},
                trackedDietary: {},
              ),
            ),
          );
          final viaGetter = await userService.getUserProfile(self);

          expect(viaGetter!.allergenPreferences!.trackedAllergens, {'ägg'});
        },
      );

      test(
        'another member IS cached — one read per member per generation, not '
        'one per call',
        () async {
          when(
            () => mockUserRepository.fetchProfile(other),
          ).thenAnswer((_) async => profileFor(other));

          await userService.lookupUserProfile(other);
          await userService.lookupUserProfile(other);

          verify(() => mockUserRepository.fetchProfile(other)).called(1);
        },
      );

      test(
        'a cached self profile with no merged settings is refetched, not '
        'served as a declaration (the getUserProfiles cache hole)',
        () async {
          // getUserProfiles/fetchProfiles batch-read public_profiles only and
          // populate this same cache, so the owner can sit in it with no
          // preferences and no failure recorded. Serving that as `found` would
          // silently switch off the signed-in user's own allergen filtering.
          when(
            () => mockUserRepository.fetchProfiles([self]),
          ).thenAnswer((_) async => [profileFor(self)]);
          await userService.getUserProfiles([self]);

          when(() => mockUserRepository.fetchProfile(self)).thenAnswer(
            (_) async => profileFor(
              self,
              settingsMerged: true,
              prefs: const UserAllergenPreferences(
                trackedAllergens: {'ägg'},
                trackedDietary: {},
              ),
            ),
          );

          final result = await userService.lookupUserProfile(self);

          expect(result.status, ProfileLookupStatus.found);
          expect(result.profile!.allergenPreferences!.trackedAllergens, {
            'ägg',
          });
          verify(() => mockUserRepository.fetchProfile(self)).called(1);
        },
      );
    });
  });
}
