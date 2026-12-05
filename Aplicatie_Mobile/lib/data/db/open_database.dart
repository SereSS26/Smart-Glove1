// Deschiderea bazei de date diferă între telefon (fișier SQLite) și browser (SQLite în WebAssembly).
export 'open_database_io.dart' if (dart.library.js_interop) 'open_database_web.dart';
