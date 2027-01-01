/// Main onboarding wizard view with PageView navigation.
import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/layout/butlery_page_body.dart';
import 'package:provider/provider.dart';
import 'package:butlery/core/bootstrap/handlers/app_shell_readiness.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/keyboard/app_actions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/services/onboarding/onboarding_hold.dart';
import 'package:butlery/viewmodels/onboarding_viewmodel.dart';
import 'package:butlery/views/onboarding/onboarding_age_gate_blocked_view.dart';
import 'package:butlery/views/onboarding/onboarding_age_gate_page.dart';
import 'package:butlery/views/onboarding/onboarding_welcome_page.dart';
import 'package:butlery/views/onboarding/onboarding_allergen_page.dart';
import 'package:butlery/views/onboarding/onboarding_setup_page.dart';
import 'package:butlery/widgets/common/brand/butlery_cloche.dart';
import 'package:butlery/widgets/onboarding/onboarding_parts.dart';
import 'package:butlery/views/onboarding/onboarding_import_page.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/profile/handlers/auth_action_handler.dart';

class OnboardingView extends StatelessWidget {
  /// When non-null, the wizard jumps to this page index on first frame
  /// (BUT-675 resume). null/0 starts the user at the age-gate as before.
  final int initialPage;

  const OnboardingView({super.key, this.initialPage = 0});

  @override
  Widget build(BuildContext context) {
    // BUT-744: VM is constructed via the DI factory (single source of truth
    // for service wiring). `initialPage` is page-level state — it's applied
    // to the VM via [setInitialPage] so the wizard's currentPage matches the
    // PageController's starting index without re-running step-completion logic.
    return ChangeNotifierProvider<OnboardingViewModel>(
      create: (_) {
        final vm = ServiceLocator.get<OnboardingViewModel>();
        if (initialPage != 0) {
          vm.setInitialPage(initialPage);
        }
        return vm;
      },
      child: _OnboardingContent(initialPage: initialPage),
    );
  }
}

class _OnboardingContent extends StatefulWidget {
  final int initialPage;

  const _OnboardingContent({this.initialPage = 0});

  @override
  State<_OnboardingContent> createState() => _OnboardingContentState();
}

class _OnboardingContentState extends State<_OnboardingContent> {
  late final PageController _pageController;
  // age-gate → welcome → allergen → import. Keep in sync with the PageView
  // children list and the viewmodel's _lastPageIndex (pageCount-1).
  static const int _pageCount = 4;
  static const Duration _doneScreenTime = Duration(milliseconds: 1800);

  /// The server did not answer the age check or the completion, so signing out
  /// is offered until the step is left.
  bool _stuck = false;
  bool _signingOut = false;

  /// One press of Nästa at a time, until the step has changed: the button is
  /// live until its next frame, and again while the next step slides in.
  bool _advancing = false;

  /// True only after the user presses Next on an under-15 birth year and
  /// explicitly confirms the year was not a typo (BUT-2782).
  bool _ageBlocked = false;

  String? get _currentUserId =>
      ServiceLocator.tryGet<AuthService>()?.currentUser?.uid;

  void _syncOnboardingImportReadiness(int page) {
    final uid = _currentUserId;
    if (uid == null) return;
    AppShellReadiness.setOnboardingImportAllowed(
      uid,
      allowed: !_ageBlocked && page == _pageCount - 1,
    );
  }

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: widget.initialPage);
    _syncOnboardingImportReadiness(widget.initialPage);
  }

  @override
  void dispose() {
    AppShellReadiness.clearOnboardingImportAllowed(_currentUserId);
    // Not during the unmount: the wrapper listening to the hold rebuilds.
    if (OnboardingHold.active.value) {
      Future.microtask(() => OnboardingHold.active.value = false);
    }
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<OnboardingViewModel>();
    final cs = Theme.of(context).colorScheme;

    // Only enter the hard blocked screen after the user pressed Next and
    // confirmed their under-15 birth year — never on the 4th typed digit.
    if (_ageBlocked) {
      return const OnboardingAgeGateBlockedView();
    }

    return PopScope(
      canPop: false,
      // Android's back goes one step back, like the Tillbaka button; the first
      // step and the setup page have nowhere to go.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (viewModel.showsSetup || viewModel.isCompleting) return;
        if (viewModel.isFirstPage) return;
        _goBack(context, viewModel);
      },
      child: Scaffold(
        backgroundColor: cs.surface,
        body: SafeArea(
          child: ButleryPageBody(
            width: PageWidth.text,
            // The wizard stays mounted under the setup page so a failed
            // completion lands on the page the user left, not on page 0.
            child: Stack(
              children: [
                Offstage(
                  offstage: viewModel.showsSetup,
                  child: TickerMode(
                    enabled: !viewModel.showsSetup,
                    child: ExcludeFocus(
                      excluding: viewModel.showsSetup,
                      child: _buildWizard(context, viewModel),
                    ),
                  ),
                ),
                if (viewModel.showsSetup) const OnboardingSetupPage(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWizard(BuildContext context, OnboardingViewModel viewModel) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: AppDimensions.layoutMarginOf(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildTopBar(context, viewModel),
          OnboardingStepDashes(
            count: _pageCount,
            current: viewModel.currentPage,
            showLabel: true,
          ),
          const SizedBox(height: AppDimensions.space16),
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: ButleryClocheMark(),
          ),
          const SizedBox(height: AppDimensions.space16),
          const OnboardingPlateRule(),
          const SizedBox(height: AppDimensions.space24),
          Expanded(
            child: PageView(
              controller: _pageController,
              // The age gate is left only through Next, after the server's yes.
              physics: viewModel.isAgeGatePage
                  ? const NeverScrollableScrollPhysics()
                  : null,
              onPageChanged: (page) {
                viewModel.setPage(page);
                _syncOnboardingImportReadiness(page);
              },
              children: const [
                OnboardingAgeGatePage(),
                OnboardingWelcomePage(),
                OnboardingAllergenPage(),
                OnboardingImportPage(),
              ],
            ),
          ),
          const SizedBox(height: AppDimensions.space16),
          _buildNavigation(context, viewModel),
          const SizedBox(height: AppDimensions.space16),
        ],
      ),
    );
  }

  // Tillbaka stands top left and the skip link top right; both keep their
  // row on the age gate, so the mark stands at the same height on every step.
  Widget _buildTopBar(BuildContext context, OnboardingViewModel viewModel) {
    // A minimum, and the two share the width: at large text a label wraps
    // instead of being cut.
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: AppDimensions.minTouchTarget,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (viewModel.isFirstPage)
            const SizedBox.shrink()
          else
            Flexible(
              child: ButleryTextButton(
                key: const ValueKey('onboarding.back'),
                label: context.l10n.onboardingBack,
                onPressed: viewModel.isCompleting
                    ? null
                    : () => _goBack(context, viewModel),
              ),
            ),
          // Up here the failure snackbar does not cover it.
          if (_stuck && _canSignOut)
            Flexible(
              child: ButleryTextButton(
                key: const ValueKey('onboarding.signOut'),
                label: context.l10n.profileLogout,
                busy: _signingOut,
                onPressed: viewModel.isCompleting || _signingOut
                    ? null
                    : _signOut,
              ),
            )
          // Age-gating is compliance, not an optional step — no skip.
          else if (!viewModel.isAgeGatePage)
            Flexible(
              child: ButleryTextButton(
                label: context.l10n.onboardingSkip,
                onPressed: viewModel.isCompleting
                    ? null
                    : () => _skipOnboarding(context, viewModel),
              ),
            ),
        ],
      ),
    );
  }

  // Next / Complete is ink, square-cornered, as the bell sketch draws it
  // Before a birth year is chosen on the age
  // gate it is an empty frame, never ink at 50 %. Completing keeps the name
  // and draws the plate line.
  Widget _buildNavigation(BuildContext context, OnboardingViewModel viewModel) {
    return OnboardingNavButtons(
      nextKey: const ValueKey('onboarding.next'),
      nextLabel: viewModel.isLastPage
          ? context.l10n.onboardingComplete
          : context.l10n.onboardingNext,
      onNext: viewModel.isAgeGatePage && viewModel.selectedBirthYear == null
          ? null
          : () => _handleNext(context, viewModel),
      busy: viewModel.isCompleting,
    );
  }

  bool get _canSignOut =>
      ServiceLocator.tryGet<AuthService>()?.currentUser != null;

  /// Signs out and leaves the account as it is: unlike the under-15 page this
  /// follows a failed call, not a rejection. A guest, who cannot sign back in,
  /// is asked first and erased. The auth gate swaps the screen.
  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    // The failure message stays until it is closed: it would follow the user
    // to the sign-in page, or hold back a message from here.
    ScaffoldMessenger.of(context).clearSnackBars();
    final tried = await AuthActionHandler.handleSignOutWithGuard(context);
    if (!mounted) return;
    setState(() => _signingOut = false);
    if (!tried) return;
    final auth = ServiceLocator.get<AuthService>();
    if (auth.currentUser != null && auth.hasError) {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.errorCouldNotLogOut,
      );
    }
  }

  void _showStuck(BuildContext context) {
    setState(() => _stuck = true);
    SnackBarUtils.showFailure(context, what: context.l10n.errorGeneric);
  }

  void _goBack(BuildContext context, OnboardingViewModel viewModel) {
    setState(() => _stuck = false);
    viewModel.previousPage();
    _syncOnboardingImportReadiness(viewModel.currentPage);
    if (isReducedMotion(context)) {
      _pageController.jumpToPage(viewModel.currentPage);
      return;
    }
    _pageController.previousPage(
      duration: AppMotion.standard.respectingMotion(context),
      curve: AppMotion.curve,
    );
  }

  Future<void> _handleNext(
    BuildContext context,
    OnboardingViewModel viewModel,
  ) async {
    if (_advancing) return;
    _advancing = true;
    try {
      await _advance(context, viewModel);
    } finally {
      _advancing = false;
    }
  }

  Future<void> _advance(
    BuildContext context,
    OnboardingViewModel viewModel,
  ) async {
    if (viewModel.isLastPage) {
      await _completeOnboarding(context, viewModel);
      return;
    }

    // BUT-1386 (ADR-0002): the age gate (page 0) is where the server-side check
    // runs and mints the `ageCompliant` claim. Verify BEFORE advancing so a
    // user who abandons and resumes in a later session already carries the
    // claim (resume re-enters PAST the gate, so this never re-fires for them).
    if (viewModel.isAgeGatePage) {
      final year = viewModel.selectedBirthYear;
      if (year == null) return;
      // Check age only on Next (never on the 4th typed digit) and ask the user
      // to confirm before locking into the permanent account-deletion screen,
      // so a typo cannot waste an adult's single-use invite while still never
      // letting an under-15 user past step 0 (BUT-2782).
      if (!viewModel.isAgeGatePassed) {
        final confirmedUnderAge = await _confirmUnderAgeYear(context, year);
        if (!context.mounted) return;
        if (confirmedUnderAge) {
          AppShellReadiness.clearOnboardingImportAllowed(_currentUserId);
          setState(() => _ageBlocked = true);
        } else {
          viewModel.setBirthYear(null);
        }
        return;
      }

      final result = await viewModel.verifyAgeGate();
      if (!context.mounted) return;
      switch (result) {
        case AgeGateAdvanceResult.rejected:
          // CF deleted the under-15 account server-side: butler rejection +
          // sign-out + route to start. Do NOT advance.
          await _handleAgeRejection(context);
          return;
        case AgeGateAdvanceResult.error:
          // Infrastructure failure — keep the user on the gate so they retry.
          _showStuck(context);
          return;
        case AgeGateAdvanceResult.compliant:
          break; // fall through to advance
      }
    }

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _stuck = false);
    viewModel.nextPage();
    _syncOnboardingImportReadiness(viewModel.currentPage);
    if (!context.mounted) return;
    if (isReducedMotion(context)) {
      _pageController.jumpToPage(viewModel.currentPage);
      return;
    }
    await _pageController.nextPage(
      duration: AppMotion.standard.respectingMotion(context),
      curve: AppMotion.curve,
    );
  }

  /// True only when the year is confirmed, which deletes the account. Closing
  /// the dialog any other way means changing the year.
  Future<bool> _confirmUnderAgeYear(BuildContext context, int year) async {
    final l10n = context.l10n;
    final confirmed = await showButleryDialog<bool>(
      context: context,
      builder: (dialogContext) => ButleryDialog(
        title: l10n.onboardingAgeGateConfirmYearTitle(year),
        message: l10n.onboardingAgeGateConfirmYearBody(year),
        actions: [
          ButleryTextButton(
            label: l10n.onboardingAgeGateConfirmYearContinue(year),
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
          ButleryDialogPrimary(
            label: l10n.onboardingAgeGateChangeYear,
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _skipOnboarding(
    BuildContext context,
    OnboardingViewModel viewModel,
  ) async {
    // Confirm first — skipping means no allergen/dietary setup, which has a
    // safety implication, so make the choice deliberate.
    final confirmed = await showButleryDialog<bool>(
      context: context,
      builder: (ctx) => ButleryDialog.confirm(
        title: ctx.l10n.onboardingSkipConfirmTitle,
        message: ctx.l10n.onboardingSkipConfirmMessage,
        primaryLabel: ctx.l10n.onboardingSkip,
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await _completeOnboarding(context, viewModel);
  }

  Future<void> _completeOnboarding(
    BuildContext context,
    OnboardingViewModel viewModel,
  ) async {
    final success = await viewModel.completeOnboarding();
    if (!context.mounted) return;
    if (success) {
      // Let "Varsågod. Det är dukat." be read before the app opens.
      // Reading time, so reduced motion keeps it.
      await Future<void>.delayed(_doneScreenTime);
      if (!context.mounted) return;
      OnboardingHold.active.value = false;
      AppActions.returnToHome(Navigator.of(context, rootNavigator: true));
    } else if (viewModel.ageRejected) {
      // BUT-1386 (ADR-0002): the verifySignupAge CF rejected the account as
      // under-15 and has already deleted the Auth record server-side. Show a
      // quiet butler-voice rejection, clear the now-invalid local session, and
      // return the user to the start screen.
      await _handleAgeRejection(context);
    } else {
      _showStuck(context);
    }
  }

  Future<void> _handleAgeRejection(BuildContext context) async {
    await showButleryDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => ButleryDialog.notice(
        title: ctx.l10n.onboardingAgeRejectedTitle,
        message: ctx.l10n.onboardingAgeRejectedBody,
      ),
    );
    // The CF already deleted the Auth account; clear local auth state so the
    // app doesn't linger on a dangling session.
    try {
      await ServiceLocator.get<AuthService>().signOut();
    } catch (_) {
      // Best-effort — the server-side account is already gone.
    }
    if (!context.mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil(
      Routes.auth,
      (route) => false,
    );
  }
}
