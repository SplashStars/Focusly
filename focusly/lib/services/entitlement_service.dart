// ─────────────────────────────────────────────────────────────────────────────
// Entitlement Service — decides what the user is allowed to do.
//
// Access model (v1.2.0):
//   1. Every install gets 3 months free, every feature, no adverts, counted
//      from ITS OWN first launch. Rolling and per-install: someone installing
//      two years from now still gets their own three months.
//   2. When those 3 months run out the user picks one, and both keep every
//      feature and all their data:
//        • Carry on free, with a banner advert
//        • Focusly Premium — an annual subscription, no adverts
//   3. Existing installs are read from the keys the old build already wrote:
//        • premium_unlocked == true  -> permanent premium, honoured forever
//        • ads_accepted     == true  -> stays on adverts, no interruption
//        • otherwise                 -> the normal per-install clock
//      No migration step and no special case: the old keys ARE the migration.
//
// There is no server. Subscription state comes from Google Play Billing on the
// device, cached so a user who opens the app on a plane is not locked out.
//
// The first-launch stamp is the only thing the free period depends on, so
// clearing app data restarts it. A known, accepted trade: the alternative
// needs a server, and this app deliberately has none.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How long every new install is free for, counted from its first launch.
const int kFreePeriodDays = 92; // 3 months

enum AccessState {
  /// Inside this install's own 3-month free period — everything, no adverts.
  freePeriod,

  /// Paid: an active subscription, or a legacy one-time unlock.
  premium,

  /// Free, with a banner advert. Every feature still works.
  supportedByAds,

  /// Free period over and no choice made yet — the choice screen is shown.
  choiceRequired,
}

class EntitlementService extends ChangeNotifier {
  static const _kFirstLaunch = 'first_launch_iso';

  /// Written by the pre-1.2.0 build when someone bought the one-time unlock.
  /// Nobody could actually buy it (the product never existed in Play), but the
  /// key is honoured anyway so that if any device does carry it, that user
  /// keeps premium forever.
  static const _kLegacyPaid = 'premium_unlocked';

  /// Written when a user chooses adverts — by the old build and by this one.
  static const _kAdsAccepted = 'ads_accepted';

  static const _kSubActive = 'sub_active';
  static const _kSubChecked = 'sub_checked_iso';

  /// How long a cached "subscription is active" answer is trusted when Play
  /// cannot be reached. Covers a holiday without internet; short enough that a
  /// lapsed subscription does not stay unlocked indefinitely.
  static const int _offlineGraceDays = 14;

  DateTime? _firstLaunch;
  bool _legacyPaid = false;
  bool _adsAccepted = false;
  bool _subActive = false;
  DateTime? _subChecked;
  bool _ready = false;

  bool get isReady => _ready;
  bool get isLegacyPaid => _legacyPaid;
  bool get adsAccepted => _adsAccepted;
  DateTime? get firstLaunch => _firstLaunch;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();

    final stored = prefs.getString(_kFirstLaunch);
    if (stored == null) {
      _firstLaunch = DateTime.now();
      await prefs.setString(_kFirstLaunch, _firstLaunch!.toIso8601String());
    } else {
      _firstLaunch = DateTime.tryParse(stored) ?? DateTime.now();
    }

    _legacyPaid = prefs.getBool(_kLegacyPaid) ?? false;
    _adsAccepted = prefs.getBool(_kAdsAccepted) ?? false;
    _subActive = prefs.getBool(_kSubActive) ?? false;
    final checked = prefs.getString(_kSubChecked);
    _subChecked = checked == null ? null : DateTime.tryParse(checked);

    _ready = true;
    notifyListeners();
  }

  /// Whole days this install has been in use.
  int get daysUsed {
    if (_firstLaunch == null) return 0;
    final d = DateTime.now().difference(_firstLaunch!).inDays;
    return d < 0 ? 0 : d; // guards a clock set backwards
  }

  /// Whole days left in this install's free period (0 once it has run out).
  int get freePeriodDaysRemaining {
    final left = kFreePeriodDays - daysUsed;
    return left < 0 ? 0 : left;
  }

  /// True while this install's own 3-month free period is still running.
  bool get inFreePeriod => freePeriodDaysRemaining > 0;

  /// A cached subscription answer is only trusted for a while.
  bool get _subTrusted {
    if (!_subActive) return false;
    if (_subChecked == null) return false;
    return DateTime.now().difference(_subChecked!).inDays <= _offlineGraceDays;
  }

  /// True when the user has a live Play subscription, as opposed to a legacy
  /// unlock. Settings uses this to decide whether Play has anything to manage.
  bool get isSubscribed => _subTrusted;

  AccessState get state {
    if (_legacyPaid) return AccessState.premium;
    if (_subTrusted) return AccessState.premium;
    if (inFreePeriod) return AccessState.freePeriod;
    if (_adsAccepted) return AccessState.supportedByAds;
    return AccessState.choiceRequired;
  }

  /// Every feature is available in every state — only adverts differ.
  bool get isPremium => state == AccessState.premium;

  /// True when a banner advert should be displayed.
  bool get showAds => state == AccessState.supportedByAds;

  /// True when the blocking choice screen must be shown.
  bool get mustChoose => state == AccessState.choiceRequired;

  /// Show a gentle heads-up in the last fortnight of the free period.
  bool get shouldNudge =>
      state == AccessState.freePeriod && freePeriodDaysRemaining <= 14;

  /// The user chose to carry on free, with adverts.
  Future<void> acceptAds() async {
    final prefs = await SharedPreferences.getInstance();
    _adsAccepted = true;
    await prefs.setBool(_kAdsAccepted, true);
    notifyListeners();
  }

  /// Record what Google Play told us about the subscription.
  ///
  /// Called on every launch and after any purchase. [active] false with a fresh
  /// timestamp is how a cancelled subscription actually ends — the user then
  /// falls back to the advert-supported tier or the choice screen.
  Future<void> setSubscriptionActive(bool active) async {
    final prefs = await SharedPreferences.getInstance();
    _subActive = active;
    _subChecked = DateTime.now();
    await prefs.setBool(_kSubActive, active);
    await prefs.setString(_kSubChecked, _subChecked!.toIso8601String());

    // Subscribing is how you get rid of the adverts, so clear the flag. If the
    // subscription later lapses the user is asked to choose again rather than
    // silently dropped back into adverts they did not re-consent to.
    if (active && _adsAccepted) {
      _adsAccepted = false;
      await prefs.setBool(_kAdsAccepted, false);
    }
    notifyListeners();
  }

  /// Debug helper — not reachable from the UI in release builds.
  Future<void> debugReset() async {
    if (!kDebugMode) return;
    final prefs = await SharedPreferences.getInstance();
    for (final k in [
      _kFirstLaunch,
      _kLegacyPaid,
      _kAdsAccepted,
      _kSubActive,
      _kSubChecked,
    ]) {
      await prefs.remove(k);
    }
    _firstLaunch = null;
    _legacyPaid = false;
    _adsAccepted = false;
    _subActive = false;
    _subChecked = null;
    notifyListeners();
  }
}
