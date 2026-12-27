// What the recipe page draws and does differently for a recipe behind an open
// link (BUT-681).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:butlery/core/constants/support_mail.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/widgets/common/image/fullscreen_image_viewer.dart';

/// The link a recipe page was opened from. [code] and [photoUrl] both open the
/// owner's recipe, so neither is put on the recipe, cached on disk or logged.
class OpenRecipeLink {
  const OpenRecipeLink({required this.code, this.photoUrl});

  final String code;

  /// Shown while the page is open and nowhere else.
  final String? photoUrl;
}

/// The photo in the head, which opens full screen.
class LinkedRecipePhoto extends StatelessWidget {
  const LinkedRecipePhoto({
    required this.url,
    required this.onFailed,
    super.key,
  });

  final String url;

  /// The page then draws itself as for a recipe without a photo.
  final VoidCallback onFailed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final plate = ColoredBox(color: cs.primary);
    return Semantics(
      label: context.l10n.a11yRecipeImageFullscreen,
      button: true,
      child: GestureDetector(
        onTap: () => FullscreenImageViewer.open(
          context,
          [url],
          photoBuilder: (context, _) => Image.network(
            // arch-allow: Image.network
            url,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) =>
                const ImageFailedPlate(retriesWhenOnline: false),
          ),
        ),
        // Not CachedNetworkImage: the photo stays off the device's disk, so it
        // is gone when the owner turns the link off.
        child: Image.network(
          // arch-allow: Image.network
          url,
          fit: BoxFit.cover,
          cacheWidth: (600 * MediaQuery.devicePixelRatioOf(context)).round(),
          frameBuilder: (_, child, frame, _) => frame == null ? plate : child,
          errorBuilder: (_, _, _) {
            WidgetsBinding.instance.addPostFrameCallback((_) => onFailed());
            return plate;
          },
        ),
      ),
    );
  }
}

/// "Anmäl": a mail to support naming the recipe's address, as on its web page.
/// The error is not logged, since it may hold that address.
Future<void> reportLinkedRecipe(BuildContext context, String code) async {
  final l10n = context.l10n;
  final subject = Uri.encodeComponent(l10n.linkedRecipeReportSubject);
  final body = Uri.encodeComponent(
    'https://butlery.se/r/$code\n\n${l10n.linkedRecipeReportBody}\n',
  );
  var opened = false;
  try {
    opened = await launchUrl(
      Uri.parse('mailto:$supportMailAddress?subject=$subject&body=$body'),
    );
  } on PlatformException {
    opened = false;
  }
  if (!opened && context.mounted) {
    SnackBarUtils.showFailure(context, what: l10n.linkedRecipeMailFailed);
  }
}
