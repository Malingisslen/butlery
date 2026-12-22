/// BUT-2569: the app's user repository is built with the audit handle the
/// own-allergen consent rows go to. Without it the grant and the withdrawal
/// are silently not recorded, and the repository suites inject their own.
library;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/modules/social_module.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/firebase_user_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/user_repository.dart';

class _MockAuth extends Mock implements AuthRepository {}

class _MockAudit extends Mock implements FirebaseAuditRepository {}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
  });

  test('SocialModule wires the consent audit into UserRepository', () async {
    final audit = _MockAudit();
    when(
      () => audit.logPermissionCheck(
        userId: any(named: 'userId'),
        operation: any(named: 'operation'),
        resourceType: any(named: 'resourceType'),
        resourceId: any(named: 'resourceId'),
        granted: any(named: 'granted'),
        metadata: any(named: 'metadata'),
      ),
    ).thenAnswer((_) async {});
    final container = GetIt.asNewInstance()
      ..registerSingleton<AuthRepository>(_MockAuth())
      ..registerSingleton<FirebaseAuditRepository>(audit);
    addTearDown(container.reset);
    await SocialModule().configure(container);

    await container<UserRepository>().logOwnAllergenConsent(
      'u1',
      granted: true,
      version: 'v1',
    );

    verify(
      () => audit.logPermissionCheck(
        userId: 'u1',
        operation: 'consent_granted',
        resourceType: FirebaseUserRepository.ownAllergenConsentResourceType,
        resourceId: 'u1',
        granted: true,
        metadata: {'consentVersion': 'v1'},
      ),
    ).called(1);
  });
}
