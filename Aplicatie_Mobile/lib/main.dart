import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'app.dart';
import 'core/backend.dart';
import 'data/db/app_database.dart';
import 'services/notification_service.dart';
import 'state/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ro');
  final prefs = await SharedPreferences.getInstance();
  if (Backend.enabled) {
    // Sesiunea se reia din telefon; fără internet, aplicația pornește oricum.
    await Supabase.initialize(url: Backend.url, publishableKey: Backend.publishableKey);
  }
  final db = await AppDatabase.open(p.join(await getDatabasesPath(), 'manusa.db'));
  await db.deleteUnfinished();
  final notifications = NotificationService();
  await notifications.init();

  runApp(
    ProviderScope(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        databaseProvider.overrideWithValue(db),
        notificationsProvider.overrideWithValue(notifications),
      ],
      child: const ManusaApp(),
    ),
  );
}
