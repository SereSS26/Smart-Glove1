import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import 'app_database.dart';

/// În browser: SQLite compilat în WebAssembly (`web/sqlite3.wasm`, `web/sqflite_sw.js`),
/// cu datele păstrate în browser (IndexedDB).
Future<AppDatabase> openAppDatabase() async => AppDatabase.open('manusa.db', factory: databaseFactoryFfiWeb);
