import 'package:cloud_functions/cloud_functions.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';

/// How the question about an unread allergy or diet was closed.
enum AllergyQuestionAnswer {
  yes('yes'),
  no('no'),

  /// The wish was to be edited, or the question was dismissed.
  none('none');

  const AllergyQuestionAnswer(this.wireValue);
  final String wireValue;
}

/// Tells the server's daily tally that a question was asked and how it was
/// closed (Malin 2026-12-27). Never which allergy or diet it was about, nor
/// what the user wrote: the question can reveal health data.
class UsageTallyService extends BaseService {
  UsageTallyService({
    required FirebaseFunctions Function() functions,
    required Future<bool> Function() hasConsent,
  }) : _functions = functions,
       _hasConsent = hasConsent;

  static const String _callableName = 'countUsage';

  final FirebaseFunctions Function() _functions;
  final Future<bool> Function() _hasConsent;

  @override
  String get serviceName => 'UsageTallyService';

  /// Sends nothing without consent to analytics. Never throws: a missed count
  /// is not something the user can act on. Not `executeServiceOperation`, which
  /// logs the error: the log line here leaves out the subject.
  Future<void> countAllergyQuestion(AllergyQuestionAnswer answer) async {
    try {
      if (!await _hasConsent()) return;
      await _functions().httpsCallable(_callableName).call<void>({
        'question': 'allergyDoubt',
        'answer': answer.wireValue,
      });
    } catch (e) {
      AppLogger.debug('[$serviceName] A count was not sent');
    }
  }
}
