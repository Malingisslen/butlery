// lib/views/auth_view.dart

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:butlery/widgets/common/layout/butlery_page_body.dart';
import 'package:butlery/models/auth/provider_sign_in_types.dart';
import 'package:butlery/widgets/auth/password_rule_tick.dart';
import 'package:butlery/viewmodels/auth_viewmodel.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/core/validators/form_validators.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/validation_utils.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/views/auth/mfa_challenge_view.dart';
import 'package:butlery/views/auth/password_reset_done_notice.dart';
import 'package:butlery/views/auth/post_sign_in_navigation.dart';
import 'package:butlery/views/auth/social_sign_in_buttons.dart';
import 'package:butlery/services/auth/password_reset_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/app/auth/auth_wrapper.dart';
import 'package:butlery/widgets/common/butlery_link.dart';
import 'package:butlery/widgets/auth/auth_surface.dart';
import 'package:butlery/widgets/auth/auth_field_theme.dart';
import 'package:butlery/widgets/auth/terms_consent_row.dart';
import 'package:butlery/views/auth/guest_start_view.dart';
import 'package:butlery/widgets/auth/guest_entry_button.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';

class AuthView extends StatefulWidget {
  const AuthView({super.key});

  /// The screen a user is sent to after a successful LOGIN.
  /// Overridable in tests so the post-login navigation can be asserted without
  /// inflating the entire main-menu service graph. Defaults to AuthWrapper, so
  /// an account that never verified its e-mail or finished onboarding (and with
  /// it the age check) meets those gates on login too, not only on cold start.
  @visibleForTesting
  static WidgetBuilder postLoginDestinationBuilder = (context) =>
      const AuthWrapper();

  @override
  State<AuthView> createState() => _AuthViewState();
}

class _AuthViewState extends State<AuthView> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _nameFocus = FocusNode();
  bool _termsAccepted = false;

  // With Google or Apple on offer, the e-mail form of "Skapa konto" stays
  // folded until asked for (Malin 2026-12-07, val 53).
  bool _emailOpen = false;

  // After the first submit an error follows the field as the user types,
  // instead of standing until the next press of the button.
  bool _submitAttempted = false;
  late final AuthViewModel _viewModel;

  final _errorKey = GlobalKey();
  final _providersKey = GlobalKey();
  final _submitKey = GlobalKey();
  String? _shownError;

  @override
  void initState() {
    super.initState();
    _viewModel = ServiceLocator.get<AuthViewModel>();
    _viewModel.addListener(_revealNewError);
    _takePasswordResetHandoff();
    showPendingGuestStartFailure(this);
  }

  void _revealNewError() {
    final error = _viewModel.errorMessage;
    if (error == _shownError) return;
    _shownError = error;
    if (error == null) return;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_scrollToError()),
    );
  }

  /// Brings the pressed button into view, then the start of the message, which
  /// wins where large text leaves no room for both.
  Future<void> _scrollToError() async {
    if (!mounted || _errorKey.currentContext == null) return;
    // Without the form there is no submit button to show.
    final pressed = _viewModel.errorFromProvider
        ? _providersKey.currentContext
        : _submitKey.currentContext ?? _providersKey.currentContext;
    if (pressed != null) {
      await Scrollable.ensureVisible(
        pressed,
        duration: AppMotion.standard.respectingMotion(context),
        curve: AppMotion.curve,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    }
    final message = _errorKey.currentContext;
    if (!mounted || message == null || !message.mounted) return;
    await Scrollable.ensureVisible(
      message,
      duration: AppMotion.standard.respectingMotion(context),
      curve: AppMotion.curve,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    );
  }

  /// After "Välj nytt lösenord" (BUT-2170): a saved password lands here with
  /// the address filled in and a receipt; a dead link opens "Glömt
  /// lösenord" so a new one can be sent.
  void _takePasswordResetHandoff() {
    switch (PasswordResetHandoff.pending) {
      case PasswordResetDone(:final email):
        _emailController.text = email;
      case PasswordResetRequestNewLink():
        PasswordResetHandoff.clear();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showPasswordResetDialog(context, _viewModel);
        });
      case null:
        break;
    }
  }

  @override
  void dispose() {
    _viewModel.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ChangeNotifierProvider.value(
      value: _viewModel,
      child: Scaffold(
        backgroundColor: cs.surface,
        body: Consumer<AuthViewModel>(
          builder: (context, viewModel, _) {
            return Column(
              children: [
                SafeArea(
                  bottom: false,
                  child: AuthWordmarkHeader(subtitle: context.l10n.authTagline),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    child: ButleryPageBody.centered(
                      child: Padding(
                        padding: const EdgeInsets.only(
                          top: AppDimensions.space24,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (PasswordResetHandoff.pending
                                is PasswordResetDone)
                              PasswordResetDoneNotice(
                                onClose: () =>
                                    setState(PasswordResetHandoff.clear),
                              ),
                            _buildLoginCard(viewModel),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                _buildFooter(),
              ],
            );
          },
        ),
      ),
    );
  }

  bool _providersOffered(AuthViewModel viewModel) => SignInProvider.values.any(
    viewModel.isProviderOffered,
  );

  bool _guestEntryEnabled() =>
      ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
        FeatureFlags.enableGuestEntry,
      ) ??
      false;

  // Under the form: "Ny här? Skapa konto" when signing in, "Har du redan ett
  // konto? Logga in" when creating an account, then "Prova utan konto" on its
  // own line (Malin 2026-12-07, val 52).
  Widget _buildModeSwitch(AuthViewModel viewModel) {
    final cs = Theme.of(context).colorScheme;
    final login = viewModel.isLoginMode;
    final row = Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          login ? context.l10n.authNewHere : context.l10n.authHaveAccount,
          style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurfaceVariant),
        ),
        ButleryTextButton(
          key: const ValueKey('auth.toggleMode'),
          label: login
              ? context.l10n.authCreateAccount
              : context.l10n.authLogin,
          tone: ButleryTextButtonTone.link,
          onPressed: viewModel.isLoading
              ? null
              : () {
                  // Clear mode-specific state so switching login<->signup
                  // doesn't carry a stale password or name.
                  _passwordController.clear();
                  _nameController.clear();
                  setState(() {
                    _submitAttempted = false;
                    _emailOpen = false;
                  });
                  viewModel.toggleAuthMode();
                },
        ),
      ],
    );
    return Column(
      children: [
        row,
        if (_guestEntryEnabled())
          GuestEntryButton(enabled: !viewModel.isLoading),
      ],
    );
  }

  Widget _buildLoginCard(AuthViewModel viewModel) {
    final cs = Theme.of(context).colorScheme;
    final showForm =
        viewModel.isLoginMode || _emailOpen || !_providersOffered(viewModel);
    // Google's and Apple's errors stand by their buttons, as does any error
    // while the form is folded; the form's own stand by its submit button.
    final errorAbove = !showForm || viewModel.errorFromProvider;
    final errorMessage = viewModel.errorMessage;
    final error = [
      if (errorMessage != null) ...[
        KeyedSubtree(
          key: _errorKey,
          child: Semantics(
            liveRegion: true,
            container: true,
            // The message scrolls inside its own node, so the live one names it.
            label: errorMessage,
            excludeSemantics: true,
            child: StateWidget.error(message: errorMessage),
          ),
        ),
        const SizedBox(height: AppDimensions.space16),
      ],
    ];
    return Container(
      color: cs.surface,
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space32,
        vertical: AppDimensions.space24 + AppDimensions.space4,
      ),
      child: AuthFieldTheme(
        child: AutofillGroup(
          child: Form(
            key: _formKey,
            autovalidateMode: _submitAttempted
                ? AutovalidateMode.onUserInteraction
                : AutovalidateMode.disabled,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    viewModel.isLoginMode
                        ? context.l10n.authLogin
                        : context.l10n.authCreateAccount,
                    style: AppTextStyles.headlineMedium.copyWith(
                      color: cs.onSurface,
                    ),
                  ),
                ),
                const SizedBox(
                  height: AppDimensions.space24 + AppDimensions.space4,
                ),
                if (errorAbove) ...error,
                KeyedSubtree(
                  key: _providersKey,
                  child: SocialSignInButtons(
                    viewModel: viewModel,
                    onSignedIn: _enterApp,
                  ),
                ),

                if (!showForm)
                  ButleryTextButton(
                    key: const ValueKey('auth.useEmail'),
                    label: context.l10n.authUseEmailInstead,
                    tone: ButleryTextButtonTone.link,
                    onPressed: viewModel.isLoading
                        ? null
                        : () => setState(() => _emailOpen = true),
                  ),

                if (showForm) ...[
                  // Name field (registration only)
                  if (!viewModel.isLoginMode) ...[
                    StyledInput(
                      key: const Key('name_field'),
                      label: context.l10n.authYourName,
                      hint: context.l10n.authEnterYourName,
                      controller: _nameController,
                      focusNode: _nameFocus,
                      textInputAction: TextInputAction.next,
                      enabled: !viewModel.isLoading,
                      validator: FormValidators.authName(),
                      autofillHints: const [AutofillHints.name],
                      onSubmitted: (_) {
                        FocusScope.of(context).requestFocus(_emailFocus);
                      },
                    ),
                    const SizedBox(height: AppDimensions.space16),
                  ],

                  // Email field
                  StyledInput(
                    key: const Key('email_field'),
                    label: context.l10n.authEmail,
                    hint: context.l10n.authEmailHint,
                    controller: _emailController,
                    focusNode: _emailFocus,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    enabled: !viewModel.isLoading,
                    validator: FormValidators.authEmail(),
                    autofillHints: const [AutofillHints.email],
                    onSubmitted: (_) {
                      FocusScope.of(context).requestFocus(_passwordFocus);
                    },
                  ),
                  const SizedBox(height: AppDimensions.space16),

                  // Password field
                  StyledInput(
                    key: const Key('password_field'),
                    label: context.l10n.authPassword,
                    hint: viewModel.isLoginMode
                        ? context.l10n.authEnterPassword
                        : context.l10n.authPasswordChoose,
                    controller: _passwordController,
                    focusNode: _passwordFocus,
                    obscureText: !viewModel.isPasswordVisible,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _handleSubmit(viewModel),
                    enabled: !viewModel.isLoading,
                    suffixIcon: AppIconButton(
                      icon: viewModel.isPasswordVisible
                          ? ButleryIcons.eyeOff
                          : ButleryIcons.eye,
                      iconSize: AppDimensions.iconSizeM,
                      semanticLabel: viewModel.isPasswordVisible
                          ? context.l10n.a11yHidePassword
                          : context.l10n.a11yShowPassword,
                      onPressed: viewModel.isLoading
                          ? null
                          : viewModel.togglePasswordVisibility,
                    ),
                    validator: viewModel.isLoginMode
                        ? FormValidators.authPassword()
                        : FormValidators.strongPassword(),
                    autofillHints: const [AutofillHints.password],
                  ),
                  if (!viewModel.isLoginMode)
                    PasswordRuleTick(controller: _passwordController),

                  // Forgot password (login mode only)
                  if (viewModel.isLoginMode) ...[
                    const SizedBox(height: AppDimensions.space8),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: ButleryTextButton(
                        label: context.l10n.authForgotPassword,
                        tone: ButleryTextButtonTone.link,
                        dense: true,
                        onPressed: viewModel.isLoading
                            ? null
                            : () =>
                                  _showPasswordResetDialog(context, viewModel),
                      ),
                    ),
                  ],

                  if (!viewModel.isLoginMode) ...[
                    const SizedBox(height: AppDimensions.space16),
                    // Terms acceptance (registration only)
                    TermsConsentRow(
                      accepted: _termsAccepted,
                      onChanged: viewModel.isLoading
                          ? null
                          : (value) => setState(() => _termsAccepted = value),
                    ),
                  ],

                  const SizedBox(height: AppDimensions.space24),

                  if (!errorAbove) ...error,

                  // Sign-in opens a flow (saffron); creating an account is a
                  // form (dark green, B-158 and Malin 2026-12-08).
                  Column(
                    key: _submitKey,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (viewModel.isLoginMode)
                        HeroButton(
                          key: const ValueKey('auth.submit'),
                          label: context.l10n.authLogin,
                          onPressed: () => _handleSubmit(viewModel),
                          busy: viewModel.isLoading,
                          expand: true,
                        )
                      else
                        FormButton(
                          key: const ValueKey('auth.submit'),
                          label: context.l10n.authCreateAccount,
                          onPressed: () => _handleSubmit(viewModel),
                          busy: viewModel.isLoading,
                          expand: true,
                        ),
                    ],
                  ),
                ],

                const SizedBox(height: AppDimensions.space24),
                _buildModeSwitch(viewModel),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _navigateToTerms() =>
      Navigator.pushNamed(context, Routes.termsOfService);

  void _navigateToPrivacy() =>
      Navigator.pushNamed(context, Routes.privacyPolicy);

  Widget _buildFooter() {
    final cs = Theme.of(context).colorScheme;

    return SafeArea(
      top: false,
      // The links' 48 dp boxes stand in for the vertical padding the row had.
      // The equal side padding keeps the gap on both sides of the dot the
      // same when a link's text is narrower than its 48 dp box.
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space8,
            ),
            child: ButleryLink(
              semanticLabel: context.l10n.a11yTermsOfServiceLink,
              onTap: _navigateToTerms,
              child: Text(
                context.l10n.authTermsOfService,
                style: AppTextStyles.labelMedium.copyWith(
                  color: context.modeColors.textLink,
                  decoration: TextDecoration.underline,
                  decorationColor: context.modeColors.textLink,
                ),
              ),
            ),
          ),
          // A separator, not content: a screen reader reads the two links.
          ExcludeSemantics(
            child: Text(
              '\u00B7',
              style: AppTextStyles.labelMedium.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space8,
            ),
            child: ButleryLink(
              semanticLabel: context.l10n.a11yPrivacyPolicyLink,
              onTap: _navigateToPrivacy,
              child: Text(
                context.l10n.profilePrivacyPolicy,
                style: AppTextStyles.labelMedium.copyWith(
                  color: context.modeColors.textLink,
                  decoration: TextDecoration.underline,
                  decorationColor: context.modeColors.textLink,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Set synchronously: the viewmodel's busy flag only turns on after the
  // service's first await, so a double tap or Enter plus a tap would otherwise
  // run the whole submit (and the login navigation) twice.
  bool _submitting = false;

  Future<void> _handleSubmit(AuthViewModel viewModel) async {
    if (_submitting) return;
    _submitting = true;
    try {
      await _runSubmit(viewModel);
    } finally {
      _submitting = false;
    }
  }

  Future<void> _runSubmit(AuthViewModel viewModel) async {
    viewModel.clearError();

    if (!_submitAttempted) setState(() => _submitAttempted = true);
    if (!_formKey.currentState!.validate()) {
      return;
    }

    // Terms acceptance required for registration
    if (!viewModel.isLoginMode && !_termsAccepted) {
      SnackBarUtils.showWarning(context, context.l10n.authTermsAcceptRequired);
      return;
    }

    FocusScope.of(context).unfocus();

    // Capture the mode before the async gap — toggleAuthMode could in theory
    // race, and we must branch navigation on the mode the submit ran under.
    final wasLoginMode = viewModel.isLoginMode;

    bool success;

    var signedInWithBackupCode = false;
    if (wasLoginMode) {
      success = await viewModel.signIn(
        email: _emailController.text,
        password: _passwordController.text,
      );
      // Two-step verification: the password was right and the second factor
      // is asked for (P6-U09).
      final challenge = viewModel.pendingMfaChallenge;
      if (!success && challenge != null && mounted) {
        final result = await Navigator.of(context).push<MfaChallengeResult>(
          MaterialPageRoute(
            builder: (_) => MfaChallengeView(
              challenge: challenge,
              email: _emailController.text.trim(),
              password: _passwordController.text,
            ),
          ),
        );
        success = result != null;
        signedInWithBackupCode =
            result == MfaChallengeResult.signedInWithBackupCode;
      }
    } else {
      success = await viewModel.register(
        email: _emailController.text,
        password: _passwordController.text,
        displayName: _nameController.text,
      );
    }

    // A successful REGISTER must NOT navigate manually: letting the auth-state
    // change drive AuthWrapper routes the new user through verification ->
    // onboarding.
    if (success && wasLoginMode && mounted) {
      AppLogger.debug('AuthView: LOGIN SUCCESS');
      _enterApp(signedInWithBackupCode: signedInWithBackupCode);
    }
  }

  void _enterApp({bool signedInWithBackupCode = false}) => navigateAfterSignIn(
    context,
    destination: AuthView.postLoginDestinationBuilder,
    signedInWithBackupCode: signedInWithBackupCode,
  );

  Future<void> _showPasswordResetDialog(
    BuildContext context,
    AuthViewModel viewModel,
  ) async {
    String emailValue = '';
    String? emailError;

    // Capture before async gap (showDialog)
    final l10n = context.l10n;

    final email = await showButleryDialog<String?>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => ButleryDialog(
          title: context.l10n.authResetPassword,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                context.l10n.authResetPasswordInstructions,
                style: AppTextStyles.bodyMedium,
              ),
              const SizedBox(height: AppDimensions.space32),
              StyledInput(
                key: const Key('reset_email_field'),
                label: context.l10n.authEmail,
                hint: context.l10n.authEmailHint,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                errorText: emailError,
                onChanged: (value) {
                  emailValue = value;
                  if (emailError != null) {
                    setDialogState(() => emailError = null);
                  }
                },
              ),
            ],
          ),
          actions: [
            DialogCancelButton(
              onPressed: () => Navigator.of(dialogContext).pop(null),
            ),
            // A dialog's primary is ink; the saffron hero belongs to the view
            // underneath. Sized to its label in the row.
            KeyedSubtree(
              key: const ValueKey('auth.resetSend'),
              child: ButleryDialogPrimary(
                label: context.l10n.commonSend,
                onPressed: () {
                  final trimmed = emailValue.trim();
                  // Validate inline so a malformed address is caught before we
                  // fire the reset (and surface success for a non-existent one).
                  if (ValidationUtils.validateEmail(trimmed) != null) {
                    setDialogState(() => emailError = l10n.authInvalidEmail);
                    return;
                  }
                  Navigator.of(dialogContext).pop(trimmed);
                },
              ),
            ),
          ],
        ),
      ),
    );

    if (email == null || !mounted) return;

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;

      final success = await viewModel.sendPasswordReset(email);

      if (!mounted) return;

      if (success) {
        SnackBarUtils.showSuccess(this.context, l10n.authResetEmailSent);
      } else {
        SnackBarUtils.showFailure(
          this.context,
          what: viewModel.errorMessage ?? l10n.authResetEmailFailed,
        );
      }
    });
  }
}
