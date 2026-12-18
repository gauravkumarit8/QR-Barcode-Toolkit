import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'l10n/app_strings.dart';
import 'screens/scan_screen.dart';
import 'screens/generate_screen.dart';
import 'screens/history_screen.dart';
import 'screens/settings_screen.dart';
import 'services/ad_pacing.dart';
import 'services/ad_service.dart';
import 'services/error_log.dart';
import 'services/history_backup_share.dart';
import 'services/history_service.dart';
import 'services/pro_service.dart';
import 'services/purchase_service.dart';
import 'services/rewarded_ad_service.dart';
import 'services/settings_service.dart';
import 'services/native_bridge.dart';
import 'services/online_link_check.dart';
import 'widgets/banner_ad_widget.dart';
import 'widgets/scam_tips_sheet.dart';

/// App-wide theme mode, set from persisted settings at startup and updated
/// live by SettingsScreen. A plain ValueNotifier is enough here — no need
/// for a full state-management package for one shared value.
final ValueNotifier<ThemeMode> themeModeNotifier = ValueNotifier(ThemeMode.system);

/// Whether Scan should auto-save each detected code to History. Loaded at
/// startup, updated live by SettingsScreen, read (not listened to for
/// rebuilds) by ScanScreen at detection time.
final ValueNotifier<bool> autoSaveScansNotifier = ValueNotifier(true);

/// Vibrate / beep when a code is scanned. Same pattern as above.
final ValueNotifier<bool> hapticFeedbackNotifier = ValueNotifier(true);
final ValueNotifier<bool> soundFeedbackNotifier = ValueNotifier(false);

/// Language chosen in Settings (a code such as 'es'), or null to follow the
/// phone's language.
final ValueNotifier<String?> languageNotifier = ValueNotifier(null);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Keep the last few errors on the device. They are only ever sent if the
  // user adds them to a support email (Settings > Contact support).
  final previousOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    previousOnError?.call(details);
    ErrorLog.record(details.exception, details.stack, source: 'flutter');
  };
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    ErrorLog.record(error, stack, source: 'async');
    return false; // keep the default handling as well
  };
  // Start every startup read at once instead of one after the other (they
  // all read the same small preferences file), then wait for them together.
  final settings = SettingsService();
  final theme = settings.getThemeMode();
  final autoSave = settings.getAutoSaveScans();
  final haptic = settings.getHapticFeedback();
  final sound = settings.getSoundFeedback();
  final language = settings.getLanguageCode();
  final pro = ProService.load();
  final pacing = AdPacing.loadAndCountLaunch();
  themeModeNotifier.value = await theme;
  autoSaveScansNotifier.value = await autoSave;
  hapticFeedbackNotifier.value = await haptic;
  soundFeedbackNotifier.value = await sound;
  languageNotifier.value = await language;
  await pro;
  await pacing;
  PurchaseService.init();
  runApp(const QrBarcodeToolkitApp());
  // Only needed when a link is opened, so it must not hold up the first frame.
  unawaited(OnlineLinkCheck.load());
}

class QrBarcodeToolkitApp extends StatelessWidget {
  const QrBarcodeToolkitApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeModeNotifier,
      builder: (context, themeMode, _) {
        return ValueListenableBuilder<String?>(
          valueListenable: languageNotifier,
          builder: (context, languageCode, _) {
            return MaterialApp(
              title: 'QR & Barcode Toolkit',
              debugShowCheckedModeBanner: false,
              theme: ThemeData(
                useMaterial3: true,
                colorSchemeSeed: Colors.teal,
                brightness: Brightness.light,
              ),
              darkTheme: ThemeData(
                useMaterial3: true,
                colorSchemeSeed: Colors.teal,
                brightness: Brightness.dark,
              ),
              themeMode: themeMode,
              // null follows the phone's language; unsupported languages use English.
              locale: languageCode == null ? null : Locale(languageCode),
              supportedLocales: AppStrings.supportedLocales,
              localizationsDelegates: const [
                AppStrings.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: const RootShell(),
            );
          },
        );
      },
    );
  }
}

class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  int _currentIndex = 0;

  // Shared between History ("Re-generate") and Generate (consumes the value).
  final ValueNotifier<String?> _regeneratePrefill = ValueNotifier(null);

  // True only while the Scan tab is the visible screen. ScanScreen pauses the
  // camera when this goes false (other tab, or Settings open on top) so the
  // camera is not left running in the background.
  final ValueNotifier<bool> _scanActive = ValueNotifier(true);

  // Path of an image shared from another app; ScanScreen decodes it and clears it.
  final ValueNotifier<String?> _sharedImage = ValueNotifier(null);

  // Tells the user when a full free history pushed older items out.
  Timer? _trimTimer;

  // Tabs that have been opened at least once. Generate and History are only
  // built when first opened, so starting the app does not pay for screens
  // nobody has looked at yet (Scan is always built: it is the first screen).
  final Set<int> _openedTabs = {0};

  late final List<Widget> _screens = [
    ScanScreen(isActive: _scanActive, sharedImage: _sharedImage),
    GenerateScreen(regeneratePrefill: _regeneratePrefill),
    HistoryScreen(
      onRegenerate: (value) {
        _regeneratePrefill.value = value;
        setState(() => _currentIndex = 1);
        _scanActive.value = false;
      },
    ),
  ];

  /// The home-screen widget or launcher shortcut was tapped while the app was
  /// already open: go back to the Scan tab (closing Settings if it is open).
  void _openScanTab() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() => _currentIndex = 0);
    _scanActive.value = true;
  }

  Future<void> _checkSharedImage() async {
    final path = await NativeBridge.takeSharedImage();
    if (path == null || !mounted) return;
    setState(() => _currentIndex = 0);
    _scanActive.value = true;
    _sharedImage.value = path;
  }

  void _onHistoryTrimmed() {
    // Wait a moment so a burst of saves (batch scanning) shows one notice.
    _trimTimer?.cancel();
    _trimTimer = Timer(const Duration(milliseconds: 1200), _showTrimNotice);
  }

  void _showTrimNotice() {
    if (!mounted || HistoryService.takeTrimmedCount() == 0) return;
    final s = AppStrings.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(s.t('history.trimmed')),
          duration: const Duration(seconds: 10),
          action: SnackBarAction(
            label: s.t('history.backUpShort'),
            onPressed: () async {
              try {
                await shareHistoryBackup();
              } catch (_) {
                // Sharing failed or was cancelled: nothing else to do.
              }
            },
          ),
        ),
      );
  }

  void _onAdsReady() {
    if (AdService.adsReady.value) RewardedAdService.preload();
  }

  @override
  void initState() {
    super.initState();
    AdService.adsReady.addListener(_onAdsReady);
    HistoryService.trimmed.addListener(_onHistoryTrimmed);
    NativeBridge.init();
    NativeBridge.onSharedImage = _checkSharedImage;
    NativeBridge.onOpenScan = _openScanTab;
    // Consent form needs a visible Activity, so start after the first frame.
    // Skipped entirely for Pro users (no ads, so no consent needed).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ScamTipsSheet.showOnce(context);
      _checkSharedImage();
      // The ads SDK is heavy to start and would compete with the camera for
      // the phone in the first seconds. Ads are not shown on the first launch
      // anyway, so they can wait a moment.
      Future<void>.delayed(const Duration(seconds: 3), () {
        if (mounted && !ProService.isPro.value) AdService.init();
      });
    });
  }

  @override
  void dispose() {
    AdService.adsReady.removeListener(_onAdsReady);
    HistoryService.trimmed.removeListener(_onHistoryTrimmed);
    _trimTimer?.cancel();
    _regeneratePrefill.dispose();
    NativeBridge.onSharedImage = null;
    NativeBridge.onOpenScan = null;
    _sharedImage.dispose();
    _scanActive.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final titles = [s.t('nav.scan'), s.t('nav.generate'), s.t('nav.history')];
    _openedTabs.add(_currentIndex);
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_currentIndex]),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: s.t('settings.title'),
            onPressed: () async {
              _scanActive.value = false;
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              );
              _scanActive.value = _currentIndex == 0;
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: IndexedStack(
              index: _currentIndex,
              children: [
                for (var i = 0; i < _screens.length; i++)
                  _openedTabs.contains(i) ? _screens[i] : const SizedBox.shrink(),
              ],
            ),
          ),
          // No banner on the Scan tab: the camera needs the whole screen and
          // an ad next to it invites accidental taps.
          BannerAdWidget(visible: _currentIndex != 0),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) {
          setState(() => _currentIndex = index);
          _scanActive.value = index == 0;
        },
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.qr_code_scanner_outlined),
            selectedIcon: const Icon(Icons.qr_code_scanner),
            label: titles[0],
          ),
          NavigationDestination(
            icon: const Icon(Icons.qr_code_2_outlined),
            selectedIcon: const Icon(Icons.qr_code_2),
            label: titles[1],
          ),
          NavigationDestination(
            icon: const Icon(Icons.history_outlined),
            selectedIcon: const Icon(Icons.history),
            label: titles[2],
          ),
        ],
      ),
    );
  }
}
