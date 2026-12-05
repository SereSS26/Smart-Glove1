import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'app_database.dart';

/// Pe telefon: fișierul `manusa.db` din folderul de baze de date al aplicației.
Future<AppDatabase> openAppDatabase() async => AppDatabase.open(p.join(await getDatabasesPath(), 'manusa.db'));
