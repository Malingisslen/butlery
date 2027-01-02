// The sign-in error stands by the buttons that caused it, and is scrolled into
// view with them on a phone.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/auth/provider_sign_in_types.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/viewmodels/auth_viewmodel.dart';
import 'package:butlery/views/auth_view.dart';
import 'package:butlery/widgets/common/state_widget.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../views/design_states/state_harness.dart';

const _wrong = 'Fel e-postadress eller lösenord. Kontrollera dina uppgifter.';
const _refused = 'Butlery är bara öppet för inbjudna just nu.';

class _Auth extends MockAuthService {
  /// Holds the provider's answer until completed.
  Completer<void>? providerAnswer;

  @override
  void clearError() => setAuthState(isAuthenticated: false, isLoading: false);

  @override
  bool isProviderOffered(SignInProvider provider) => true;

  @override
  Future<bool> signInWithEmail({
    required String email,
    required String password,
  }) async {
    setAuthState(isAuthenticated: false, isLoading: false, error: _wrong);
    notifyListeners();
    return false;
  }

  @override
  Future<ProviderSignInOutcome> signInWithProvider(
    SignInProvider provider,
  ) async {
    await providerAnswer?.future;
    setAuthState(isAuthenticated: false, isLoading: false, error: _refused);
    notifyListeners();
    return ProviderSignInOutcome.failed;
  }
}

void main() {
  late _Auth auth;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    await loadButlerySans();
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    auth = _Auth()..setAuthState(isAuthenticated: false, isLoading: false);
    TestServiceLocator.registerMock<AuthService>(auth);
    TestServiceLocator.registerMock<AuthViewModel>(
      AuthViewModel(authService: auth),
    );
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    prod.ServiceLocator.reset();
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  final submit = find.byKey(const ValueKey('auth.submit'));
  final google = find.byKey(const ValueKey('auth.provider.google'));
  final error = find.byType(StateWidget);

  Future<void> pump(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      stateApp(
        mode: Brightness.light,
        home: const AuthView(),
        textScale: textScale,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, Finder button) async {
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> signIn(WidgetTester tester) async {
    await tester.enterText(
      find.byKey(const Key('email_field')),
      'anna@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('password_field')),
      'hemligt123',
    );
    await press(tester, submit);
  }

  Rect viewport(WidgetTester tester) =>
      tester.getRect(find.byType(SingleChildScrollView).first);

  testWidgets('at 200 % both provider buttons show their whole name', (
    tester,
  ) async {
    await pump(tester, textScale: 2);
    for (final name in ['Fortsätt med Google', 'Fortsätt med Apple']) {
      final label = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(name), matching: find.byType(RichText)),
      );
      expect(label.didExceedMaxLines, isFalse, reason: name);
      expect(label.overflow, isNot(TextOverflow.ellipsis), reason: name);
      // A button of fixed height squeezes the paragraph without an overflow.
      expect(
        label.size.height,
        greaterThanOrEqualTo(label.getMaxIntrinsicHeight(label.size.width)),
        reason: name,
      );
    }
  });

  testWidgets('a form error stands above the submit button, both in view', (
    tester,
  ) async {
    await pump(tester);
    await signIn(tester);

    expect(error, findsOneWidget);
    expect(
      tester.getRect(error).top,
      greaterThan(tester.getRect(google).bottom),
    );
    expect(
      tester.getRect(error).bottom,
      lessThanOrEqualTo(tester.getRect(submit).top),
    );
    final view = viewport(tester);
    expect(tester.getRect(error).top, greaterThanOrEqualTo(view.top));
    expect(tester.getRect(submit).bottom, lessThanOrEqualTo(view.bottom));
  });

  testWidgets('at 200 % the start of a form error is in view', (tester) async {
    await pump(tester, textScale: 2);
    await signIn(tester);

    final view = viewport(tester);
    expect(tester.getRect(error).top, greaterThanOrEqualTo(view.top - 0.5));
    expect(tester.getRect(error).top, lessThan(view.bottom));
  });

  testWidgets('a Google error moves above the provider buttons, one message '
      'at a time', (tester) async {
    await pump(tester);
    await signIn(tester);
    await press(tester, google);

    expect(error, findsOneWidget);
    expect(find.text(_wrong), findsNothing);
    expect(
      tester.getRect(error).bottom,
      lessThanOrEqualTo(tester.getRect(google).top),
    );
    final view = viewport(tester);
    expect(tester.getRect(error).top, greaterThanOrEqualTo(view.top - 0.5));
    expect(tester.getRect(google).bottom, lessThanOrEqualTo(view.bottom));

    await signIn(tester);
    expect(find.text(_refused), findsNothing);
    expect(
      tester.getRect(error).top,
      greaterThan(tester.getRect(google).bottom),
    );
  });

  testWidgets('an old form error is gone while Google is asked', (
    tester,
  ) async {
    await pump(tester);
    await signIn(tester);
    final answer = auth.providerAnswer = Completer<void>();
    await tester.ensureVisible(google);
    await tester.pumpAndSettle();
    await tester.tap(google);
    await tester.pump();

    expect(find.text(_wrong), findsNothing);

    answer.complete();
    await tester.pumpAndSettle();
    expect(find.text(_refused), findsOneWidget);
  });

  testWidgets('the error is announced by a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    await signIn(tester);

    expect(
      tester.getSemantics(
        find.ancestor(
          of: error,
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.liveRegion == true,
          ),
        ),
      ),
      isSemantics(isLiveRegion: true, label: _wrong),
    );
    handle.dispose();
  });

  RenderParagraph title(WidgetTester tester) => tester.renderObject(
    find.descendant(of: find.text(_wrong), matching: find.byType(RichText)),
  );

  testWidgets('at 100 % the error title keeps its size', (tester) async {
    await pump(tester);
    await signIn(tester);

    expect(
      tester.getRect(find.text(_wrong)).width,
      moreOrLessEquals(title(tester).size.width, epsilon: 0.01),
    );
  });

  testWidgets('at 200 % the error title splits no word', (tester) async {
    await pump(tester, textScale: 2);
    await signIn(tester);

    // A break at the hyphen in "e-postadress" is ordinary line breaking.
    for (final word in RegExp(r'[^\s-]+').allMatches(_wrong)) {
      final boxes = title(tester).getBoxesForSelection(
        TextSelection(baseOffset: word.start, extentOffset: word.end),
      );
      expect(
        boxes.map((box) => box.top.round()).toSet(),
        hasLength(1),
        reason: word.group(0),
      );
    }
  });

  for (final reduced in [true, false]) {
    testWidgets(
      'the scroll to the error is ${reduced ? 'instant' : 'animated'} with '
      'reduced motion ${reduced ? 'on' : 'off'}',
      (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(disableAnimations: reduced);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        await pump(tester);
        await tester.enterText(
          find.byKey(const Key('email_field')),
          'anna@example.com',
        );
        await tester.enterText(
          find.byKey(const Key('password_field')),
          'hemligt123',
        );
        await tester.ensureVisible(submit);
        await tester.pumpAndSettle();
        final page = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        final before = page.pixels;

        await tester.tap(submit);
        await tester.pump();
        await tester.pump();
        final atOnce = page.pixels;
        await tester.pumpAndSettle();

        expect(page.pixels, isNot(before), reason: 'the page had to scroll');
        expect(atOnce, reduced ? page.pixels : isNot(page.pixels));
      },
    );
  }
}
