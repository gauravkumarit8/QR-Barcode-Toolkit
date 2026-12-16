import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../l10n/app_strings.dart';
import '../services/online_link_check.dart';
import '../utils/link_safety.dart';
import '../utils/scan_content.dart';

/// A red box listing one or more warnings.
class WarningBox extends StatelessWidget {
  final List<String> messages;

  const WarningBox({super.key, required this.messages});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, size: 18, color: scheme.error),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < messages.length; i++) ...[
                  if (i > 0) const SizedBox(height: 6),
                  Text(
                    messages[i],
                    style: TextStyle(fontSize: 13, color: scheme.onErrorContainer),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A calm, neutral note (not a warning): used for advice that applies to many
/// perfectly good codes, such as "check the sticker is not pasted over another".
class InfoBox extends StatelessWidget {
  final String message;

  const InfoBox({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 18, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

void _toast(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<void> _launch(BuildContext context, Uri uri, String failureMessage) async {
  try {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!context.mounted) return;
    if (!ok) _toast(context, failureMessage);
  } catch (_) {
    if (context.mounted) _toast(context, failureMessage);
  }
}

/// Asks before opening a scanned link. The site name (host) is shown large,
/// on its own, because that is the part that tells you where you are really
/// going; the long path after it is shown small. Used for links from both
/// the Scan result and History, so neither route skips the check.
Future<void> openLinkSafely(BuildContext context, Uri uri) async {
  final s = AppStrings.of(context);
  final assessment = LinkSafety.assess(uri);
  final reasons = [
    for (final issue in assessment.issues) s.t(issue.key, issue.args),
  ];
  final rest = LinkSafety.restOf(uri);

  // Optional online check (Settings, off by default). It runs while the
  // dialog is already on screen, so the person is never kept waiting; the
  // dialog updates when the answer arrives.
  final useOnline = OnlineLinkCheck.active && OnlineLinkCheck.addressToCheck(uri) != null;
  final online = ValueNotifier<OnlineCheckResult?>(null);
  var dialogClosed = false;
  if (useOnline) {
    unawaited(OnlineLinkCheck.check(uri).then((result) {
      if (!dialogClosed) online.value = result;
    }));
  }

  final proceed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final text = Theme.of(dialogContext).textTheme;
      return ValueListenableBuilder<OnlineCheckResult?>(
        valueListenable: online,
        builder: (dialogContext, onlineResult, _) {
          final flagged = onlineResult?.verdict == OnlineVerdict.flagged;
          final level = flagged ? LinkLevel.danger : assessment.level;
          final hasReasons = reasons.isNotEmpty || flagged;
          return AlertDialog(
            title: Text(s.t('safety.openLinkTitle')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _VerdictBanner(
                    level: level,
                    label: flagged
                        ? s.t('safety.verdictFlagged')
                        : switch (assessment.level) {
                            LinkLevel.none => s.t('safety.verdictNone'),
                            LinkLevel.caution => s.t('safety.verdictCaution'),
                            LinkLevel.danger => s.t('safety.verdictDanger'),
                          },
                    note: flagged ? s.t('safety.onlineFlaggedNote') : s.t('safety.verdictNote'),
                  ),
                  if (useOnline && !flagged) ...[
                    const SizedBox(height: 8),
                    _OnlineStatus(result: onlineResult),
                  ],
                  const SizedBox(height: 12),
                  Text(s.t('safety.goingTo'), style: text.labelMedium),
                  const SizedBox(height: 2),
                  Text(
                    uri.host,
                    style: text.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  if (rest.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        rest,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall,
                      ),
                    ),
                  if (reasons.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    WarningBox(messages: reasons),
                  ],
                  if (LinkSafety.looksLikePayment(uri)) ...[
                    const SizedBox(height: 12),
                    InfoBox(message: s.t('safety.stickerTip')),
                  ],
                ],
              ),
            ),
            // For a likely trick the safe choice (Cancel) is the prominent
            // button and opening is the small red one.
            actions: level == LinkLevel.danger
                ? [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(dialogContext).colorScheme.error,
                      ),
                      child: Text(s.t('safety.openAnyway')),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: Text(s.t('common.cancel')),
                    ),
                  ]
                : [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: Text(s.t('common.cancel')),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      style: hasReasons
                          ? FilledButton.styleFrom(
                              backgroundColor: Theme.of(dialogContext).colorScheme.error,
                            )
                          : null,
                      child: Text(
                        hasReasons ? s.t('safety.openAnyway') : s.t('common.open'),
                      ),
                    ),
                  ],
          );
        },
      );
    },
  );
  dialogClosed = true;

  if (proceed != true || !context.mounted) return;
  await _launch(context, uri, s.t('safety.noApp'));
}

/// One quiet line under the verdict banner about the optional online check:
/// working, nothing found, or not available. (A match is shown by the banner.)
class _OnlineStatus extends StatelessWidget {
  final OnlineCheckResult? result;

  const _OnlineStatus({required this.result});

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final style = Theme.of(context).textTheme.bodySmall;
    final Widget leading;
    final String message;
    switch (result?.verdict) {
      case null:
        leading = const SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2),
        );
        message = s.t('safety.onlineChecking');
      case OnlineVerdict.clear:
        leading = const Icon(Icons.travel_explore, size: 16);
        message = s.t('safety.onlineClear');
      case OnlineVerdict.unavailable:
        leading = const Icon(Icons.cloud_off_outlined, size: 16);
        message = s.t('safety.onlineUnavailable');
      case OnlineVerdict.flagged:
        return const SizedBox.shrink();
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(top: 2), child: leading),
        const SizedBox(width: 8),
        Expanded(child: Text(message, style: style)),
      ],
    );
  }
}

/// Last chance before a payment app opens: says who is being paid and how
/// much, and repeats that scanning a code is never how you receive money.
Future<void> confirmAndOpenPayment(
  BuildContext context,
  Uri uri,
  PaymentInfo info,
) async {
  final s = AppStrings.of(context);
  final who = info.payeeName ?? info.payeeId ?? s.t('safety.payWho');
  final amount = info.amountLabel;

  final proceed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(s.t('safety.payTitle')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              amount == null
                  ? s.t('safety.payNoAmount', {'who': who})
                  : s.t('safety.payAmount', {'who': who, 'amount': amount}),
              style: Theme.of(dialogContext).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            WarningBox(messages: [s.t(info.warningKey)]),
            const SizedBox(height: 10),
            InfoBox(message: s.t('safety.stickerTip')),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(s.t('common.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(s.t('safety.iWantToPay')),
        ),
      ],
    ),
  );

  if (proceed != true || !context.mounted) return;
  await _launch(context, uri, s.t('safety.noPaymentApp'));
}

/// The headline of the "Open this link?" dialog: a colour, an icon and one
/// line saying how the on-device check came out, with a reminder that the
/// check is not a guarantee.
class _VerdictBanner extends StatelessWidget {
  final LinkLevel level;
  final String label;
  final String note;

  const _VerdictBanner({
    required this.level,
    required this.label,
    required this.note,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (Color color, IconData icon) = switch (level) {
      LinkLevel.none => (scheme.primary, Icons.check_circle_outline),
      LinkLevel.caution => (Colors.orange.shade800, Icons.warning_amber_rounded),
      LinkLevel.danger => (scheme.error, Icons.gpp_bad_outlined),
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Color.alphaBlend(color.withAlpha(30), scheme.surface),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(120)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(color: color, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 2),
                Text(note, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
