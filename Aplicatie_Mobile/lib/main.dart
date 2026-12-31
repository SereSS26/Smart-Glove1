import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase, FlutterAuthClientOptions;

import 'l10n/messages.dart';
import 'app.dart';
import 'auth/auth.dart' show DemoSession;
import 'auth/password_recovery.dart';
import 'core/backend.dart';
import 'data/db/open_database.dart';
import 'data/demo_seed.dart';
import 'data/secure_store.dart';
import 'services/notification_service.dart';
import 'services/share_origin.dart' show cleanTempExports;
import 'state/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ro');
  final prefs = await SharedPreferences.getInstance();
  await UiMessages.load(prefs.getString('ui.language') ?? 'ro');
  final secure = kIsWeb ? SecureStore.plain(prefs) : await SecureStore.open(prefs);
  PasswordRecoveryTracker? recovery;
  if (Backend.enabled) {
    final tracker = recovery = PasswordRecoveryTracker();
    // Sesiunea se reia din telefon; fără internet, aplicația pornește oricum.
    await Supabase.initialize(
      url: Backend.url,
      publishableKey: Backend.publishableKey,
      authOptions: FlutterAuthClientOptions(
        // Browserul nu are un loc criptat; acolo SDK-ul își ține sesiunea ca de obicei.
        localStorage: kIsWeb ? null : SecureSessionStorage(secure, 'sb-${Uri.parse(Backend.url).host.split('.').first}-auth-token'),
        pkceAsyncStorage: kIsWeb ? null : SecurePkceStorage(secure),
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
  if (DemoSession(prefs).restore() != null) await fillDemoHistory(db);
  unawaited(cleanTempExports());
  final notifications = NotificationService();
  await notifications.init();

  runApp(
    ProviderScope(
      // Fiecare ecran are butonul lui „Încearcă din nou”; reîncercările ascunse ar întârzia mesajul de eroare.
      retry: (_, _) => null,
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        secureStoreProvider.overrideWithValue(secure),
        databaseProvider.overrideWithValue(db),
        notificationsProvider.overrideWithValue(notifications),
        passwordRecoveryBootstrapProvider.overrideWithValue(recovery),
      ],
      child: const ManusaApp(),
    ),
  );
}
