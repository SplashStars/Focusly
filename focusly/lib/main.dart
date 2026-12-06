// ─────────────────────────────────────────────────────────────────────────────
// Focusly — Your Daily Planner
//
// Access model (v1.2.0):
//   • Every install is free for 3 months from its own first launch — every
//     feature, no adverts.
//   • After that the user picks one, and both keep every feature:
//       - carry on free, with a banner advert
//       - Focusly Premium, an annual subscription, no adverts
//   • Existing installs keep whatever they already had: anyone on adverts
//     stays on adverts, anyone who paid keeps premium permanently.
//
// The choice screen is the ONLY thing that ever stands in front of the app,
// and only once the free period has actually run out.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'theme/app_theme.dart';
import 'providers/task_provider.dart';
import 'providers/habit_provider.dart';
import 'providers/project_provider.dart';
import 'services/notification_service.dart';
import 'services/daily_reminder_service.dart';
import 'services/theme_controller.dart';
import 'services/nav_service.dart';
import 'services/locale_controller.dart';
import 'l10n/app_localizations.dart';
import 'services/focus_service.dart';
import 'services/entitlement_service.dart';
import 'services/iap_service.dart';
import 'services/ads_service.dart';
import 'screens/main_screen.dart';
import 'screens/upgrade/upgrade_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  await NotificationService.instance.init();
  await NotificationService.instance.requestPermissions();

  // Queue the standing daily nudge. Re-running this every launch also repairs
  // the schedule after a reboot or an app update, when Android drops alarms.
  final dailyReminder = DailyReminderService();
  await dailyReminder.load();

  // Resolve the palette before the first frame, otherwise a light-theme user
  // sees one dark frame on every launch.
  final themeController = ThemeController();
  await themeController.load();

  // Resolve the language before the first frame too, so no screen renders in
  // the wrong language and then swaps.
  final localeController = LocaleController();
  await localeController.load();

  // Resolve entitlement before the first frame so we never flash the wrong screen.
  final entitlement = EntitlementService();
  await entitlement.load();

  runApp(FocuslyApp(
    entitlement: entitlement,
    dailyReminder: dailyReminder,
    themeController: themeController,
    localeController: localeController,
  ));
}

class FocuslyApp extends StatelessWidget {
  final EntitlementService entitlement;
  final DailyReminderService dailyReminder;
  final ThemeController themeController;
  final LocaleController localeController;

  const FocuslyApp({
    super.key,
    required this.entitlement,
    required this.dailyReminder,
    required this.themeController,
    required this.localeController,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => TaskProvider()),
        ChangeNotifierProvider(create: (_) => HabitProvider()),
        ChangeNotifierProvider(create: (_) => ProjectProvider()),
        ChangeNotifierProvider(create: (_) => NavService()),
        ChangeNotifierProvider(create: (_) => FocusService()),
        ChangeNotifierProvider<EntitlementService>.value(value: entitlement),
        ChangeNotifierProvider<DailyReminderService>.value(value: dailyReminder),
        ChangeNotifierProvider<ThemeController>.value(value: themeController),
        ChangeNotifierProvider<LocaleController>.value(value: localeController),
        ChangeNotifierProvider(create: (_) => AdsService()),
        ChangeNotifierProvider(
          create: (_) {
            final iap = IAPService();
            // Whatever Google Play says about the subscription is written
            // straight back to the entitlement cache - there is no server.
            iap.onSubscriptionState = entitlement.setSubscriptionActive;
            iap.initialize();
            return iap;
          },
        ),
      ],
      child: Consumer2<ThemeController, LocaleController>(
        builder: (context, themes, locales, _) {
          return MaterialApp(
            title: L10n.t.focuslyDailyPlanner,
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: themes.isDark ? ThemeMode.dark : ThemeMode.light,
            // Arabic flips the whole layout; Flutter handles that from the
            // locale, which is why this is set rather than left to the device.
            locale: locales.locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const _AccessGate(),
          );
        },
      ),
    );
  }
}

/// Shows the choice screen only when the free period has run out and the user
/// has not yet picked adverts or Premium. Every other state goes straight in.
class _AccessGate extends StatelessWidget {
  const _AccessGate();

  @override
  Widget build(BuildContext context) {
    return Consumer<EntitlementService>(
      builder: (context, ent, _) {
        if (ent.mustChoose) return const UpgradeScreen();
        return const MainScreen();
      },
    );
  }
}
