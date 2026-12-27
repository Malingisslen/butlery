/// Opening the recipe behind an open link (BUT-681). The code in the link is
/// what opens the recipe, so neither it nor an error that may hold it is
/// logged.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/bootstrap/handlers/deep_link_handler.dart';
import 'package:butlery/core/bootstrap/handlers/incoming_share_handler.dart';
import 'package:butlery/core/bootstrap/handlers/short_link.dart';
import 'package:butlery/core/constants/routes.dart';

/// Whether the app has a signed-in person on its main pages, so a linked
/// recipe can open without covering the terms, the age check or the
/// introduction.
abstract final class RecipeLinkReadiness {
  static String? _uid;

  static bool isReady(String? uid) => uid != null && uid == _uid;

  static void markReady(String uid) => _uid = uid;

  static void reset() => _uid = null;
}

/// Pushes the page for [code].
void openLinkedRecipe(NavigatorState navigator, String code) {
  unawaited(navigator.pushNamed(Routes.linkedRecipe, arguments: code));
}

/// Keeps [code] until [RecipeLinkCheckpoint] is drawn, for a link given where
/// the recipe must not open yet.
void holdRecipeLink(String code) =>
    DeepLinkHandler().holdLink('https://butlery.se/r/$code');

/// Opens [text] when it is a recipe link; false when it is anything else.
bool openPastedRecipeLink(BuildContext context, String? text) {
  final code = recipeLinkCodeIn(text);
  if (code == null) return false;
  openLinkedRecipe(Navigator.of(context), code);
  return true;
}

/// Stands around the main pages, which `AuthWrapper` draws only when nothing
/// else is left to answer, and opens what has waited for that.
class RecipeLinkCheckpoint extends StatefulWidget {
  const RecipeLinkCheckpoint({
    required this.uid,
    required this.child,
    super.key,
  });

  final String uid;
  final Widget child;

  @override
  State<RecipeLinkCheckpoint> createState() => _RecipeLinkCheckpointState();
}

class _RecipeLinkCheckpointState extends State<RecipeLinkCheckpoint> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      RecipeLinkReadiness.markReady(widget.uid);
      unawaited(DeepLinkHandler().processPendingDeepLink(context));
      unawaited(IncomingShareHandler().processPendingShare());
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
