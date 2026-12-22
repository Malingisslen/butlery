/// BUT-2609: what each answer of `fetchYoutubeVideo` means to the app.
library;

// FirebaseFunctionsException's constructor is @protected.
// ignore_for_file: invalid_use_of_protected_member

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/repositories/firebase/firebase_youtube_video_repository.dart';
import 'package:butlery/repositories/interfaces/youtube_video_repository.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../infrastructure/mocks/production_mocks.dart';

class _Result extends Fake
    implements HttpsCallableResult<Map<String, dynamic>> {
  _Result(this.data);

  @override
  final Map<String, dynamic> data;
}

class _Callable extends Fake implements HttpsCallable {
  _Callable(this.functions);

  final _Functions functions;

  @override
  Future<HttpsCallableResult<T>> call<T extends Object?>([
    Object? parameters,
  ]) async {
    functions.sent.add(parameters);
    if (functions.error case final e?) throw e;
    return _Result(functions.response) as HttpsCallableResult<T>;
  }
}

class _Functions extends Fake implements FirebaseFunctions {
  final sent = <Object?>[];
  String? name;
  Object? error;
  Map<String, dynamic> response = {};

  @override
  HttpsCallable httpsCallable(String name, {HttpsCallableOptions? options}) {
    this.name = name;
    return _Callable(this);
  }
}

void main() {
  late _Functions functions;
  late FakeAuthRepository auth;

  setUp(() {
    functions = _Functions();
    auth = FakeAuthRepository()..setAuthState(userId: 'u1');
  });

  Future<YouTubeVideoText> fetch({String? guestImportId}) =>
      FirebaseYouTubeVideoRepository(
        authRepository: auth,
        functions: functions,
      ).fetchVideoText('dQw4w9WgXcQ', guestImportId: guestImportId);

  test('sends the id alone, and a guest\'s import id beside it', () async {
    functions.response = {'status': 'ok', 'title': 'T', 'description': 'D'};

    final video = await fetch();
    await fetch(guestImportId: 'g1');

    expect(functions.name, 'fetchYoutubeVideo');
    expect(functions.sent, [
      {'videoId': 'dQw4w9WgXcQ'},
      {'videoId': 'dQw4w9WgXcQ', 'guestImportId': 'g1'},
    ]);
    expect(video.status, YouTubeVideoStatus.ok);
    expect((video.title, video.description), ('T', 'D'));
  });

  test('every other answer carries no text', () async {
    for (final (status, read) in [
      ('not_found', YouTubeVideoStatus.notFound),
      ('quota', YouTubeVideoStatus.quota),
      ('unavailable', YouTubeVideoStatus.unavailable),
      ('något nytt', YouTubeVideoStatus.unavailable),
    ]) {
      functions.response = {'status': status, 'title': 'T'};
      final video = await fetch();
      expect(video.status, read, reason: status);
      expect(video.title, isEmpty, reason: status);
    }
  });

  test('a refusal is told apart from a lost connection', () async {
    FirebaseFunctionsException refused(String code, [String? reason]) =>
        FirebaseFunctionsException(
          message: 'x',
          code: code,
          details: reason == null ? null : {'reason': reason},
        );
    for (final (error, read) in <(Object, YouTubeVideoStatus)>[
      (refused('resource-exhausted'), YouTubeVideoStatus.rateLimited),
      (
        refused('resource-exhausted', 'guest-import-limit'),
        YouTubeVideoStatus.guestLimit,
      ),
      (
        refused('resource-exhausted', 'guest-call-limit'),
        YouTubeVideoStatus.guestLimit,
      ),
      (
        refused('resource-exhausted', 'guest-capacity'),
        YouTubeVideoStatus.unavailable,
      ),
      (refused('unavailable'), YouTubeVideoStatus.noAnswer),
      (refused('internal'), YouTubeVideoStatus.noAnswer),
      (refused('failed-precondition'), YouTubeVideoStatus.unavailable),
      (StateError('plugin'), YouTubeVideoStatus.noAnswer),
    ]) {
      functions.error = error;
      expect((await fetch()).status, read, reason: '$error');
    }
  });

  test('nobody signed in means no call', () async {
    auth.setAuthState();
    await expectLater(fetch(), throwsA(isA<PermissionDeniedException>()));
    expect(functions.sent, isEmpty);
  });
}
