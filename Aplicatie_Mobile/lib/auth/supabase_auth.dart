import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../l10n/messages.dart';
import 'auth.dart';

/// Conturile din Supabase. Profilul (nume, rol, cod) se ține și în telefon,
/// ca aplicația să pornească autentificată și fără internet.
class SupabaseAuth extends AuthRepository {
  SupabaseAuth(this._client, this._prefs);

  final sb.SupabaseClient _client;
  final SharedPreferences _prefs;

  static const _profileKey = 'auth.profile';
  static const _rememberKey = 'auth.remember';

  @override
  bool get canRegister => true;

  @override
  AppUser? restore() {
    final session = _client.auth.currentSession;
    final cached = _prefs.getString(_profileKey);
    if (session == null || cached == null) return null;
    if (_prefs.getBool(_rememberKey) == false) {
      // „Ține-mă minte” oprit: sesiunea ține doar până la închiderea aplicației.
      unawaited(signOut());
      return null;
    }
    try {
      final user = appUserFromProfile(jsonDecode(cached) as Map<String, dynamic>);
      return user.id == session.user.id ? user : null;
    } on FormatException {
      // Un profil local deteriorat nu trebuie să împiedice deschiderea aplicației.
      unawaited(_prefs.remove(_profileKey));
      return null;
    } on TypeError {
      unawaited(_prefs.remove(_profileKey));
      return null;
    }
  }

  @override
  Future<AppUser> signIn(String email, String password, {bool remember = true}) async {
    final e = email.trim().toLowerCase();
    if (e.isEmpty || password.isEmpty) throw AuthException(tr('Scrie e-mailul și parola.'));
    if (!AuthValidation.isValidEmail(e)) throw AuthException(tr('E-mailul nu pare corect.'));
    return _guard(() async {
      await _client.auth.signInWithPassword(email: e, password: password);
      return _loadProfile(remember: remember);
    });
  }

  @override
  Future<AppUser> signUp({required String name, int? age, String diagnosis = '', required String email, required String password}) async {
    final e = email.trim().toLowerCase();
    if (name.trim().isEmpty) throw AuthException(tr('Scrie numele tău.'));
    if (age != null && (age < 1 || age > 130)) throw AuthException(tr('Vârsta trebuie să fie între 1 și 130 de ani.'));
    if (!AuthValidation.isValidEmail(e)) throw AuthException(tr('E-mailul nu pare corect.'));
    final passwordError = AuthValidation.validateNewPassword(password);
    if (passwordError != null) throw AuthException(passwordError);
    return _guard(() async {
      final res = await _client.auth.signUp(
        email: e,
        password: password,
        data: {'full_name': name.trim(), 'age': ?age?.toString(), 'diagnosis': diagnosis.trim()},
      );
      if (res.session == null) {
        throw AuthException(tr('Contul e creat. Deschide e-mailul de confirmare, apoi intră în cont.'));
      }
      return _loadProfile(remember: true);
    });
  }

  /// Pe telefon se deschide aplicația; în browser se revine la adresa curentă,
  /// inclusiv subfolderul GitHub Pages. Ambele se adaugă în Supabase Redirect URLs.
  static String get resetRedirect => passwordResetRedirect(web: kIsWeb, base: Uri.base);

  @override
  Future<void> sendResetLink(String email) async {
    final e = email.trim().toLowerCase();
    if (e.isEmpty) throw AuthException(tr('Scrie e-mailul contului.'));
    if (!AuthValidation.isValidEmail(e)) throw AuthException(tr('E-mailul nu pare corect.'));
    await _guard(() => _client.auth.resetPasswordForEmail(e, redirectTo: resetRedirect));
  }

  @override
  Stream<void> get passwordRecovery =>
      _client.auth.onAuthStateChange.where((s) => s.event == sb.AuthChangeEvent.passwordRecovery).map((_) {});

  @override
  Future<AppUser> setNewPassword(String newPassword) async {
    final passwordError = AuthValidation.validateNewPassword(newPassword);
    if (passwordError != null) throw AuthException(passwordError);
    return _guard(() async {
      await _client.auth.updateUser(sb.UserAttributes(password: newPassword));
      return _loadProfile(remember: true);
    });
  }

  @override
  Future<void> signOut() async {
    await _prefs.remove(_profileKey);
    await _prefs.remove(_rememberKey);
    try {
      await _client.auth.signOut();
    } catch (_) {
      // Fără internet: sesiunea locală e ștearsă oricum.
    }
  }

  Future<AppUser> _loadProfile({required bool remember}) async {
    final id = _client.auth.currentUser!.id;
    final row = await _client.from('profiles').select().eq('id', id).single();
    await _prefs.setString(_profileKey, jsonEncode(row));
    await _prefs.setBool(_rememberKey, remember);
    return appUserFromProfile(row);
  }

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on AuthException {
      rethrow;
    } catch (e) {
      throw AuthException(authMessage(e));
    }
  }
}

String passwordResetRedirect({required bool web, required Uri base}) => web
    ? Uri(scheme: base.scheme, host: base.host, port: base.hasPort ? base.port : null, path: base.path.isEmpty ? '/' : base.path).toString()
    : 'ro.manusa.app://login-callback';

/// Rândul din `profiles` → utilizatorul aplicației.
AppUser appUserFromProfile(Map<String, dynamic> r) {
  final doctor = r['role'] == 'doctor';
  final age = r['age'] as int?;
  final diagnosis = (r['diagnosis'] as String? ?? '').trim();
  final details = doctor
      ? (r['details'] as String? ?? '').trim()
      : [
          if (age != null) tr('{0} ani', [age]),
          if (diagnosis.isNotEmpty) diagnosis,
        ].join(' · ');
  return AppUser(
    id: r['id'] as String,
    name: (r['full_name'] as String? ?? '').trim().isEmpty ? (r['email'] as String? ?? '') : (r['full_name'] as String).trim(),
    email: r['email'] as String? ?? '',
    role: doctor ? UserRole.doctor : UserRole.patient,
    details: details.isEmpty ? (doctor ? 'Medic' : 'Pacient') : details,
    code: doctor ? null : r['patient_code'] as String?,
  );
}

/// Eroarea serverului → mesaj în română, gata de afișat.
String authMessage(Object e) {
  if (e is SocketException || e is TimeoutException || e is sb.AuthRetryableFetchException || '$e'.contains('SocketException')) {
    return tr('Nu e conexiune la internet. Încearcă din nou.');
  }
  if (e is sb.AuthWeakPasswordException) return tr('Parola trebuie să aibă cel puțin 8 caractere.');
  if (e is sb.AuthException) {
    return switch (e.code) {
      'invalid_credentials' => tr('E-mailul sau parola nu se potrivesc.'),
      'email_not_confirmed' => tr('Confirmă întâi adresa, din e-mailul primit.'),
      'user_already_exists' || 'email_exists' => tr('Există deja un cont cu acest e-mail.'),
      'weak_password' => tr('Parola trebuie să aibă cel puțin 8 caractere.'),
      'otp_expired' => tr('Codul e greșit sau a expirat. Cere altul.'),
      'over_email_send_rate_limit' || 'over_request_rate_limit' => tr('Prea multe încercări. Mai încearcă peste câteva minute.'),
      'email_address_not_authorized' => tr(
        'Serverul de e-mail al versiunii de test trimite doar către adresele echipei. Cere-i lui Artur să-ți schimbe parola.',
      ),
      'session_expired' ||
      'flow_state_expired' ||
      'flow_state_not_found' => tr('Linkul a expirat sau a fost deschis pe alt telefon. Cere altul.'),
      'email_address_invalid' || 'validation_failed' => tr('E-mailul nu pare corect.'),
      'same_password' => tr('Parola nouă trebuie să fie diferită de cea veche.'),
      'signup_disabled' => tr('Crearea conturilor e oprită momentan.'),
      _ => tr('Nu a mers. Încearcă din nou.'),
    };
  }
  if (e is sb.PostgrestException) return tr('Contul există, dar profilul nu s-a putut citi. Încearcă din nou.');
  return tr('Nu a mers. Încearcă din nou.');
}
