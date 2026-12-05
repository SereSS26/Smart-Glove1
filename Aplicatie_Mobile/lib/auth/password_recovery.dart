import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

/// Reține recuperarea confirmată de Supabase până când utilizatorul salvează
/// parola. Ultimul eveniment din SDK poate fi deja un refresh la montarea UI.
class PasswordRecoveryTracker {
  StreamSubscription<sb.AuthState>? _subscription;
  final _changes = StreamController<bool>.broadcast(sync: true);
  bool _pending = false;

  bool get pending => _pending;
  Stream<bool> get changes => _changes.stream;

  /// Se apelează înainte ca SDK-ul să schimbe codul/tokenul din callback pe o
  /// sesiune. Apelurile ulterioare nu adaugă abonamente duplicate.
  void bind(Stream<sb.AuthState> events) {
    _subscription ??= events.listen(
      (state) {
        if (state.event == sb.AuthChangeEvent.passwordRecovery && state.session != null) {
          _set(true);
        } else if (state.event == sb.AuthChangeEvent.signedOut) {
          _set(false);
        }
      },
      // O eroare de rețea la refresh nu este o recuperare de parolă sau logout.
      onError: (Object _, StackTrace _) {},
    );
  }

  void complete() => _set(false);

  void _set(bool value) {
    if (_pending == value) return;
    _pending = value;
    _changes.add(value);
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    await _changes.close();
  }
}

/// Aceiași parametri folosiți de filtrul implicit Supabase, atât în query cât
/// și în fragment. Tipul linkului nu activează singur recuperarea parolei.
bool isAuthCallbackUri(Uri uri) {
  try {
    final fragment = Uri.splitQueryString(uri.fragment);
    return const [
      'access_token',
      'code',
      'error',
      'error_code',
      'error_description',
    ].any((key) => uri.queryParameters.containsKey(key) || fragment.containsKey(key));
  } on FormatException {
    return false;
  }
}
