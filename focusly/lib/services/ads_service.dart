// ─────────────────────────────────────────────────────────────────────────────
// Ads Service — the banner shown to users who chose adverts over Premium.
//
// Adverts are ONLY loaded when EntitlementService.showAds is true, i.e. the
// 3-month free period has ended and the user explicitly chose adverts. People
// inside their free period and subscribers never see one.
//
// CONSENT: in the EEA and the UK, Google's EU user consent policy requires a
// consent message BEFORE the advertising ID is read or a personalised ad is
// requested. The pre-1.2.0 build had none, which was a live policy breach. The
// User Messaging Platform handles it here: outside those regions
// canRequestAds() is true straight away and the user sees nothing, so this
// costs non-EEA users a single no-op round trip and nothing else.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

class AdConfig {
  /// Google's official TEST banner unit. Serves real-looking test ads and
  /// never generates invalid traffic.
  static const String testBanner = 'ca-app-pub-3940256099942544/6300978111';

  /// Real AdMob banner unit id (AdMob app: Focusly - Daily Planner).
  static const String prodBanner = 'ca-app-pub-7215079923944618/9228143354';

  /// Uses the production unit in release builds, the test unit otherwise.
  static String get bannerUnitId {
    if (kReleaseMode && prodBanner.isNotEmpty) return prodBanner;
    return testBanner;
  }

  /// True once a real AdMob unit has been wired in.
  static bool get isConfigured => prodBanner.isNotEmpty;
}

class AdsService extends ChangeNotifier {
  bool _initialized = false;
  bool _consentAsked = false;
  bool _privacyOptionsRequired = false;

  bool get isInitialized => _initialized;

  /// True when the user is in a region where they must be able to re-open the
  /// consent form later. Settings shows its row only when this is true.
  bool get privacyOptionsRequired => _privacyOptionsRequired;

  /// Gather consent if required, then start the ads SDK.
  ///
  /// Safe to call repeatedly; the work happens once.
  Future<void> initialize() async {
    if (_initialized) return;

    await _gatherConsent();

    // Inside the EEA this is false until the user has answered the form; if
    // they decline, we simply never initialise the SDK and no advert loads.
    // Outside the EEA it is true immediately.
    bool canRequest;
    try {
      canRequest = await ConsentInformation.instance.canRequestAds();
    } catch (_) {
      canRequest = false;
    }
    if (!canRequest) {
      notifyListeners();
      return;
    }

    await MobileAds.instance.initialize();
    _initialized = true;
    notifyListeners();
  }

  Future<void> _gatherConsent() async {
    if (_consentAsked) return;
    _consentAsked = true;

    final done = Completer<void>();
    try {
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () async {
          try {
            if (await ConsentInformation.instance.isConsentFormAvailable()) {
              await ConsentForm.loadAndShowConsentFormIfRequired((_) {});
            }
            final status = await ConsentInformation.instance
                .getPrivacyOptionsRequirementStatus();
            _privacyOptionsRequired =
                status == PrivacyOptionsRequirementStatus.required;
          } catch (_) {
            // Form failed to load or show. canRequestAds() stays false inside
            // the EEA, so we fall through to showing no advert at all, which
            // is the safe direction to fail in.
          }
          if (!done.isCompleted) done.complete();
        },
        (FormError error) {
          if (!done.isCompleted) done.complete();
        },
      );
    } catch (_) {
      if (!done.isCompleted) done.complete();
    }

    // Never let a slow or wedged consent round trip hold up the first frame.
    await done.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () {},
    );
  }

  /// Re-open the consent form so a user can change their mind. Required by
  /// Google wherever [privacyOptionsRequired] is true.
  Future<void> showPrivacyOptions() async {
    try {
      await ConsentForm.showPrivacyOptionsForm((_) {});
    } catch (_) {
      // Nothing useful to tell the user; the form simply does not appear.
    }
  }

  /// Create a fresh banner. The caller owns disposal.
  BannerAd createBanner({VoidCallback? onLoaded, VoidCallback? onFailed}) {
    return BannerAd(
      adUnitId: AdConfig.bannerUnitId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) => onLoaded?.call(),
        onAdFailedToLoad: (ad, err) {
          ad.dispose();
          onFailed?.call();
        },
      ),
    );
  }
}
