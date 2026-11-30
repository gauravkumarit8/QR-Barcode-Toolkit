import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n/app_strings.dart';

/// A short "how QR scams work" sheet. Shown once on first launch, and again
/// whenever the user opens Settings > Scam safety tips.
class ScamTipsSheet {
  static const _seenKey = 'scam_tips_seen_v1';

  static Future<void> showOnce(BuildContext context) async {
    var seen = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      seen = prefs.getBool(_seenKey) ?? false;
    } catch (_) {
      // If storage fails, skip the sheet rather than risk showing it every launch.
    }
    if (seen) return;

    // Give the first screen (and any consent form) a moment to settle.
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    if (!context.mounted) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_seenKey, true);
    } catch (_) {}
    if (!context.mounted) return;
    await show(context);
  }

  static Future<void> show(BuildContext context) {
    final s = AppStrings.of(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.t('tips.title'),
                style: Theme.of(sheetContext)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              _Tip(icon: Icons.link, text: s.t('tips.hidden')),
              _Tip(icon: Icons.layers_outlined, text: s.t('tips.stickers')),
              _Tip(icon: Icons.payments_outlined, text: s.t('tips.pay')),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: Text(s.t('common.gotIt')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  final IconData icon;
  final String text;

  const _Tip({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 14),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyLarge)),
        ],
      ),
    );
  }
}
