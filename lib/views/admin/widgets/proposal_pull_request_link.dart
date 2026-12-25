import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';

const String kButleryPullRequestBase =
    'https://github.com/Malingisslen/butlery/pull/';

/// Only an https link on github.com is opened; the URL comes from a callable
/// response, so it is checked before it reaches the browser.
@visibleForTesting
bool isTrustedGithubUrl(String url) {
  final uri = Uri.tryParse(url);
  return uri != null && uri.scheme == 'https' && uri.host == 'github.com';
}

Future<void> _openUrl(String url) async {
  if (!isTrustedGithubUrl(url)) return;
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (e) {
    AppLogger.warning('Could not open $url: $e');
  }
}

class ProposalPullRequestLink extends StatelessWidget {
  const ProposalPullRequestLink({required this.number, this.url, super.key});

  final int? number;
  final String? url;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final target = (url != null && isTrustedGithubUrl(url!))
        ? url
        : (number == null ? null : '$kButleryPullRequestBase$number');
    if (target == null) return const SizedBox.shrink();
    return Row(
      children: [
        if (number != null && number! > 0)
          Text(
            l10n.adminProposalPullRequest(number!),
            style: AppTextStyles.bodySmall,
          ),
        ButleryTextButton(
          key: const ValueKey('open-github'),
          label: l10n.adminProposalOpenOnGithub,
          onPressed: () => _openUrl(target),
        ),
      ],
    );
  }
}
