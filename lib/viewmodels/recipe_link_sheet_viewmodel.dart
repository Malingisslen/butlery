import 'package:butlery/models/recipe/own_recipe_link.dart';
import 'package:butlery/services/recipe/own_recipe_link_service.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

/// What the sheet knows about the recipe's link. [unknown] is a failed read:
/// there may be a link that is on.
enum RecipeLinkState { checking, off, on, unknown }

/// What "Stäng av länken" came to. [undoCode] is what Ångra reopens, null
/// where there is nothing Ångra could honestly turn back on.
typedef RecipeLinkClosed = ({bool done, String? undoCode});

/// The open link part of the share sheet (BUT-681).
///
/// The sheet may be dismissed while a call is out, so every method stays
/// usable after [dispose].
class RecipeLinkSheetViewModel extends BaseViewModel {
  RecipeLinkSheetViewModel({
    required OwnRecipeLinkService service,
    required this.recipeId,
  }) : _service = service;

  final OwnRecipeLinkService _service;

  /// Null where the recipe cannot have a link, or nothing is to be read.
  final String? recipeId;

  RecipeLinkState _link = RecipeLinkState.off;
  String? _code;
  OwnRecipeLinkFailure? _failure;
  bool _refused = false;
  bool _busy = false;
  int _reads = 0;

  RecipeLinkState get link => _link;

  /// Why the last open or close did not happen.
  OwnRecipeLinkFailure? get failure => _failure;

  /// The server has said this recipe or account gets no link.
  bool get refused => _refused;

  bool get busy => _busy;

  static const Set<OwnRecipeLinkFailure> _lasting = {
    OwnRecipeLinkFailure.recipeGone,
    OwnRecipeLinkFailure.recipeShared,
    OwnRecipeLinkFailure.accountGone,
    OwnRecipeLinkFailure.linkBlocked,
    OwnRecipeLinkFailure.coarseWords,
    OwnRecipeLinkFailure.accountTooNew,
    OwnRecipeLinkFailure.notAllowed,
    OwnRecipeLinkFailure.signedOut,
  };

  Future<void> load() async {
    if (recipeId == null) return;
    _link = RecipeLinkState.checking;
    notifyListeners();
    await _read();
  }

  /// The link to hand out, or null with [failure] saying why not.
  Future<OpenedRecipeLink?> open() async {
    final id = recipeId;
    if (id == null || _busy) return null;
    _start();
    try {
      return await _service.open(id);
    } on OwnRecipeLinkException catch (e) {
      if (e.failure == OwnRecipeLinkFailure.offline) await _read();
      _failure = e.failure;
      _refused = _lasting.contains(e.failure);
      return null;
    } finally {
      _finish();
    }
  }

  Future<RecipeLinkClosed> close() async {
    const notDone = (done: false, undoCode: null);
    final id = recipeId;
    if (id == null || _busy) return notDone;
    final code = _link == RecipeLinkState.on ? _code : null;
    _start();
    try {
      final wasOpen = await _service.close(id);
      _reads++;
      _link = RecipeLinkState.off;
      return (done: true, undoCode: wasOpen ? code : null);
    } on OwnRecipeLinkException catch (e) {
      if (e.failure == OwnRecipeLinkFailure.offline) {
        await _read();
        // The answer was lost on the way back.
        if (_link == RecipeLinkState.off) return (done: true, undoCode: code);
      }
      _failure = e.failure;
      return notDone;
    } finally {
      _finish();
    }
  }

  /// Ångra. Null when the link is on again, else why it is not.
  Future<OwnRecipeLinkFailure?> reopen(String code) async {
    final id = recipeId;
    if (id == null) return OwnRecipeLinkFailure.other;
    try {
      await _service.open(id, reopenCode: code);
      return null;
    } on OwnRecipeLinkException catch (e) {
      if (e.failure != OwnRecipeLinkFailure.offline) return e.failure;
      await _read();
      return _link == RecipeLinkState.on ? null : e.failure;
    }
  }

  Future<void> _read() async {
    final read = ++_reads;
    RecipeLinkState state;
    String? code;
    try {
      final row = await _service.read(recipeId!);
      state = row != null && row.isOpen
          ? RecipeLinkState.on
          : RecipeLinkState.off;
      code = row?.code;
    } on OwnRecipeLinkException {
      state = RecipeLinkState.unknown;
    }
    // A close or a later read knows better than a slow one.
    if (read != _reads) return;
    _link = state;
    _code = code;
    notifyListeners();
  }

  void _start() {
    _busy = true;
    _failure = null;
    notifyListeners();
  }

  void _finish() {
    _busy = false;
    notifyListeners();
  }
}
