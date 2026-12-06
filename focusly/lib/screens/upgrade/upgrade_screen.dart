// ─────────────────────────────────────────────────────────────────────────────
// Upgrade Screen — the choice at the end of the 3-month free period.
//
// Two ways to carry on, and BOTH keep every feature and all existing data:
//   • Focusly Premium — an annual subscription, no adverts
//   • Carry on free, with a banner advert
//
// The screen blocks only when the user has not chosen yet (mustChoose). Opened
// from Settings afterwards it is an ordinary, dismissible page, and someone
// already on adverts sees just the Premium offer rather than being asked to
// pick adverts they already have.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../theme/app_theme.dart';
import '../../services/entitlement_service.dart';
import '../../services/iap_service.dart';
import '../../services/locale_controller.dart';

class UpgradeScreen extends StatelessWidget {
  const UpgradeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final iap = context.watch<IAPService>();
    final ent = context.watch<EntitlementService>();
    final busy = iap.uiState == PurchaseUiState.loading ||
        iap.uiState == PurchaseUiState.pending;

    // No way out until a choice is made — that is the whole point of this
    // state. Everywhere else the screen behaves like a normal page.
    final blocking = ent.mustChoose;

    return PopScope(
      canPop: !blocking,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: blocking
            ? null
            : AppBar(
                backgroundColor: AppColors.background,
                elevation: 0,
                leading: IconButton(
                  icon: Icon(Icons.close, color: AppColors.textSecondary),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(24, blocking ? 32 : 8, 24, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      gradient: AppColors.goldGradient,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Icon(Icons.workspace_premium,
                        color: Colors.white, size: 38),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  _title(ent, blocking),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _subtitle(ent, blocking),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 28),

                if (!ent.isPremium) ...[
                  // ── Focusly Premium, annual ─────────────────────────────
                  _OptionCard(
                    highlighted: true,
                    badge: L10n.t.bestValue,
                    icon: Icons.workspace_premium,
                    iconColor: AppColors.gold,
                    title: L10n.t.focuslyPremium,
                    price: iap.priceLabel,
                    priceNote: L10n.t.perYear,
                    bullets: [
                      L10n.t.noAdvertsEver,
                      L10n.t.everyFeatureStaysUnlocked,
                      L10n.t.cancelAnytimeInPlay,
                    ],
                    action: ElevatedButton(
                      onPressed: busy
                          ? null
                          : () => context.read<IAPService>().subscribe(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.gold,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: busy
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : Text(L10n.t.subscribeYearly,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 15)),
                    ),
                  ),

                  // ── Carry on free, with adverts ─────────────────────────
                  // Hidden for someone already on adverts: they have this.
                  if (!ent.showAds) ...[
                    const SizedBox(height: 16),
                    _OptionCard(
                      highlighted: false,
                      icon: Icons.campaign_outlined,
                      iconColor: AppColors.primaryLight,
                      title: L10n.t.continueFree,
                      price: L10n.t.free,
                      priceNote: L10n.t.supportedByAdverts,
                      bullets: [
                        L10n.t.everyFeatureStaysUnlocked,
                        L10n.t.aSmallBannerAdvertIsShown,
                        L10n.t.nothingToPay,
                        L10n.t.youCanUnlockLaterAtAny,
                      ],
                      action: OutlinedButton(
                        onPressed: busy
                            ? null
                            : () async {
                                await context
                                    .read<EntitlementService>()
                                    .acceptAds();
                                if (context.mounted && !blocking) {
                                  Navigator.of(context).maybePop();
                                }
                              },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                          side: BorderSide(color: AppColors.surfaceHighlight),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: Text(L10n.t.continueWithAdverts,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 15)),
                      ),
                    ),
                  ],
                ],

                if (iap.error != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.error.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(10),
                      border:
                          Border.all(color: AppColors.error.withOpacity(0.4)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline,
                            color: AppColors.error, size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            iap.error!,
                            style:
                                TextStyle(color: AppColors.error, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 20),
                TextButton(
                  onPressed:
                      busy ? null : () => context.read<IAPService>().restore(),
                  child: Text(
                    L10n.t.alreadyPaidRestorePurchase,
                    style:
                        TextStyle(color: AppColors.textSecondary, fontSize: 13),
                  ),
                ),
                if (!blocking)
                  TextButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: Text(
                      L10n.t.notNow,
                      style:
                          TextStyle(color: AppColors.textMuted, fontSize: 13),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _title(EntitlementService ent, bool blocking) {
    if (ent.isPremium) return L10n.t.premiumActive;
    if (blocking) return L10n.t.your3MonthsAreUp;
    return L10n.t.focuslyPremium;
  }

  String _subtitle(EntitlementService ent, bool blocking) {
    if (ent.isPremium) return L10n.t.thankYouEverythingUnlocked;
    if (blocking) return L10n.t.thanksForUsingFocuslyChooseHow;
    if (ent.inFreePeriod) return L10n.t.everythingFreeUntil;
    return L10n.t.yourFreePeriodHasEnded;
  }
}

class _OptionCard extends StatelessWidget {
  final bool highlighted;
  final String? badge;
  final IconData icon;
  final Color iconColor;
  final String title;
  final String price;
  final String priceNote;
  final List<String> bullets;
  final Widget action;

  const _OptionCard({
    required this.highlighted,
    this.badge,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.price,
    required this.priceNote,
    required this.bullets,
    required this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: highlighted
              ? AppColors.gold.withOpacity(0.55)
              : AppColors.surfaceHighlight,
          width: highlighted ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: iconColor, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (badge != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.gold.withOpacity(0.18),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    badge!,
                    style: TextStyle(
                      color: AppColors.gold,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                price,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  priceNote,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          for (final b in bullets)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.check, color: iconColor, size: 16),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      b,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          action,
        ],
      ),
    );
  }
}
