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
    version: '0.12.0',
    items: [
      WhatsNewItem(
        title: _firstWeekTitle,
        body: _firstWeekBody,
        route: Routes.weeklyMenu,
      ),
      WhatsNewItem(title: _importDetailsTitle, body: _importDetailsBody),
      WhatsNewItem(
        title: _shoppingRangeTitle,
        body: _shoppingRangeBody,
        route: Routes.shoppingList,
      ),
    ],
  ),
  WhatsNewRelease(
    version: '0.11.0',
    items: [
      WhatsNewItem(
        title: _partyDinnerTitle,
        body: _partyDinnerBody,
        route: Routes.weeklyMenu,
      ),
      WhatsNewItem(title: _portionSwapTitle, body: _portionSwapBody),
      WhatsNewItem(
        title: _buyLaterTitle,
        body: _buyLaterBody,
        route: Routes.shoppingList,
      ),
      WhatsNewItem(title: _saferAllergensTitle, body: _saferAllergensBody),
      WhatsNewItem(title: _chatRecipeShareTitle, body: _chatRecipeShareBody),
    ],
  ),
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

String _firstWeekTitle(AppLocalizations l10n) => l10n.whatsNewFirstWeekTitle;
String _firstWeekBody(AppLocalizations l10n) => l10n.whatsNewFirstWeekBody;
String _importDetailsTitle(AppLocalizations l10n) =>
    l10n.whatsNewImportDetailsTitle;
String _importDetailsBody(AppLocalizations l10n) =>
    l10n.whatsNewImportDetailsBody;
String _shoppingRangeTitle(AppLocalizations l10n) =>
    l10n.whatsNewShoppingRangeTitle;
String _shoppingRangeBody(AppLocalizations l10n) =>
    l10n.whatsNewShoppingRangeBody;
String _partyDinnerTitle(AppLocalizations l10n) =>
    l10n.whatsNewPartyDinnerTitle;
String _partyDinnerBody(AppLocalizations l10n) => l10n.whatsNewPartyDinnerBody;
String _portionSwapTitle(AppLocalizations l10n) =>
    l10n.whatsNewPortionSwapTitle;
String _portionSwapBody(AppLocalizations l10n) => l10n.whatsNewPortionSwapBody;
String _buyLaterTitle(AppLocalizations l10n) => l10n.whatsNewBuyLaterTitle;
String _buyLaterBody(AppLocalizations l10n) => l10n.whatsNewBuyLaterBody;
String _saferAllergensTitle(AppLocalizations l10n) =>
    l10n.whatsNewSaferAllergensTitle;
String _saferAllergensBody(AppLocalizations l10n) =>
    l10n.whatsNewSaferAllergensBody;
String _chatRecipeShareTitle(AppLocalizations l10n) =>
    l10n.whatsNewChatRecipeShareTitle;
String _chatRecipeShareBody(AppLocalizations l10n) =>
    l10n.whatsNewChatRecipeShareBody;
String _leftoversTitle(AppLocalizations l10n) => l10n.whatsNewLeftoversTitle;
String _leftoversBody(AppLocalizations l10n) => l10n.whatsNewLeftoversBody;
String _dishSwapTitle(AppLocalizations l10n) => l10n.whatsNewDishSwapTitle;
String _dishSwapBody(AppLocalizations l10n) => l10n.whatsNewDishSwapBody;
String _webSearchTitle(AppLocalizations l10n) => l10n.whatsNewWebSearchTitle;
String _webSearchBody(AppLocalizations l10n) => l10n.whatsNewWebSearchBody;
