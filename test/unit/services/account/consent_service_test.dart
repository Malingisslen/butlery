/// Comprehensive unit tests for ConsentService (GDPR Article 7).
///
/// Tests consent management, consent validation, renewal checking, and audit trail.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/repositories/firebase/firebase_consent_repository.dart';

import '../../../test_support/base_unit_test.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

// Mocks
class MockFirebaseConsentRepository extends Mock
    implements FirebaseConsentRepository {}

void main() {
  group('ConsentService - GDPR Consent Management', () {
    late ConsentService service;
    late FakeAuthRepository mockAuthRepository;
    late MockFirebaseConsentRepository mockConsentRepository;

    // Test data
    const testUserId = 'user-123';
    const currentVersion = '1.1.0';

    final testConsentPurposes = ConsentPurposes(
      essentialServices: true,
      dataProcessing: true,
      analytics: true,
      marketing: false,
      socialFeatures: true,
      pushNotifications: false,
    );

    final testUserConsent = UserConsent(
      userId: testUserId,
      purposes: testConsentPurposes,
      grantedAt: DateTime(2025, 1, 1),
      updatedAt: null,
      consentVersion: currentVersion,
      deviceInfo: 'Test Device',
    );

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      await TestServiceLocator.initialize();

      // Register fallback values for mocktail
      registerFallbackValue(
        UserConsent(
          userId: 'fallback',
          purposes: ConsentPurposes.defaults(),
          grantedAt: DateTime.now(),
          consentVersion: '1.0.0',
          deviceInfo: 'Test Device',
        ),
      );
    });

    setUp(() {
      // Create mocks
      mockAuthRepository = FakeAuthRepository();
      mockConsentRepository = MockFirebaseConsentRepository();

      // Configure mock auth
      mockAuthRepository.setAuthState(userId: testUserId);

      // Create service
      service = ConsentService(
        authRepository: mockAuthRepository,
        consentRepository: mockConsentRepository,
      );
    });

    tearDown(() async {
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    // ===== CONSENT RETRIEVAL =====

    group('Consent Retrieval', () {
      test('should get user consent successfully', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => testUserConsent);

        // Act
        final result = await service.getUserConsent();

        // Assert
        expect(result, isNotNull);
        expect(result!.userId, testUserId);
        expect(result.purposes.analytics, isTrue);
        expect(result.consentVersion, currentVersion);
        verify(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).called(1);
      });

      test('should return null when no consent exists', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null);

        // Act
        final result = await service.getUserConsent();

        // Assert
        expect(result, isNull);
      });

      test('should return null when user not authenticated', () async {
        // Arrange
        mockAuthRepository.setAuthState(userId: null);

        // Act
        final result = await service.getUserConsent();

        // Assert
        expect(result, isNull);
        verifyNever(() => mockConsentRepository.getUserConsent(any()));
      });

      test('should handle repository errors gracefully', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenThrow(Exception('Firestore error'));

        // Act
        final result = await service.getUserConsent();

        // Assert
        expect(result, isNull); // BaseService error handling returns default
      });
    });

    // ===== CONSENT SAVING =====

    group('Consent Saving', () {
      test('should save new consent successfully', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null); // No existing consent
        when(
          () => mockConsentRepository.saveConsent(
            testUserId,
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).thenAnswer((_) async => true);

        // Act
        final result = await service.saveConsent(testConsentPurposes);

        // Assert
        expect(result, isTrue);
        verify(
          () => mockConsentRepository.saveConsent(
            testUserId,
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).called(1);
      });

      test('should update existing consent', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => testUserConsent);
        when(
          () => mockConsentRepository.saveConsent(
            testUserId,
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).thenAnswer((_) async => true);

        final updatedPurposes = testConsentPurposes.copyWith(
          marketing: true,
          pushNotifications: true,
        );

        // Act
        final result = await service.saveConsent(updatedPurposes);

        // Assert
        expect(result, isTrue);
        final captured = verify(
          () => mockConsentRepository.saveConsent(
            testUserId,
            captureAny(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).captured;
        final savedConsent = captured.first as UserConsent;
        expect(savedConsent.purposes.marketing, isTrue);
        expect(savedConsent.purposes.pushNotifications, isTrue);
        expect(savedConsent.updatedAt, isNotNull);
      });

      for (final (stored, saved) in [
        ('99.0.0', '99.0.0'),
        ('1.0.0', currentVersion),
        ('', currentVersion),
      ]) {
        test('saving over an accepted $stored leaves $saved', () async {
          var onServer = testUserConsent;
          when(
            () => mockConsentRepository.getUserConsent(testUserId),
          ).thenAnswer((_) async => onServer);
          when(
            () => mockConsentRepository.saveConsent(
              testUserId,
              any(),
              askedVersion: any(named: 'askedVersion'),
            ),
          ).thenAnswer((_) async => true);
          // The session holds a copy from before the other device's answer.
          await service.readConsent();
          onServer = testUserConsent.copyWith(consentVersion: stored);

          expect(await service.saveConsent(testConsentPurposes), isTrue);

          final written =
              verify(
                    () => mockConsentRepository.saveConsent(
                      testUserId,
                      captureAny(),
                      askedVersion: currentVersion,
                    ),
                  ).captured.single
                  as UserConsent;
          expect(written.consentVersion, saved);
        });
      }

      test('should set correct device info', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null);
        when(
          () => mockConsentRepository.saveConsent(
            testUserId,
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).thenAnswer((_) async => true);

        // Act
        final result = await service.saveConsent(testConsentPurposes);

        // Assert
        expect(result, isTrue);
        final captured = verify(
          () => mockConsentRepository.saveConsent(
            testUserId,
            captureAny(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).captured;
        final savedConsent = captured.first as UserConsent;
        expect(savedConsent.deviceInfo, isNotEmpty);
      });

      test('should return false when user not authenticated', () async {
        // Arrange
        mockAuthRepository.setAuthState(userId: null);

        // Act
        final result = await service.saveConsent(testConsentPurposes);

        // Assert
        expect(result, isFalse);
        verifyNever(
          () => mockConsentRepository.saveConsent(
            any(),
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        );
      });

      test('should handle save failure', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null);
        when(
          () => mockConsentRepository.saveConsent(
            testUserId,
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).thenAnswer((_) async => false);

        // Act
        final result = await service.saveConsent(testConsentPurposes);

        // Assert
        expect(result, isFalse);
      });

      test('should handle repository errors during save', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null);
        when(
          () => mockConsentRepository.saveConsent(
            testUserId,
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).thenThrow(Exception('Network error'));

        // Act
        final result = await service.saveConsent(testConsentPurposes);

        // Assert
        expect(result, isFalse);
      });
    });

    // ===== CONSENT CHECKING =====

    group('Consent Checking', () {
      test('should check analytics consent', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => testUserConsent);

        // Act
        final result = await service.hasConsent(ConsentPurpose.analytics);

        // Assert
        expect(result, isTrue);
      });

      test('should check marketing consent', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => testUserConsent);

        // Act
        final result = await service.hasConsent(ConsentPurpose.marketing);

        // Assert
        expect(result, isFalse);
      });

      test('should check social features consent', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => testUserConsent);

        // Act
        final result = await service.hasConsent(ConsentPurpose.socialFeatures);

        // Assert
        expect(result, isTrue);
      });

      test('should check push notifications consent', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => testUserConsent);

        // Act
        final result = await service.hasConsent(
          ConsentPurpose.pushNotifications,
        );

        // Assert
        expect(result, isFalse);
      });

      test('should check essential services consent', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => testUserConsent);

        // Act
        final result = await service.hasConsent(
          ConsentPurpose.essentialServices,
        );

        // Assert
        expect(result, isTrue);
      });

      test('should check data processing consent', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => testUserConsent);

        // Act
        final result = await service.hasConsent(ConsentPurpose.dataProcessing);

        // Assert
        expect(result, isTrue);
      });

      test('should return false when no consent exists', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null);

        // Act
        final result = await service.hasConsent(ConsentPurpose.analytics);

        // Assert
        expect(result, isFalse);
      });
    });

    group('One purpose at a time (BUT-2650)', () {
      void stubGrant(Future<UserConsent> Function(Invocation) answer) => when(
        () => mockConsentRepository.grantPurpose(
          testUserId,
          ConsentPurpose.aiProcessing,
          firstConsent: any(named: 'firstConsent'),
        ),
      ).thenAnswer(answer);

      test('a yes to AI goes to the store even when the session copy already '
          'says yes', () async {
        // Withdrawn on another device after this session read it.
        final withAi = testUserConsent.copyWith(
          purposes: testUserConsent.purposes.granting(
            ConsentPurpose.aiProcessing,
          ),
        );
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => withAi);
        expect(await service.hasConsent(ConsentPurpose.aiProcessing), isTrue);
        stubGrant((_) async => withAi);

        expect(await service.grantPurpose(ConsentPurpose.aiProcessing), isTrue);
        verify(
          () => mockConsentRepository.grantPurpose(
            testUserId,
            ConsentPurpose.aiProcessing,
            firstConsent: any(named: 'firstConsent'),
          ),
        ).called(1);
        verifyNever(
          () => mockConsentRepository.saveConsent(
            any(),
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        );
      });

      test('the first consent of someone without a record holds AI and the '
          'required purposes only', () async {
        stubGrant(
          (call) async => call.namedArguments[#firstConsent] as UserConsent,
        );

        await service.grantPurpose(ConsentPurpose.aiProcessing);

        final first =
            verify(
                  () => mockConsentRepository.grantPurpose(
                    testUserId,
                    ConsentPurpose.aiProcessing,
                    firstConsent: captureAny(named: 'firstConsent'),
                  ),
                ).captured.single
                as UserConsent;
        expect(first.purposes.toMap(), {
          'essentialServices': true,
          'dataProcessing': true,
          'analytics': false,
          'marketing': false,
          'socialFeatures': false,
          'pushNotifications': false,
          'aiProcessing': true,
        });
        expect(first.userId, testUserId);
        expect(first.consentVersion, currentVersion);
      });

      test('a grant that fails answers false and saves nothing', () async {
        stubGrant((_) async => throw Exception('offline'));

        expect(
          await service.grantPurpose(ConsentPurpose.aiProcessing),
          isFalse,
        );
        verifyNever(
          () => mockConsentRepository.saveConsent(
            any(),
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        );
      });

      test('the granted consent is what the session reads next', () async {
        stubGrant(
          (_) async => testUserConsent.copyWith(
            purposes: testUserConsent.purposes.granting(
              ConsentPurpose.aiProcessing,
            ),
          ),
        );
        var notified = 0;
        service.addListener(() => notified++);

        await service.grantPurpose(ConsentPurpose.aiProcessing);

        expect(await service.hasConsent(ConsentPurpose.aiProcessing), isTrue);
        expect(notified, 1);
        verifyNever(() => mockConsentRepository.getUserConsent(any()));
      });

      test('nothing is saved over choices that could not be read', () async {
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenThrow(Exception('offline'));

        expect(
          await service.saveConsent(ConsentPurposes.defaults()),
          isFalse,
        );
        verifyNever(
          () => mockConsentRepository.saveConsent(
            any(),
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        );
      });

      test('a failed read is refused but not remembered', () async {
        var offline = true;
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer(
          (_) async => offline ? throw Exception('offline') : testUserConsent,
        );
        expect(await service.getUserConsent(), isNull);

        offline = false;
        expect(await service.getUserConsent(), testUserConsent);
      });

      test(
        'a refresh and a forgotten copy both read the store again',
        () async {
          when(
            () => mockConsentRepository.getUserConsent(testUserId),
          ).thenAnswer((_) async => testUserConsent);
          await service.readConsent();
          await service.readConsent();
          await service.readConsent(refresh: true);
          service.forgetCachedConsent();
          await service.readConsent();

          verify(
            () => mockConsentRepository.getUserConsent(testUserId),
          ).called(3);
        },
      );
    });

    // ===== CONSENT RENEWAL =====

    group('Consent Renewal', () {
      test('should detect when consent needs renewal', () async {
        // Arrange
        final outdatedConsent = testUserConsent.copyWith(
          consentVersion: '0.9.0', // Old version
        );
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => outdatedConsent);

        // Act
        final result = await service.needsConsentRenewal();

        // Assert
        expect(result, isTrue);
      });

      test('should detect when consent is current', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => testUserConsent);

        // Act
        final result = await service.needsConsentRenewal();

        // Assert
        expect(result, isFalse);
      });

      test('an app older than the accepted version does not ask', () async {
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer(
          (_) async => testUserConsent.copyWith(consentVersion: '99.0.0'),
        );

        expect(await service.needsConsentRenewal(), isFalse);
      });

      test('a consent that cannot be read asks for no renewal', () async {
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenThrow(Exception('offline'));

        expect(await service.needsConsentRenewal(), isFalse);
      });

      test('without a consent record there is nothing to renew', () async {
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null);

        expect(await service.needsConsentRenewal(), isFalse);
      });
    });

    // ===== RAISED TERMS =====

    group('Raised terms', () {
      void acceptedTerms(String? version) => when(
        () => mockConsentRepository.fetchAcceptedTermsVersion(testUserId),
      ).thenAnswer((_) async => version);

      for (final (name, record) in [
        ('without a consent record', null),
        ('with a current consent record', testUserConsent),
      ]) {
        group(name, () {
          setUp(() {
            when(
              () => mockConsentRepository.getUserConsent(testUserId),
            ).thenAnswer((_) async => record);
          });

          test('someone who accepted the current terms is not asked', () async {
            acceptedTerms(UserService.currentTermsVersion);

            expect(await service.needsTermsAcceptance(), isFalse);
          });

          test('an app older than the acceptance does not ask', () async {
            acceptedTerms('99.0');

            expect(await service.needsTermsAcceptance(), isFalse);
          });

          test('someone who accepted an older version is asked', () async {
            acceptedTerms('0.9');

            expect(await service.needsTermsAcceptance(), isTrue);
          });

          test('someone with no acceptance on record is asked', () async {
            acceptedTerms(null);

            expect(await service.needsTermsAcceptance(), isTrue);
          });
        });
      }

      test('a new account has nothing optional granted', () async {
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null);

        for (final purpose in ConsentPurpose.values) {
          expect(await service.hasConsent(purpose), isFalse);
        }
      });

      test('an acceptance that cannot be read waits', () async {
        when(
          () => mockConsentRepository.fetchAcceptedTermsVersion(testUserId),
        ).thenThrow(Exception('offline'));

        expect(await service.needsTermsAcceptance(), isFalse);
      });
    });

    // ===== REQUIRED CONSENTS =====

    group('Required Consents', () {
      test('should validate required consents are granted', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => testUserConsent);

        // Act
        final result = await service.hasRequiredConsents();

        // Assert
        expect(result, isTrue);
      });

      test('should detect missing essential services consent', () async {
        // Arrange
        final invalidConsent = testUserConsent.copyWith(
          purposes: testConsentPurposes.copyWith(essentialServices: false),
        );
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => invalidConsent);

        // Act
        final result = await service.hasRequiredConsents();

        // Assert
        expect(result, isFalse);
      });

      test('should detect missing data processing consent', () async {
        // Arrange
        final invalidConsent = testUserConsent.copyWith(
          purposes: testConsentPurposes.copyWith(dataProcessing: false),
        );
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => invalidConsent);

        // Act
        final result = await service.hasRequiredConsents();

        // Assert
        expect(result, isFalse);
      });

      test('should return false when no consent exists', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null);

        // Act
        final result = await service.hasRequiredConsents();

        // Assert
        expect(result, isFalse);
      });
    });

    // ===== CONSENT REVOCATION =====

    group('acceptCurrentVersion', () {
      void stub(Future<UserConsent?> Function(Invocation) answer) => when(
        () => mockConsentRepository.acceptVersion(
          testUserId,
          consentVersion: currentVersion,
          deviceInfo: any(named: 'deviceInfo'),
        ),
      ).thenAnswer(answer);

      test('what the store answers replaces the session copy', () async {
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => testUserConsent);
        await service.readConsent();
        final withdrawnElsewhere = testUserConsent.copyWith(
          purposes: ConsentPurposes.defaults(),
        );
        stub((_) async => withdrawnElsewhere);

        expect(await service.acceptCurrentVersion(), isTrue);
        expect(await service.getUserConsent(), withdrawnElsewhere);
        verifyNever(
          () => mockConsentRepository.saveConsent(
            any(),
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        );
      });

      test('no record or a failed write is a no', () async {
        stub((_) async => null);
        expect(await service.acceptCurrentVersion(), isFalse);
        stub((_) async => throw Exception('offline'));
        expect(await service.acceptCurrentVersion(), isFalse);
      });
    });

    group('Consent Revocation', () {
      void stubWithdrawal(Future<bool> Function(Invocation) answer) => when(
        () => mockConsentRepository.withdrawOptionalPurposes(
          testUserId,
          askedVersion: currentVersion,
          deviceInfo: any(named: 'deviceInfo'),
        ),
      ).thenAnswer(answer);

      test(
        'a withdrawal counts at once and the listeners hear of it',
        () async {
          var stored = testUserConsent;
          when(
            () => mockConsentRepository.getUserConsent(testUserId),
          ).thenAnswer((_) async => stored);
          expect(await service.hasConsent(ConsentPurpose.analytics), isTrue);
          stubWithdrawal((_) async {
            stored = testUserConsent.copyWith(
              purposes: ConsentPurposes.defaults(),
            );
            return true;
          });
          var notified = 0;
          service.addListener(() => notified++);

          expect(await service.revokeOptionalConsents(), isTrue);

          expect(notified, 1);
          expect(await service.hasConsent(ConsentPurpose.analytics), isFalse);
        },
      );

      test('withdrawing works when the consent cannot be read', () async {
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenThrow(Exception('offline'));
        stubWithdrawal((_) async => true);

        expect(await service.revokeOptionalConsents(), isTrue);
        verifyNever(
          () => mockConsentRepository.saveConsent(
            any(),
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        );
      });

      test('without a record, the defaults are saved', () async {
        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null);
        stubWithdrawal((_) async => false);
        when(
          () => mockConsentRepository.saveConsent(
            testUserId,
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).thenAnswer((_) async => true);

        // Act
        final result = await service.revokeOptionalConsents();

        // Assert
        expect(result, isTrue);
        final captured = verify(
          () => mockConsentRepository.saveConsent(
            testUserId,
            captureAny(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).captured;
        final savedConsent = captured.first as UserConsent;
        expect(savedConsent.purposes.essentialServices, isTrue);
        expect(savedConsent.purposes.dataProcessing, isTrue);
        expect(savedConsent.purposes.analytics, isFalse);
        expect(savedConsent.purposes.marketing, isFalse);
        expect(savedConsent.purposes.socialFeatures, isFalse);
        expect(savedConsent.purposes.pushNotifications, isFalse);
      });

      test('should return false when user not authenticated', () async {
        // Arrange
        mockAuthRepository.setAuthState(userId: null);

        // Act
        final result = await service.revokeOptionalConsents();

        // Assert
        expect(result, isFalse);
      });

      test('should handle revocation errors', () async {
        // Arrange
        stubWithdrawal((_) async => false);
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null);
        when(
          () => mockConsentRepository.saveConsent(
            testUserId,
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).thenThrow(Exception('Network error'));

        // Act
        final result = await service.revokeOptionalConsents();

        // Assert
        expect(result, isFalse);
      });
    });

    // ===== CONSENT HISTORY =====

    group('Consent History', () {
      test('should get consent history', () async {
        // Arrange
        final history = [
          testUserConsent,
          testUserConsent.copyWith(
            grantedAt: DateTime(2025, 1, 15),
            consentVersion: '0.9.0',
          ),
        ];
        when(
          () => mockConsentRepository.getConsentHistory(testUserId),
        ).thenAnswer((_) async => history);

        // Act
        final result = await service.getConsentHistory();

        // Assert
        expect(result.length, 2);
        expect(result.first.consentVersion, currentVersion);
        expect(result.last.consentVersion, '0.9.0');
      });

      test('should return empty list when no history', () async {
        // Arrange
        when(
          () => mockConsentRepository.getConsentHistory(testUserId),
        ).thenAnswer((_) async => []);

        // Act
        final result = await service.getConsentHistory();

        // Assert
        expect(result, isEmpty);
      });

      test('should return empty list when user not authenticated', () async {
        // Arrange
        mockAuthRepository.setAuthState(userId: null);

        // Act
        final result = await service.getConsentHistory();

        // Assert
        expect(result, isEmpty);
        verifyNever(() => mockConsentRepository.getConsentHistory(any()));
      });

      test('should handle history retrieval errors', () async {
        // Arrange
        when(
          () => mockConsentRepository.getConsentHistory(testUserId),
        ).thenThrow(Exception('Database error'));

        // Act
        final result = await service.getConsentHistory();

        // Assert
        expect(result, isEmpty);
      });
    });

    // ===== SERVICE INFO =====

    group('Service Info', () {
      test('should return current consent version', () {
        // Act
        final version = service.currentConsentVersion;

        // Assert
        expect(version, currentVersion);
      });

      test('should return service name', () {
        // Act
        final name = service.serviceName;

        // Assert
        expect(name, 'ConsentService');
      });
    });

    group('checkSafely — fail-closed consent gate', () {
      test('returns false when service is null', () async {
        final result = await ConsentService.checkSafely(
          null,
          ConsentPurpose.pushNotifications,
        );
        expect(result, isFalse);
      });

      test('returns true when consent is granted', () async {
        when(() => mockConsentRepository.getUserConsent(testUserId)).thenAnswer(
          (_) async => testUserConsent.copyWith(
            purposes: testConsentPurposes.copyWith(pushNotifications: true),
          ),
        );
        // Clear cache so fresh fetch happens
        service.clearConsentCache();

        final result = await ConsentService.checkSafely(
          service,
          ConsentPurpose.pushNotifications,
        );
        expect(result, isTrue);
      });

      test('returns false when consent is denied', () async {
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => testUserConsent); // pushNotifications=false

        final result = await ConsentService.checkSafely(
          service,
          ConsentPurpose.pushNotifications,
        );
        expect(result, isFalse);
      });

      test('returns false when hasConsent throws (fail-closed)', () async {
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenThrow(Exception('Firestore unavailable'));

        final result = await ConsentService.checkSafely(
          service,
          ConsentPurpose.analytics,
          logTag: 'TestTag',
        );
        expect(result, isFalse);
      });
    });

    group('consent change listeners (BUT-752 multi-listener)', () {
      test('single listener fires after successful save', () async {
        var callbackFired = false;
        service.addListener(() => callbackFired = true);

        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null);
        when(
          () => mockConsentRepository.saveConsent(
            testUserId,
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).thenAnswer((_) async => true);

        await service.saveConsent(testConsentPurposes);

        expect(callbackFired, isTrue);
      });

      test('does not fire on failed save', () async {
        var callbackFired = false;
        service.addListener(() => callbackFired = true);

        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null);
        when(
          () => mockConsentRepository.saveConsent(
            testUserId,
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).thenAnswer((_) async => false);

        await service.saveConsent(testConsentPurposes);

        expect(callbackFired, isFalse);
      });

      test('save with no listeners is safe', () async {
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null);
        when(
          () => mockConsentRepository.saveConsent(
            testUserId,
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).thenAnswer((_) async => true);

        await service.saveConsent(testConsentPurposes);
      });

      test(
        'multiple listeners all fire',
        () async {
          // The prior single-callback API would have lost one of them.
          var fcmFired = false;
          var searchFired = false;
          service.addListener(() => fcmFired = true);
          service.addListener(() => searchFired = true);

          when(
            () => mockConsentRepository.getUserConsent(testUserId),
          ).thenAnswer((_) async => null);
          when(
            () => mockConsentRepository.saveConsent(
              testUserId,
              any(),
              askedVersion: any(named: 'askedVersion'),
            ),
          ).thenAnswer((_) async => true);

          await service.saveConsent(testConsentPurposes);

          expect(fcmFired, isTrue);
          expect(searchFired, isTrue);
        },
      );

      test('removed listener does not fire', () async {
        var fired = 0;
        void listener() => fired++;
        service.addListener(listener);
        service.removeListener(listener);

        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null);
        when(
          () => mockConsentRepository.saveConsent(
            testUserId,
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).thenAnswer((_) async => true);

        await service.saveConsent(testConsentPurposes);

        expect(fired, 0);
      });

      test('listener that throws does not block other listeners', () async {
        // Defence in depth — one bad subscriber must not silently
        // disable consent-change propagation for the others. Flutter's
        // ChangeNotifier routes listener exceptions to FlutterError.onError
        // and continues with the next listener.
        var goodFired = false;
        service.addListener(() {
          throw StateError('listener-A blew up');
        });
        service.addListener(() => goodFired = true);

        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null);
        when(
          () => mockConsentRepository.saveConsent(
            testUserId,
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).thenAnswer((_) async => true);

        await service.saveConsent(testConsentPurposes);

        expect(goodFired, isTrue);
      });
    });

    // ===== GDPR COMPLIANCE =====

    group('GDPR Compliance', () {
      test('should track all 6 consent purposes', () async {
        // This test verifies GDPR Article 7 requirements for specific consent

        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => testUserConsent);

        // Act & Assert - Check all 6 purposes
        expect(
          await service.hasConsent(ConsentPurpose.essentialServices),
          isTrue,
        );
        expect(await service.hasConsent(ConsentPurpose.dataProcessing), isTrue);
        expect(await service.hasConsent(ConsentPurpose.analytics), isTrue);
        expect(await service.hasConsent(ConsentPurpose.marketing), isFalse);
        expect(await service.hasConsent(ConsentPurpose.socialFeatures), isTrue);
        expect(
          await service.hasConsent(ConsentPurpose.pushNotifications),
          isFalse,
        );
      });

      test('should maintain audit trail via repository', () async {
        // Audit logging is handled by FirebaseConsentRepository

        // Arrange
        when(
          () => mockConsentRepository.getUserConsent(testUserId),
        ).thenAnswer((_) async => null);
        when(
          () => mockConsentRepository.saveConsent(
            testUserId,
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).thenAnswer((_) async => true);

        // Act
        await service.saveConsent(testConsentPurposes);

        // Assert - Verify repository was called (which handles audit logging)
        verify(
          () => mockConsentRepository.saveConsent(
            testUserId,
            any(),
            askedVersion: any(named: 'askedVersion'),
          ),
        ).called(1);
      });

      test('should allow consent withdrawal (revocation)', () async {
        // GDPR Article 7(3): Right to withdraw consent

        // Arrange
        when(
          () => mockConsentRepository.withdrawOptionalPurposes(
            testUserId,
            askedVersion: any(named: 'askedVersion'),
            deviceInfo: any(named: 'deviceInfo'),
          ),
        ).thenAnswer((_) async => true);

        // Act
        final result = await service.revokeOptionalConsents();

        // Assert
        expect(result, isTrue);
      });

      test('should provide consent history for accountability', () async {
        // Arrange
        final history = [testUserConsent];
        when(
          () => mockConsentRepository.getConsentHistory(testUserId),
        ).thenAnswer((_) async => history);

        // Act
        final result = await service.getConsentHistory();

        // Assert
        expect(result, isNotEmpty);
        expect(result.first.grantedAt, isNotNull);
        expect(result.first.deviceInfo, isNotEmpty);
      });
    });
  });

  // BUT-751: shared analytics-consent gate.
  group('hasAnalyticsConsent (GetIt helper) - BUT-751', () {
    late GetIt container;
    late FakeAuthRepository mockAuthRepository;
    late MockFirebaseConsentRepository mockConsentRepository;

    setUp(() {
      container = GetIt.asNewInstance();
      mockAuthRepository = FakeAuthRepository();
      mockAuthRepository.setAuthState(userId: 'gate-user');
      mockConsentRepository = MockFirebaseConsentRepository();
    });

    test('denies when ConsentService is not registered', () async {
      // Pre-sign-in / pre-bootstrap path — must fail closed.
      expect(await hasAnalyticsConsent(container), isFalse);
    });

    test('denies when consent doc is missing', () async {
      when(
        () => mockConsentRepository.getUserConsent(any()),
      ).thenAnswer((_) async => null);
      container.registerSingleton<ConsentService>(
        ConsentService(
          authRepository: mockAuthRepository,
          consentRepository: mockConsentRepository,
        ),
      );

      expect(await hasAnalyticsConsent(container), isFalse);
    });

    test('denies when ConsentService.hasConsent throws', () async {
      when(
        () => mockConsentRepository.getUserConsent(any()),
      ).thenThrow(Exception('repo down'));
      container.registerSingleton<ConsentService>(
        ConsentService(
          authRepository: mockAuthRepository,
          consentRepository: mockConsentRepository,
        ),
      );

      // Must not propagate — deny by default per GDPR Art. 7.
      expect(await hasAnalyticsConsent(container), isFalse);
    });

    test('grants when analytics consent purpose is true', () async {
      final granted = UserConsent(
        userId: 'gate-user',
        purposes: ConsentPurposes(
          essentialServices: true,
          dataProcessing: true,
          analytics: true,
          marketing: false,
          socialFeatures: true,
          pushNotifications: false,
        ),
        grantedAt: DateTime(2026, 1, 1),
        updatedAt: null,
        consentVersion: '1.1.0',
        deviceInfo: 'Test',
      );
      when(
        () => mockConsentRepository.getUserConsent(any()),
      ).thenAnswer((_) async => granted);
      container.registerSingleton<ConsentService>(
        ConsentService(
          authRepository: mockAuthRepository,
          consentRepository: mockConsentRepository,
        ),
      );

      expect(await hasAnalyticsConsent(container), isTrue);
    });

    test('denies when analytics consent purpose is false', () async {
      final denied = UserConsent(
        userId: 'gate-user',
        purposes: ConsentPurposes(
          essentialServices: true,
          dataProcessing: true,
          analytics: false,
          marketing: false,
          socialFeatures: true,
          pushNotifications: false,
        ),
        grantedAt: DateTime(2026, 1, 1),
        updatedAt: null,
        consentVersion: '1.1.0',
        deviceInfo: 'Test',
      );
      when(
        () => mockConsentRepository.getUserConsent(any()),
      ).thenAnswer((_) async => denied);
      container.registerSingleton<ConsentService>(
        ConsentService(
          authRepository: mockAuthRepository,
          consentRepository: mockConsentRepository,
        ),
      );

      expect(await hasAnalyticsConsent(container), isFalse);
    });
  });
}
