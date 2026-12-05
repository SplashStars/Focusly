// ─────────────────────────────────────────────────────────────────────────────
// Entitlement Service — decides what the user is allowed to do.
//
// Access model (v1.2.0):
//   1. Every install gets 3 months free, with every feature, counted from ITS
//      OWN first launch. The clock is per-install and rolling: someone who
//      installs two years from now still gets their own three months. There is
//      no fixed company-wide launch date.
//   2. After those 3 months:
//        • Grandfathered installs  -> premium forever, free
//        • Active subscribers      -> premium
//        • Everyone else           -> the free tier, which keeps tasks, habits,
//          the focus timer, Strict Mode and reminders. Premium adds depth.
//   3. There are no adverts in this app, at any tier.
//
// There is no server. Subscription state comes from Google Play Billing on the
// device, cached so a user who opens the app on a plane is not locked out.
//
// The first-launch stamp is the only thing the free period depends on, so
// clearing app data restarts it. That is a known, accepted trade: the
// alternative needs a server, and this app deliberately has none.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How long every new install is free for, counted from its first launch.
const int kFreePeriodDays = 92; // 3 months

enum AccessState {
  /// Inside this install's own 3-month free period — everything is unlocked.
  freePeriod,

  /// Premium: an active subscription, or an install we grandfathered.
  premium,

  /// The permanent free tier.
  free,
}

class EntitlementService extends ChangeNotifier {
  static const _kFirstLaunch = 'first_launch_iso';
  static const _kGrandfathered = 'grandfathered';
  static const _kSubActive = 'sub_active';
  static const _kSubChecked = 'sub_checked_iso';

  /// How long a cached "subscription is active" answer is trusted when Play
  /// cannot be reached. Covers a holiday without internet; short enough that a
  /// lapsed subscription does not stay unlocked indefinitely.
  static const int _offlineGraceDays = 14;

  DateTime? _firstLaunch;
  bool _grandfathered = false;
  bool _subActive = false;
  DateTime? _subChecked;
  bool _ready = false;

  bool get isReady => _ready;
  bool get isGrandfathered => _grandfathered;
  DateTime? get firstLaunch => _firstLaunch;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();

    // Decide grandfathering BEFORE writing the first-launch stamp. An install
    // that already carries the stamp predates this version, which means it was
    // made under the old "pay $2.99 once" promise on the store listing. We
    // cannot honour a product that never existed in Play, so those users get
    // premium outright instead. Decided once and then frozen.
    if (!prefs.containsKey(_kGrandfathered)) {
      final isExistingInstall = prefs.containsKey(_kFirstLaunch);
      _grandfathered = isExistingInstall;
      await prefs.setBool(_kGrandfathered, isExistingInstall);
    } else {
      _grandfathered = prefs.getBool(_kGrandfathered) ?? false;
    }

    final stored = prefs.getString(_kFirstLaunch);
    if (stored == null) {
      _firstLaunch = DateTime.now();
      await prefs.setString(_kFirstLaunch, _firstLaunch!.toIso8601String());
    } else {
      _firstLaunch = DateTime.tryParse(stored) ?? DateTime.now();
    }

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

  /// Whole days left in this install's own free period (0 once it has run out).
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

  /// True when the user actually has a live Play subscription, as opposed to
  /// being grandfathered or inside the free period. The Settings screen uses
  /// this to decide whether there is anything to manage in Google Play.
  bool get isSubscribed => _subTrusted;

  AccessState get state {
    if (_grandfathered) return AccessState.premium;
    if (_subTrusted) return AccessState.premium;
    if (inFreePeriod) return AccessState.freePeriod;
    return AccessState.free;
  }

  /// True when every feature is available, whatever the reason.
  bool get hasFullAccess => state != AccessState.free;

  /// True when premium specifically is owned, rather than merely being inside
  /// the free period. Used by the paywall to decide what to offer.
  bool get isPremium => state == AccessState.premium;

  /// Show a gentle heads-up in the last fortnight of the free period.
  bool get shouldNudge =>
      state == AccessState.freePeriod && freePeriodDaysRemaining <= 14;

  /// Record what Google Play told us about the subscription.
  ///
  /// Called on every launch and after any purchase. [active] false with a fresh
  /// timestamp is how a cancelled subscription actually ends.
  Future<void> setSubscriptionActive(bool active) async {
    final prefs = await SharedPreferences.getInstance();
    _subActive = active;
    _subChecked = DateTime.now();
    await prefs.setBool(_kSubActive, active);
    await prefs.setString(_kSubChecked, _subChecked!.toIso8601String());
    notifyListeners();
  }

  /// Debug helper — not reachable from the UI in release builds.
  Future<void> debugReset() async {
    if (!kDebugMode) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kFirstLaunch);
    await prefs.remove(_kGrandfathered);
    await prefs.remove(_kSubActive);
    await prefs.remove(_kSubChecked);
    _firstLaunch = null;
    _grandfathered = false;
    _subActive = false;
    _subChecked = null;
    notifyListeners();
  }
}
