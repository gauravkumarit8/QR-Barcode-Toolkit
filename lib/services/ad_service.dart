import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Wraps Google Mobile Ads (AdMob) initialization and consent.
///
/// Play Store / GDPR / US-state-privacy compliance:
/// the UMP (User Messaging Platform) consent flow runs FIRST. Ads are only
/// initialized and requested if UMP says [ConsentInformation.canRequestAds].
class AdService {
  /// Debug builds (flutter run, the CI debug APK) always show Google's TEST
  /// ads, so you can never click your own real ads while developing: that can
  /// get an AdMob account banned. Release builds use your real ad units.
  ///
  /// To try real ads on your own phone, add it as a test device in the AdMob
  /// console (Settings > Test devices): real units then show test ads there.
  static const bool useTestAds = kDebugMode;

  // Google's official Android test banner unit.
  static const _testBannerUnitId = 'ca-app-pub-3940256099942544/6300978111';
  // Google's official Android test rewarded and native units.
  static const _testRewardedUnitId = 'ca-app-pub-3940256099942544/5224354917';
  static const _testNativeUnitId = 'ca-app-pub-3940256099942544/2247696110';
  // Real banner ad unit (AdMob console).
  static const _prodBannerUnitId = 'ca-app-pub-8712457399917631/9322115260';
  // Real rewarded and native ad units (AdMob console).
  static const _prodRewardedUnitId = 'ca-app-pub-8712457399917631/3966233847';
  static const _prodNativeUnitId = 'ca-app-pub-8712457399917631/8938971881';

  static String get bannerUnitId =>
      useTestAds ? _testBannerUnitId : _prodBannerUnitId;

  static String get rewardedUnitId =>
      useTestAds ? _testRewardedUnitId : _prodRewardedUnitId;

  static String get nativeUnitId =>
      useTestAds ? _testNativeUnitId : _prodNativeUnitId;

  /// True once consent is resolved and the Mobile Ads SDK is initialized.
  static final ValueNotifier<bool> adsReady = ValueNotifier(false);

  static bool _started = false;

  /// Call once, after the first frame (the consent form needs an Activity).
  static Future<void> init() async {
    if (_started) return;
    _started = true;

    final consentDone = Completer<void>();

    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () {
        // Shows the consent form only if the user's region requires it.
        ConsentForm.loadAndShowConsentFormIfRequired((FormError? error) {
          if (!consentDone.isCompleted) consentDone.complete();
        });
      },
      (FormError error) {
        // Consent info failed to update (e.g. offline). Fall through and let
        // canRequestAds() decide based on any previously stored consent.
        if (!consentDone.isCompleted) consentDone.complete();
      },
    );

    await consentDone.future;

    if (await ConsentInformation.instance.canRequestAds()) {
      await MobileAds.instance.initialize();
      adsReady.value = true;
    }
  }

  /// Whether the app must offer a "Privacy settings" entry (required in
  /// some regions so users can change their consent choice later).
  static Future<bool> privacyOptionsRequired() async {
    final status =
        await ConsentInformation.instance.getPrivacyOptionsRequirementStatus();
    return status == PrivacyOptionsRequirementStatus.required;
  }

  static void showPrivacyOptions() {
    ConsentForm.showPrivacyOptionsForm((FormError? error) {});
  }
}
