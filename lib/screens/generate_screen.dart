import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:barcode_widget/barcode_widget.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../models/history_item.dart';
import '../l10n/app_strings.dart';
import '../services/export_service.dart';
import '../services/review_prompt.dart';
import '../services/share_service.dart';
import '../services/history_service.dart';
import '../services/pro_service.dart';
import '../utils/code_payloads.dart';
import '../utils/event_payload.dart';
import '../utils/pdf_sheets.dart';
import '../utils/pix_payload.dart';
import '../utils/sepa_payload.dart';
import 'print_sheet_screen.dart';
import '../utils/qr_style.dart';
import '../utils/scan_content.dart';
import '../utils/svg_export.dart';
import '../utils/upi_link.dart';
import '../widgets/pro_gate.dart';

enum _GenType { text, url, wifi, phone, upi, pix, sepa, email, sms, whatsapp, location, contact, event, barcode }

enum _WifiEncryption { wpa, wep, none }

enum _BarcodeFormat {
  code128, ean13, ean8, upcA, upcE, code39, code93, codabar, itf, itf14,
  // 2D codes: Data Matrix and Aztec are square, PDF417 is wide.
  dataMatrix, pdf417, aztec,
}

class GenerateScreen extends StatefulWidget {
  final ValueNotifier<String?> regeneratePrefill;

  const GenerateScreen({super.key, required this.regeneratePrefill});

  @override
  State<GenerateScreen> createState() => _GenerateScreenState();
}

class _GenerateScreenState extends State<GenerateScreen> {
  final _historyService = HistoryService();
  final _previewKey = GlobalKey();

  _GenType _selected = _GenType.text;

  final _textController = TextEditingController();
  final _urlController = TextEditingController();
  final _phoneController = TextEditingController();
  final _ssidController = TextEditingController();
  final _passwordController = TextEditingController();
  final _barcodeValueController = TextEditingController();
  final _upiIdController = TextEditingController();
  final _upiNameController = TextEditingController();
  final _upiAmountController = TextEditingController();
  final _upiNoteController = TextEditingController();
  final _pixKeyController = TextEditingController();
  final _pixNameController = TextEditingController();
  final _pixCityController = TextEditingController();
  final _pixAmountController = TextEditingController();
  final _pixMessageController = TextEditingController();
  final _sepaNameController = TextEditingController();
  final _sepaIbanController = TextEditingController();
  final _sepaBicController = TextEditingController();
  final _sepaAmountController = TextEditingController();
  final _sepaReferenceController = TextEditingController();
  final _emailController = TextEditingController();
  final _emailSubjectController = TextEditingController();
  final _emailBodyController = TextEditingController();
  final _smsNumberController = TextEditingController();
  final _smsMessageController = TextEditingController();
  final _waNumberController = TextEditingController();
  final _waMessageController = TextEditingController();
  final _locationController = TextEditingController();
  final _contactNameController = TextEditingController();
  final _contactPhoneController = TextEditingController();
  final _contactEmailController = TextEditingController();
  final _contactOrgController = TextEditingController();
  final _contactWebsiteController = TextEditingController();

  // Event (calendar) code. The start is the next full hour and the event
  // lasts an hour until the person changes it.
  final _eventTitleController = TextEditingController();
  final _eventLocationController = TextEditingController();
  final _eventDescriptionController = TextEditingController();
  bool _eventAllDay = false;
  DateTime _eventStart = _nextFullHour();
  DateTime _eventEnd = _nextFullHour().add(const Duration(hours: 1));

  static DateTime _nextFullHour() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, now.hour + 1);
  }

  _WifiEncryption _wifiEncryption = _WifiEncryption.wpa;
  bool _wifiHidden = false;

  // QR style (Pro). Colours are 0xAARRGGBB integers, see QrStyleRules.
  int _fgArgb = QrStyleRules.defaultForeground;
  int _bgArgb = QrStyleRules.defaultBackground;
  bool _rounded = false; // shape of the dots
  bool _roundedCorners = false; // shape of the three big corner squares
  bool _frameOn = false; // a border with text ("SCAN ME") around the code
  final _frameTextController = TextEditingController();
  Uint8List? _logoBytes;
  _BarcodeFormat _barcodeFormat = _BarcodeFormat.code128;

  bool _saving = false;

  @override
  void initState() {
    super.initState();
    widget.regeneratePrefill.addListener(_onRegeneratePrefill);
    // This screen is built the first time it is opened. If that is because
    // History asked to re-generate a code, the value was set before this
    // screen existed, so the listener alone would never see it.
    if (widget.regeneratePrefill.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onRegeneratePrefill();
      });
    }
  }

  @override
  void dispose() {
    widget.regeneratePrefill.removeListener(_onRegeneratePrefill);
    _textController.dispose();
    _urlController.dispose();
    _phoneController.dispose();
    _ssidController.dispose();
    _passwordController.dispose();
    _barcodeValueController.dispose();
    _upiIdController.dispose();
    _upiNameController.dispose();
    _upiAmountController.dispose();
    _upiNoteController.dispose();
    _pixKeyController.dispose();
    _pixNameController.dispose();
    _pixCityController.dispose();
    _pixAmountController.dispose();
    _pixMessageController.dispose();
    _sepaNameController.dispose();
    _sepaIbanController.dispose();
    _sepaBicController.dispose();
    _sepaAmountController.dispose();
    _sepaReferenceController.dispose();
    _emailController.dispose();
    _emailSubjectController.dispose();
    _emailBodyController.dispose();
    _smsNumberController.dispose();
    _smsMessageController.dispose();
    _waNumberController.dispose();
    _waMessageController.dispose();
    _frameTextController.dispose();
    _locationController.dispose();
    _contactNameController.dispose();
    _contactPhoneController.dispose();
    _contactEmailController.dispose();
    _contactOrgController.dispose();
    _contactWebsiteController.dispose();
    _eventTitleController.dispose();
    _eventLocationController.dispose();
    _eventDescriptionController.dispose();
    super.dispose();
  }

  void _onRegeneratePrefill() {
    final value = widget.regeneratePrefill.value;
    if (value == null) return;
    // A UPI pay link goes back into the UPI form. A "collect" request does
    // not: this generator only makes pay links, so it stays as plain text.
    final scanned = ScanContent.parse(value).payment;
    final upi = (scanned != null &&
            scanned.scheme == 'upi' &&
            !scanned.isCollectRequest &&
            scanned.payeeId != null)
        ? scanned
        : null;
    setState(() {
      if (upi != null) {
        _selected = _GenType.upi;
        _upiIdController.text = upi.payeeId!;
        _upiNameController.text = upi.payeeName ?? '';
        _upiAmountController.text = upi.amount ?? '';
        _upiNoteController.text = upi.note ?? '';
      } else {
        _selected = _GenType.text;
        _textController.text = value;
      }
    });
    widget.regeneratePrefill.value = null;
  }

  String get _qrData {
    switch (_selected) {
      case _GenType.text:
        return _textController.text;
      case _GenType.url:
        return CodePayloads.normalizeUrl(_urlController.text);
      case _GenType.phone:
        return CodePayloads.tel(_phoneController.text);
      case _GenType.wifi:
        if (_ssidController.text.isEmpty) return '';
        final enc = switch (_wifiEncryption) {
          _WifiEncryption.wpa => 'WPA',
          _WifiEncryption.wep => 'WEP',
          _WifiEncryption.none => 'nopass',
        };
        final password = enc == 'nopass'
            ? ''
            : 'P:${_escapeWifi(_passwordController.text)};';
        return 'WIFI:T:$enc;S:${_escapeWifi(_ssidController.text)};${password}H:$_wifiHidden;;';
      case _GenType.upi:
        return UpiLink.build(
              vpa: _upiIdController.text,
              name: _upiNameController.text,
              amount: _upiAmountController.text,
              note: _upiNoteController.text,
            ) ??
            '';
      case _GenType.pix:
        return PixPayload.build(
              key: _pixKeyController.text,
              name: _pixNameController.text,
              city: _pixCityController.text,
              amount: _pixAmountController.text,
              message: _pixMessageController.text,
            ) ??
            '';
      case _GenType.sepa:
        return SepaPayload.build(
              name: _sepaNameController.text,
              iban: _sepaIbanController.text,
              bic: _sepaBicController.text,
              amount: _sepaAmountController.text,
              reference: _sepaReferenceController.text,
            ) ??
            '';
      case _GenType.email:
        return CodePayloads.mailto(
          address: _emailController.text,
          subject: _emailSubjectController.text,
          body: _emailBodyController.text,
        );
      case _GenType.sms:
        return CodePayloads.smsto(
          number: _smsNumberController.text,
          message: _smsMessageController.text,
        );
      case _GenType.whatsapp:
        return CodePayloads.whatsapp(
          number: _waNumberController.text,
          message: _waMessageController.text,
        );
      case _GenType.location:
        return CodePayloads.geo(_locationController.text);
      case _GenType.contact:
        return CodePayloads.contactVCard(
          name: _contactNameController.text,
          phone: _contactPhoneController.text,
          email: _contactEmailController.text,
          organization: _contactOrgController.text,
          website: _contactWebsiteController.text,
        );
      case _GenType.event:
        return EventPayload.build(
          title: _eventTitleController.text,
          start: _eventStart,
          end: _eventEnd,
          allDay: _eventAllDay,
          location: _eventLocationController.text,
          description: _eventDescriptionController.text,
        );
      case _GenType.barcode:
        return _barcodeValueController.text;
    }
  }

  /// Wi-Fi QR format: backslash-escape \ ; , : and " so a password such as
  /// "pa;ss" doesn't corrupt the code (phones would read the wrong password).
  String _escapeWifi(String v) =>
      v.replaceAllMapped(RegExp(r'[\\;,:"]'), (m) => '\\${m[0]}');

  bool get _barcodeNeedsDigits =>
      _barcodeFormat == _BarcodeFormat.ean13 ||
      _barcodeFormat == _BarcodeFormat.ean8 ||
      _barcodeFormat == _BarcodeFormat.upcA ||
      _barcodeFormat == _BarcodeFormat.upcE ||
      _barcodeFormat == _BarcodeFormat.itf ||
      _barcodeFormat == _BarcodeFormat.itf14;

  String get _barcodeHint => switch (_barcodeFormat) {
        _BarcodeFormat.code128 => _t('gen.hintCode128'),
        _BarcodeFormat.ean13 => _t('gen.hintEan13'),
        _BarcodeFormat.ean8 => _t('gen.hintEan8'),
        _BarcodeFormat.upcA => _t('gen.hintUpcA'),
        _BarcodeFormat.upcE => _t('gen.hintUpcE'),
        _BarcodeFormat.code39 => _t('gen.hintCode39'),
        _BarcodeFormat.code93 => _t('gen.hintCode39'),
        _BarcodeFormat.codabar => _t('gen.hintCodabar'),
        _BarcodeFormat.itf => _t('gen.hintItf'),
        _BarcodeFormat.itf14 => _t('gen.hintItf14'),
        _BarcodeFormat.dataMatrix ||
        _BarcodeFormat.pdf417 ||
        _BarcodeFormat.aztec =>
          _t('gen.hint2d'),
      };

  /// Data Matrix, PDF417 and Aztec: drawn without the human-readable text and
  /// (except PDF417) in a square.
  bool get _barcodeIs2d =>
      _barcodeFormat == _BarcodeFormat.dataMatrix ||
      _barcodeFormat == _BarcodeFormat.pdf417 ||
      _barcodeFormat == _BarcodeFormat.aztec;

  /// Preview size: wide for linear codes and PDF417, square for the rest.
  Size get _barcodeSize => switch (_barcodeFormat) {
        _BarcodeFormat.dataMatrix || _BarcodeFormat.aztec => const Size(200, 200),
        _BarcodeFormat.pdf417 => const Size(260, 110),
        _ => const Size(250, 120),
      };

  bool get _hasData => _selected == _GenType.barcode
      ? _barcodeValueController.text.isNotEmpty
      : _qrData.isNotEmpty;

  Barcode get _barcode => switch (_barcodeFormat) {
        _BarcodeFormat.code128 => Barcode.code128(),
        _BarcodeFormat.ean13 => Barcode.ean13(),
        _BarcodeFormat.ean8 => Barcode.ean8(),
        _BarcodeFormat.upcA => Barcode.upcA(),
        _BarcodeFormat.upcE => Barcode.upcE(),
        _BarcodeFormat.code39 => Barcode.code39(),
        _BarcodeFormat.code93 => Barcode.code93(),
        _BarcodeFormat.codabar => Barcode.codabar(),
        _BarcodeFormat.itf => Barcode.itf(),
        _BarcodeFormat.itf14 => Barcode.itf14(),
        _BarcodeFormat.dataMatrix => Barcode.dataMatrix(),
        _BarcodeFormat.pdf417 => Barcode.pdf417(),
        _BarcodeFormat.aztec => Barcode.aztec(),
      };

  /// [targetWidth] (in pixels) is for print-quality export: the preview is
  /// vector-drawn, so rendering it at a higher scale gives a sharp image
  /// instead of an enlarged blurry one.
  /// True when the QR code differs from plain black on white squares.
  /// Linear barcodes are never styled.
  bool get _styleActive =>
      _selected != _GenType.barcode &&
      !QrStyleRules.isDefault(
        foreground: _fgArgb,
        background: _bgArgb,
        rounded: _rounded,
        roundedCorners: _roundedCorners,
        framed: _frameOn,
        hasLogo: _logoBytes != null,
      );

  int get _errorLevel {
    final level = QrStyleRules.ecLevel(styled: _styleActive, hasLogo: _logoBytes != null);
    return switch (level) {
      QrEcLevel.low => QrErrorCorrectLevel.L,
      QrEcLevel.medium => QrErrorCorrectLevel.M,
      QrEcLevel.high => QrErrorCorrectLevel.H,
    };
  }

  /// Puts the code inside a border with a text bar underneath (default
  /// "SCAN ME"), when the frame option is on. The frame is part of the
  /// preview, so PNG export and print-quality export include it. SVG export
  /// stays plain.
  Widget _wrapFrame(Widget code) {
    if (!_frameOn) return code;
    final fg = Color(_fgArgb);
    final bg = Color(_bgArgb);
    final typed = _frameTextController.text.trim();
    final label = typed.isEmpty ? _t('gen.scanMeText') : typed;
    return Container(
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: fg, width: 4),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Plenty of light margin around the code, so scanners can find it.
          Padding(padding: const EdgeInsets.all(18), child: code),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            decoration: BoxDecoration(
              color: fg,
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10)),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: bg,
                fontSize: 20,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickLogo() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 256,
        maxHeight: 256,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() => _logoBytes = bytes);
    } catch (_) {
      _snack(_t('gen.couldNotOpenImage'));
    }
  }

  Future<Uint8List?> _capturePreviewPng({double? targetWidth}) async {
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          _previewKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        debugPrint('QR capture: no RenderRepaintBoundary found at preview key');
        return null;
      }
      final ratio = targetWidth == null ? 3.0 : targetWidth / boundary.size.width;
      final image = await boundary.toImage(pixelRatio: ratio);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData?.buffer.asUint8List();
      if (bytes == null || bytes.isEmpty) {
        debugPrint('QR capture: toByteData returned null/empty');
        return null;
      }
      return bytes;
    } catch (e) {
      debugPrint('QR capture failed: $e');
      return null;
    }
  }

  Future<void> _savePng() async {
    if (!_hasData) return;
    if (_styleActive && !await unlockOrWatchAd(context, feature: AppStrings.of(context).t('feature.styled'))) return;
    if (!mounted) return;
    setState(() => _saving = true);
    final bytes = await _capturePreviewPng();
    if (!mounted) return;
    setState(() => _saving = false);

    if (bytes == null) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_t('gen.couldNotSaveImage'))));
      }
      return;
    }

    var ok = true;
    try {
      await Gal.putImageBytes(
        bytes,
        name: 'qr_${DateTime.now().millisecondsSinceEpoch}',
      );
    } catch (_) {
      ok = false;
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ok ? _t('gen.savedToGallery') : _t('gen.saveFailed'))),
      );
    }
    if (ok) ReviewPrompt.recordPositiveAction();
  }

  Future<void> _share() async {
    if (!_hasData) return;
    if (_styleActive && !await unlockOrWatchAd(context, feature: AppStrings.of(context).t('feature.styled'))) return;
    if (!mounted) return;
    final bytes = await _capturePreviewPng();
    final shareText = _selected == _GenType.barcode ? _barcodeValueController.text : _qrData;
    if (bytes == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_t('gen.shareTextOnly'))),
        );
      }
      await ShareService.text(shareText);
      return;
    }
    await ShareService.files(
      [XFile.fromData(bytes, name: 'code.png', mimeType: 'image/png')],
      text: shareText,
    );
    ReviewPrompt.recordPositiveAction();
  }

  /// Shorthand for translated text in this screen.
  String _t(String key, [Map<String, Object?> args = const {}]) =>
      AppStrings.of(context).t(key, args);

  /// Field checks return a translation key (or null when the value is fine).
  String? _err(String? key) => key == null ? null : _t(key);

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openPrintSheet() async {
    final isPro = ProService.isPro.value;
    const proChip = Chip(label: Text('Pro'), visualDensity: VisualDensity.compact);
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Text(
                _t('gen.printQuality'),
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: Text(_t('gen.highResPng')),
              subtitle: Text(_t('gen.highResPngSub')),
              trailing: isPro ? null : proChip,
              onTap: () {
                Navigator.pop(sheetContext);
                _saveHighResPng();
              },
            ),
            ListTile(
              leading: const Icon(Icons.draw_outlined),
              title: Text(_t('gen.svgVector')),
              subtitle: Text(_t('gen.svgVectorSub')),
              trailing: isPro ? null : proChip,
              onTap: () {
                Navigator.pop(sheetContext);
                _exportSvg();
              },
            ),
            if (_selected == _GenType.wifi)
              ListTile(
                leading: const Icon(Icons.wifi),
                title: Text(_t('gen.wifiSignPdf')),
                subtitle: Text(_t('gen.wifiSignPdfSub')),
                trailing: isPro ? null : proChip,
                onTap: () {
                  Navigator.pop(sheetContext);
                  _makeWifiSign();
                },
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Text(
                _t('gen.marginNote'),
                style: Theme.of(sheetContext).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A printable A4 page with a big Wi-Fi code, the network name and,
  /// if the user wants, the password.
  Future<void> _makeWifiSign() async {
    if (_selected != _GenType.wifi || !_hasData) return;
    final hasPassword =
        _wifiEncryption != _WifiEncryption.none && _passwordController.text.isNotEmpty;
    var showPassword = hasPassword;
    if (hasPassword) {
      final go = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(_t('gen.wifiSignTitle')),
            content: CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: showPassword,
              onChanged: (v) => setDialogState(() => showPassword = v ?? false),
              title: Text(_t('gen.printPassword')),
              subtitle: Text(_t('gen.printPasswordSub')),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(_t('common.cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(_t('gen.createPdf')),
              ),
            ],
          ),
        ),
      );
      if (go != true || !mounted) return;
    }
    if (!await unlockOrWatchAd(context, feature: AppStrings.of(context).t('feature.print'))) return;
    if (!mounted) return;
    try {
      final bytes = await PdfSheets.wifiSign(
        qrData: _qrData,
        ssid: _ssidController.text,
        password: showPassword ? _passwordController.text : null,
        title: _t('pdf.wifiTitle'),
        networkLabel: _t('pdf.network'),
        passwordLabel: _t('pdf.password'),
        hint: _t('pdf.wifiHint'),
      );
      await ExportService.shareBytesFile(
        bytes,
        baseName: 'qr-toolkit-wifi-sign',
        extension: 'pdf',
        mimeType: 'application/pdf',
      );
    } catch (_) {
      _snack(_t('gen.couldNotCreatePdf'));
    }
  }

  Future<void> _saveHighResPng() async {
    if (!_hasData) return;
    if (!await unlockOrWatchAd(context, feature: AppStrings.of(context).t('feature.print'))) return;
    if (!mounted) return;
    setState(() => _saving = true);
    final bytes = await _capturePreviewPng(targetWidth: 2048);
    if (mounted) setState(() => _saving = false);
    if (bytes == null) {
      _snack(_t('gen.couldNotCreateImage'));
      return;
    }
    var ok = true;
    try {
      await Gal.putImageBytes(
        bytes,
        name: 'qr_print_${DateTime.now().millisecondsSinceEpoch}',
      );
    } catch (_) {
      ok = false;
    }
    _snack(ok ? _t('gen.savedPrintImage') : _t('gen.saveFailed'));
    if (ok) ReviewPrompt.recordPositiveAction();
  }

  Future<void> _exportSvg() async {
    if (!_hasData) return;
    if (!await unlockOrWatchAd(context, feature: AppStrings.of(context).t('feature.print'))) return;
    if (!mounted) return;
    final String svg;
    try {
      svg = _selected == _GenType.barcode
          ? (_barcodeIs2d
              ? SvgExport.matrix(
                  _barcode,
                  _barcodeValueController.text,
                  square: _barcodeFormat != _BarcodeFormat.pdf417,
                )
              : SvgExport.linear(_barcode, _barcodeValueController.text))
          : SvgExport.qr(_qrData);
    } on FormatException {
      _snack(_t('gen.tooLong'));
      return;
    } catch (_) {
      _snack(_selected == _GenType.barcode
          ? _t('gen.invalidBarcode')
          : _t('gen.couldNotCreateSvg'));
      return;
    }
    try {
      await ExportService.shareTextFile(
        svg,
        baseName: 'qr-toolkit-code',
        extension: 'svg',
        mimeType: 'image/svg+xml',
      );
    } catch (_) {
      _snack(_t('gen.couldNotShare'));
    }
  }

  Future<void> _saveToHistory() async {
    if (!_hasData) return;
    final value = _selected == _GenType.barcode ? _barcodeValueController.text : _qrData;
    await _historyService.add(HistoryItem(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      type: 'generate',
      value: value,
      timestamp: DateTime.now(),
    ));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_t('scan.savedToHistory'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: _GenType.values.map((type) {
              return ChoiceChip(
                label: Text(_labelFor(type)),
                selected: _selected == type,
                onSelected: (_) => setState(() => _selected = type),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          _buildForm(),
          if (_selected != _GenType.barcode) ...[
            const SizedBox(height: 8),
            _buildStyleSection(),
          ],
          const SizedBox(height: 24),
          Center(
            child: RepaintBoundary(
              key: _previewKey,
              child: Container(
                padding: const EdgeInsets.all(16),
                color: Colors.white,
                child: !_hasData
                    ? SizedBox(
                        height: 200,
                        width: 250,
                        child: Center(child: Text(_t('gen.preview'))),
                      )
                    : _selected == _GenType.barcode
                        ? BarcodeWidget(
                            barcode: _barcode,
                            data: _barcodeValueController.text,
                            width: _barcodeSize.width,
                            height: _barcodeSize.height,
                            drawText: !_barcodeIs2d,
                            errorBuilder: (context, error) => SizedBox(
                              width: _barcodeSize.width,
                              height: _barcodeSize.height,
                              child: Center(
                                child: Text(
                                  _t('gen.invalidFormat'),
                                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          )
                        : _wrapFrame(QrImageView(
                            data: _qrData,
                            version: QrVersions.auto,
                            size: 200,
                            backgroundColor: Color(_bgArgb),
                            errorCorrectionLevel: _errorLevel,
                            eyeStyle: QrEyeStyle(
                              eyeShape: _roundedCorners ? QrEyeShape.circle : QrEyeShape.square,
                              color: Color(_fgArgb),
                            ),
                            dataModuleStyle: QrDataModuleStyle(
                              dataModuleShape:
                                  _rounded ? QrDataModuleShape.circle : QrDataModuleShape.square,
                              color: Color(_fgArgb),
                            ),
                            embeddedImage: _logoBytes == null
                                ? null
                                : ResizeImage(MemoryImage(_logoBytes!), width: 128),
                            embeddedImageStyle: const QrEmbeddedImageStyle(size: Size(44, 44)),
                            errorStateBuilder: (context, error) => SizedBox(
                              width: 200,
                              height: 200,
                              child: Center(
                                child: Text(
                                  _t('gen.tooMuchData'),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          )),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Many "free" QR generators make dynamic codes that stop working
          // when a trial ends. Ours are static: the data is inside the code.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(Icons.all_inclusive, size: 16, color: outline),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    _t('gen.staticNote'),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: outline),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: !_hasData || _saving ? null : _savePng,
                child: Text(_saving ? _t('gen.saving') : _t('gen.savePng')),
              ),
              OutlinedButton(onPressed: !_hasData ? null : _share, child: Text(_t('common.share'))),
              OutlinedButton(
                onPressed: !_hasData ? null : _saveToHistory,
                child: Text(_t('gen.saveToHistory')),
              ),
              OutlinedButton.icon(
                onPressed: !_hasData ? null : _openPrintSheet,
                icon: const Icon(Icons.print_outlined),
                label: Text(_t('gen.printQualityShort')),
              ),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const PrintSheetScreen()),
                ),
                icon: const Icon(Icons.grid_view_outlined),
                label: Text(_t('gen.sheetOfCodes')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStyleSection() {
    final isPro = ProService.isPro.value;
    final labelStyle = Theme.of(context).textTheme.labelLarge;
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 8),
      title: Row(
        children: [
          Text(_t('gen.style')),
          const SizedBox(width: 8),
          if (!isPro)
            const Chip(label: Text('Pro'), visualDensity: VisualDensity.compact),
        ],
      ),
      subtitle: Text(_t('gen.styleSub')),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_t('gen.codeColor'), style: labelStyle),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            for (final c in QrStyleRules.foregrounds)
              _ColorDot(
                argb: c.argb,
                label: c.name,
                selected: _fgArgb == c.argb,
                onTap: () => setState(() => _fgArgb = c.argb),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(_t('gen.background'), style: labelStyle),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            for (final c in QrStyleRules.backgrounds)
              _ColorDot(
                argb: c.argb,
                label: c.name,
                selected: _bgArgb == c.argb,
                onTap: () => setState(() => _bgArgb = c.argb),
              ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(_t('gen.roundedDots')),
          value: _rounded,
          onChanged: (v) => setState(() => _rounded = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(_t('gen.roundedCorners')),
          value: _roundedCorners,
          onChanged: (v) => setState(() => _roundedCorners = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(_t('gen.scanFrame')),
          value: _frameOn,
          onChanged: (v) => setState(() => _frameOn = v),
        ),
        if (_frameOn)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              controller: _frameTextController,
              maxLength: 20,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: _t('gen.frameText'),
                hintText: _t('gen.scanMeText'),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _pickLogo,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text(_logoBytes == null ? _t('gen.addLogo') : _t('gen.changeLogo')),
            ),
            if (_logoBytes != null)
              TextButton(
                onPressed: () => setState(() => _logoBytes = null),
                child: Text(_t('gen.removeLogo')),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          _t('gen.styleNote'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _buildForm() {
    switch (_selected) {
      case _GenType.text:
        return TextField(
          controller: _textController,
          maxLines: 4,
          minLines: 1,
          decoration: InputDecoration(border: OutlineInputBorder(), labelText: _t('gen.typeText')),
          onChanged: (_) => setState(() {}),
        );
      case _GenType.url:
        return TextField(
          controller: _urlController,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'URL',
            hintText: 'example.com',
            helperText: _t('gen.urlHelper'),
          ),
          onChanged: (_) => setState(() {}),
        );
      case _GenType.phone:
        return TextField(
          controller: _phoneController,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(border: OutlineInputBorder(), labelText: _t('gen.fieldPhone')),
          onChanged: (_) => setState(() {}),
        );
      case _GenType.wifi:
        return Column(
          children: [
            TextField(
              controller: _ssidController,
              decoration: InputDecoration(border: OutlineInputBorder(), labelText: _t('gen.ssid')),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passwordController,
              obscureText: true,
              decoration: InputDecoration(border: OutlineInputBorder(), labelText: _t('gen.password')),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<_WifiEncryption>(
              value: _wifiEncryption,
              decoration: InputDecoration(border: OutlineInputBorder(), labelText: _t('gen.encryption')),
              items: [
                DropdownMenuItem(value: _WifiEncryption.wpa, child: Text('WPA/WPA2')),
                DropdownMenuItem(value: _WifiEncryption.wep, child: Text('WEP')),
                DropdownMenuItem(value: _WifiEncryption.none, child: Text(_t('gen.encNone'))),
              ],
              onChanged: (v) => setState(() => _wifiEncryption = v ?? _wifiEncryption),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(_t('gen.hiddenNetwork')),
              value: _wifiHidden,
              onChanged: (v) => setState(() => _wifiHidden = v ?? false),
            ),
          ],
        );
      case _GenType.upi:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _upiIdController,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: 'UPI ID',
                hintText: 'name@bank',
                errorText: _err(UpiLink.vpaError(_upiIdController.text)),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _upiNameController,
              maxLength: UpiLink.nameMax,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _t('gen.payeeName'),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: _upiAmountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: _t('gen.amountRupees'),
                helperText: _t('gen.amountHelper'),
                errorText: _err(UpiLink.amountError(_upiAmountController.text)),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _upiNoteController,
              maxLength: UpiLink.noteMax,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _t('gen.noteOptional'),
              ),
              onChanged: (_) => setState(() {}),
            ),
            Text(
              _t('gen.upiWarning'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
          ],
        );
      case _GenType.pix:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _pixKeyController,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: _t('gen.pixKey'),
                helperText: _t('gen.pixKeyHelper'),
                errorText: _err(PixPayload.keyError(_pixKeyController.text)),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _pixNameController,
              maxLength: PixPayload.nameMax,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _t('gen.receiverName'),
                helperText: _t('gen.receiverNameHelper'),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: _pixCityController,
              maxLength: PixPayload.cityMax,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _t('gen.city'),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: _pixAmountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: _t('gen.amountReais'),
                helperText: _t('gen.amountHelper'),
                errorText: _err(PixPayload.amountError(_pixAmountController.text)),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _pixMessageController,
              maxLength: 40,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _t('gen.messageOptional'),
              ),
              onChanged: (_) => setState(() {}),
            ),
            Text(
              _t('gen.pixWarning'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
          ],
        );
      case _GenType.sepa:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _sepaNameController,
              maxLength: SepaPayload.nameMax,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _t('gen.receiverName'),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: _sepaIbanController,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: 'IBAN',
                errorText: _err(SepaPayload.ibanError(_sepaIbanController.text)),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _sepaBicController,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: _t('gen.bicOptional'),
                helperText: _t('gen.bicHelper'),
                errorText: _err(SepaPayload.bicError(_sepaBicController.text)),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _sepaAmountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: _t('gen.amountEuro'),
                helperText: _t('gen.amountHelper'),
                errorText: _err(SepaPayload.amountError(_sepaAmountController.text)),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _sepaReferenceController,
              maxLength: SepaPayload.textMax,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _t('gen.paymentReference'),
              ),
              onChanged: (_) => setState(() {}),
            ),
            Text(
              _t('gen.sepaWarning'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
          ],
        );
      case _GenType.email:
        return Column(
          children: [
            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: _t('gen.emailAddress'),
                errorText: _err(CodePayloads.emailError(_emailController.text)),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _emailSubjectController,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _t('gen.subjectOptional'),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _emailBodyController,
              maxLines: 4,
              minLines: 1,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _t('gen.messageOptional'),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        );
      case _GenType.sms:
        return Column(
          children: [
            TextField(
              controller: _smsNumberController,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _t('gen.fieldPhone'),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _smsMessageController,
              maxLines: 4,
              minLines: 1,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _t('gen.messageOptional'),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        );
      case _GenType.whatsapp:
        return Column(
          children: [
            TextField(
              controller: _waNumberController,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: _t('gen.whatsappNumber'),
                helperText: _t('gen.whatsappHelper'),
                errorText: _err(CodePayloads.whatsappError(_waNumberController.text)),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _waMessageController,
              maxLines: 4,
              minLines: 1,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _t('gen.messageOptional'),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        );
      case _GenType.location:
        return TextField(
          controller: _locationController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: _t('gen.latLng'),
            hintText: '48.8584, 2.2945',
            helperText: _t('gen.latLngHelper'),
            errorText: _err(CodePayloads.locationError(_locationController.text)),
          ),
          onChanged: (_) => setState(() {}),
        );
      case _GenType.contact:
        return Column(
          children: [
            TextField(
              controller: _contactNameController,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _t('gen.name'),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _contactPhoneController,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _t('gen.phoneOptional'),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _contactEmailController,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: _t('gen.emailOptional'),
                errorText: _err(CodePayloads.emailError(_contactEmailController.text)),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _contactOrgController,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _t('gen.companyOptional'),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _contactWebsiteController,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _t('gen.websiteOptional'),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        );
      case _GenType.event:
        return _buildEventForm();
      case _GenType.barcode:
        return Column(
          children: [
            DropdownButtonFormField<_BarcodeFormat>(
              value: _barcodeFormat,
              decoration: InputDecoration(border: OutlineInputBorder(), labelText: _t('gen.format')),
              items: const [
                DropdownMenuItem(value: _BarcodeFormat.code128, child: Text('Code128')),
                DropdownMenuItem(value: _BarcodeFormat.ean13, child: Text('EAN-13')),
                DropdownMenuItem(value: _BarcodeFormat.ean8, child: Text('EAN-8')),
                DropdownMenuItem(value: _BarcodeFormat.upcA, child: Text('UPC-A')),
                DropdownMenuItem(value: _BarcodeFormat.upcE, child: Text('UPC-E')),
                DropdownMenuItem(value: _BarcodeFormat.code39, child: Text('Code39')),
                DropdownMenuItem(value: _BarcodeFormat.code93, child: Text('Code93')),
                DropdownMenuItem(value: _BarcodeFormat.codabar, child: Text('Codabar')),
                DropdownMenuItem(value: _BarcodeFormat.itf, child: Text('ITF')),
                DropdownMenuItem(value: _BarcodeFormat.itf14, child: Text('ITF-14')),
                DropdownMenuItem(value: _BarcodeFormat.dataMatrix, child: Text('Data Matrix')),
                DropdownMenuItem(value: _BarcodeFormat.pdf417, child: Text('PDF417')),
                DropdownMenuItem(value: _BarcodeFormat.aztec, child: Text('Aztec')),
              ],
              onChanged: (v) => setState(() => _barcodeFormat = v ?? _barcodeFormat),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _barcodeValueController,
              keyboardType:
                  _barcodeNeedsDigits ? TextInputType.number : TextInputType.text,
              inputFormatters:
                  _barcodeNeedsDigits ? [FilteringTextInputFormatter.digitsOnly] : null,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: _t('gen.value'),
                helperText: _barcodeHint,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        );
    }
  }

  // ------------------------------------------------------------ event form

  Future<void> _pickEventDate(bool isStart) async {
    final current = isStart ? _eventStart : _eventEnd;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    _applyEventTime(
      isStart,
      DateTime(picked.year, picked.month, picked.day, current.hour, current.minute),
    );
  }

  Future<void> _pickEventTime(bool isStart) async {
    final current = isStart ? _eventStart : _eventEnd;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (picked == null || !mounted) return;
    _applyEventTime(
      isStart,
      DateTime(current.year, current.month, current.day, picked.hour, picked.minute),
    );
  }

  /// Changing the start moves the end with it, so the event keeps its length
  /// (an hour, or the same number of days for an all-day event).
  void _applyEventTime(bool isStart, DateTime value) {
    setState(() {
      if (!isStart) {
        _eventEnd = value;
        return;
      }
      if (_eventAllDay) {
        final startDay = DateTime(_eventStart.year, _eventStart.month, _eventStart.day);
        final endDay = DateTime(_eventEnd.year, _eventEnd.month, _eventEnd.day);
        final days = (endDay.difference(startDay).inHours / 24).round();
        _eventEnd = DateTime(value.year, value.month, value.day + (days < 0 ? 0 : days),
            _eventEnd.hour, _eventEnd.minute);
      } else {
        final length = _eventEnd.difference(_eventStart);
        _eventEnd = value.add(length > Duration.zero ? length : const Duration(hours: 1));
      }
      _eventStart = value;
    });
  }

  Widget _buildEventForm() {
    final loc = MaterialLocalizations.of(context);
    final use24 = MediaQuery.alwaysUse24HourFormatOf(context);
    String dateText(DateTime d) => loc.formatMediumDate(d);
    String timeText(DateTime d) =>
        loc.formatTimeOfDay(TimeOfDay.fromDateTime(d), alwaysUse24HourFormat: use24);
    final endProblem = EventPayload.endError(
      start: _eventStart,
      end: _eventEnd,
      allDay: _eventAllDay,
    );

    Widget when(String label, DateTime value, bool isStart) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pickEventDate(isStart),
                    icon: const Icon(Icons.calendar_today_outlined, size: 18),
                    label: Text(dateText(value), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
                if (!_eventAllDay) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickEventTime(isStart),
                      icon: const Icon(Icons.schedule, size: 18),
                      label: Text(timeText(value), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
              ],
            ),
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _eventTitleController,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: _t('gen.eventTitle'),
          ),
          onChanged: (_) => setState(() {}),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(_t('gen.eventAllDay')),
          value: _eventAllDay,
          onChanged: (v) => setState(() => _eventAllDay = v),
        ),
        when(_t('gen.eventStarts'), _eventStart, true),
        const SizedBox(height: 12),
        when(_t('gen.eventEnds'), _eventEnd, false),
        if (endProblem != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _t(endProblem),
              style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12),
            ),
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _eventLocationController,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: _t('gen.eventLocationOptional'),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _eventDescriptionController,
          textCapitalization: TextCapitalization.sentences,
          keyboardType: TextInputType.multiline,
          minLines: 1,
          maxLines: 3,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: _t('gen.eventDescriptionOptional'),
          ),
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }

  String _labelFor(_GenType type) {
    switch (type) {
      case _GenType.text:
        return _t('gen.typeText');
      case _GenType.url:
        return 'URL';
      case _GenType.wifi:
        return _t('gen.typeWifi');
      case _GenType.phone:
        return _t('gen.typePhone');
      case _GenType.upi:
        return 'UPI';
      case _GenType.pix:
        return 'Pix';
      case _GenType.sepa:
        return 'SEPA';
      case _GenType.email:
        return _t('gen.typeEmail');
      case _GenType.sms:
        return 'SMS';
      case _GenType.whatsapp:
        return 'WhatsApp';
      case _GenType.location:
        return _t('gen.typeLocation');
      case _GenType.contact:
        return _t('gen.typeContact');
      case _GenType.event:
        return _t('gen.typeEvent');
      case _GenType.barcode:
        return _t('gen.typeBarcode');
    }
  }
}

/// A round colour swatch used in the style options.
class _ColorDot extends StatelessWidget {
  final int argb;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ColorDot({
    required this.argb,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Color(argb),
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? scheme.primary : scheme.outline,
                width: selected ? 3 : 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
