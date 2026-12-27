/// Content services initialization stage.
/// Handles initialization of content-related services including recipe
/// management, menu planning, import functionality, and search services.
library;

import 'package:butlery/core/bootstrap/retagging_start.dart';
import 'package:butlery/core/bootstrap/stages/bootstrap_stage.dart';
import 'package:butlery/core/di/modules/core_module.dart';
import 'package:butlery/core/di/modules/content_module.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/parsing/ingredient_registry_service.dart';

/// Content stage for recipe and menu service initialization.
/// This stage ensures that all content-related services are properly
/// initialized and ready for use. It handles:
/// - Recipe management services
/// - Menu planning and organization
/// - Import functionality (text, photo, URL, archive)
/// - Search and discovery services
/// - Storage and file management
/// - Offline content synchronization
/// - Automatic retagging of failed recipes
class ContentStage implements BootstrapStage {
  /// BUT-431 cold-start: when true, [execute] skips the Firestore ingredient
  /// enrich so it can run after the first frame. The registry already falls
  /// back to static [KnownIngredients] until enrichment lands, so deferring
  /// only delays enrichment — it never throws. Defaults to false so the admin
  /// entry point keeps the original eager behavior.
  static bool deferIngredientEnrich = false;

  @override
  String get name => 'Content';

  @override
  List<Type> get requiredModules => [CoreModule, ContentModule];

  @override
  Duration get timeout => const Duration(seconds: 45);

  @override
  int get priority => 20; // After Core stage

  @override
  bool get isOptional => false; // Critical for app functionality

  @override
  Future<void> execute() async {
    try {
      // Content module initialization is handled by the DI container
      // UnifiedRecipeService.initialize() is called during ContentModule.initialize()
      // No duplicate initialization needed here - the early return guard would prevent it anyway

      // Enrich ingredient registry from Firestore (Firebase = source of truth).
      // BUT-431: when deferral is on, main() runs this after the first frame
      // via [enrichIngredientRegistry]; the registry falls back to static
      // KnownIngredients until then, so parsing still works in the meantime.
      if (!deferIngredientEnrich) {
        await enrichIngredientRegistry();
      }

      // CRIT-5 FIX: automatic retry of failed tagging
      startRetagging();
    } catch (e) {
      throw BootstrapException(
        name,
        'execution',
        'Content services initialization failed',
        e,
      );
    }
  }

  /// Loads Firestore ingredients into the registry so CRF and normalizer
  /// can use Firebase as the source of truth for ingredient recognition.
  /// Static + public so the deferred post-frame path (BUT-431) can invoke the
  /// exact same work. Idempotent: [IngredientRegistryService.enrichFromFirestore]
  /// guards on its internal enriched flag.
  static Future<void> enrichIngredientRegistry() async {
    try {
      final registry = ServiceLocator.tryGet<IngredientRegistryService>();
      if (registry != null) {
        await registry.enrichFromFirestore();
      }
    } catch (e) {
      // Non-critical: falls back to static KnownIngredients
      AppLogger.warning('Failed to enrich ingredient registry: $e');
    }
  }

  @override
  Future<bool> validate() async {
    try {
      // Validation is primarily handled by the DI container's health checks
      // This stage confirms content services are ready

      return true;
    } catch (e) {
      return false;
    }
  }
}
