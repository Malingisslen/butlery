import 'package:flutter/material.dart';
import 'package:butlery/core/router/manual_entry_route.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/keyboard/app_actions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/animation_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/firebase/firebase_auth_repository.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';

// Deferred loading infrastructure
import 'package:butlery/core/router/deferred_module_loader.dart';
import 'package:butlery/core/router/async_route_builder.dart';
import 'package:butlery/core/router/modules/extraction_deferred_module.dart';
import 'package:butlery/core/router/modules/social_deferred_module.dart';
import 'package:butlery/core/router/modules/messaging_deferred_module.dart';

// Auth view (eager - always needed)
import 'package:butlery/views/auth_view.dart';
import 'package:butlery/views/auth/set_new_password_view.dart';

// Onboarding (eager - needed before home screen for new users)
import 'package:butlery/views/onboarding/onboarding_view.dart';

// Core recipe views (eager - needed on home screen)
import 'package:butlery/views/fran_sociala_medier_view.dart';
import 'package:butlery/views/recipe_detail_view.dart';
import 'package:butlery/views/edit_recipe_view.dart';
import 'package:butlery/views/veckomeny_view.dart' as vecko;

// Shell layout (IndexedStack for tab state preservation)
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/layout_scaffolds.dart';

// Settings views
import 'package:butlery/views/more/account_area_view.dart';
import 'package:butlery/views/more/account_email_view.dart';
import 'package:butlery/views/more/account_password_view.dart';
import 'package:butlery/views/more/account_sign_in_methods_view.dart';
import 'package:butlery/views/more/app_settings_view.dart';
import 'package:butlery/views/more/help_area_view.dart';
import 'package:butlery/views/more/blocked_users_view.dart';
import 'package:butlery/views/more/privacy_area_view.dart';
import 'package:butlery/views/admin/moderator_review_view.dart';
import 'package:butlery/views/settings/allergen_preferences_view.dart';
import 'package:butlery/views/family/min_familj_view.dart';
import 'package:butlery/views/settings/notification_preferences_view.dart';
import 'package:butlery/views/settings/mfa_settings_view.dart';
import 'package:butlery/views/settings/collection_stats_view.dart';
import 'package:butlery/views/settings/cook_history_view.dart';
import 'package:butlery/views/quick_capture_view.dart';
import 'package:butlery/views/personal_tags_view.dart';

// Cooking mode
import 'package:butlery/views/cooking_mode_view.dart';
import 'package:butlery/views/ingredient_search/ingredient_search_view.dart';

// Notifications
import 'package:butlery/views/notifications/notifications_view.dart';

// Legal
import 'package:butlery/views/legal/terms_of_service_view.dart';
import 'package:butlery/views/legal/privacy_policy_view.dart';
import 'package:butlery/views/legal/community_guidelines_view.dart';

// Settings — moderation
import 'package:butlery/models/social/decision_detail_args.dart';
import 'package:butlery/views/settings/appeal_form_view.dart';
import 'package:butlery/views/settings/decision_detail_view.dart';
import 'package:butlery/views/settings/my_content_decisions_view.dart';
import 'package:butlery/views/settings/my_reports_view.dart';
import 'package:butlery/views/settings/trash_view.dart';
import 'package:butlery/views/settings/licenses_view.dart';

// Help
import 'package:butlery/views/faq_view.dart';

// The offline queue (P4-U19)
import 'package:butlery/views/sync/sync_queue_view.dart';

// Models (needed for route arguments)
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/core/router/recipe_detail_route_args.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';

/// Centralized application router managing navigation and route generation for Butlery.
/// This class implements a comprehensive routing system that handles all navigation
/// throughout the application, including authentication checks, route animations,
/// error handling, and argument passing. It provides a single point of control
/// for all navigation logic and ensures consistent behavior across the app.
/// **Key Features:**
/// - Centralized route management with named routes
/// - Authentication-protected routes with automatic redirect
/// - Custom route animations based on navigation context
/// - Type-safe argument passing with validation
/// - Comprehensive error handling with user-friendly fallbacks
/// - Programmatic navigation utilities
/// - Route resolution and preprocessing
/// **Architecture Integration:**
/// - Works with Routes constants for route definitions
/// - Integrates with FirebaseAuthRepository for authentication
/// - Supports all major app sections (recipes, social, messaging, shopping)
/// - Provides consistent UI transitions and animations
/// **Route Categories:**
/// - **Base Routes**: Authentication, home screen
/// - **Recipe Routes**: Creation, editing, import, detail views
/// - **Menu & Shopping Routes**: Weekly planning, shopping lists
/// - **Social Routes**: Friends, profiles, sharing, collaboration
/// - **Messaging Routes**: Conversations, chat interfaces
/// **Usage Examples:**
/// ```dart
/// // Navigate with arguments
/// AppRouter.navigateTo(
///   context,
///   Routes.recipeDetail,
///   arguments: recipe
/// );
/// // Navigate and replace current route
/// AppRouter.navigateAndReplace(context, Routes.auth);
/// // Back to Hem (never push Routes.home)
/// AppActions.returnToHome(Navigator.of(context, rootNavigator: true));
/// ```
/// **Error Handling:**
/// - Missing arguments result in user-friendly error screens
/// - Unknown routes show appropriate error messages
/// - Authentication failures redirect to login
/// - All errors provide navigation back to home screen
class AppRouter {
  static final FirebaseAuthRepository _authRepository =
      FirebaseAuthRepository();

  static bool _modulesInitialized = false;

  /// Initialize deferred modules for lazy loading
  /// Call this once at app startup (e.g., in main.dart)
  static void initializeDeferredModules() {
    if (_modulesInitialized) return;

    DeferredModuleLoader.register('extraction', ExtractionDeferredModule());
    DeferredModuleLoader.register('social', SocialDeferredModule());
    DeferredModuleLoader.register('messaging', MessagingDeferredModule());

    _modulesInitialized = true;
  }

  /// Main route generator that handles all app navigation
  static Route<dynamic> generateRoute(RouteSettings settings) {
    try {
      final routeName = Routes.resolveRoute(settings.name ?? '/');

      // Ensure deferred modules are initialized
      initializeDeferredModules();

      // Check authentication for protected routes
      if (Routes.requiresAuth(routeName)) {
        if (!_isUserAuthenticated()) {
          return _buildRoute(
            const AuthView(),
            settings,
            RouteAnimationType.fade,
          );
        }
      }

      // Check if route is handled by a deferred module
      final moduleName = DeferredModuleLoader.findModuleForRoute(routeName);
      if (moduleName != null) {
        return AsyncRouteBuilder.buildDeferredRoute(
          routeName: routeName,
          settings: settings,
          moduleName: moduleName,
          animationType: Routes.getAnimationType(routeName),
        );
      }

      // Eager routes (core app functionality)
      switch (routeName) {
        case Routes.home:
          return _buildRoute(
            LayoutScaffolds.mainMenu(initialIndex: LayoutScaffolds.homeTab),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.auth:
          return _buildRoute(
            const AuthView(),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.setNewPassword:
          final code = settings.arguments;
          if (code is! String) return errorRoute();
          return _buildRoute(
            SetNewPasswordView(code: code),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.onboarding:
          return _buildRoute(
            const OnboardingView(),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.addRecipe:
          // Old links: adding is a sheet now, so land on the start tab.
          return _buildRoute(
            LayoutScaffolds.mainMenu(initialIndex: LayoutScaffolds.homeTab),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.quickCapture:
          return _buildRoute(
            const QuickCaptureView(),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.manualEntry:
          return _buildRoute(
            ManualEntryRoute.page(settings.arguments),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.fromSocialMedia:
          return _buildRoute(
            FranSocialaMedierView.fromRouteArguments(settings.arguments),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.recipeDetail:
          final args = decodeRecipeDetailRouteArgs(settings.arguments);
          final recipe = args.recipe;
          if (recipe == null) {
            return errorRoute('Recipe argument missing for detail view');
          }
          return _buildRoute(
            RecipeDetailView(
              recipe: recipe,
              scrollToComments: args.scrollToComments,
              readOnly: args.readOnly,
              publicCopy: args.publicCopy,
              shareRequest: args.shareRequest,
              presentServings: args.presentServings,
              cookbookName: args.cookbookName,
              cookbookNote: args.cookbookNote,
              householdRecipe: args.householdRecipe,
              householdOwnerName: args.householdOwnerName,
            ),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.editRecipe:
          final recipe = settings.arguments as Recipe?;
          if (recipe == null) {
            return errorRoute('Recipe argument missing for edit view');
          }
          return _buildRoute(
            EditRecipeView(recipe: recipe),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.weeklyMenu:
          final menu = settings.arguments as SharedMenu?;
          if (menu != null) {
            return _buildRoute(
              vecko.VeckomenyView(sharedMenu: menu),
              settings,
              Routes.getAnimationType(routeName),
            );
          }
          return _buildRoute(
            LayoutScaffolds.mainMenu(initialIndex: LayoutScaffolds.menuTab),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.realtimeMenu:
          return _buildRoute(
            vecko.VeckomenyView(
              realtimeMenuId: liveMenuIdFrom(settings.arguments),
            ),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.shoppingList:
          return _buildRoute(
            LayoutScaffolds.mainMenu(initialIndex: LayoutScaffolds.shoppingTab),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.more:
          // PQ-17: Mer is the shell's fourth tab.
          return _buildRoute(
            LayoutScaffolds.mainMenu(initialIndex: LayoutScaffolds.moreTab),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.syncQueue:
          return _buildRoute(
            // The Mer row names where Back leads ("Tillbaka till Mer").
            SyncQueueView(backTo: _backToArgument(settings)),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.cookingMode:
          // BUT-1613: accept either a bare Recipe (every existing caller) or a
          // {recipe, presentServings} map (from a planned weekly-menu meal, so
          // cooking mode opens pre-scaled to who's home).
          final cookingArgs = settings.arguments;
          Recipe? recipe;
          int? presentServings;
          var copyInsteadOfEdit = false;
          if (cookingArgs is Recipe) {
            recipe = cookingArgs;
          } else if (cookingArgs is Map<String, dynamic>) {
            recipe = cookingArgs['recipe'] as Recipe?;
            presentServings = cookingArgs['presentServings'] as int?;
            // Q6-05 = C: from recipe detail, someone else's recipe.
            copyInsteadOfEdit =
                cookingArgs['copyInsteadOfEdit'] as bool? ?? false;
          }
          if (recipe == null) {
            return errorRoute('Recipe argument missing for cooking mode');
          }
          return _buildRoute(
            CookingModeView(
              recipe: recipe,
              presentServings: presentServings,
              copyInsteadOfEdit: copyInsteadOfEdit,
            ),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.ingredientSearch:
          return _buildRoute(
            const IngredientSearchView(),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.notifications:
          return _buildRoute(
            const NotificationsView(),
            settings,
            Routes.getAnimationType(routeName),
          );

        case Routes.settings:
          return _buildRoute(
            const AppSettingsView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.settingsAccount:
        case Routes.settingsAccountSecurity:
          return _buildRoute(
            const AccountAreaView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.settingsPrivacy:
          return _buildRoute(
            const PrivacyAreaView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.settingsBlocked:
          return _buildRoute(
            const BlockedUsersView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.settingsHelp:
        case Routes.settingsAbout:
          return _buildRoute(
            const HelpAreaView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.settingsFamily:
          return _buildRoute(
            MinFamiljView(backTo: _backToArgument(settings)),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.settingsAllergens:
          return _buildRoute(
            AllergenPreferencesView(backTo: _backToArgument(settings)),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.settingsPersonalTags:
          return _buildRoute(
            PersonalTagsView(backTo: _backToArgument(settings)),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.settingsNotifications:
          return _buildRoute(
            const NotificationPreferencesView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.settingsAccountEmail:
          return _buildRoute(
            const AccountEmailView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.settingsAccountPassword:
          return _buildRoute(
            const AccountPasswordView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.settingsAccountSignInMethods:
          return _buildRoute(
            const AccountSignInMethodsView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.settingsAccountTwoStep:
          return _buildRoute(
            const MfaSettingsView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.collectionStats:
          return _buildRoute(
            const CollectionStatsView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.cookHistory:
          return _buildRoute(
            const CookHistoryView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.moderatorReview:
          return _buildRoute(
            const ModeratorReviewView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.termsOfService:
          return _buildRoute(
            const TermsOfServiceView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.privacyPolicy:
          return _buildRoute(
            const PrivacyPolicyView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.communityGuidelines:
          return _buildRoute(
            const CommunityGuidelinesView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.myReports:
          return _buildRoute(
            const MyReportsView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.myContentDecisions:
          return _buildRoute(
            const MyContentDecisionsView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.decisionDetail:
          final detailArgs = settings.arguments;
          return _buildRoute(
            detailArgs is DecisionDetailArgs
                ? DecisionDetailView(args: detailArgs)
                : const MyReportsView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.appealForm:
          final formArgs = settings.arguments;
          return _buildRoute(
            formArgs is AppealFormArgs
                ? AppealFormView(args: formArgs)
                : const MyReportsView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.settingsTrash:
          return _buildRoute(
            const TrashView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.settingsLicenses:
          return _buildRoute(
            const LicensesView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        case Routes.faq:
          return _buildRoute(
            const FaqView(),
            settings,
            RouteAnimationType.slideFromRight,
          );

        default:
          // Deep link paths are handled by DeepLinkHandler before router —
          // gracefully fall back to home if they reach here
          const deepLinkPaths = [
            '/recipe',
            '/invite',
            '/menu',
            '/shopping',
            '/profile',
          ];
          if (deepLinkPaths.any((p) => routeName.startsWith(p))) {
            // Gate the fallback on auth: rendering the authenticated main menu
            // for a signed-out user (e.g. cold-start deep link before sign-in)
            // would leak the protected home shell. Route them to login instead.
            if (!_isUserAuthenticated()) {
              return _buildRoute(
                const AuthView(),
                settings,
                RouteAnimationType.fade,
              );
            }
            return _buildRoute(
              LayoutScaffolds.mainMenu(),
              settings,
              RouteAnimationType.fade,
            );
          }
          return errorRoute('Unknown route: ${settings.name}');
      }
    } catch (e) {
      return errorRoute('Error navigating to ${settings.name}: $e');
    }
  }

  /// Handle unknown routes
  static Route<dynamic> handleUnknownRoute(RouteSettings settings) {
    return errorRoute('Unknown route: ${settings.name}');
  }

  /// A page with several ways in names Back only when its caller passed
  /// where Back leads as the route's argument.
  static String? _backToArgument(RouteSettings settings) =>
      settings.arguments is String ? settings.arguments as String : null;

  /// Build route with appropriate animation based on route type
  static Route<dynamic> _buildRoute(
    Widget page,
    RouteSettings settings,
    RouteAnimationType animationType,
  ) {
    switch (animationType) {
      case RouteAnimationType.fade:
        return PageRouteBuilder(
          settings: settings,
          pageBuilder: (context, animation, secondaryAnimation) => page,
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            // Skip animation when reduced motion is enabled (WCAG 2.3.3)
            if (!AnimationUtils.shouldAnimate(context)) return child;
            return FadeTransition(opacity: animation, child: child);
          },
          transitionDuration: AppMotion.standard,
        );

      case RouteAnimationType.slideFromBottom:
        return PageRouteBuilder(
          settings: settings,
          pageBuilder: (context, animation, secondaryAnimation) => page,
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            if (!AnimationUtils.shouldAnimate(context)) return child;
            const begin = Offset(0.0, 1.0);
            const end = Offset.zero;
            const curve = AppMotion.curve;
            final tween = Tween(
              begin: begin,
              end: end,
            ).chain(CurveTween(curve: curve));
            final offsetAnimation = animation.drive(tween);
            return SlideTransition(position: offsetAnimation, child: child);
          },
          transitionDuration: AppMotion.standard,
        );

      case RouteAnimationType.slideFromRight:
        return PageRouteBuilder(
          settings: settings,
          pageBuilder: (context, animation, secondaryAnimation) => page,
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            if (!AnimationUtils.shouldAnimate(context)) return child;
            const begin = Offset(1.0, 0.0);
            const end = Offset.zero;
            const curve = AppMotion.curve;
            final tween = Tween(
              begin: begin,
              end: end,
            ).chain(CurveTween(curve: curve));
            final offsetAnimation = animation.drive(tween);
            return SlideTransition(position: offsetAnimation, child: child);
          },
          transitionDuration: AppMotion.standard,
        );

      case RouteAnimationType.scale:
        return PageRouteBuilder(
          settings: settings,
          pageBuilder: (context, animation, secondaryAnimation) => page,
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            if (!AnimationUtils.shouldAnimate(context)) return child;
            const begin = 0.0;
            const end = 1.0;
            const curve = AppMotion.curve;
            final tween = Tween(
              begin: begin,
              end: end,
            ).chain(CurveTween(curve: curve));
            final scaleAnimation = animation.drive(tween);
            return ScaleTransition(scale: scaleAnimation, child: child);
          },
          transitionDuration: AppMotion.standard,
        );
    }
  }

  /// Create error route with scale animation
  @visibleForTesting
  static Route<dynamic> errorRoute([String? message]) {
    if (message != null) AppLogger.warning(message);
    return PageRouteBuilder(
      pageBuilder: (context, animation, secondaryAnimation) =>
          ButleryPage.undersida(
            title: context.l10n.errorTitle,
            width: PageWidth.compact,
            body: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ButleryIcon(
                    ButleryIcons.triangleAlert,
                    size: AppDimensions.iconSizeXl,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(height: AppDimensions.space32),
                  Text(
                    context.l10n.errorPageNotFound,
                    style: AppTextStyles.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppDimensions.space16),
                  ActionButtons.primaryButton(
                    context,
                    label: context.l10n.errorBackToStart,
                    onPressed: () => AppActions.returnToHome(
                      Navigator.of(context, rootNavigator: true),
                    ),
                  ),
                ],
              ),
            ),
          ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (!AnimationUtils.shouldAnimate(context)) return child;
        const begin = 0.0;
        const end = 1.0;
        const curve = AppMotion.curve;
        final tween = Tween(
          begin: begin,
          end: end,
        ).chain(CurveTween(curve: curve));
        final scaleAnimation = animation.drive(tween);
        return ScaleTransition(scale: scaleAnimation, child: child);
      },
      transitionDuration: AppMotion.standard,
    );
  }

  @visibleForTesting
  static String? liveMenuIdFrom(Object? arguments) {
    if (arguments is! Map) return null;
    final id = arguments['menuId'];
    return id is String && id.isNotEmpty ? id : null;
  }

  /// Check if user is authenticated
  static bool _isUserAuthenticated() {
    return _authRepository.getCurrentUser() != null;
  }

  /// Navigate to a route programmatically
  static Future<dynamic> navigateTo(
    BuildContext context,
    String routeName, {
    Object? arguments,
  }) {
    return Navigator.of(context).pushNamed(routeName, arguments: arguments);
  }

  /// Navigate and replace current route
  static Future<dynamic> navigateAndReplace(
    BuildContext context,
    String routeName, {
    Object? arguments,
  }) {
    return Navigator.of(
      context,
    ).pushReplacementNamed(routeName, arguments: arguments);
  }

  /// Navigate and clear stack
  static Future<dynamic> navigateAndClearStack(
    BuildContext context,
    String routeName, {
    Object? arguments,
  }) {
    return Navigator.of(context).pushNamedAndRemoveUntil(
      routeName,
      (route) => false,
      arguments: arguments,
    );
  }

  /// Go back
  static void goBack(BuildContext context, [dynamic result]) {
    Navigator.of(context).pop(result);
  }

  /// Check if can go back
  static bool canGoBack(BuildContext context) {
    return Navigator.of(context).canPop();
  }
}
