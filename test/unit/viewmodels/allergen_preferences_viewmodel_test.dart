import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/services/user_service/own_allergen_list_base.dart';
import 'package:butlery/viewmodels/allergen_preferences_viewmodel.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/user_service.dart';

import '../../test_support/base_unit_test.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/own_preferences_stub.dart';
import '../../infrastructure/mocks/production_mocks.dart';

void main() {
  group('AllergenPreferencesViewModel', () {
    late AllergenPreferencesViewModel viewModel;
    late MockUserService mockUserService;

    // Shared test preferences seeded from service
    final givenAt = DateTime.utc(2026, 10, 1);
    final seedPreferences = const UserAllergenPreferences(
      trackedAllergens: {'gluten', 'mjölk'},
      trackedDietary: {'vegansk'},
      showOnDetail: true,
      showCoverage: false,
    ).withOwnConsent(givenAt);

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      registerFallbackValue(UserAllergenPreferences.defaults);
      registerFallbackValue(OwnAllergenListBase(UserAllergenPreferences.none));
    });

    setUp(() async {
      await TestServiceLocator.initialize();
      mockUserService = MockUserService();

      stubOwnPreferences(mockUserService, seedPreferences);
      // The getter falls back to defaults the user never ticked; a model that
      // read it would start from those instead of the stored list.
      when(
        () => mockUserService.allergenPreferences,
      ).thenReturn(UserAllergenPreferences.defaults);
      when(
        () => mockUserService.updateAllergenPreferences(
          any(),
          builtOn: any(named: 'builtOn'),
        ),
      ).thenAnswer((_) async => true);

      TestServiceLocator.registerMock<UserService>(mockUserService);
      viewModel = AllergenPreferencesViewModel(userService: mockUserService);
    });

    tearDown(() async {
      viewModel.dispose();
      await TestServiceLocator.reset();
      BaseUnitTest.resetMocks();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    // ---- Initialization ----

    group('initialization', () {
      test('should load preferences from UserService', () {
        expect(viewModel.preferences, equals(seedPreferences));
      });

      test('should have trackedAllergens matching seed data', () {
        expect(viewModel.trackedAllergens, equals({'gluten', 'mjölk'}));
      });

      test('should have trackedDietary matching seed data', () {
        expect(viewModel.trackedDietary, equals({'vegansk'}));
      });

      test('should have hasChanges false initially', () {
        expect(viewModel.hasChanges, isFalse);
      });

      test('should have isLoading false initially', () {
        expect(viewModel.isLoading, isFalse);
      });

      test('should have no error initially', () {
        expect(viewModel.hasError, isFalse);
      });

      test('should reflect display settings from seed data', () {
        expect(viewModel.showOnDetail, isTrue);
        expect(viewModel.showCoverage, isFalse);
      });

      test('should report tracked allergens via isAllergenTracked', () {
        expect(viewModel.isAllergenTracked('gluten'), isTrue);
        expect(viewModel.isAllergenTracked('mjölk'), isTrue);
        expect(viewModel.isAllergenTracked('nötter'), isFalse);
      });

      test('should report tracked dietary via isDietaryTracked', () {
        expect(viewModel.isDietaryTracked('vegansk'), isTrue);
        expect(viewModel.isDietaryTracked('vegetarisk'), isFalse);
      });
    });

    // ---- Toggle allergen ----

    group('toggleAllergen', () {
      test('should remove allergen when currently tracked', () {
        viewModel.toggleAllergen('gluten');

        expect(viewModel.isAllergenTracked('gluten'), isFalse);
        expect(viewModel.trackedAllergens, equals({'mjölk'}));
      });

      test('should add allergen when not currently tracked', () {
        viewModel.toggleAllergen('nötter');

        expect(viewModel.isAllergenTracked('nötter'), isTrue);
        expect(
          viewModel.trackedAllergens,
          equals({'gluten', 'mjölk', 'nötter'}),
        );
      });

      test('should set hasChanges to true after toggle', () {
        viewModel.toggleAllergen('gluten');

        expect(viewModel.hasChanges, isTrue);
      });

      test('should toggle allergen back after two toggles', () {
        viewModel.toggleAllergen('gluten'); // remove
        expect(viewModel.isAllergenTracked('gluten'), isFalse);

        viewModel.toggleAllergen('gluten'); // add back
        expect(viewModel.isAllergenTracked('gluten'), isTrue);
      });

      test('should notify listeners when toggling', () {
        var notified = false;
        viewModel.addListener(() => notified = true);

        viewModel.toggleAllergen('gluten');

        expect(notified, isTrue);
      });
    });

    // ---- Toggle dietary ----

    group('toggleDietary', () {
      test('should remove dietary when currently tracked', () {
        viewModel.toggleDietary('vegansk');

        expect(viewModel.isDietaryTracked('vegansk'), isFalse);
        expect(viewModel.trackedDietary, isEmpty);
      });

      test('should add dietary when not currently tracked', () {
        viewModel.toggleDietary('vegetarisk');

        expect(viewModel.isDietaryTracked('vegetarisk'), isTrue);
        expect(viewModel.trackedDietary, equals({'vegansk', 'vegetarisk'}));
      });

      test('should set hasChanges to true after toggle', () {
        viewModel.toggleDietary('vegansk');

        expect(viewModel.hasChanges, isTrue);
      });

      test('should toggle dietary back after two toggles', () {
        viewModel.toggleDietary('vegansk'); // remove
        expect(viewModel.isDietaryTracked('vegansk'), isFalse);

        viewModel.toggleDietary('vegansk'); // add back
        expect(viewModel.isDietaryTracked('vegansk'), isTrue);
      });

      test('should notify listeners when toggling', () {
        var notified = false;
        viewModel.addListener(() => notified = true);

        viewModel.toggleDietary('vegetarisk');

        expect(notified, isTrue);
      });
    });

    // ---- Display settings ----

    group('display settings', () {
      test('should update showOnDetail and set hasChanges', () {
        viewModel.setShowOnDetail(false);

        expect(viewModel.showOnDetail, isFalse);
        expect(viewModel.hasChanges, isTrue);
      });

      test('should update showCoverage and set hasChanges', () {
        viewModel.setShowCoverage(true);

        expect(viewModel.showCoverage, isTrue);
        expect(viewModel.hasChanges, isTrue);
      });

      test('should notify listeners when changing showOnDetail', () {
        var notified = false;
        viewModel.addListener(() => notified = true);

        viewModel.setShowOnDetail(false);

        expect(notified, isTrue);
      });

      test('should notify listeners when changing showCoverage', () {
        var notified = false;
        viewModel.addListener(() => notified = true);

        viewModel.setShowCoverage(true);

        expect(notified, isTrue);
      });
    });

    // ---- Save ----

    group('save', () {
      test('should call updateAllergenPreferences on success', () async {
        viewModel.toggleAllergen('gluten'); // make a change first

        final result = await viewModel.save();

        expect(result, isTrue);
        verify(
          () => mockUserService.updateAllergenPreferences(
            any(),
            builtOn: any(named: 'builtOn'),
          ),
        ).called(1);
      });

      test('should clear hasChanges on successful save', () async {
        viewModel.toggleAllergen('gluten');
        expect(viewModel.hasChanges, isTrue);

        await viewModel.save();

        expect(viewModel.hasChanges, isFalse);
      });

      test('should set hasError when service returns false', () async {
        when(
          () => mockUserService.updateAllergenPreferences(
            any(),
            builtOn: any(named: 'builtOn'),
          ),
        ).thenAnswer((_) async => false);

        viewModel.toggleAllergen('gluten');
        final result = await viewModel.save();

        // executeAsyncVoid catches the thrown exception and returns false
        expect(result, isFalse);
        expect(viewModel.hasError, isTrue);
      });

      test('should keep hasChanges when save fails', () async {
        when(
          () => mockUserService.updateAllergenPreferences(
            any(),
            builtOn: any(named: 'builtOn'),
          ),
        ).thenAnswer((_) async => false);

        viewModel.toggleAllergen('gluten');
        await viewModel.save();

        // hasChanges stays true because save() only clears it on success
        expect(viewModel.hasChanges, isTrue);
      });

      test('an ordinary failure keeps the edit on screen', () async {
        when(
          () => mockUserService.updateAllergenPreferences(
            any(),
            builtOn: any(named: 'builtOn'),
          ),
        ).thenAnswer((_) async => false);
        viewModel.toggleAllergen('ägg');

        await viewModel.save();

        expect(viewModel.isAllergenTracked('ägg'), isTrue);
        expect(viewModel.hasChanges, isTrue);
      });

      test('a refusal after the consent changed elsewhere resets to the stored '
          'list, so the next tap cannot write the old one', () async {
        when(
          () => mockUserService.updateAllergenPreferences(
            any(),
            builtOn: any(named: 'builtOn'),
          ),
        ).thenAnswer((_) async {
          stubOwnPreferences(mockUserService, UserAllergenPreferences.none);
          return false;
        });
        viewModel.toggleAllergen('ägg');

        expect(await viewModel.save(), isFalse);

        expect(viewModel.trackedAllergens, isEmpty);
        expect(viewModel.trackedDietary, isEmpty);
        expect(viewModel.hasChanges, isFalse);
        expect(viewModel.hasError, isTrue);
      });

      test('should set hasError when service throws', () async {
        when(
          () => mockUserService.updateAllergenPreferences(
            any(),
            builtOn: any(named: 'builtOn'),
          ),
        ).thenThrow(Exception('Network error'));

        viewModel.toggleAllergen('gluten');
        final result = await viewModel.save();

        expect(result, isFalse);
        expect(viewModel.hasError, isTrue);
      });

      test('should pass current preferences to service', () async {
        viewModel.toggleAllergen('gluten'); // removes gluten
        viewModel.setShowCoverage(true);

        await viewModel.save();

        final captured =
            verify(
                  () => mockUserService.updateAllergenPreferences(
                    captureAny(),
                    builtOn: any(named: 'builtOn'),
                  ),
                ).captured.single
                as UserAllergenPreferences;

        expect(captured.trackedAllergens, equals({'mjölk'}));
        expect(captured.showCoverage, isTrue);
      });
    });

    // ---- Consent (BUT-2569) ----

    AllergenPreferencesViewModel modelFor(UserProfile profile) {
      when(() => mockUserService.currentUserProfile).thenReturn(profile);
      final model = AllergenPreferencesViewModel(userService: mockUserService);
      addTearDown(model.dispose);
      return model;
    }

    UserProfile profileWith(
      UserAllergenPreferences? stored, {
      bool settingsMerged = true,
    }) => UserProfile(
      uid: 'u1',
      displayName: 'Test',
      email: 'test@example.com',
      joinedAt: DateTime(2026),
      lastActiveAt: DateTime(2026),
      allergenPreferences: stored,
      settingsMerged: settingsMerged,
    );

    UserAllergenPreferences lastSaved() =>
        verify(
              () => mockUserService.updateAllergenPreferences(
                captureAny(),
                builtOn: any(named: 'builtOn'),
              ),
            ).captured.last
            as UserAllergenPreferences;

    group('nothing stored', () {
      test('starts with nothing chosen, not the general defaults', () {
        final model = modelFor(profileWith(null));

        expect(model.trackedAllergens, isEmpty);
        expect(model.trackedDietary, isEmpty);
        expect(model.hasStoredChoices, isFalse);
      });

      test(
        'a display change stores no allergens and needs no consent',
        () async {
          final model = modelFor(profileWith(null));

          model.setShowCoverage(false);
          expect(model.needsConsentToSave, isFalse);
          await model.save();

          final saved = lastSaved();
          expect(saved.trackedAllergens, isEmpty);
          expect(saved.trackedDietary, isEmpty);
          expect(saved.showCoverage, isFalse);
        },
      );

      test('the first choice needs consent until it is granted', () async {
        final model = modelFor(profileWith(null));
        model.toggleAllergen('ägg');
        expect(model.needsConsentToSave, isTrue);

        final now = DateTime.utc(2026, 12, 21, 8);
        withClock(Clock.fixed(now), model.grantConsent);

        expect(model.needsConsentToSave, isFalse);
        await model.save();
        expect(lastSaved().consentGrantedAt, now);
      });
    });

    test('an edit under consent keeps the date it was given', () async {
      viewModel.toggleAllergen('ägg');
      expect(viewModel.needsConsentToSave, isFalse);

      await viewModel.save();

      expect(lastSaved().consentGrantedAt, givenAt);
    });

    test('unread settings are flagged, never shown as nothing chosen', () {
      final model = modelFor(profileWith(null, settingsMerged: false));

      expect(model.settingsUnread, isTrue);
    });

    test('a list taken while unread stays unread when the settings arrive, '
        'until reload shows the real one', () async {
      final model = modelFor(profileWith(null, settingsMerged: false));
      when(
        () => mockUserService.currentUserProfile,
      ).thenReturn(profileWith(seedPreferences));
      when(mockUserService.retryLoadProfile).thenAnswer((_) async {});

      expect(model.settingsUnread, isTrue);
      expect(model.trackedAllergens, isEmpty);

      await model.reload();

      expect(model.settingsUnread, isFalse);
      expect(model.preferences, seedPreferences);
    });

    test('reload reads the profile again and shows what it holds', () async {
      final model = modelFor(profileWith(null, settingsMerged: false));
      when(mockUserService.retryLoadProfile).thenAnswer((_) async {
        when(
          () => mockUserService.currentUserProfile,
        ).thenReturn(profileWith(seedPreferences));
      });

      await model.reload();

      expect(model.settingsUnread, isFalse);
      expect(model.preferences, seedPreferences);
    });

    test('removeAll withdraws and keeps the display settings', () async {
      when(mockUserService.withdrawAllergenConsent).thenAnswer((_) async {
        when(
          () => mockUserService.currentUserProfile,
        ).thenReturn(profileWith(seedPreferences.withoutChoices()));
        return true;
      });
      viewModel.toggleAllergen('ägg');

      expect(await viewModel.removeAll(), isTrue);

      expect(viewModel.trackedAllergens, isEmpty);
      expect(viewModel.trackedDietary, isEmpty);
      expect(viewModel.showCoverage, isFalse);
      expect(viewModel.hasStoredChoices, isFalse);
      expect(viewModel.hasChanges, isFalse);
    });

    test('a failed removal keeps showing the stored list', () async {
      when(
        mockUserService.withdrawAllergenConsent,
      ).thenAnswer((_) async => false);

      expect(await viewModel.removeAll(), isFalse);

      expect(viewModel.trackedAllergens, {'gluten', 'mjölk'});
    });

    // ---- Discard changes ----

    group('discardChanges', () {
      test('should reload preferences from service', () {
        viewModel.toggleAllergen('gluten'); // mutate local state
        viewModel.setShowOnDetail(false);

        viewModel.discardChanges();

        // Should match the seed preferences from the mock
        expect(viewModel.preferences, equals(seedPreferences));
        expect(viewModel.isAllergenTracked('gluten'), isTrue);
      });

      test('should clear hasChanges', () {
        viewModel.toggleAllergen('gluten');
        expect(viewModel.hasChanges, isTrue);

        viewModel.discardChanges();

        expect(viewModel.hasChanges, isFalse);
      });

      test('should notify listeners', () {
        viewModel.toggleAllergen('gluten');

        var notified = false;
        viewModel.addListener(() => notified = true);

        viewModel.discardChanges();

        expect(notified, isTrue);
      });

      test('should use current service value when discarding', () {
        // Simulate the service returning different preferences after an external update
        const updatedPreferences = UserAllergenPreferences(
          trackedAllergens: {'soja'},
          trackedDietary: {'vegetarisk'},
          showOnDetail: false,
          showCoverage: true,
        );
        stubOwnPreferences(mockUserService, updatedPreferences);

        viewModel.discardChanges();

        expect(viewModel.preferences, equals(updatedPreferences));
        expect(viewModel.trackedAllergens, equals({'soja'}));
        expect(viewModel.showOnDetail, isFalse);
      });
    });
  });
}
