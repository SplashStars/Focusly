// ─────────────────────────────────────────────────────────────────────────────
// IAP Service — Focusly Premium, an annual subscription (focusly_premium).
//
// Annual only: there is no monthly plan, by design.
//
// There is no backend, so entitlement is read from Google Play on the device.
// On every launch we ask Play to re-deliver active purchases; whatever it says
// is written back to EntitlementService, which caches it for offline use. That
// cache is what lets a cancelled subscription actually lapse: Play simply stops
// re-delivering the purchase, we see nothing, and we record "not active".
//
// This NEVER blocks the app at launch. The free tier is a real product.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import '../services/locale_controller.dart';

/// Play Console: Monetise > Products > Subscriptions.
const String kPremiumProductId = 'focusly_premium';

enum PurchaseUiState { idle, loading, pending, success, error }

class IAPService extends ChangeNotifier {
  final InAppPurchase _iap = InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _sub;

  bool _available = false;
  ProductDetails? _product;
  PurchaseUiState _uiState = PurchaseUiState.idle;
  String? _error;

  /// True once we have seen an active subscription in the current query.
  bool _sawActive = false;

  /// Set by the app so Play's answer can be persisted.
  Future<void> Function(bool active)? onSubscriptionState;

  bool get isAvailable => _available;
  ProductDetails? get product => _product;
  PurchaseUiState get uiState => _uiState;
  String? get error => _error;

  /// Localised price straight from Play, so the user sees their own currency.
  /// The fallback is only ever shown if the store could not be reached.
  String get priceLabel => _product?.price ?? r'$4.99';

  Future<void> initialize() async {
    _available = await _iap.isAvailable();
    if (!_available) {
      // Store unreachable: say nothing about the subscription rather than
      // wrongly reporting it inactive and locking out a paying user.
      notifyListeners();
      return;
    }

    _sub = _iap.purchaseStream.listen(
      _onPurchaseUpdate,
      onDone: () => _sub?.cancel(),
      onError: (Object e) {
        _uiState = PurchaseUiState.error;
        _error = e.toString();
        notifyListeners();
      },
    );

    final response = await _iap.queryProductDetails({kPremiumProductId});
    if (response.productDetails.isNotEmpty) {
      _product = response.productDetails.first;
    }
    notifyListeners();

    await refreshEntitlement();
  }

  /// Ask Play to re-deliver active purchases, then record the answer.
  ///
  /// Play gives no "finished" callback, so we listen for a short window and
  /// treat silence as "nothing active". That is the standard approach for an
  /// app with no server, and the worst case is a user who re-opens the app.
  Future<void> refreshEntitlement() async {
    if (!_available) return;
    _sawActive = false;
    try {
      await _iap.restorePurchases();
    } catch (_) {
      return; // Could not reach Play — leave the cached answer alone.
    }
    await Future<void>.delayed(const Duration(seconds: 4));
    await onSubscriptionState?.call(_sawActive);
  }

  Future<void> _onPurchaseUpdate(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      switch (p.status) {
        case PurchaseStatus.pending:
          _uiState = PurchaseUiState.pending;
          notifyListeners();
          break;

        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          if (p.productID == kPremiumProductId) {
            _sawActive = true;
            await onSubscriptionState?.call(true);
            _uiState = PurchaseUiState.success;
            notifyListeners();
          }
          break;

        case PurchaseStatus.error:
          _uiState = PurchaseUiState.error;
          _error = p.error?.message ?? L10n.t.purchaseFailedPleaseTryAgain;
          notifyListeners();
          break;

        case PurchaseStatus.canceled:
          _uiState = PurchaseUiState.idle;
          notifyListeners();
          break;
      }

      if (p.pendingCompletePurchase) {
        await _iap.completePurchase(p);
      }
    }
  }

  /// Start the Google Play subscription flow.
  ///
  /// Subscriptions go through buyNonConsumable on Android; the plugin routes it
  /// to the right Play Billing call from the product type.
  Future<void> subscribe() async {
    if (!_available || _product == null) {
      _uiState = PurchaseUiState.error;
      _error = L10n.t.theStoreIsUnavailableRightNow;
      notifyListeners();
      return;
    }
    _uiState = PurchaseUiState.loading;
    _error = null;
    notifyListeners();

    try {
      await _iap.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: _product!),
      );
    } catch (e) {
      _uiState = PurchaseUiState.error;
      _error = e.toString();
      notifyListeners();
    }
  }

  /// Restore on a reinstall or a new phone.
  Future<void> restore() async {
    if (!_available) return;
    _uiState = PurchaseUiState.loading;
    _error = null;
    notifyListeners();
    await refreshEntitlement();
    if (_uiState == PurchaseUiState.loading) {
      _uiState = PurchaseUiState.idle;
      notifyListeners();
    }
  }

  void clearError() {
    _error = null;
    _uiState = PurchaseUiState.idle;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
