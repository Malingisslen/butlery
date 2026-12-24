import 'package:butlery/core/utils/logger.dart' as app_logger;
import 'package:butlery/repositories/firebase/firebase_data_export_repository.dart';
import 'package:butlery/services/account/export/export_pagination_helper.dart'
    show ExportPaginationHelper, sanitizeForJson;

/// Recipe invitations in the Art. 15 export: the recipes others have invited
/// the user to, and whom the user has invited to theirs. The deletion cascade
/// erases both.
class RecipeInvitationsExportManager {
  final FirebaseDataExportRepository _exports;

  static const String _logTag = 'RecipeInvitationsExportManager';

  RecipeInvitationsExportManager({
    required FirebaseDataExportRepository dataExportRepository,
  }) : _exports = dataExportRepository;

  /// Never the recipe itself: it is the owner's, and the user reads it in the
  /// app for as long as the invitation stands. The keys are named one by one
  /// so a new field on the copy stays out until someone decides on it.
  Future<Map<String, dynamic>> exportInvitedRecipes(String userId) async {
    try {
      final page = await ExportPaginationHelper.fetchCapped(
        type: 'invited_recipes',
        fetch: (max) =>
            _exports.exportInvitedRecipes(userId, maxDocuments: max),
      );
      return {
        'total_count': page.items.length,
        'invited_recipes': [
          for (final entry in page.items) _invited(_map(entry['data'])),
        ],
        'data_minimisation':
            'Recipes other people have invited you to are listed by title, '
            'with what you have added to them yourself. Their content is left '
            'out, because the recipes belong to the people who invited you. '
            'You can read them in the app while the invitation stands. An '
            'invitation marked paused is to a recipe its owner has put in '
            'the trash.',
        if (page.truncated) 'truncated': true,
      };
    } catch (e) {
      return _failed('invited recipes', 'invited-recipes-export-failed', e);
    }
  }

  Future<Map<String, dynamic>> exportInvitationsSent(String userId) async {
    try {
      final page = await ExportPaginationHelper.fetchCapped(
        type: 'recipe_invitations_sent',
        fetch: (max) =>
            _exports.exportRecipeInvitationsSent(userId, maxDocuments: max),
      );
      return {
        'total_count': page.items.length,
        'recipes': [
          for (final entry in page.items) _sent(_map(entry['data'])),
        ],
        'data_minimisation':
            'An invitation to a whole group is shown as the number of people '
            'it reached, as in the app; someone who said yes is listed under '
            'invited instead. Invitations you sent to one person are listed '
            'with your friend requests.',
        if (page.truncated) 'truncated': true,
      };
    } catch (e) {
      return _failed(
        'sent recipe invitations',
        'recipe-invitations-sent-export-failed',
        e,
      );
    }
  }

  Map<String, dynamic> _invited(Map<String, dynamic> data) => {
    'recipe_id': data['recipeId'],
    'title': _map(data['core'])['title'],
    'owner_id': data['ownerId'],
    'owner_display_name': data['ownerDisplayName'],
    'accepted_at': sanitizeForJson(data['acceptedAt']),
    'paused': data['state'] == 'trashed',
    'your_additions': sanitizeForJson(data['mine']),
  };

  Map<String, dynamic> _sent(Map<String, dynamic> data) {
    final seats = _map(data['seats']);
    final groups = _map(data['groupInvites']);
    return {
      'recipe_id': data['recipeId'],
      'invited': [
        for (final seat in seats.entries)
          {
            'user_id': seat.key,
            'accepted_at': sanitizeForJson(_map(seat.value)['since']),
            'through_group_id': _map(seat.value)['viaGroupId'],
          },
      ],
      'group_invitations': [
        for (final group in groups.entries)
          {
            'group_id': group.key,
            'people_reached': _map(group.value)['count'],
            'sent_at': sanitizeForJson(_map(group.value)['sentAt']),
            'expires_at': sanitizeForJson(_map(group.value)['expiresAt']),
          },
      ],
    };
  }

  Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  // The exception stays in the log: its text can carry paths and other
  // people's ids (BUT-1760).
  Map<String, dynamic> _failed(String section, String code, Object e) {
    app_logger.AppLogger.error('[$_logTag] Failed to export $section', e);
    return {'error': 'Could not export $section.', 'error_code': code};
  }
}
