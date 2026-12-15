// The account the Inloggningssätt sheet tests sign in with, and the pump
// that opens the sheet over a page.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/auth/provider_sign_in_types.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/views/more/account_sign_in_methods_sheet.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart' as mocks;
import 'account_sheet_test_host.dart';

/// An account that holds [methods] and records what the page asks of it.
class MethodsAuth extends mocks.MockAuthService {
  MethodsAuth(Set<String> methods, {this.address = 'anna@example.com'})
    : methods = {...methods};

  final Set<String> methods;
  final String? address;
  final linked = <SignInProvider>[];
  final unlinked = <SignInProvider>[];
  final passwords = <String>[];
  String? reason;
  bool succeeds = true;
  bool revokes = false;
  final reauthThrough = <SignInProvider>[];

  /// What the fresh sign-in the page asks for first answers.
  ProviderSignInOutcome reauthOutcome = ProviderSignInOutcome.signedIn;
  int reauthentications = 0;

  @override
  SignInProvider? reauthenticationProvider({bool forDeletion = false}) =>
      SignInProvider.google;

  @override
  bool get revokesAppleOnUnlink => revokes;

  @override
  Future<ProviderSignInOutcome> reauthenticateWithProvider(
    SignInProvider provider,
  ) async {
    reauthentications++;
    reauthThrough.add(provider);
    return reauthOutcome;
  }

  @override
  bool get hasPasswordSignIn => methods.contains('password');

  @override
  bool isProviderLinked(SignInProvider provider) =>
      methods.contains(provider.providerId);

  @override
  bool isProviderOffered(SignInProvider provider) => true;

  @override
  String? providerAccountEmail(SignInProvider provider) =>
      isProviderLinked(provider) ? 'anna@gmail.example' : null;

  @override
  String? get currentUserEmail => address;

  @override
  bool get canUnlinkSignInMethod => methods.length > 1;

  @override
  String? get errorMessage => reason;

  @override
  Future<bool> linkProvider(SignInProvider provider) async {
    linked.add(provider);
    if (!succeeds) return false;
    methods.add(provider.providerId);
    notifyListeners();
    return true;
  }

  @override
  Future<bool> unlinkProvider(SignInProvider provider) async {
    unlinked.add(provider);
    if (!succeeds) return false;
    methods.remove(provider.providerId);
    notifyListeners();
    return true;
  }

  @override
  Future<bool> addPasswordSignIn(String password) async {
    passwords.add(password);
    if (!succeeds) return false;
    methods.add('password');
    notifyListeners();
    return true;
  }
}

/// Signs in an account holding [methods] and opens the sheet. At normal text
/// size the view is made tall enough that every row is on screen.
Future<MethodsAuth> pumpSignInMethods(
  WidgetTester tester,
  Set<String> methods, {
  String? address = 'anna@example.com',
}) async {
  final auth = MethodsAuth(methods, address: address)
    ..setAuthState(
      currentUser: MockFactory.createMockUser(uid: 'anna'),
      isAuthenticated: true,
    );
  TestServiceLocator.registerMock<AuthService>(auth);
  if (tester.platformDispatcher.textScaleFactor == 1.0) {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }
  await openAccountSheet(tester, showAccountSignInMethodsSheet);
  return auth;
}
