import 'package:flutter/material.dart';
import '../l10n/app_strings.dart';
import '../services/export_service.dart';
import '../services/pro_service.dart';
import '../utils/pdf_sheets.dart';
import '../widgets/pro_gate.dart';

/// Paste a list of texts or links and get a printable PDF with one QR code
/// for each (for example table numbers, shelf labels or name tags).
class PrintSheetScreen extends StatefulWidget {
  const PrintSheetScreen({super.key});

  @override
  State<PrintSheetScreen> createState() => _PrintSheetScreenState();
}

class _PrintSheetScreenState extends State<PrintSheetScreen> {
  static const _freeLimit = 12;
  static const _proLimit = 200;

  final _controller = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Shorthand for translated text in this screen.
  String _t(String key, [Map<String, Object?> args = const {}]) =>
      AppStrings.of(context).t(key, args);

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _create() async {
    final items = SheetItem.parse(_controller.text);
    if (items.isEmpty) {
      _snack(_t('sheet.emptyInput'));
      return;
    }
    final isPro = ProService.isPro.value;
    final limit = isPro ? _proLimit : _freeLimit;
    if (items.length > limit) {
      if (isPro) {
        _snack(_t('sheet.limitProUser', {'limit': _proLimit, 'count': items.length}));
      } else {
        await showProRequired(
          context,
          feature: _t('sheet.limitPro', {'limit': _proLimit, 'free': _freeLimit}),
        );
      }
      return;
    }
    if (!await unlockOrWatchAd(context, feature: AppStrings.of(context).t('feature.print'))) {
      return;
    }
    if (!mounted) return;

    final valid = items.where((i) => PdfSheets.canEncode(i.value)).toList();
    final skipped = items.length - valid.length;
    if (valid.isEmpty) {
      _snack(_t('sheet.noneFit'));
      return;
    }

    setState(() => _busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 50)); // let the spinner show
    try {
      final bytes = await PdfSheets.qrGrid(valid);
      await ExportService.shareBytesFile(
        bytes,
        baseName: 'qr-toolkit-sheet',
        extension: 'pdf',
        mimeType: 'application/pdf',
      );
      if (skipped > 0) {
        _snack(_t('sheet.skipped', {'count': skipped}));
      }
    } catch (_) {
      _snack(_t('gen.couldNotCreatePdf'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final count = SheetItem.parse(_controller.text).length;
    final pages = (count / 12).ceil();
    return Scaffold(
      appBar: AppBar(title: Text(_t('sheet.title'))),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _t('sheet.intro'),
              style: text.bodyMedium,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              minLines: 8,
              maxLines: 14,
              keyboardType: TextInputType.multiline,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: 'Table 1, https://example.com/menu?t=1\n'
                    'Table 2, https://example.com/menu?t=2\n'
                    'https://example.com',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Text(
              count == 0
                  ? _t('sheet.countNone', {'free': _freeLimit, 'limit': _proLimit})
                  : _t('sheet.count', {
                      'count': count,
                      'pages': pages,
                      'free': _freeLimit,
                      'limit': _proLimit,
                    }),
              style: text.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              _t('sheet.captionNote'),
              style: text.bodySmall,
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy || count == 0 ? null : _create,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.picture_as_pdf_outlined),
                label: Text(_busy ? _t('sheet.creating') : _t('gen.createPdf')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
