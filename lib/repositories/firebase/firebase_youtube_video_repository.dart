import 'package:cloud_functions/cloud_functions.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/youtube_video_repository.dart';
import 'package:butlery/repositories/mixins/permission_validation_mixin.dart';

/// Asks the callable `fetchYoutubeVideo`, which holds the API key.
///
/// Not a [BaseFirebaseRepository]: nothing is stored, so there is no document
/// to serialise.
class FirebaseYouTubeVideoRepository
    with PermissionValidationMixin
    implements YouTubeVideoRepository {
  FirebaseYouTubeVideoRepository({
    required AuthRepository authRepository,
    FirebaseFunctions? functions,
  }) : _authRepository = authRepository,
       _injectedFunctions = functions;

  // The server gives up on YouTube after its own, shorter limit.
  static const _timeout = Duration(seconds: 30);

  final AuthRepository _authRepository;
  final FirebaseFunctions? _injectedFunctions;

  late final FirebaseFunctions _functions =
      _injectedFunctions ??
      FirebaseFunctions.instanceFor(region: 'europe-west1');

  @override
  Future<YouTubeVideoText> fetchVideoText(
    String videoId, {
    String? guestImportId,
  }) async {
    _requireSignedIn();
    try {
      final result = await _functions
          .httpsCallable(
            'fetchYoutubeVideo',
            options: HttpsCallableOptions(timeout: _timeout),
          )
          .call<Map<String, dynamic>>({
            'videoId': videoId,
            'guestImportId': ?guestImportId,
          });
      return _read(result.data);
    } on FirebaseFunctionsException catch (e) {
      final status = _statusOf(e);
      // The code only: the message could carry the request.
      AppLogger.warning(
        'YouTubeVideoRepository: ${e.code}, read as ${status.name}',
      );
      return YouTubeVideoText(status: status);
    } catch (e) {
      AppLogger.warning(
        'YouTubeVideoRepository: no answer (${e.runtimeType})',
      );
      return const YouTubeVideoText(status: YouTubeVideoStatus.noAnswer);
    }
  }

  void _requireSignedIn() {
    final userId = _authRepository.currentUserId;
    if (userId != null && userId.isNotEmpty) return;
    logPermissionCheck(
      userId: 'anonymous',
      resource: 'youtube_video',
      operation: 'fetch_youtube_video',
      granted: false,
      details: 'not signed in',
    );
    throw PermissionDeniedException(
      'Sign-in required to read a video',
      operation: 'fetch_youtube_video',
    );
  }

  static YouTubeVideoText _read(Map<String, dynamic> data) {
    final status = switch (data['status']) {
      'ok' => YouTubeVideoStatus.ok,
      'not_found' => YouTubeVideoStatus.notFound,
      'quota' => YouTubeVideoStatus.quota,
      _ => YouTubeVideoStatus.unavailable,
    };
    if (status != YouTubeVideoStatus.ok) {
      return YouTubeVideoText(status: status);
    }
    return YouTubeVideoText(
      status: status,
      title: (data['title'] as String?).orEmpty(),
      description: (data['description'] as String?).orEmpty(),
    );
  }

  static YouTubeVideoStatus _statusOf(FirebaseFunctionsException e) {
    final details = e.details;
    final reason = details is Map ? details['reason'] : null;
    if (reason == 'guest-import-limit' || reason == 'guest-call-limit') {
      return YouTubeVideoStatus.guestLimit;
    }
    if (reason == 'guest-capacity') return YouTubeVideoStatus.unavailable;
    return switch (e.code) {
      'resource-exhausted' => YouTubeVideoStatus.rateLimited,
      // The plugin reports a lost connection as one of these, and so does a
      // server that broke down: the caller checks the network.
      'unavailable' ||
      'internal' ||
      'deadline-exceeded' ||
      'unknown' ||
      'cancelled' => YouTubeVideoStatus.noAnswer,
      _ => YouTubeVideoStatus.unavailable,
    };
  }
}
