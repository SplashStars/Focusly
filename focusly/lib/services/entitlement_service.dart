// ─────────────────────────────────────────────────────────────────────────────
// Entitlement Service — decides what the user is allowed to do.
//
// Access model (v1.2.0):
//   1. Everyone is free, with every feature, until the end of the launch free
//      period: kCommercialLaunch + 3 months. ONE global clock, not a per-install
//      countdown, so the free launch is a real phase of the business rather than
//      a rolling trial that never ends.
//   2. After that date:
//        • Grandfathered installs  -> premium forever, free
//        • Active subscribers      -> premium
//        • Everyone else           -> the free tier, which keeps tasks, habits,
//          the focus timer, Strict Mode and reminders. Premium adds depth.
//   3. There are no adverts in this app, at any tier.
//
// There is no server. Subscription state comes from Google Play Billing on the
// device, cached so a user who opens the app on a plane is not locked out.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The official commercial launch date.
///
/// CHANGE THIS before shipping. Everything free runs from here to +3 months,
/// and the date is also shown to users, so it must be the real one.
final DateTime kCommercialLaunch = DateTime.utc(2026, 12, 31);

/// Length of the free launch phase.
const int kFreeLaunchDays = 92; // ~3 months

/// The moment the free launch phase ends and premium starts mattering.
final DateTime kFreePeriodEnds =
    kCommercialLaunch.add(const Duration(days: kFreeLaunchDays));

enum AccessState {
  /// Inside the global free launch window — everyone has everything.
  freeLaunch,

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

  /// True while the global free launch window is still open.
  bool get inFreeLaunch => DateTime.now().toUtc().isBefore(kFreePeriodEnds);

  /// Whole days left in the free launch window (0 once it has closed).
  int get freeLaunchDaysRemaining {
    final left = kFreePeriodEnds.difference(DateTime.now().toUtc()).inDays;
    return left < 0 ? 0 : left;
  }

  /// A cached subscription answer is only trusted for a while.
  bool get _subTrusted {
    if (!_subActive) return false;
    if (_subChecked == null) return false;
    return DateTime.now().difference(_subChecked!).inDays <= _offlineGraceDays;
  }

  AccessState get state {
    if (_grandfathered) return AccessState.premium;
    if (_subTrusted) return AccessState.premium;
    if (inFreeLaunch) return AccessState.freeLaunch;
    return AccessState.free;
  }

  /// True when every feature is available, whatever the reason.
  bool get hasFullAccess => state != AccessState.free;

  /// True when premium specifically is owned, rather than merely being inside
  /// the free launch window. Used by the paywall to decide what to offer.
  bool get isPremium => state == AccessState.premium;

  /// Show a gentle heads-up in the last fortnight of the free launch window.
  bool get shouldNudge =>
      state == AccessState.freeLaunch && freeLaunchDaysRemaining <= 14;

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
