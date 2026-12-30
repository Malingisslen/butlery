/**
 * Site Config Seeding - Admin function to populate site_configs collection
 *
 * This function seeds CSS selectors and metadata for Swedish recipe sites.
 * Site configs enable the SiteConfigTier to extract recipes without
 * requiring app releases for new site support.
 *
 * Usage:
 * - Firebase Console: Call the function manually
 * - CLI: firebase functions:call seedSiteConfigs
 */

import { onCall, HttpsError, CallableRequest } from "firebase-functions/v2/https";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { logger } from "firebase-functions/logger";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { DecodedIdToken } from "firebase-admin/auth";
import { requireAdmin } from "../shared/require-admin";

// Note: db is accessed lazily to ensure initializeApp() has been called
const getDb = () => getFirestore();

/**
 * List of admin user IDs allowed to seed configs.
 * M16: Must use custom claims for production security.
 */
const ADMIN_UIDS: string[] = [
  // Add your admin UIDs here as a fallback, but prefer custom claims
  // "your-admin-uid-here",
];

/**
 * M16: Check if user is an admin using custom claims.
 * Falls back to UID list only if custom claims aren't set up yet.
 *
 * SECURITY: In production, set admin=true custom claim on admin users:
 *   getAuth().setCustomUserClaims(uid, { admin: true })
 */
function isAdmin(uid: string, token?: DecodedIdToken): boolean {
  // M16: Primary check - custom claims (preferred)
  if (token?.admin === true) {
    return true;
  }

  // M16: Secondary check - role claim
  if (token?.role === "admin") {
    return true;
  }

  // M16: Fallback to UID list (only if list is not empty)
  // SECURITY: Empty list does NOT grant access (was a bug)
  if (ADMIN_UIDS.length > 0 && ADMIN_UIDS.includes(uid)) {
    logger.warn(
      `M16: Admin access via UID list for ${uid}. ` +
      `Consider migrating to custom claims for production.`
    );
    return true;
  }

  return false;
}

/**
 * Site configuration interface matching Dart SiteConfig model
 */
interface SiteConfigData {
  domain: string;
  titleSelector?: string;
  titleSelectorFallback?: string;
  ingredientsSelector?: string;
  ingredientsSelectorFallback?: string;
  instructionsSelector?: string;
  instructionsSelectorFallback?: string;
  portionsSelector?: string;
  timeSelector?: string;
  imageSelector?: string;
  descriptionSelector?: string;
  isSupported: boolean;
  qualityScore: number;
  successCount: number;
  failureCount: number;
  lastUpdated: FirebaseFirestore.FieldValue;
}

/**
 * Swedish recipe site configurations.
 *
 * These selectors are based on analysis of each site's HTML structure.
 * They should be validated and updated as sites change their markup.
 */
const SITE_CONFIGS: SiteConfigData[] = [
  // ICA - Sweden's largest grocery chain (redesigns frequently)
  {
    domain: "ica.se",
    titleSelector: "h1.recipe-header__title",
    titleSelectorFallback: "h1[class*='recipe']",
    ingredientsSelector: ".ingredients-list-group__card li",
    ingredientsSelectorFallback: "[class*='ingredient'] li",
    instructionsSelector: ".cooking-steps-main__step",
    instructionsSelectorFallback: "[class*='cooking-step'], [class*='instruction'] li",
    portionsSelector: ".recipe-header__servings",
    timeSelector: ".recipe-header__time",
    imageSelector: ".recipe-header__image img",
    descriptionSelector: ".recipe-header__preamble",
    isSupported: true,
    qualityScore: 0.9,
    successCount: 0,
    failureCount: 0,
    lastUpdated: FieldValue.serverTimestamp(),
  },

  // Arla - Major Swedish dairy company
  {
    domain: "arla.se",
    titleSelector: "h1.recipe-title",
    ingredientsSelector: ".ingredient-list li",
    instructionsSelector: ".method-step",
    portionsSelector: ".servings-selector",
    timeSelector: ".recipe-time",
    imageSelector: ".recipe-hero-image img",
    isSupported: true,
    qualityScore: 0.85,
    successCount: 0,
    failureCount: 0,
    lastUpdated: FieldValue.serverTimestamp(),
  },

  // Köket - Popular Swedish recipe site (redesigns frequently)
  {
    domain: "koket.se",
    titleSelector: "h1.recipe-title",
    titleSelectorFallback: "h1[class*='recipe']",
    ingredientsSelector: ".ingredients-list li",
    ingredientsSelectorFallback: "[class*='ingredient'] li",
    instructionsSelector: ".instructions-step",
    instructionsSelectorFallback: "[class*='instruction'] li, [class*='method'] li",
    portionsSelector: ".portions-value",
    timeSelector: ".cooking-time",
    imageSelector: ".recipe-image img",
    isSupported: true,
    qualityScore: 0.85,
    successCount: 0,
    failureCount: 0,
    lastUpdated: FieldValue.serverTimestamp(),
  },

  // Recept.se - Swedish recipe aggregator
  {
    domain: "recept.se",
    titleSelector: "h1.recipe-name",
    ingredientsSelector: ".ingredient-item",
    instructionsSelector: ".instruction-step",
    portionsSelector: ".servings",
    timeSelector: ".time-total",
    imageSelector: ".recipe-photo img",
    isSupported: true,
    qualityScore: 0.8,
    successCount: 0,
    failureCount: 0,
    lastUpdated: FieldValue.serverTimestamp(),
  },

  // Coop - Swedish grocery cooperative
  {
    domain: "coop.se",
    titleSelector: "h1.recipe-title",
    ingredientsSelector: ".recipe-ingredients li",
    instructionsSelector: ".recipe-instructions li",
    portionsSelector: ".recipe-servings",
    timeSelector: ".recipe-time",
    imageSelector: ".recipe-image img",
    isSupported: true,
    qualityScore: 0.8,
    successCount: 0,
    failureCount: 0,
    lastUpdated: FieldValue.serverTimestamp(),
  },

  // Tasteline - Swedish recipe community
  {
    domain: "tasteline.com",
    titleSelector: "h1.recipe-title",
    ingredientsSelector: ".ingredients-list li",
    instructionsSelector: ".instructions-list li",
    portionsSelector: ".portions",
    timeSelector: ".cooking-time",
    isSupported: true,
    qualityScore: 0.75,
    successCount: 0,
    failureCount: 0,
    lastUpdated: FieldValue.serverTimestamp(),
  },

  // Mathem - Swedish online grocery
  {
    domain: "mathem.se",
    titleSelector: "h1.recipe-name",
    ingredientsSelector: ".ingredient-row",
    instructionsSelector: ".instruction-step",
    portionsSelector: ".servings-count",
    isSupported: true,
    qualityScore: 0.75,
    successCount: 0,
    failureCount: 0,
    lastUpdated: FieldValue.serverTimestamp(),
  },

  // Allt om Mat - Swedish food magazine
  {
    domain: "alltommat.se",
    titleSelector: "h1.article-title",
    titleSelectorFallback: "h1",
    ingredientsSelector: ".recipe-ingredients li",
    ingredientsSelectorFallback: "[class*='ingredient'] li",
    instructionsSelector: ".recipe-method li",
    instructionsSelectorFallback: "[class*='method'] li, [class*='instruction'] li",
    portionsSelector: ".recipe-servings",
    timeSelector: ".recipe-time",
    isSupported: true,
    qualityScore: 0.8,
    successCount: 0,
    failureCount: 0,
    lastUpdated: FieldValue.serverTimestamp(),
  },

  // Receptfavoriter - Swedish recipe aggregator (no schema.org)
  // HTML uses standard h1 + ul/li for ingredients + ol/li for instructions
  {
    domain: "receptfavoriter.se",
    titleSelector: "h1",
    ingredientsSelector: "ul li",
    instructionsSelector: "ol li",
    portionsSelector: "p",
    timeSelector: "ul li",
    imageSelector: ".teaser img, img[src*='recept']",
    isSupported: true,
    qualityScore: 0.75,
    successCount: 0,
    failureCount: 0,
    lastUpdated: FieldValue.serverTimestamp(),
  },

  // Landleys Kök - Swedish food blog (no schema.org, uses FoodiePress plugin)
  {
    domain: "landleyskok.se",
    titleSelector: "h2",
    titleSelectorFallback: "h1",
    ingredientsSelector: ".foodiepress-wrapper p",
    ingredientsSelectorFallback: "[class*='recipe'] p",
    instructionsSelector: ".howto li",
    instructionsSelectorFallback: "[class*='instruction'] li",
    imageSelector: "img.lazyload, .wp-block-image img",
    isSupported: true,
    qualityScore: 0.7,
    successCount: 0,
    failureCount: 0,
    lastUpdated: FieldValue.serverTimestamp(),
  },
];

/**
 * Admin callable to populate site_configs collection.
 * Uses merge: true to preserve existing successCount/failureCount.
 */
export const seedSiteConfigs = onCall(
  { cors: WEB_CALLABLE_ORIGINS },
  async (request: CallableRequest) => {
    // Require authentication
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Must be logged in to seed site configs"
      );
    }

    // Check admin permission (M16: pass token for custom claims check)
    if (!isAdmin(request.auth.uid, request.auth.token as DecodedIdToken)) {
      throw new HttpsError(
        "permission-denied",
        "Only admins can seed site configs"
      );
    }

    logger.info("Seeding site configs", {
      userId: request.auth.uid,
      configCount: SITE_CONFIGS.length,
    });

    try {
      const batch = getDb().batch();

      for (const config of SITE_CONFIGS) {
        const docRef = getDb().collection("site_configs").doc(config.domain);
        // Use merge to preserve existing statistics
        batch.set(docRef, config, { merge: true });
      }

      await batch.commit();

      logger.info("Site configs seeded successfully", {
        count: SITE_CONFIGS.length,
      });

      return {
        success: true,
        count: SITE_CONFIGS.length,
        domains: SITE_CONFIGS.map((c) => c.domain),
      };
    } catch (error) {
      logger.error("Failed to seed site configs", { error });
      throw new HttpsError(
        "internal",
        "Failed to seed site configs"
      );
    }
  }
);

/**
 * getSiteConfigStats - Admin callable to get site config statistics
 *
 * Returns success/failure rates for each configured site.
 */
export const getSiteConfigStats = onCall(
  { cors: WEB_CALLABLE_ORIGINS },
  async (request: CallableRequest) => {
    requireAdmin(request);

    try {
      const snapshot = await getDb().collection("site_configs").get();

      const stats = snapshot.docs.map((doc) => {
        const data = doc.data();
        const successCount = data.successCount || 0;
        const failureCount = data.failureCount || 0;
        const total = successCount + failureCount;
        const successRate = total > 0 ? successCount / total : 0;

        return {
          domain: doc.id,
          isSupported: data.isSupported,
          qualityScore: data.qualityScore,
          successCount,
          failureCount,
          successRate: Math.round(successRate * 100),
          lastUpdated: data.lastUpdated,
        };
      });

      // Sort by success rate descending
      stats.sort((a, b) => b.successRate - a.successRate);

      return { success: true, stats };
    } catch (error) {
      logger.error("Failed to get site config stats", { error });
      throw new HttpsError(
        "internal",
        "Failed to get site config stats"
      );
    }
  }
);
