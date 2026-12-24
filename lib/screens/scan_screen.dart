import 'dart:async';
import 'dart:io' show File, Platform;
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';
import '../main.dart'
    show autoSaveScansNotifier, hapticFeedbackNotifier, soundFeedbackNotifier;
import '../models/history_item.dart';
import '../l10n/app_strings.dart';
import '../services/export_service.dart';
import '../services/native_bridge.dart';
import '../services/review_prompt.dart';
import '../services/share_service.dart';
import '../services/history_service.dart';
import '../utils/contact_card.dart';
import '../utils/batch_quantity.dart';
import '../utils/image_invert.dart';
import '../utils/product_lookup.dart';
import '../utils/csv_builder.dart';
import '../utils/scan_content.dart';
import '../utils/scan_notices.dart';
import '../widgets/pro_gate.dart';
import '../widgets/safety_dialogs.dart';

/// Scan tab.
///
/// Camera permission is requested only after an in-app explanation, never on
/// app launch (Play policy). The camera is paused whenever this tab is not
/// the visible screen or the app is in the background, so it never runs
/// unseen (battery, and the green camera-in-use dot on Android 12+).
class ScanScreen extends StatefulWidget {
  /// True while the Scan tab is the visible screen (driven by RootShell).
  final ValueListenable<bool> isActive;

  /// Path of an image shared to the app from another app. Decoded once, then
  /// cleared by this screen.
  final ValueNotifier<String?>? sharedImage;

  const ScanScreen({super.key, required this.isActive, this.sharedImage});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _Action {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const _Action(this.label, this.icon, this.onTap);
}

/// One code captured in batch mode.
class _BatchEntry {
  final String value;
  final BarcodeFormat format;
  final DateTime at;

  /// How many of this code there are (for counting stock); see BatchQuantity.
  int quantity = 1;

  _BatchEntry(this.value, this.format, this.at);
}

class _ScanScreenState extends State<ScanScreen> with WidgetsBindingObserver {
  final _historyService = HistoryService();
  // Not final: "light-on-dark" mode needs a controller built with invertImage.
  // The camera analysis size is left at the scanner library's default
  // (1920x1080 on Android). Lowering it would speed up weak phones but shrink
  // the distance at which small 1D barcodes read, so it is not done blindly.
  MobileScannerController _scannerController = MobileScannerController();
  bool _invertMode = false;

  // Help card shown when nothing has been read for a while.
  bool _showHelp = false;

  // Tap-to-focus ring, shown where the user last tapped.
  Offset? _focusPoint;
  Timer? _focusTimer;
  int _pointersDown = 0;
  // Set by the zoom bar when it is touched, so that touch does not also draw
  // the tap-to-focus ring under the slider.
  bool _zoomBarTouched = false;

  bool _permissionGranted = false;
  bool _permissionPermanentlyDenied = false;
  bool _torchOn = false;

  String? _lastScanValue;
  BarcodeFormat? _lastScanFormat;
  bool _savedToHistory = false;

  // Batch mode: keep scanning, collect every distinct code into a list.
  bool _batchMode = false;
  final List<_BatchEntry> _batch = [];
  final Set<String> _batchSeen = {};
  int _idSeq = 0; // keeps history ids unique when several codes are saved at once

  // Several codes in one frame (e.g. a parcel with multiple barcodes): we
  // collect for a moment, and if there is more than one, ask which one.
  final Map<String, Barcode> _pending = {};
  Timer? _decideTimer;
  bool _choosing = false;
  DateTime _ignoreDetectionsUntil = DateTime.fromMillisecondsSinceEpoch(0);

  // Camera lifecycle.
  bool _tabActive = true;
  bool _appResumed = true;
  bool _cameraRunning = true; // MobileScanner auto-starts when first built

  Timer? _idleHintTimer;
  bool _shownIdleHint = false;

  // Zoom: mobile_scanner's scale is 0.0 (min) to 1.0 (max). Pinch gives
  // direct control; the auto-nudge zooms in gradually if nothing is detected,
  // to help with small or far-away codes.
  double _zoomScale = 0.0;
  double _pinchStartZoom = 0.0;
  Timer? _autoZoomTimer;
  static const _maxAutoZoom = 0.6;
  static const _autoZoomStep = 0.15;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabActive = widget.isActive.value;
    widget.isActive.addListener(_onTabActiveChanged);
    widget.sharedImage?.addListener(_onSharedImage);
    _refreshPermission();
    WidgetsBinding.instance.addPostFrameCallback((_) => _onSharedImage());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.isActive.removeListener(_onTabActiveChanged);
    widget.sharedImage?.removeListener(_onSharedImage);
    _decideTimer?.cancel();
    _focusTimer?.cancel();
    _cancelIdleTimers();
    _scannerController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- lifecycle

  void _onTabActiveChanged() {
    _tabActive = widget.isActive.value;
    _syncCamera();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    // The user may have just granted permission in system settings.
    if (_appResumed) _refreshPermission();
    _syncCamera();
  }

  Future<void> _syncCamera() async {
    if (!_permissionGranted) return;
    final shouldRun = _tabActive && _appResumed;
    if (shouldRun == _cameraRunning) return;
    _cameraRunning = shouldRun;

    if (!shouldRun) {
      _cancelIdleTimers();
      _decideTimer?.cancel();
      _decideTimer = null;
      _pending.clear();
    }

    try {
      if (shouldRun) {
        await _scannerController.start();
      } else {
        await _scannerController.stop();
      }
    } catch (_) {
      // start()/stop() throw if the camera is already in that state — harmless.
    }

    if (shouldRun && mounted) {
      setState(() {
        _torchOn = false; // the torch turns off when the camera restarts
        _zoomScale = 0.0;
      });
      if (_lastScanValue == null) _startIdleTimers();
    }
  }

  // --------------------------------------------------------------- permission

  Future<void> _refreshPermission() async {
    final status = await Permission.camera.status;
    if (!mounted) return;
    final justGranted = status.isGranted && !_permissionGranted;
    setState(() {
      _permissionGranted = status.isGranted;
      _permissionPermanentlyDenied = status.isPermanentlyDenied;
    });
    if (justGranted) _startIdleTimers();
  }

  Future<void> _onAllowCameraPressed() async {
    if (_permissionPermanentlyDenied) {
      await openAppSettings();
      return;
    }
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_t('scan.cameraTitle')),
        content: Text(
          _t('scan.cameraBody'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_t('common.notNow')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_t('common.continue')),
          ),
        ],
      ),
    );
    if (go != true) return;

    final status = await Permission.camera.request();
    if (!mounted) return;
    setState(() {
      _permissionGranted = status.isGranted;
      _permissionPermanentlyDenied = status.isPermanentlyDenied;
    });
    if (status.isGranted) _startIdleTimers();
  }

  // ------------------------------------------------------------ idle & zoom

  void _startIdleTimers() {
    _idleHintTimer?.cancel();
    _idleHintTimer = Timer(const Duration(seconds: 10), () {
      if (!mounted ||
          _lastScanValue != null ||
          _batch.isNotEmpty ||
          _shownIdleHint ||
          !_cameraRunning) {
        return;
      }
      _shownIdleHint = true;
      setState(() => _showHelp = true);
    });
    _startAutoZoom();
  }

  void _cancelIdleTimers() {
    _idleHintTimer?.cancel();
    _autoZoomTimer?.cancel();
  }

  /// Every 3s with no detection, zoom in a little further (up to a cap).
  /// Skipped in batch mode, where the user is moving between items.
  void _startAutoZoom() {
    _autoZoomTimer?.cancel();
    _autoZoomTimer = Timer.periodic(const Duration(seconds: 3), (timer) {
      if (!mounted || _lastScanValue != null || !_cameraRunning) {
        timer.cancel();
        return;
      }
      if (_batchMode || _zoomScale >= _maxAutoZoom) return;
      _setZoom((_zoomScale + _autoZoomStep).clamp(0.0, _maxAutoZoom).toDouble());
    });
  }

  void _toggleTorch() {
    unawaited(_scannerController.toggleTorch().catchError((_) {}));
    setState(() => _torchOn = !_torchOn);
  }

  /// Light-on-dark mode (Android): the camera image is inverted before it is
  /// read, so white-on-black codes work. It needs a new controller, because the
  /// setting is fixed when a controller is created.
  Future<void> _toggleInvertMode() async {
    final old = _scannerController;
    try {
      await old.stop();
    } catch (_) {
      // Already stopped.
    }
    if (!mounted) return;
    setState(() {
      _invertMode = !_invertMode;
      _scannerController = MobileScannerController(invertImage: _invertMode);
      _torchOn = false;
      _zoomScale = 0.0;
      _showHelp = false;
    });
    // The old preview is replaced on this frame; release its camera after.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(old.dispose()));
  }

  void _showFocusRing(Offset position) {
    _focusTimer?.cancel();
    setState(() => _focusPoint = position);
    _focusTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _focusPoint = null);
    });
  }

  void _setZoom(double value) {
    final clamped = value.clamp(0.0, 1.0).toDouble();
    setState(() => _zoomScale = clamped);
    unawaited(_scannerController.setZoomScale(clamped).catchError((_) {}));
  }

  // ---------------------------------------------------------------- detection

  void _onDetect(BarcodeCapture capture) {
    if (!_cameraRunning) return;
    if (_batchMode) {
      _addToBatch(capture.barcodes);
      return;
    }
    if (_lastScanValue != null || _choosing) return;
    if (DateTime.now().isBefore(_ignoreDetectionsUntil)) return;

    for (final b in capture.barcodes) {
      final v = b.rawValue;
      if (v != null && v.isNotEmpty) _pending[v] = b;
    }
    if (_pending.isEmpty) return;

    // Wait a beat so a second code entering the frame is included before we
    // decide — this is what stops "first code wins" on parcels with several.
    _decideTimer ??= Timer(const Duration(milliseconds: 350), _decide);
  }

  Future<void> _decide() async {
    _decideTimer = null;
    if (!mounted || _lastScanValue != null) return;
    final found = _pending.values.toList();
    _pending.clear();
    await _resolveFound(found);
  }

  Future<void> _resolveFound(List<Barcode> found) async {
    if (found.isEmpty) return;
    if (found.length == 1) {
      _accept(found.first.rawValue!, found.first.format);
      return;
    }
    _choosing = true;
    final picked = await _showChooser(found);
    _choosing = false;
    if (!mounted) return;
    if (picked == null) {
      // Dismissed: don't instantly re-open the chooser for the same codes.
      _ignoreDetectionsUntil = DateTime.now().add(const Duration(seconds: 2));
      return;
    }
    _accept(picked.rawValue!, picked.format);
  }

  Future<Barcode?> _showChooser(List<Barcode> found) {
    return showModalBottomSheet<Barcode>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Text(
                _t('scan.multiCodes'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final b in found)
                    ListTile(
                      leading: const Icon(Icons.qr_code_2),
                      title: Text(
                        b.rawValue ?? '',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(_formatName(b.format)),
                      onTap: () => Navigator.pop(context, b),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _giveFeedback() {
    if (hapticFeedbackNotifier.value) HapticFeedback.mediumImpact();
    if (soundFeedbackNotifier.value) SystemSound.play(SystemSoundType.click);
  }

  void _accept(String value, BarcodeFormat format) {
    _cancelIdleTimers();
    _giveFeedback();
    setState(() {
      _lastScanValue = value;
      _lastScanFormat = format;
      _savedToHistory = false;
    });
    if (autoSaveScansNotifier.value) _saveToHistory();
  }

  void _dismissResult() {
    setState(() {
      _lastScanValue = null;
      _lastScanFormat = null;
      _savedToHistory = false;
    });
    _setZoom(0.0);
    _startIdleTimers();
  }

  /// Decodes a QR/barcode from an existing photo. Works even before camera
  /// permission is granted (the system photo picker needs no permission).
  Future<void> _pickFromGallery() async {
    final XFile? file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    await _scanImageFile(file.path);
  }

  void _onSharedImage() {
    final path = widget.sharedImage?.value;
    if (path == null) return;
    widget.sharedImage!.value = null;
    _scanImageFile(path);
  }

  /// Decodes codes from an image file: one picked from the gallery, or one
  /// shared to this app from another app.
  Future<void> _scanImageFile(String path) async {
    BarcodeCapture? capture;
    try {
      capture = await _scannerController.analyzeImage(path);
    } catch (_) {
      capture = null;
    }
    if (!mounted) return;

    bool hasCode(BarcodeCapture? c) =>
        (c?.barcodes ?? const <Barcode>[]).any((b) => (b.rawValue ?? '').isNotEmpty);
    if (!hasCode(capture)) {
      // Nothing readable: the code may be light on a dark background, which
      // the reader cannot handle. Try again on an inverted copy.
      final flipped = await ImageInverter.invertedCopy(path);
      if (flipped != null) {
        try {
          capture = await _scannerController.analyzeImage(flipped);
        } catch (_) {
          // Keep the first (empty) result.
        }
        try {
          File(flipped).deleteSync();
        } catch (_) {}
      }
    }
    if (!mounted) return;

    final unique = <String, Barcode>{};
    for (final b in capture?.barcodes ?? const <Barcode>[]) {
      final v = b.rawValue;
      if (v != null && v.isNotEmpty) unique[v] = b;
    }
    if (unique.isEmpty) {
      _snack(_t('scan.noCodeInImage'));
      return;
    }
    if (_batchMode) {
      _addToBatch(unique.values.toList());
      return;
    }
    await _resolveFound(unique.values.toList());
  }

  // -------------------------------------------------------------------- batch

  Future<void> _toggleBatch() async {
    if (!_batchMode) {
      if (_lastScanValue != null) _dismissResult();
      setState(() => _batchMode = true);
      return;
    }
    if (_batch.isNotEmpty) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(_t('scan.leaveBatchTitle')),
          content: Text(
            autoSaveScansNotifier.value
                ? _t('scan.leaveBatchKept', {'count': _batch.length})
                : _t('scan.leaveBatchLost', {'count': _batch.length}),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(_t('scan.keepScanning')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(_t('scan.clearAndLeave')),
            ),
          ],
        ),
      );
      if (leave != true || !mounted) return;
    }
    setState(() {
      _batchMode = false;
      _batch.clear();
      _batchSeen.clear();
    });
  }

  /// Adds every code in [barcodes] that is not already in the batch.
  void _addToBatch(List<Barcode> barcodes) {
    var added = false;
    for (final b in barcodes) {
      final v = b.rawValue;
      if (v == null || v.isEmpty || !_batchSeen.add(v)) continue;
      _batch.add(_BatchEntry(v, b.format, DateTime.now()));
      added = true;
      if (autoSaveScansNotifier.value) _saveValueToHistory(v);
    }
    if (!added) return;
    _cancelIdleTimers();
    _giveFeedback();
    setState(() {});
  }

  Future<void> _openBatchReview() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(sheetContext).size.height * 0.8,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _t('scan.batchCount', {'count': _batch.length}),
                                style: Theme.of(sheetContext).textTheme.titleMedium,
                              ),
                              // Shown only once some code has a quantity above one.
                              if (BatchQuantity.total(_batch.map((b) => b.quantity)) != _batch.length)
                                Text(
                                  _t('scan.batchTotal', {
                                    'total': BatchQuantity.total(_batch.map((b) => b.quantity)),
                                  }),
                                  style: Theme.of(sheetContext).textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          tooltip: _t('common.close'),
                          onPressed: () => Navigator.pop(sheetContext),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: _batch.length,
                      itemBuilder: (context, i) {
                        final e = _batch[_batch.length - 1 - i]; // newest first
                        return ListTile(
                          dense: true,
                          title: Text(
                            e.value,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${_formatName(e.format)} · ${_kindTitle(ScanContent.parse(e.value).kind)}',
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.remove_circle_outline),
                                    tooltip: _t('scan.quantityLess'),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: e.quantity <= BatchQuantity.min
                                        ? null
                                        : () {
                                            setState(() => e.quantity = BatchQuantity.step(e.quantity, -1));
                                            setSheetState(() {});
                                          },
                                  ),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(minWidth: 28),
                                    child: Text(
                                      '${e.quantity}',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.add_circle_outline),
                                    tooltip: _t('scan.quantityMore'),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: e.quantity >= BatchQuantity.max
                                        ? null
                                        : () {
                                            setState(() => e.quantity = BatchQuantity.step(e.quantity, 1));
                                            setSheetState(() {});
                                          },
                                  ),
                                ],
                              ),
                            ],
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            tooltip: _t('scan.removeFromList'),
                            onPressed: () {
                              setState(() {
                                _batchSeen.remove(e.value);
                                _batch.remove(e);
                              });
                              if (_batch.isEmpty) {
                                Navigator.pop(sheetContext);
                              } else {
                                setSheetState(() {});
                              }
                            },
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: () => _exportBatchCsv(sheetContext),
                          icon: const Icon(Icons.table_chart_outlined),
                          label: Text(_t('history.exportCsv')),
                        ),
                        OutlinedButton.icon(
                          onPressed: _copyBatch,
                          icon: const Icon(Icons.copy_outlined),
                          label: Text(_t('scan.copyAll')),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => ShareService.text(_batchAsText()),
                          icon: const Icon(Icons.share_outlined),
                          label: Text(_t('scan.shareList')),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _batchAsText() => _batch.map((e) => e.value).join('\n');

  Future<void> _copyBatch() async {
    await Clipboard.setData(ClipboardData(text: _batchAsText()));
    _snack(_t('scan.copiedCodes', {'count': _batch.length}));
  }

  Future<void> _exportBatchCsv(BuildContext sheetContext) async {
    if (!await unlockOrWatchAd(sheetContext, feature: AppStrings.of(sheetContext).t('feature.csv'))) return;
    if (!mounted) return;
    final rows = [
      for (final e in _batch)
        [
          e.at.toIso8601String(),
          ScanContent.parse(e.value).kind.name,
          _formatName(e.format),
          e.value,
          '${e.quantity}',
        ],
    ];
    final csv = CsvBuilder.build(const ['date_time', 'type', 'format', 'value', 'quantity'], rows);
    try {
      await ExportService.shareCsv(csv, baseName: 'qr-toolkit-batch');
      ReviewPrompt.recordPositiveAction();
    } catch (_) {
      _snack(_t('history.csvFailed'));
    }
  }

  // ------------------------------------------------------------------ actions

  /// Shorthand for translated text in this screen.
  String _t(String key, [Map<String, Object?> args = const {}]) =>
      AppStrings.of(context).t(key, args);

  void _snack(String message, {int seconds = 3}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: Duration(seconds: seconds)),
      );
  }

  Future<void> _copyText(String text, String confirmation) async {
    await Clipboard.setData(ClipboardData(text: text));
    _snack(confirmation);
  }

  Future<void> _launch(Uri uri) async {
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) _snack(_t('scan.noApp'));
    } catch (_) {
      _snack(_t('scan.noApp'));
    }
  }

  /// The scanned value as it should be searched: a UPC-E barcode is written
  /// out as the 12-digit UPC-A that shops list it under.
  String _lookupCodeFor(String raw) =>
      ProductLookup.searchCode(raw, upcE: _lastScanFormat == BarcodeFormat.upcE);

  Future<void> _searchOnline() async {
    await _launch(ProductLookup.webSearch(_lookupCodeFor(_lastScanValue!)));
  }

  Future<void> _comparePrices() async {
    await _launch(ProductLookup.shoppingSearch(_lookupCodeFor(_lastScanValue!)));
  }

  Future<void> _saveValueToHistory(String value) {
    return _historyService.add(HistoryItem(
      id: '${DateTime.now().microsecondsSinceEpoch}-${_idSeq++}',
      type: 'scan',
      value: value,
      timestamp: DateTime.now(),
    ));
  }

  Future<void> _saveToHistory() async {
    final value = _lastScanValue;
    if (value == null || _savedToHistory) return;
    setState(() => _savedToHistory = true); // set first: avoids double-saves
    await _saveValueToHistory(value);
  }

  /// True for retail product barcodes (EAN-13/8, UPC-A/E) with a numeric value.
  bool get _isProductBarcode {
    final format = _lastScanFormat;
    final value = _lastScanValue;
    if (format == null || value == null) return false;
    final isProductFormat = format == BarcodeFormat.ean13 ||
        format == BarcodeFormat.ean8 ||
        format == BarcodeFormat.upcA ||
        format == BarcodeFormat.upcE;
    return isProductFormat && RegExp(r'^\d+$').hasMatch(value);
  }

  /// Saves the network through Android's own confirmation. Where that isn't
  /// possible (older phones, WEP networks) the password is copied and Wi-Fi
  /// settings are opened instead.
  Future<void> _connectWifi(WifiInfo w) async {
    final ok = await NativeBridge.addWifi(
      ssid: w.ssid,
      password: w.password,
      security: w.security,
    );
    if (ok || !mounted) return;
    if (w.hasPassword) await Clipboard.setData(ClipboardData(text: w.password!));
    _snack(w.hasPassword
        ? _t('scan.wifiPasswordCopied', {'ssid': w.ssid})
        : _t('scan.wifiChoose', {'ssid': w.ssid}));
    await NativeBridge.openWifiSettings();
  }

  /// Smaller extra buttons under the main one. For a retail barcode: the
  /// book page (when it is an ISBN) and the food facts page. Both open in the
  /// browser, so nothing is sent from the app.
  List<_Action> _extraActions(ScanContent c) {
    if (c.kind != ScanKind.product) return const [];
    final code = _lookupCodeFor(c.raw);
    final book = ProductLookup.bookPage(c.raw);
    final food = ProductLookup.foodPage(code);
    // The Amazon site for the phone's region, when there is one.
    final country = WidgetsBinding.instance.platformDispatcher.locale.countryCode;
    final amazon = ProductLookup.amazonSearch(code, country);
    final amazonDomain = ProductLookup.amazonDomain(country);
    return [
      if (book != null) _Action(_t('scan.bookDetails'), Icons.menu_book_outlined, () => _launch(book)),
      if (food != null) _Action(_t('scan.foodFacts'), Icons.restaurant_outlined, () => _launch(food)),
      if (amazon != null && amazonDomain != null)
        _Action('A${amazonDomain.substring(1)}', Icons.shopping_cart_outlined, () => _launch(amazon)),
    ];
  }

  _Action? _primaryAction(ScanContent c) {
    switch (c.kind) {
      case ScanKind.url:
        return _Action(_t('scan.openLink'), Icons.open_in_new, () => openLinkSafely(context, c.uri!));
      case ScanKind.wifi:
        final w = c.wifi!;
        return _Action(_t('scan.connect'), Icons.wifi, () => _connectWifi(w));
      case ScanKind.phone:
        return _Action(_t('scan.call'), Icons.call_outlined, () => _launch(c.uri!));
      case ScanKind.email:
        return _Action(_t('scan.sendEmail'), Icons.email_outlined, () => _launch(c.uri!));
      case ScanKind.sms:
        return _Action(_t('scan.sendMessage'), Icons.sms_outlined, () => _launch(c.uri!));
      case ScanKind.geo:
        return _Action(_t('scan.openInMaps'), Icons.map_outlined, () => _launch(c.uri!));
      case ScanKind.product:
        return _Action(_t('scan.comparePrices'), Icons.price_check, _comparePrices);
      case ScanKind.payment:
        final payUri = c.uri;
        if (payUri == null) return null; // e.g. a merchant QR with no app link
        return _Action(_t('scan.openPaymentApp'), Icons.payments_outlined,
            () => confirmAndOpenPayment(context, payUri, c.payment!));
      case ScanKind.contact:
        return _Action(_t('scan.saveContact'), Icons.person_add_alt_1_outlined,
            () => _saveContact(c.contact!));
      case ScanKind.event:
        return _Action(
            _t('scan.addToCalendar'), Icons.event_outlined, () => _addToCalendar(c.event!));
      case ScanKind.text:
        return _Action(_t('scan.searchOnline'), Icons.search, _searchOnline);
    }
  }

  /// Shares the card as a .vcf file; choosing Contacts in the share sheet
  /// opens the phone's own "add contact" screen.
  Future<void> _saveContact(ContactCard contact) async {
    try {
      await ExportService.shareTextFile(
        contact.toVCard(),
        baseName: 'contact',
        extension: 'vcf',
        mimeType: 'text/vcard',
      );
    } catch (_) {
      _snack(_t('scan.contactFileFailed'));
    }
  }

  /// Shares the event as a .ics file; choosing Calendar in the share sheet
  /// opens the phone's own "add event" screen.
  Future<void> _addToCalendar(EventInfo event) async {
    try {
      await ExportService.shareTextFile(
        event.toIcs(),
        baseName: 'event',
        extension: 'ics',
        mimeType: 'text/calendar',
      );
    } catch (_) {
      _snack(_t('scan.calendarFileFailed'));
    }
  }

  String _kindTitle(ScanKind kind) => switch (kind) {
        ScanKind.url => _t('scan.kindLink'),
        ScanKind.wifi => _t('scan.kindWifi'),
        ScanKind.phone => _t('scan.kindPhone'),
        ScanKind.email => _t('scan.kindEmail'),
        ScanKind.sms => _t('scan.kindSms'),
        ScanKind.geo => _t('scan.kindLocation'),
        ScanKind.product => _t('scan.kindProduct'),
        ScanKind.payment => _t('scan.kindPayment'),
        ScanKind.contact => _t('scan.kindContact'),
        ScanKind.event => _t('scan.kindCalendar'),
        ScanKind.text => _t('scan.kindText'),
      };

  String _formatName(BarcodeFormat f) {
    switch (f) {
      case BarcodeFormat.qrCode:
        return _t('scan.formatQr');
      case BarcodeFormat.ean13:
        return 'EAN-13';
      case BarcodeFormat.ean8:
        return 'EAN-8';
      case BarcodeFormat.upcA:
        return 'UPC-A';
      case BarcodeFormat.upcE:
        return 'UPC-E';
      case BarcodeFormat.code128:
        return 'Code 128';
      case BarcodeFormat.code39:
        return 'Code 39';
      case BarcodeFormat.code93:
        return 'Code 93';
      case BarcodeFormat.codabar:
        return 'Codabar';
      // The scanner library has several names for the interleaved 2 of 5
      // family; all of them are shown as ITF (ITF-14 is the same bars).
      case BarcodeFormat.itf:
      case BarcodeFormat.itf14:
      case BarcodeFormat.itf2of5:
      case BarcodeFormat.itf2of5WithChecksum:
        return 'ITF';
      case BarcodeFormat.dataMatrix:
        return 'Data Matrix';
      case BarcodeFormat.pdf417:
        return 'PDF417';
      case BarcodeFormat.aztec:
        return 'Aztec';
      default:
        return _t('scan.formatBarcode');
    }
  }

  // -------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    if (!_permissionGranted) return _buildPermissionPrompt();

    final value = _lastScanValue;
    final content = value == null
        ? null
        : ScanContent.parse(value, isProductBarcode: _isProductBarcode);

    return Column(
      children: [
        Expanded(child: _buildCameraArea()),
        if (content != null)
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.45,
            ),
            child: SingleChildScrollView(
              child: _ResultPanel(
                content: content,
                headline:
                    '${_formatName(_lastScanFormat ?? BarcodeFormat.unknown)} · ${_kindTitle(content.kind)}',
                primary: _primaryAction(content),
                extras: _extraActions(content),
                savedToHistory: _savedToHistory,
                onCopy: () => _copyText(content.raw, _t('scan.copied')),
                onShare: () => ShareService.text(content.raw),
                onSave: _saveToHistory,
                onDismiss: _dismissResult,
              ),
            ),
          )
        else if (_batchMode)
          _BatchBar(
            count: _batch.length,
            last: _batch.isEmpty ? null : _batch.last.value,
            onReview: _openBatchReview,
            onExit: _toggleBatch,
          ),
      ],
    );
  }

  Widget _buildPermissionPrompt() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.camera_alt_outlined, size: 48),
            const SizedBox(height: 16),
            Text(
              _permissionPermanentlyDenied
                  ? _t('scan.cameraOff')
                  : _t('scan.cameraNeeded'),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _onAllowCameraPressed,
              child: Text(_permissionPermanentlyDenied ? _t('scan.openSettings') : _t('scan.allowCamera')),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _pickFromGallery,
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(_t('scan.fromPhotoInstead')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCameraArea() {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        _pointersDown++;
        // One finger: show where the camera is focusing. Two fingers are a
        // pinch to zoom, not a focus tap.
        if (_zoomBarTouched) {
          _zoomBarTouched = false;
        } else if (_pointersDown == 1) {
          _showFocusRing(e.localPosition);
        }
      },
      onPointerUp: (_) => _pointersDown = _pointersDown > 0 ? _pointersDown - 1 : 0,
      onPointerCancel: (_) => _pointersDown = _pointersDown > 0 ? _pointersDown - 1 : 0,
      child: GestureDetector(
      onScaleStart: (_) => _pinchStartZoom = _zoomScale,
      onScaleUpdate: (details) {
        // details.scale is relative to the gesture start, so apply it on top
        // of the zoom recorded at onScaleStart (not the current zoom, which
        // would compound every frame).
        _autoZoomTimer?.cancel(); // a manual pinch overrides the auto-nudge
        _setZoom(_pinchStartZoom + (details.scale - 1) * 0.5);
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            key: ValueKey(_invertMode),
            controller: _scannerController,
            onDetect: _onDetect,
            tapToFocus: true,
          ),
          if (_focusPoint != null)
            Positioned(
              left: _focusPoint!.dx - 28,
              top: _focusPoint!.dy - 28,
              child: const IgnorePointer(child: _FocusRing()),
            ),
          if (_invertMode)
            Positioned(
              top: _zoomScale > 0.01 ? 44 : 12,
              left: 12,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _t('scan.invertMode'),
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
            ),
          IgnorePointer(
            child: Center(
              // About 60% of the shorter side, so the frame suits small
              // phones, tall phones and tablets alike.
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final side =
                      (constraints.biggest.shortestSide * 0.6).clamp(170.0, 300.0).toDouble();
                  return SizedBox(
                    width: side,
                    height: side,
                    child: CustomPaint(painter: _ScanFramePainter()),
                  );
                },
              ),
            ),
          ),
          if (_zoomScale > 0.01)
            Positioned(
              top: 12,
              left: 12,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${(1 + _zoomScale * 4).toStringAsFixed(1)}x',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
            ),
          Positioned(
            top: 8,
            right: 8,
            // A vertical Wrap: if the camera area is short (tall result panel
            // on a small phone) the buttons flow into a second column instead
            // of overflowing.
            child: Wrap(
              direction: Axis.vertical,
              spacing: 8,
              runSpacing: 8,
              children: [
                _CamButton(
                  icon: _torchOn ? Icons.flash_on : Icons.flash_off,
                  tooltip: _t('scan.flashlight'),
                  active: _torchOn,
                  onPressed: _toggleTorch,
                ),
                _CamButton(
                  icon: Icons.cameraswitch_outlined,
                  tooltip: _t('scan.switchCamera'),
                  onPressed: () =>
                      unawaited(_scannerController.switchCamera().catchError((_) {})),
                ),
                if (Platform.isAndroid)
                  _CamButton(
                    icon: Icons.contrast,
                    tooltip: _t('scan.invertMode'),
                    active: _invertMode,
                    onPressed: _toggleInvertMode,
                  ),
                _CamButton(
                  icon: Icons.photo_library_outlined,
                  tooltip: _t('scan.fromGallery'),
                  onPressed: _pickFromGallery,
                ),
                _CamButton(
                  icon: Icons.layers_outlined,
                  tooltip: _batchMode ? _t('scan.leaveBatch') : _t('scan.batchScan'),
                  active: _batchMode,
                  onPressed: _toggleBatch,
                ),
              ],
            ),
          ),
          if (_showHelp && _lastScanValue == null && !_batchMode)
            Positioned(
              bottom: 44,
              left: 12,
              right: 12,
              child: _ScanHelpCard(
                message: _t('scan.troubleHint'),
                flashlightLabel: _t('scan.helpFlashlight'),
                invertLabel: Platform.isAndroid && !_invertMode ? _t('scan.invertMode') : null,
                closeTooltip: _t('common.close'),
                onFlashlight: _torchOn ? null : _toggleTorch,
                onInvert: _toggleInvertMode,
                onClose: () => setState(() => _showHelp = false),
              ),
            ),
          // A visible zoom control for people who do not find the pinch. It
          // sits just above the hint and is hidden while the help card or a
          // result is showing.
          if (_lastScanValue == null && !_showHelp)
            Positioned(
              bottom: 56,
              left: 0,
              right: 0,
              child: Center(
                child: Listener(
                  // A child's pointer handler runs before the camera area's
                  // own, so this flag is set in time (see _zoomBarTouched).
                  onPointerDown: (_) => _zoomBarTouched = true,
                  child: _ZoomBar(
                    value: _zoomScale,
                    label: _t('scan.zoom'),
                    zoomInTooltip: _t('scan.zoomIn'),
                    zoomOutTooltip: _t('scan.zoomOut'),
                    onChanged: (v) {
                      _autoZoomTimer?.cancel(); // a manual change overrides the auto-nudge
                      _setZoom(v);
                    },
                  ),
                ),
              ),
            ),
          if (_lastScanValue == null)
            Positioned(
              bottom: 16,
              left: 0,
              right: 0,
              child: IgnorePointer(
                // A dark pill keeps the hint readable over any camera image
                // (white text alone vanishes on a bright scene).
                child: Center(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 24),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      _batchMode
                          ? _t('scan.batchHint')
                          : _t('scan.pointAt'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
    );
  }
}

/// Zoom out, a slider and zoom in, on a dark pill so it stays readable over
/// any camera image. [value] runs from 0 (no zoom) to 1 (the most).
class _ZoomBar extends StatelessWidget {
  final double value;
  final String label;
  final String zoomInTooltip;
  final String zoomOutTooltip;
  final ValueChanged<double> onChanged;

  const _ZoomBar({
    required this.value,
    required this.label,
    required this.zoomInTooltip,
    required this.zoomOutTooltip,
    required this.onChanged,
  });

  static String _x(double v) => '${(1 + v * 4).toStringAsFixed(1)}x';

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 280),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.remove, color: Colors.white, size: 20),
            tooltip: zoomOutTooltip,
            onPressed: value <= 0 ? null : () => onChanged((value - 0.1).clamp(0.0, 1.0).toDouble()),
          ),
          Flexible(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: Colors.white,
                inactiveTrackColor: Colors.white30,
                thumbColor: Colors.white,
                overlayColor: Colors.white24,
              ),
              child: Semantics(
                label: label,
                child: Slider(
                  value: value.clamp(0.0, 1.0).toDouble(),
                  onChanged: onChanged,
                  semanticFormatterCallback: _x,
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.add, color: Colors.white, size: 20),
            tooltip: zoomInTooltip,
            onPressed: value >= 1 ? null : () => onChanged((value + 0.1).clamp(0.0, 1.0).toDouble()),
          ),
        ],
      ),
    );
  }
}

/// Round translucent icon button that stays readable over any camera image.
class _CamButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool active;

  const _CamButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? Colors.amber : Colors.black54,
      shape: const CircleBorder(),
      child: IconButton(
        icon: Icon(icon, color: active ? Colors.black : Colors.white),
        tooltip: tooltip,
        onPressed: onPressed,
      ),
    );
  }
}

/// Four L-shaped corner markers (the standard "scan frame" look).
class _ScanFramePainter extends CustomPainter {
  static const _cornerLength = 28.0;
  static const _strokeWidth = 4.0;
  static const _radius = 16.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = _strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    void corner(Offset origin, bool right, bool bottom) {
      final dx = right ? -1.0 : 1.0;
      final dy = bottom ? -1.0 : 1.0;
      final path = Path()
        ..moveTo(origin.dx, origin.dy + dy * _cornerLength)
        ..lineTo(origin.dx, origin.dy + dy * _radius)
        ..quadraticBezierTo(
          origin.dx,
          origin.dy,
          origin.dx + dx * _radius,
          origin.dy,
        )
        ..lineTo(origin.dx + dx * _cornerLength, origin.dy);
      canvas.drawPath(path, paint);
    }

    corner(const Offset(0, 0), false, false);
    corner(Offset(size.width, 0), true, false);
    corner(Offset(0, size.height), false, true);
    corner(Offset(size.width, size.height), true, true);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Compact bar shown in batch mode: how many codes so far, the latest one,
/// and a Review button that opens the list.
class _BatchBar extends StatelessWidget {
  final int count;
  final String? last;
  final VoidCallback onReview;
  final VoidCallback onExit;

  const _BatchBar({
    required this.count,
    required this.last,
    required this.onReview,
    required this.onExit,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    count == 0 ? AppStrings.of(context).t('scan.batchMode') : AppStrings.of(context).t('scan.batchBar', {'count': count}),
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                  ),
                  Text(
                    last == null ? AppStrings.of(context).t('scan.scanOneAfter') : AppStrings.of(context).t('scan.last', {'value': last}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (count > 0)
              FilledButton(onPressed: onReview, child: Text(AppStrings.of(context).t('scan.review'))),
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: AppStrings.of(context).t('scan.leaveBatch'),
              onPressed: onExit,
            ),
          ],
        ),
      ),
    );
  }
}

/// Result shown under the camera after a scan. One prominent primary action
/// that fits the content, plus Copy / Share / Save.
class _ResultPanel extends StatelessWidget {
  final ScanContent content;
  final String headline;
  final _Action? primary;
  final List<_Action> extras;
  final bool savedToHistory;
  final VoidCallback onCopy;
  final VoidCallback onShare;
  final VoidCallback onSave;
  final VoidCallback onDismiss;

  const _ResultPanel({
    required this.content,
    required this.headline,
    required this.primary,
    this.extras = const [],
    required this.savedToHistory,
    required this.onCopy,
    required this.onShare,
    required this.onSave,
    required this.onDismiss,
  });

  String _spokenSummary() {
    final host = content.kind == ScanKind.url ? content.uri?.host : null;
    return (host == null || host.isEmpty) ? headline : '$headline. $host';
  }

  Widget _body(BuildContext context) {
    final wifi = content.wifi;
    if (content.kind == ScanKind.wifi && wifi != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            wifi.ssid,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(wifi.security == 'nopass'
              ? AppStrings.of(context).t('scan.openNetwork')
              : AppStrings.of(context).t('scan.security', {'value': wifi.security})),
          if (wifi.hasPassword) SelectableText(AppStrings.of(context).t('scan.password', {'value': wifi.password})),
        ],
      );
    }
    final pay = content.payment;
    if (content.kind == ScanKind.payment && pay != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            pay.payeeName ?? AppStrings.of(context).t('scan.nameNotGiven'),
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          if (pay.payeeId != null) SelectableText(AppStrings.of(context).t('scan.upiId', {'value': pay.payeeId})),
          if (pay.locationLabel != null) Text(pay.locationLabel!),
          Text(pay.amountLabel != null
              ? AppStrings.of(context).t('scan.amount', {'value': pay.amountLabel})
              : AppStrings.of(context).t('scan.amountChoose')),
          if (pay.note != null) Text(AppStrings.of(context).t('scan.note', {'value': pay.note})),
          const SizedBox(height: 4),
          Text(AppStrings.of(context).t('scan.checkPayee')),
          const SizedBox(height: 10),
          WarningBox(messages: [AppStrings.of(context).t(pay.warningKey)]),
        ],
      );
    }
    final contact = content.contact;
    if (content.kind == ScanKind.contact && contact != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            contact.displayName,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          if (contact.title != null || contact.organization != null)
            Text([contact.title, contact.organization].whereType<String>().join(', ')),
          for (final p in contact.phones.take(3)) SelectableText(AppStrings.of(context).t('scan.phoneLine', {'value': p})),
          for (final e in contact.emails.take(3)) SelectableText(AppStrings.of(context).t('scan.emailLine', {'value': e})),
          // Links from a card are shown as text only, never opened from here.
          for (final u in contact.urls.take(2)) SelectableText(u),
          if (contact.address != null) Text(contact.address!),
        ],
      );
    }
    final event = content.event;
    if (content.kind == ScanKind.event && event != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            event.title ?? AppStrings.of(context).t('scan.event'),
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          Text(event.whenLabel),
          if (event.location != null) Text(event.location!),
          if (event.description != null)
            Text(event.description!, maxLines: 4, overflow: TextOverflow.ellipsis),
        ],
      );
    }
    return SelectableText(content.raw, maxLines: 5);
  }

  @override
  Widget build(BuildContext context) {
    final notices = [
      for (final n in ScanNotices.forContent(content))
        n.text((k, a) => AppStrings.of(context).t(k, a)),
    ];
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  // A live region: a screen reader announces it as soon as a
                  // code is found, so a blind user hears what was scanned.
                  // Only the kind (and a link's site name) is spoken, never
                  // the full text, so a Wi-Fi password is not read aloud.
                  child: Semantics(
                    liveRegion: true,
                    excludeSemantics: true,
                    label: _spokenSummary(),
                    child: Text(
                      headline,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: Theme.of(context).colorScheme.primary,
                          ),
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: AppStrings.of(context).t('scan.scanAgain'),
                  onPressed: onDismiss,
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _body(context),
                  if (notices.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    WarningBox(messages: notices),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (primary != null)
                  FilledButton.icon(
                    onPressed: primary!.onTap,
                    icon: Icon(primary!.icon),
                    label: Text(primary!.label),
                  ),
                for (final extra in extras)
                  OutlinedButton.icon(
                    onPressed: extra.onTap,
                    icon: Icon(extra.icon),
                    label: Text(extra.label),
                  ),
                OutlinedButton.icon(
                  onPressed: onCopy,
                  icon: const Icon(Icons.copy_outlined),
                  label: Text(AppStrings.of(context).t('common.copy')),
                ),
                OutlinedButton.icon(
                  onPressed: onShare,
                  icon: const Icon(Icons.share_outlined),
                  label: Text(AppStrings.of(context).t('common.share')),
                ),
                if (!savedToHistory)
                  TextButton.icon(
                    onPressed: onSave,
                    icon: const Icon(Icons.bookmark_add_outlined),
                    label: Text(AppStrings.of(context).t('common.save')),
                  ),
              ],
            ),
            if (savedToHistory)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  AppStrings.of(context).t('scan.savedToHistory'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Shown over the camera when nothing has been read for a while: one tap to
/// turn on the flashlight, and (Android) one tap for light-on-dark codes.
class _ScanHelpCard extends StatelessWidget {
  final String message;
  final String flashlightLabel;
  final String? invertLabel;
  final String closeTooltip;
  final VoidCallback? onFlashlight;
  final VoidCallback onInvert;
  final VoidCallback onClose;

  const _ScanHelpCard({
    required this.message,
    required this.flashlightLabel,
    required this.invertLabel,
    required this.closeTooltip,
    required this.onFlashlight,
    required this.onInvert,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    const light = TextStyle(color: Colors.white, fontSize: 13);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
      decoration: BoxDecoration(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Padding(padding: const EdgeInsets.only(top: 4), child: Text(message, style: light))),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: closeTooltip,
                onPressed: onClose,
                icon: const Icon(Icons.close, color: Colors.white70, size: 18),
              ),
            ],
          ),
          Wrap(
            spacing: 4,
            children: [
              if (onFlashlight != null)
                TextButton.icon(
                  onPressed: onFlashlight,
                  icon: const Icon(Icons.flash_on, size: 18),
                  label: Text(flashlightLabel),
                ),
              if (invertLabel != null)
                TextButton.icon(
                  onPressed: onInvert,
                  icon: const Icon(Icons.contrast, size: 18),
                  label: Text(invertLabel!),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The ring that shows where a tap focused the camera.
class _FocusRing extends StatelessWidget {
  const _FocusRing();

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1.4, end: 1.0),
      duration: const Duration(milliseconds: 250),
      builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
        ),
      ),
    );
  }
}
