/// Comprehensive authentication ViewModel providing advanced user authentication and state management for Flutter applications.
/// This module implements sophisticated authentication management following Single Responsibility Principle,
/// handling all aspects of user authentication including credential validation, authentication flow coordination,
/// reactive state management, and comprehensive error handling. It provides complete authentication infrastructure while
/// maintaining clean separation from UI rendering, data persistence, and business logic implementation.
/// **Single Responsibility Focus:**
/// This module exclusively handles authentication presentation layer concerns:
/// - **Authentication Excellence**: Complete login/register flow management with comprehensive credential validation
/// - **Reactive State Management**: Advanced state coordination with automatic UI synchronization and loading states
/// - **Form Validation Intelligence**: Sophisticated input validation with Swedish localization and user feedback
/// - **Mode Management**: Dynamic authentication mode switching with clean state transitions
/// - **Service Integration**: Seamless coordination with AuthService while maintaining presentation layer separation
/// **What This Module Does NOT Handle:**
/// - Actual authentication implementation (handled by AuthService and Firebase Auth)
/// - User data persistence and profile management (handled by UserService and Firestore)
/// - UI rendering and widget creation (handled by AuthView and authentication UI components)
/// - Navigation and routing logic (handled by navigation services and app routing)
/// **Authentication ViewModel Features:**
/// - **Dual Mode Authentication**: Seamless switching between login and registration flows with state preservation
/// - **Advanced Input Validation**: Comprehensive email, password, and display name validation with Swedish error messages
/// - **Reactive Loading States**: Automatic loading indicator management with service state synchronization
/// - **Password Visibility Control**: Enhanced user experience with password visibility toggling
/// - **Error State Management**: Comprehensive error handling with validation feedback and service error integration
/// **Usage Examples:**
/// ```dart
/// // Basic authentication flow
/// final authViewModel = AuthViewModel();
/// // Sign in with comprehensive validation
/// final success = await authViewModel.signIn(
///   email: 'erik.svensson@example.com',
///   password: '<password>',
/// );
/// // Registration with complete validation
/// if (authViewModel.isLoginMode == false) {
///   final registered = await authViewModel.register(
///     email: 'anna.andersson@example.com',
///     password: '<password>',
///     displayName: 'Anna Andersson',
///   );
/// }
/// // Mode switching with state management
/// authViewModel.toggleAuthMode(); // Switch between login/register
/// // Password reset functionality
/// final resetSent = await authViewModel.sendPasswordReset(
///   'erik.svensson@example.com',
/// );
/// // Reactive state monitoring
/// if (authViewModel.isLoading) {
///   // Show loading spinner
/// } else if (authViewModel.errorMessage != null) {
///   // Display error message
/// }
/// ```

// lib/viewmodels/auth_viewmodel.dart

import 'package:flutter/foundation.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/auth/sign_out_guard.dart';
import 'package:butlery/models/auth/mfa_types.dart';
import 'package:butlery/models/auth/provider_sign_in_types.dart';
import 'package:butlery/core/validators/password_rule.dart';
import 'package:butlery/core/utils/validation_utils.dart';
import 'package:butlery/core/mixins/state_notifier_mixin.dart';
import 'package:butlery/core/mixins/async_operation_mixin.dart';
import 'package:butlery/core/l10n/app_locale.dart';

/// Comprehensive authentication ViewModel providing advanced user authentication and state management for Flutter applications.
/// Serves as the presentation layer coordinator for all authentication flows, providing reactive state management,
/// comprehensive input validation, and seamless integration with AuthService while maintaining clean MVVM architecture
/// separation between authentication business logic and UI presentation concerns.
class AuthViewModel extends ChangeNotifier
    with StateNotifierMixin, AsyncOperationMixin {
  final AuthService _authService;
  final SignOutGuard _signOutGuard;

  /// Authentication mode state controlling login/register UI flow presentation.
  /// true = login mode, false = register mode
  bool _isLoginMode = true;

  /// Password visibility state for enhanced user experience and credential entry.
  bool _isPasswordVisible = false;

  /// Local validation error message for form validation feedback
  String? _validationError;

  bool _errorFromProvider = false;

  /// Whether the latest attempt went to Google or Apple, so the view can put
  /// its error by the buttons that were pressed.
  bool get errorFromProvider => _errorFromProvider;

  /// Loading state inherited from AuthService indicating active authentication operations.
  /// Delegates to AuthService loading state since the service manages the actual
  /// authentication operations. AsyncOperationMixin's loading state is not used
  /// for AuthViewModel to maintain consistency with service state.
  @override
  bool get isLoading => _authService.isLoading;

  /// Error message combining validation, mixin, and service errors for comprehensive user feedback.
  /// Provides localized error messages from authentication operations, validation failures,
  /// and service errors for direct display to users in authentication UI components.
  /// Priority: validation errors > mixin errors > service errors.
  String? get errorMessage =>
      _validationError ?? error ?? _authService.errorMessage;

  /// Authentication state indicating current user authentication status from AuthService.
  /// Reflects real-time authentication state for UI conditional rendering and
  /// navigation flow control based on user authentication status.
  bool get isAuthenticated => _authService.isAuthenticated;

  /// Current authentication mode for UI flow control and form field management.
  /// Controls whether authentication UI displays login or registration form
  /// with appropriate fields and validation for the selected authentication mode.
  bool get isLoginMode => _isLoginMode;

  /// Password field visibility state for improved user experience during credential entry.
  /// Controls password field visibility toggle allowing users to verify password
  /// input while maintaining security best practices for credential handling.
  bool get isPasswordVisible => _isPasswordVisible;

  /// The second-factor challenge a sign-in is waiting for, or null. A
  /// sign-in that returns false with this set is not a failure: the view
  /// shows the challenge.
  MfaResolverInfo? get pendingMfaChallenge => _authService.pendingMfaChallenge;

  /// Whether "Fortsätt med [provider]" is shown on this platform (BUT-916).
  bool isProviderOffered(SignInProvider provider) =>
      _authService.isProviderOffered(provider);

  /// The password account a provider sign-in found, for "Koppla ihop".
  PendingProviderLink? get pendingProviderLink =>
      _authService.pendingProviderLink;

  /// "Fortsätt med Google / Apple". One sheet at a time, like [signIn].
  Future<ProviderSignInOutcome> signInWithProvider(SignInProvider provider) {
    final running = _providerInFlight;
    if (running != null) return running;
    // An older error must not move over to these buttons while this runs.
    clearError();
    _errorFromProvider = true;
    final future = _authService.signInWithProvider(provider).whenComplete(() {
      _providerInFlight = null;
    });
    _providerInFlight = future;
    return future;
  }

  Future<ProviderSignInOutcome>? _providerInFlight;

  /// Initializes authentication ViewModel with reactive AuthService integration and state synchronization.
  /// Establishes comprehensive listener connection to AuthService ensuring automatic state synchronization
  /// for authentication status, loading indicators, and error messages to maintain reactive UI updates
  /// and consistent user experience across all authentication operations.
  /// [authService] The authentication service for handling auth operations
  AuthViewModel({
    required AuthService authService,
    SignOutGuard? signOutGuard,
  }) : _authService = authService,
       _signOutGuard =
           signOutGuard ??
           SignOutGuard(
             authService: authService,
             source: const OfflinePendingChangesSource(
               offlineService: ServiceLocator.tryGet<OfflineService>,
             ),
           ) {
    // Clear any existing errors on initialization
    _validationError = null;
    _authService.clearError();
    // Listen for changes from AuthService to maintain reactive state
    _authService.addListener(_onAuthServiceChanged);
  }

  /// Toggles authentication mode between login and registration with comprehensive state management.
  /// Switches UI context between login and registration flows while clearing existing error messages
  /// to provide clean user experience and proper state transitions during authentication mode changes.
  /// Essential for dual-mode authentication UI with seamless mode switching.
  void toggleAuthMode() {
    _isLoginMode = !_isLoginMode;
    // Clear any validation or service errors when switching modes
    clearError();
    notifyListeners();
  }

  /// Toggles password field visibility for enhanced user experience during credential entry.
  /// Provides password visibility control allowing users to verify credential input
  /// while maintaining security best practices and improving authentication usability.
  void togglePasswordVisibility() {
    _isPasswordVisible = !_isPasswordVisible;
    notifyListeners();
  }

  /// Authenticates user with comprehensive credential validation and service coordination.
  /// [email] User's email address for authentication
  /// [password] User's password for authentication
  /// Returns true if authentication succeeds, false if validation fails or authentication errors occur.
  /// Performs comprehensive input validation before delegating to AuthService for actual authentication,
  /// ensuring data integrity and providing immediate feedback for validation errors with Swedish localization.
  /// **Validation Features:**
  /// - Email format validation with Unicode support for international characters
  /// - Automatic error message management with user-friendly feedback
  /// **Usage Example:**
  /// ```dart
  /// final success = await authViewModel.signIn(
  ///   email: 'erik.svensson@example.com',
  ///   password: '<password>',
  /// );
  /// if (success) {
  ///   // Navigate to main app
  /// } else {
  ///   // Display error from authViewModel.errorMessage
  /// }
  /// ```
  Future<bool> signIn({required String email, required String password}) =>
      _singleFlight(
        'signIn',
        () => _signIn(email: email, password: password),
      );

  Future<bool> _signIn({
    required String email,
    required String password,
  }) async {
    _errorFromProvider = false;
    // Validate input before processing
    if (!_validateEmail(email)) {
      return false;
    }

    if (!_validatePassword(password, isNewPassword: false)) {
      return false;
    }

    // Delegate to AuthService for authentication
    // Note: Loading and error state managed by AuthService, not AsyncOperationMixin
    return await _authService.signInWithEmail(
      email: email.trim(),
      password: password,
    );
  }

  /// Registers new user account with comprehensive validation and profile creation coordination.
  /// [email] User's email address for account creation
  /// [password] Secure password meeting minimum requirements
  /// [displayName] User's display name for profile creation
  /// Returns true if registration succeeds, false if validation fails or registration errors occur.
  /// Performs comprehensive validation on all input fields before creating account through AuthService,
  /// ensuring complete data integrity and optimal user experience during account registration.
  /// **Validation Coverage:**
  /// - Email format validation with international character support
  /// - Password strength validation with security requirements
  /// - Display name validation with minimum length requirements
  /// - Automatic error feedback with Swedish localized messages
  /// **Usage Example:**
  /// ```dart
  /// final registered = await authViewModel.register(
  ///   email: 'anna.andersson@example.com',
  ///   password: '<password>',
  ///   displayName: 'Anna Andersson',
  /// );
  /// if (registered) {
  ///   // Navigate to welcome screen
  /// } else {
  ///   // Handle registration error
  /// }
  /// ```
  Future<bool> register({
    required String email,
    required String password,
    required String displayName,
  }) => _singleFlight(
    'register',
    () => _register(email: email, password: password, displayName: displayName),
  );

  /// A second tap or Enter while a request is in flight joins it instead of
  /// sending another: the busy state only shows after the service's first
  /// await, so the button is still live for a double tap before it.
  final Map<String, Future<bool>> _inFlight = {};

  Future<bool> _singleFlight(String key, Future<bool> Function() run) {
    final running = _inFlight[key];
    if (running != null) return running;
    final future = run().whenComplete(() {
      // Block body: returning remove()'s Future would make whenComplete await
      // itself.
      _inFlight.remove(key);
    });
    _inFlight[key] = future;
    return future;
  }

  Future<bool> _register({
    required String email,
    required String password,
    required String displayName,
  }) async {
    _errorFromProvider = false;
    // Validate all input fields before processing
    if (!_validateEmail(email)) {
      return false;
    }

    if (!_validatePassword(password, isNewPassword: true)) {
      return false;
    }

    if (!_validateDisplayName(displayName)) {
      return false;
    }

    // Delegate to AuthService for account creation
    // Note: Loading and error state managed by AuthService, not AsyncOperationMixin
    return await _authService.registerWithEmail(
      email: email.trim(),
      password: password,
      displayName: displayName.trim(),
    );
  }

  /// Performs comprehensive user sign out with complete session cleanup and state management.
  /// Coordinates with AuthService to perform secure user logout including session termination,
  /// token cleanup, and authentication state reset for complete user session management.
  /// Essential for secure authentication flows and proper user session lifecycle management.
  ///
  /// A user-initiated sign-out, so the queue guard runs first
  /// (Q-P6-E16). Returns the unsaved changes that
  /// blocked it; [PendingChanges.none] means the user was signed out. A
  /// blocked caller shows the confirmation (#utloggningko) and calls
  /// [discardPendingAndSignOut] only if the user chose to throw them away.
  Future<PendingChanges> signOut() async {
    final pending = await _signOutGuard.pendingForCurrentUser();
    if (!pending.isEmpty) return pending;
    await _authService.signOut();
    return PendingChanges.none;
  }

  /// "Logga ut och släng ändringarna": empties this user's queue, then signs
  /// out. Only ever after the user chose it.
  Future<void> discardPendingAndSignOut() async {
    await _signOutGuard.discardForCurrentUser();
    await _authService.signOut();
  }

  /// Sends password reset email with comprehensive validation and service coordination.
  /// [email] User's email address for password reset delivery
  /// Returns true if password reset email is sent successfully, false if validation fails.
  /// Performs email validation before delegating to AuthService for password reset email delivery,
  /// ensuring valid email addresses and providing proper user feedback for password recovery flows.
  /// **Usage Example:**
  /// ```dart
  /// final resetSent = await authViewModel.sendPasswordReset(
  ///   'erik.svensson@example.com',
  /// );
  /// if (resetSent) {
  ///   // Show success message
  /// } else {
  ///   // Display validation error
  /// }
  /// ```
  Future<bool> sendPasswordReset(String email) async {
    _errorFromProvider = false;
    if (!_validateEmail(email)) {
      return false;
    }

    // Delegate to AuthService for password reset
    // Note: Loading and error state managed by AuthService, not AsyncOperationMixin
    return await _authService.sendPasswordResetEmail(email.trim());
  }

  /// Validates the trimmed email and sets the error message on failure.
  /// [email] Email address to validate
  /// Returns true if the email passes, false otherwise.
  /// Only the shape is checked; Firebase Auth makes the final call.
  bool _validateEmail(String email) {
    final error = ValidationUtils.validateEmail(email.trim());
    if (error != null) {
      _setError(error);
      return false;
    }

    return true;
  }

  /// Validates password strength with security requirements and Swedish localized feedback.
  /// [password] Password to validate
  /// Returns true if password meets security requirements, false otherwise with error feedback.
  bool _validatePassword(String password, {required bool isNewPassword}) {
    final l = AppLocale.current;
    if (password.isEmpty) {
      _setError(l.errorPasswordCannotBeEmpty);
      return false;
    }

    // Signing in checks nothing but presence: an older, shorter password
    // must still work, and Firebase makes the call.
    if (isNewPassword && !PasswordRule.accepts(password)) {
      _setError(l.validationPasswordRule);
      return false;
    }

    return true;
  }

  /// Validates display name format with user experience requirements and Swedish localization.
  /// [displayName] Display name to validate
  /// Returns true if display name meets requirements, false otherwise with user feedback.
  /// Ensures minimum display name length for proper user identification and profile creation
  /// with immediate validation feedback for optimal user registration experience.
  bool _validateDisplayName(String displayName) {
    final l = AppLocale.current;
    if (displayName.isEmpty) {
      _setError(l.errorDisplayNameCannotBeEmpty);
      return false;
    }

    if (displayName.length < 2) {
      _setError(l.errorDisplayNameMinLength);
      return false;
    }

    return true;
  }

  /// Manages local validation error state with automatic UI notification and consistency patterns.
  /// [message] Error message for user display and validation feedback
  /// Handles validation error state management locally in the ViewModel layer,
  /// keeping validation errors separate from service-level authentication errors.
  void _setError(String message) {
    // Keep validation errors local to the ViewModel
    _validationError = message;
    notifyListeners();
  }

  /// Handles reactive state synchronization from AuthService state changes with automatic UI updates.
  /// Provides seamless state synchronization between AuthService and ViewModel ensuring
  /// all authentication state changes are immediately reflected in UI components
  /// for consistent user experience and real-time authentication status updates.
  void _onAuthServiceChanged() {
    notifyListeners();
  }

  /// Clears existing error messages with service coordination and clean state management.
  /// Provides comprehensive error state cleanup by clearing validation errors,
  /// mixin errors, and service-level authentication errors for consistent state management
  /// across the entire authentication system and clean user experience during flow transitions.
  @override
  void clearError() {
    if (isDisposed) return;

    _validationError = null;
    _errorFromProvider = false;
    super.clearError(); // Clear mixin error from StateNotifierMixin
    _authService.clearError();
    notifyListeners();
  }

  /// Performs comprehensive ViewModel disposal with listener cleanup and memory management.
  /// Removes AuthService listener connections and performs complete resource cleanup
  /// to prevent memory leaks and ensure proper ViewModel lifecycle management
  /// in dynamic authentication UI scenarios with ViewModel creation and disposal.
  @override
  void dispose() {
    // Remove AuthService listener when ViewModel is disposed
    _authService.removeListener(_onAuthServiceChanged);
    super.dispose();
  }
}
