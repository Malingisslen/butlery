import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/social/report_reason.dart';
import 'package:butlery/services/moderation/moderation_appeals_service.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

/// "Stäng en receptlänk": look a pasted link up, then close it for a reason.
class ModeratorLinkCloseViewModel extends BaseViewModel {
  ModeratorLinkCloseViewModel({required ModerationAppealsService service})
    : _service = service;

  final ModerationAppealsService _service;

  String _link = '';
  ReportedRecipeLink? _found;
  ReportReason? _reason;
  RecipeLinkFailure? _failure;

  /// Null until the link as it now reads has been looked up.
  ReportedRecipeLink? get found => _found;
  ReportReason? get reason => _reason;
  RecipeLinkFailure? get failure => _failure;

  bool get canLookUp => _link.isNotEmpty && !isLoading;
  bool get canClose =>
      _found != null && !_found!.closed && _reason != null && !isLoading;

  // The view keeps the field read-only while a call runs, so an answer always
  // belongs to the link on screen.
  void setLink(String value) {
    final link = value.trim();
    if (link == _link) return;
    _link = link;
    _found = null;
    _reason = null;
    _failure = null;
    notifyListeners();
  }

  void setReason(ReportReason reason) {
    _reason = reason;
    notifyListeners();
  }

  Future<void> lookUp() async {
    if (!canLookUp) return;
    final found = await _call();
    if (found == null || isDisposed) return;
    _found = found;
    notifyListeners();
  }

  /// True when the server answers that the link is stopped.
  Future<bool> close() async {
    if (!canClose) return false;
    final answer = await _call(reason: _reason);
    return answer != null && answer.closed;
  }

  Future<ReportedRecipeLink?> _call({ReportReason? reason}) async {
    _failure = null;
    setLoading(true);
    try {
      return await _service.closeReportedRecipeLink(_link, reason: reason);
    } on RecipeLinkException catch (e) {
      AppLogger.error('Recipe link call refused', e);
      _failure = e.failure;
    } catch (e) {
      AppLogger.error('Recipe link call failed', e);
      _failure = RecipeLinkFailure.other;
    } finally {
      setLoading(false);
    }
    return null;
  }
}
