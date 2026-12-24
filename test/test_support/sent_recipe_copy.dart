import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';

/// The row `shareRecipeCopies` writes for one recipient (BUT-2660).
Map<String, dynamic> sentCopyRow({
  String sender = 'malin',
  String recipient = 'anna',
  String? message,
  String title = 'Svamppasta',
  Object? copy,
}) => {
  'contentType': 'recipe',
  'copySenderId': sender,
  'sharedByDisplayName': 'Malin',
  'sharedAt': Timestamp.fromDate(DateTime.utc(2026, 12, 24)),
  'shareMessage': message,
  'sharedToUserIds': [recipient],
  'originalRecipeId': 'r1',
  'recipeTitle': title,
  'recipeCopy':
      copy ??
      {
        'title': title,
        'description': '',
        'createdBy': 'somebody-else',
        'createdAt': DateTime.utc(2026, 11).toIso8601String(),
        'ingredients': ['400 g svamp', '2 dl grädde'],
        'instructions': ['Stek', 'Koka'],
        'mealType': 'Middag',
        'portions': 4,
        'tagOverrides': TagOverrides(
          allergenOverrides: {'milk': TriState.contains},
        ).toJson(),
      },
};

SharedRecipe sentCopy({String id = 'rc_1', String? message}) =>
    SharedRecipe.fromMap(id, sentCopyRow(message: message));
