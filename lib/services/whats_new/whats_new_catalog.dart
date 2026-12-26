import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/l10n/app_localizations.dart';

class WhatsNewItem {
  const WhatsNewItem({
    required this.title,
    required this.body,
    this.route,
    this.appOnly = false,
  });

  /// News about something the web app does not have.
  final bool appOnly;

  final String Function(AppLocalizations l10n) title;
  final String Function(AppLocalizations l10n) body;

  /// Named route opened when the item is tapped; null makes the item plain text.
  final String? route;
}

class WhatsNewRelease {
  const WhatsNewRelease({required this.version, required this.items});

  /// Display name as shown to the user, e.g. "1.4"; compared numerically.
  final String version;
  final List<WhatsNewItem> items;
}

/// Entries are added per release once the texts are approved.
const List<WhatsNewRelease> whatsNewReleases = [
  WhatsNewRelease(
    version: '0.10.0',
    items: [
      WhatsNewItem(
        title: _leftoversTitle,
        body: _leftoversBody,
        route: Routes.weeklyMenu,
      ),
      WhatsNewItem(title: _dishSwapTitle, body: _dishSwapBody),
      WhatsNewItem(
        title: _webSearchTitle,
        body: _webSearchBody,
        appOnly: true,
      ),
    ],
  ),
];

String _leftoversTitle(AppLocalizations l10n) => l10n.whatsNewLeftoversTitle;
String _leftoversBody(AppLocalizations l10n) => l10n.whatsNewLeftoversBody;
String _dishSwapTitle(AppLocalizations l10n) => l10n.whatsNewDishSwapTitle;
String _dishSwapBody(AppLocalizations l10n) => l10n.whatsNewDishSwapBody;
String _webSearchTitle(AppLocalizations l10n) => l10n.whatsNewWebSearchTitle;
String _webSearchBody(AppLocalizations l10n) => l10n.whatsNewWebSearchBody;
