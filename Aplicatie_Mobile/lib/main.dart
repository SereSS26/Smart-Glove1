import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase, FlutterAuthClientOptions;

import 'l10n/messages.dart';
import 'app.dart';
import 'auth/password_recovery.dart';
import 'core/backend.dart';
import 'data/db/open_database.dart';
import 'services/notification_service.dart';
import 'state/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ro');
  final prefs = await SharedPreferences.getInstance();
  await UiMessages.load(prefs.getString('ui.language') ?? 'ro');
  PasswordRecoveryTracker? recovery;
  if (Backend.enabled) {
    final tracker = recovery = PasswordRecoveryTracker();
    // Sesiunea se reia din telefon; fără internet, aplicația pornește oricum.
    await Supabase.initialize(
      url: Backend.url,
      publishableKey: Backend.publishableKey,
      authOptions: FlutterAuthClientOptions(
        detectSessionInUriPredicate: (uri) {
          // SDK-ul a creat clientul, dar încă nu a procesat acest callback.
          // Păstrăm evenimentul confirmat înainte de runApp și de orice refresh.
          tracker.bind(Supabase.instance.client.auth.onAuthStateChange);
          return isAuthCallbackUri(uri);
        },
      ),
    );
    tracker.bind(Supabase.instance.client.auth.onAuthStateChange);
  }
  final db = await openAppDatabase();
  await db.deleteUnfinished();
  final notifications = NotificationService();
  await notifications.init();

  runApp(
    ProviderScope(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        databaseProvider.overrideWithValue(db),
        notificationsProvider.overrideWithValue(notifications),
        passwordRecoveryBootstrapProvider.overrideWithValue(recovery),
      ],
      child: const ManusaApp(),
    ),
  );
}
