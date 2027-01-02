/// Comprehensive connectivity validation utility providing reliable internet and Firebase connection testing.
/// This utility class implements sophisticated connectivity validation using multiple DNS servers, timeout management,
/// and specialized Firebase connectivity testing. It provides reliable connectivity detection for applications requiring
/// robust network validation with graceful degradation strategies and comprehensive error handling throughout
/// different network conditions and connectivity scenarios.
/// **Architecture Integration:**
/// - Uses [InternetAddress.lookup] for DNS-based connectivity validation with multiple server fallbacks
/// - Integrates with [ConnectivityRepository] for Firebase-specific connectivity testing and validation
/// - Coordinates with [AppLogger] for detailed connectivity debugging and performance monitoring
/// - Implements timeout-based validation preventing hanging operations in poor network conditions
/// - Provides comprehensive connectivity result categorization for appropriate application responses
/// **Connectivity Validation Features:**
/// - **Basic Internet Testing**: Simple DNS lookup validation with Google DNS for rapid connectivity detection
/// - **Robust Multi-Server Testing**: Name lookups for several independent hosts
/// - **Firebase Connectivity**: Specialized Firebase database connectivity testing through repository abstraction
/// - **Comprehensive Results**: Detailed connectivity categorization including none, limited, full, and unknown states
/// - **Timeout Management**: Configurable timeout handling preventing indefinite waiting in poor network conditions
/// - **Error Recovery**: Graceful error handling with appropriate fallback strategies and detailed logging
/// **DNS Server Strategy:**
/// - **Primary**: Google DNS (google.com) for general internet connectivity validation
/// - **Secondary**: Cloudflare (cloudflare.com) for alternative CDN-based validation
/// - **Host names only**: an IP literal resolves without a network, so it proves nothing
/// - **Timeout**: Progressive timeout strategies from 3-5 seconds for optimal performance
/// **Usage Examples:**
/// ```dart
/// // Basic internet connectivity check
/// final hasInternet = await ConnectivityCheck.hasInternetConnection();
/// // Robust multi-server connectivity validation
/// final isConnected = await ConnectivityCheck.hasRobustInternetConnection();
/// // Firebase-specific connectivity testing
/// final firebaseOnline = await ConnectivityCheck.hasFirebaseConnectivity();
/// // Comprehensive connectivity analysis
/// final result = await ConnectivityCheck.checkConnectivity();
/// switch (result) {
///   case ConnectivityResult.full:
///     // Enable all online features
///     break;
///   case ConnectivityResult.limited:
///     // Enable basic features, disable Firebase-dependent functionality
///     break;
///   case ConnectivityResult.none:
///     // Switch to offline mode
///     break;
/// }
/// ```

import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/interfaces/connectivity_repository.dart';
import 'package:butlery/core/providers/application_provider.dart';

/// Connectivity validation utility providing reliable internet and Firebase connection testing with comprehensive error handling.
/// This utility class implements multiple validation strategies for different connectivity requirements, from basic
/// internet connectivity to specialized Firebase database connectivity. It provides timeout-managed validation with
/// graceful degradation and comprehensive connectivity result categorization for optimal application behavior.
/// **Static Utility Design:**
/// All methods are static for convenient access without instantiation overhead, providing pure utility functions
/// with comprehensive error handling and timeout management for reliable connectivity validation across different
/// network conditions and device environments.
class ConnectivityCheck {
  /// The name lookup behind every probe here, replaceable in tests.
  @visibleForTesting
  static Future<List<InternetAddress>> Function(String host) lookup =
      InternetAddress.lookup;

  /// Host names only: `lookup` answers an IP literal without asking the
  /// network (BUT-2856).
  static const _probeHosts = [
    'google.com',
    'cloudflare.com',
    'firestore.googleapis.com',
  ];

  static Future<bool> _anyResolves(List<String> hosts, Duration timeout) async {
    for (final host in hosts) {
      try {
        final result = await lookup(host).timeout(timeout);
        if (result.isNotEmpty && result[0].rawAddress.isNotEmpty) return true;
      } catch (_) {
        continue;
      }
    }
    return false;
  }

  /// Performs basic internet connectivity validation using Google DNS with timeout management.
  /// This method provides rapid internet connectivity detection through a single DNS lookup to Google's
  /// reliable DNS servers. It implements a 3-second timeout for responsive validation without hanging
  /// operations in poor network conditions, making it ideal for quick connectivity checks.
  /// Returns `true` if internet connectivity is available, `false` if offline or connection fails
  /// **Validation Strategy:**
  /// - **DNS Target**: google.com for reliable, globally available DNS resolution
  /// - **Timeout**: 3 seconds for responsive validation without indefinite waiting
  /// - **Error Handling**: Comprehensive exception handling for SocketException and general errors
  /// - **Performance**: Single DNS lookup for rapid connectivity validation
  /// **Usage Examples:**
  /// ```dart
  /// // Quick connectivity check before network operations
  /// if (await ConnectivityCheck.hasInternetConnection()) {
  ///   // Proceed with network operations
  ///   await syncData();
  /// } else {
  ///   // Handle offline state
  ///   showOfflineMessage();
  /// }
  /// ```
  /// **Performance:** O(1) - Single DNS lookup with 3-second timeout
  static Future<bool> hasInternetConnection() async {
    if (kIsWeb) return true;
    return _anyResolves(const ['google.com'], const Duration(seconds: 3));
  }

  /// Whether any of the probe hosts can be looked up, 5 seconds per host.
  ///
  /// A cached answer or a captive portal can still read as online, and the
  /// web build always does.
  static Future<bool> hasRobustInternetConnection() async {
    if (kIsWeb) return true;
    return _anyResolves(_probeHosts, const Duration(seconds: 5));
  }

  static const _firebaseHosts = [
    'firestore.googleapis.com',
    'firebase.googleapis.com',
  ];

  /// Whether the database answers, with a host name lookup as failover.
  static Future<bool> hasFirebaseConnectivity() async {
    try {
      // First try the repository-based check (standard approach)
      final connectivityRepo = ServiceLocator.get<ConnectivityRepository>();
      final repoResult = await connectivityRepo
          .checkFirebaseConnection()
          .timeout(const Duration(seconds: 5));

      if (repoResult) {
        return true;
      }

      AppLogger.debug('Repository Firebase check failed, trying DNS failover');

      // If repository check fails, try DNS failover approach
      return await _testFirebaseWithDNSFailover();
    } catch (e) {
      AppLogger.debug(
        'Firebase connectivity test failed, trying DNS failover: $e',
      );

      // If repository completely fails, try DNS failover
      return await _testFirebaseWithDNSFailover();
    }
  }

  /// Whether a Firebase host name can be looked up.
  static Future<bool> _testFirebaseWithDNSFailover() async {
    if (kIsWeb) return false;
    final resolved = await _anyResolves(
      _firebaseHosts,
      const Duration(seconds: 3),
    );
    if (!resolved) AppLogger.debug('No Firebase host name resolved');
    return resolved;
  }

  /// Performs comprehensive connectivity analysis with enhanced DNS resilience and detailed result categorization.
  /// This enhanced method executes complete connectivity validation including internet connectivity with DNS failover,
  /// Firebase connectivity, and intelligent error handling. It provides detailed connectivity status
  /// information.
  /// Returns [ConnectivityResult] with detailed connectivity status categorization
  /// **Enhanced Connectivity Analysis Process:**
  /// 1. **Enhanced Internet Validation**: Tests connectivity using multiple DNS servers with extended diversity
  /// 2. **Firebase Validation with Failover**: Tests Firebase connectivity with a host name lookup as failover
  /// 3. **Intelligent Result Categorization**: Provides detailed connectivity status with degraded state support
  /// 4. **Comprehensive Error Handling**: Graceful handling of DNS failures and network issues
  /// **Result Categories:**
  /// - **ConnectivityResult.full**: Complete internet and Firebase connectivity available
  /// - **ConnectivityResult.limited**: Internet available but Firebase unreachable (may be DNS issues)
  /// - **ConnectivityResult.degraded**: Partial connectivity with DNS issues but some services reachable
  /// - **ConnectivityResult.none**: No internet connectivity detected
  /// - **ConnectivityResult.unknown**: Unable to determine connectivity due to errors
  /// **Usage Examples:**
  /// ```dart
  /// // Enhanced connectivity-based feature management with DNS resilience
  /// final connectivity = await ConnectivityCheck.checkConnectivity();
  /// switch (connectivity) {
  ///   case ConnectivityResult.full:
  ///     enableAllFeatures();
  ///     break;
  ///   case ConnectivityResult.limited:
  ///   case ConnectivityResult.degraded:
  ///     enableBasicFeatures();
  ///     enableOfflineQueue();
  ///     break;
  ///   case ConnectivityResult.none:
  ///     enableOfflineMode();
  ///     break;
  ///   case ConnectivityResult.unknown:
  ///     showConnectivityWarning();
  ///     break;
  /// }
  /// ```
  /// **Performance:** Sequential validation with DNS failover and comprehensive error handling
  static Future<ConnectivityResult> checkConnectivity() async {
    try {
      // Check enhanced internet connectivity with additional DNS servers
      final hasInternet = await hasRobustInternetConnection();
      if (!hasInternet) {
        return ConnectivityResult.none;
      }

      // Check Firebase connectivity with DNS failover
      final hasFirebase = await hasFirebaseConnectivity();
      if (!hasFirebase) {
        // If Firebase fails but internet works, it might be DNS issues - mark as limited
        AppLogger.warning(
          'Internet available but Firebase unreachable - possible DNS issues',
        );
        return ConnectivityResult.limited;
      }

      return ConnectivityResult.full;
    } catch (e) {
      AppLogger.error('Connectivity check failed: $e');
      return ConnectivityResult.unknown;
    }
  }

  /// Whether any of the probe hosts can be looked up, 3 seconds per host.
  static Future<bool> hasEnhancedDNSResolution() async {
    if (kIsWeb) return false;
    return _anyResolves(_probeHosts, const Duration(seconds: 3));
  }
}

/// Comprehensive connectivity status enumeration providing detailed connectivity categorization for optimal application behavior.
/// This enumeration defines the possible connectivity states returned by the connectivity validation system,
/// enabling applications to make informed decisions about feature availability and appropriate user experience
/// adaptations. Each state represents a distinct connectivity condition with specific characteristics and recommended responses.
/// **Connectivity State Categories:**
/// - [none] Complete absence of internet connectivity requiring offline mode activation
/// - [limited] Internet connectivity available but Firebase services unreachable
/// - [full] Complete connectivity with both internet and Firebase database access
/// - [unknown] Connectivity status cannot be determined due to validation errors
/// **Usage Examples:**
/// ```dart
/// final connectivity = await ConnectivityCheck.checkConnectivity();
/// switch (connectivity) {
///   case ConnectivityResult.full:
///     // Enable all online features including Firebase-dependent operations
///     enableRealTimeSync();
///     enableSocialFeatures();
///     break;
///   case ConnectivityResult.limited:
///     // Enable basic online features, disable Firebase operations
///     enableBasicNetworkFeatures();
///     disableRealTimeFeatures();
///     break;
///   case ConnectivityResult.none:
///     // Switch to complete offline mode
///     enableOfflineMode();
///     disableAllNetworkFeatures();
///     break;
///   case ConnectivityResult.unknown:
///     // Handle uncertain connectivity with conservative approach
///     showConnectivityWarning();
///     enableLimitedMode();
///     break;
/// }
/// ```
enum ConnectivityResult {
  /// Complete absence of internet connectivity requiring offline mode activation.
  /// This state indicates that no internet connection could be established through any of the tested
  /// DNS servers, requiring the application to switch to complete offline mode with local-only
  /// functionality and queued operations for later synchronization.
  none,

  /// Internet connectivity available but Firebase services unreachable.
  /// This state indicates that basic internet connectivity exists but Firebase database services
  /// are not accessible, enabling basic online features while disabling Firebase-dependent
  /// functionality such as real-time synchronization and social features.
  limited,

  /// Partial connectivity with DNS resolution issues but some services reachable.
  degraded,

  /// Complete connectivity with both internet and Firebase database access.
  /// This state indicates optimal connectivity conditions with both internet and Firebase services
  /// available, enabling all application features including real-time synchronization, social
  /// interactions, and collaborative functionality.
  full,

  /// Connectivity status cannot be determined due to validation errors.
  /// This state indicates that connectivity validation encountered errors preventing accurate
  /// status determination, requiring conservative feature management and appropriate user
  /// communication about uncertain connectivity conditions.
  unknown,
}
