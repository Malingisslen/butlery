// lib/widgets/more/more_search.dart
//
// The search over Mer and the settings pages behind it (Mer del 2, Malin's
// pick B on mockup 28). The index is built from the same labels the pages show,
// so a renamed row is found under its new name; the aliases are matching
// keywords only and are never drawn.
library;

import 'package:butlery/services/search/typo_search.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/guest/guest_account_sheet.dart';

class MoreSearchEntry {
  const MoreSearchEntry({
    required this.id,
    required this.label,
    required this.route,
    this.parent,
    this.aliases = const [],
    this.needsAccount = false,
    this.namesBack = false,
  });

  final String id;
  final String label;
  final String route;

  /// The page the entry lives on, shown under the label for a nested setting.
  final String? parent;

  /// Extra words that find the entry, lower case, in both app languages.
  final List<String> aliases;
  final bool needsAccount;
  final bool namesBack;

  String get _haystack => [label, ?parent, ...aliases].join(' ').toLowerCase();
}

List<MoreSearchEntry> moreSearchEntries(AppLocalizations l10n) {
  final account = l10n.settingsAccountAreaTitle;
  final privacy = l10n.settingsPrivacyAreaTitle;
  final app = l10n.settingsAppTitle;
  final help = l10n.settingsHelpTitle;
  return [
    MoreSearchEntry(
      id: 'notifications',
      label: l10n.moreNotifications,
      route: Routes.notifications,
    ),
    MoreSearchEntry(
      id: 'messages',
      label: l10n.messagingTitle,
      route: Routes.messages,
      needsAccount: true,
      aliases: const ['chatt', 'chat', 'messages'],
    ),
    MoreSearchEntry(
      id: 'friends',
      label: l10n.socialFriendsAndGroups,
      route: Routes.friends,
      needsAccount: true,
      aliases: const ['vänner', 'grupper', 'friends', 'groups'],
    ),
    MoreSearchEntry(
      id: 'shared',
      label: l10n.profileSharedWithMe,
      route: Routes.shared,
      needsAccount: true,
      aliases: const ['delat', 'shared'],
    ),
    MoreSearchEntry(
      id: 'family',
      label: l10n.moreFamily,
      route: Routes.settingsFamily,
      needsAccount: true,
      namesBack: true,
      aliases: const ['familj', 'hushåll', 'household', 'family'],
    ),
    MoreSearchEntry(
      id: 'allergens',
      label: l10n.moreAllergens,
      route: Routes.settingsAllergens,
      namesBack: true,
      aliases: const ['allergener', 'allergi', 'kost', 'diet', 'allergies'],
    ),
    MoreSearchEntry(
      id: 'tags',
      label: l10n.morePersonalTags,
      route: Routes.settingsPersonalTags,
      namesBack: true,
      aliases: const ['taggar', 'tags'],
    ),
    MoreSearchEntry(
      id: 'cook-history',
      label: l10n.cookHistoryTitle,
      route: Routes.cookHistory,
    ),
    MoreSearchEntry(
      id: 'collection-stats',
      label: l10n.moreCollectionStats,
      route: Routes.collectionStats,
      aliases: const ['statistik', 'stats'],
    ),
    MoreSearchEntry(
      id: 'trash',
      label: l10n.trashTitle,
      route: Routes.settingsTrash,
      aliases: const ['papperskorg', 'raderade recept', 'trash', 'deleted'],
    ),
    MoreSearchEntry(
      id: 'account',
      label: account,
      route: Routes.settingsAccount,
      aliases: const ['konto', 'logga ut', 'sign out', 'account'],
    ),
    // E-post, lösenord and inloggningssätt are sheets over the account page
    // (Mer del 5b), so each finds the page whose row opens it.
    MoreSearchEntry(
      id: 'email',
      label: l10n.settingsAccountEmail,
      route: Routes.settingsAccount,
      parent: account,
      aliases: const ['e-post', 'epost', 'mejl', 'email'],
    ),
    MoreSearchEntry(
      id: 'password',
      label: l10n.settingsAccountPassword,
      route: Routes.settingsAccount,
      parent: account,
      aliases: const ['password', 'byta lösenord'],
    ),
    MoreSearchEntry(
      id: 'sign-in-methods',
      label: l10n.settingsSignInMethodsTitle,
      route: Routes.settingsAccount,
      parent: account,
      aliases: const ['google', 'apple', 'inloggning', 'sign in'],
    ),
    MoreSearchEntry(
      id: 'two-step',
      label: l10n.settingsAccountTwoStep,
      route: Routes.settingsAccountTwoStep,
      parent: account,
      aliases: const ['2fa', 'mfa', 'tvåfaktor', 'two-step', 'authenticator'],
    ),
    MoreSearchEntry(
      id: 'privacy',
      label: privacy,
      route: Routes.settingsPrivacy,
      aliases: const ['integritet', 'gdpr', 'privacy'],
    ),
    MoreSearchEntry(
      id: 'consents',
      label: l10n.settingsConsents,
      route: Routes.settingsPrivacy,
      parent: privacy,
      aliases: const ['samtycke', 'consent'],
    ),
    MoreSearchEntry(
      id: 'blocked',
      label: l10n.settingsBlockedPeople,
      route: Routes.settingsBlocked,
      parent: privacy,
      aliases: const ['blockera', 'blockerade', 'blocked', 'block'],
    ),
    MoreSearchEntry(
      id: 'export',
      label: l10n.profileExportData,
      route: Routes.settingsPrivacy,
      parent: privacy,
      aliases: const ['exportera', 'ladda ner data', 'download my data'],
    ),
    MoreSearchEntry(
      id: 'backup',
      label: l10n.settingsBackupTitle,
      route: Routes.settingsPrivacy,
      parent: privacy,
      aliases: const ['backup', 'återställ', 'restore'],
    ),
    MoreSearchEntry(
      id: 'privacy-policy',
      label: l10n.profilePrivacyPolicy,
      route: Routes.settingsPrivacy,
      parent: privacy,
      aliases: const ['policy', 'integritetspolicy'],
    ),
    MoreSearchEntry(
      id: 'delete-account',
      label: l10n.profileDeleteAccount,
      route: Routes.settingsPrivacy,
      parent: privacy,
      aliases: const [
        'radera konto',
        'ta bort konto',
        'avsluta konto',
        'delete account',
        'remove account',
      ],
    ),
    MoreSearchEntry(
      id: 'app-settings',
      label: app,
      route: Routes.settings,
      aliases: const ['inställningar', 'settings'],
    ),
    MoreSearchEntry(
      id: 'language',
      label: l10n.settingsLanguageTitle,
      route: Routes.settings,
      parent: app,
      aliases: const ['svenska', 'english', 'engelska', 'language'],
    ),
    MoreSearchEntry(
      id: 'theme',
      label: l10n.profileTheme,
      route: Routes.settings,
      parent: app,
      aliases: const ['mörkt läge', 'ljust läge', 'dark mode', 'utseende'],
    ),
    MoreSearchEntry(
      id: 'notification-settings',
      label: l10n.settingsNotificationSettings,
      route: Routes.settingsNotifications,
      parent: app,
      aliases: const ['notiser', 'push', 'sammanfattning', 'notifications'],
    ),
    MoreSearchEntry(
      id: 'quiet-hours',
      label: l10n.notificationQuietHoursTitle,
      route: Routes.settingsNotifications,
      parent: l10n.settingsNotificationSettings,
      aliases: const ['natten', 'stör ej', 'quiet hours', 'do not disturb'],
    ),
    MoreSearchEntry(
      id: 'auto-pantry',
      label: l10n.settingsAutoAddPantryTitle,
      route: Routes.settings,
      parent: app,
      aliases: const ['skafferi', 'inköp', 'pantry'],
    ),
    MoreSearchEntry(
      id: 'help',
      label: help,
      route: Routes.settingsHelp,
      aliases: const ['hjälp', 'om butlery', 'help', 'about'],
    ),
    MoreSearchEntry(
      id: 'faq',
      label: l10n.profileFaq,
      route: Routes.faq,
      parent: help,
      aliases: const ['faq', 'frågor', 'questions'],
    ),
    MoreSearchEntry(
      id: 'terms',
      label: l10n.legalTermsOfService,
      route: Routes.termsOfService,
      parent: help,
      aliases: const ['villkor', 'terms'],
    ),
    MoreSearchEntry(
      id: 'guidelines',
      label: l10n.legalCommunityGuidelines,
      route: Routes.communityGuidelines,
      parent: help,
      aliases: const ['regler', 'guidelines', 'rules'],
    ),
    MoreSearchEntry(
      id: 'my-cases',
      label: l10n.myCasesTitle,
      route: Routes.myCases,
      parent: help,
      aliases: const [
        'anmälan',
        'rapporter',
        'reports',
        'beslut',
        'överklaga',
        'decisions',
        'appeal',
        'cases',
      ],
    ),
    MoreSearchEntry(
      id: 'licenses',
      label: l10n.settingsLicensesTitle,
      route: Routes.settingsLicenses,
      parent: help,
      aliases: const ['licenser', 'licenses', 'open source'],
    ),
  ];
}

/// Every word of [query] has to appear somewhere in the entry, so a longer
/// query only narrows. A blank query matches nothing.
List<MoreSearchEntry> filterMoreSearch(
  List<MoreSearchEntry> entries,
  String query,
) {
  final words = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return const [];
  return TypoSearch.filter(
    entries,
    query,
    exact: (entry) => words.every(entry._haystack.contains),
    texts: (entry) => [entry._haystack],
  );
}

class MoreSearchResults extends StatelessWidget {
  const MoreSearchResults({
    required this.query,
    required this.isGuest,
    super.key,
  });

  final String query;
  final bool isGuest;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final hits = filterMoreSearch(moreSearchEntries(l10n), query);
    if (hits.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppDimensions.space24),
        child: Text(
          l10n.moreSearchNoResults(query.trim()),
          style: AppTextStyles.bodyMedium.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return ButleryListSection(
      rows: [
        for (final hit in hits)
          ButleryListRow(
            key: ValueKey<String>('more-search-${hit.id}'),
            label: hit.label,
            subtitle: hit.parent,
            // A guest has no account to do these with, as on the rows in Mer.
            value: isGuest && hit.needsAccount
                ? l10n.guestRequiresAccount
                : null,
            onTap: isGuest && hit.needsAccount
                ? () => showGuestAccountSheet(
                    context,
                    GuestAccountReason.together,
                  )
                : () => openDetail(
                    context,
                    hit.route,
                    arguments: hit.namesBack ? l10n.moreTitle : null,
                  ),
          ),
      ],
    );
  }
}
