import 'dart:typed_data';
import 'package:barcode/barcode.dart' as bc;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// One code on a printable sheet: the text inside the code, and the caption
/// printed under it.
class SheetItem {
  final String label;
  final String value;

  const SheetItem(this.label, this.value);

  /// Reads pasted text, one code per line. A caption can be put before the
  /// first comma ("Table 1, https://example.com/menu?t=1"). A line without a
  /// caption is printed under its own text. Blank lines are skipped.
  ///
  /// A short word before a comma is always taken as a caption, so a plain
  /// text like "Hello, world" becomes the caption "Hello" for the text "world".
  static List<SheetItem> parse(String text) {
    final items = <SheetItem>[];
    for (final raw in text.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final comma = line.indexOf(',');
      if (comma > 0 && comma <= 30) {
        final before = line.substring(0, comma).trim();
        final after = line.substring(comma + 1).trim();
        final looksLikeData = before.contains('://') || before.contains('.') || before.contains('@');
        if (before.isNotEmpty && after.isNotEmpty && !looksLikeData) {
          items.add(SheetItem(before, after));
          continue;
        }
      }
      items.add(SheetItem(line, line));
    }
    return items;
  }

  /// The most codes one series may add (the Pro sheet limit).
  static const maxSeries = 200;

  /// Lines for a numbered series, ready to put in the sheet's text box: for
  /// example text "https://example.com/menu?t=#" and caption "Table #" from 1
  /// to 3 give "Table 1, https://example.com/menu?t=1" and so on.
  ///
  /// A "#" in [text] or [caption] becomes the number; without one the number
  /// is added at the end of [text]. [digits] pads with leading zeros (3 gives
  /// 007). Returns an empty list when the input is not usable: no text, a
  /// start above the end, a negative start, or more than [maxSeries] codes.
  /// A caption the sheet could not read back as a caption (see [parse]) is
  /// left out, and the code is then printed under its own text.
  static List<String> series({
    String caption = '',
    required String text,
    required int from,
    required int to,
    int digits = 0,
  }) {
    final body = text.trim();
    if (body.isEmpty || from < 0 || to < from || to - from + 1 > maxSeries) {
      return const [];
    }
    final pad = digits.clamp(0, 9).toInt();
    final lines = <String>[];
    for (var n = from; n <= to; n++) {
      final number = n.toString().padLeft(pad, '0');
      final value = body.contains('#') ? body.replaceAll('#', number) : '$body$number';
      final label = caption.trim().replaceAll('#', number);
      lines.add(_captionUsable(label) ? '$label, $value' : value);
    }
    return lines;
  }

  /// A caption works only if [parse] will take the text before the comma as a
  /// caption: short, and not looking like a link, address or e-mail.
  static bool _captionUsable(String label) =>
      label.isNotEmpty &&
      label.length <= 29 &&
      !label.contains(',') &&
      !label.contains('.') &&
      !label.contains('@') &&
      !label.contains('://');
}

/// Builds printable PDFs. The codes are drawn as vector shapes, so they stay
/// sharp at any print size, and nothing is sent anywhere.
///
/// The standard PDF fonts only cover Latin letters, so captions in other
/// scripts are left out instead of printing as empty boxes.
class PdfSheets {
  static const _cellWidth = 170.0;
  static const _cellHeight = 184.0;

  static bc.Barcode _qr() =>
      bc.Barcode.qrCode(errorCorrectLevel: bc.BarcodeQRCorrectionLevel.medium);

  /// True when [value] fits in a QR code.
  static bool canEncode(String value) {
    if (value.isEmpty) return false;
    try {
      _qr().make(value, width: 10, height: 10).toList();
      return true;
    } catch (_) {
      return false;
    }
  }

  static bool _latin(String s) => s.runes.every((r) => r <= 0xFF);

  static String _clip(String s, int max) => s.length <= max ? s : '${s.substring(0, max - 1)}...';

  /// A4 pages of QR codes with captions, 3 across and 4 down (12 per page).
  static Future<Uint8List> qrGrid(List<SheetItem> items) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => [
          pw.Wrap(children: [for (final item in items) _cell(item)]),
        ],
      ),
    );
    return doc.save();
  }

  static pw.Widget _cell(SheetItem item) {
    final caption = _latin(item.label) ? _clip(item.label, 48) : '';
    return pw.Container(
      width: _cellWidth,
      height: _cellHeight,
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey400, width: 0.5),
      ),
      child: pw.Column(
        mainAxisAlignment: pw.MainAxisAlignment.center,
        children: [
          pw.Container(
            color: PdfColors.white,
            padding: const pw.EdgeInsets.all(6),
            child: pw.BarcodeWidget(
              barcode: _qr(),
              data: item.value,
              width: 110,
              height: 110,
            ),
          ),
          pw.SizedBox(height: 6),
          pw.Text(
            caption,
            textAlign: pw.TextAlign.center,
            maxLines: 2,
            style: const pw.TextStyle(fontSize: 10),
          ),
        ],
      ),
    );
  }

  /// One A4 page: a large code that joins a Wi-Fi network, the network name
  /// and (optionally) the password, ready to print and put on a wall or table.
  static Future<Uint8List> wifiSign({
    required String qrData,
    required String ssid,
    String? password,
  }) async {
    final doc = pw.Document();
    final showSsid = ssid.isNotEmpty && _latin(ssid);
    final printablePassword =
        (password != null && password.isNotEmpty && _latin(password)) ? password : null;
    const label = pw.TextStyle(fontSize: 13, color: PdfColors.grey700);
    const value = pw.TextStyle(fontSize: 26, fontWeight: pw.FontWeight.bold);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        build: (context) => pw.Center(
          child: pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            children: [
              pw.Text(
                'Scan to join our Wi-Fi',
                style: const pw.TextStyle(fontSize: 34, fontWeight: pw.FontWeight.bold),
              ),
              pw.SizedBox(height: 28),
              pw.Container(
                color: PdfColors.white,
                padding: const pw.EdgeInsets.all(14),
                child: pw.BarcodeWidget(
                  barcode: _qr(),
                  data: qrData,
                  width: 320,
                  height: 320,
                ),
              ),
              pw.SizedBox(height: 28),
              if (showSsid) ...[
                pw.Text('Network', style: label),
                pw.Text(ssid, style: value),
                pw.SizedBox(height: 14),
              ],
              if (printablePassword != null) ...[
                pw.Text('Password', style: label),
                pw.Text(printablePassword, style: value),
                pw.SizedBox(height: 14),
              ],
              pw.SizedBox(height: 10),
              pw.Text(
                "Open your phone's camera and point it at the code.",
                style: const pw.TextStyle(fontSize: 14, color: PdfColors.grey700),
              ),
            ],
          ),
        ),
      ),
    );
    return doc.save();
  }
}
