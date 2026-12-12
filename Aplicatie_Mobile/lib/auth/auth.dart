import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/messages.dart';

/// Rolul contului. Vine din cont (mai târziu din baza de date), nu dintr-un comutator pe ecran.
enum UserRole { patient, doctor }

/// Utilizatorul autentificat.
class AppUser {
  const AppUser({required this.id, required this.name, required this.email, required this.role, required this.details, this.code});

  final String id;
  final String name;
  final String email;
  final UserRole role;

  /// Pacient: vârsta și diagnosticul; medic: specialitatea.
  final String details;

  /// Codul pacientului pentru legarea de medic.
  final String? code;

  bool get isDoctor => role == UserRole.doctor;

  /// „Ion Popescu” → „IP”.
  String get initials => name.replaceAll('Dr. ', '').split(' ').where((p) => p.isNotEmpty).take(2).map((p) => p[0]).join().toUpperCase();

  /// „Ion Popescu” → „Ion”; la medic, „Dr. Pavel”.
  String get shortName => isDoctor ? 'Dr. ${name.split(' ').last}' : name.split(' ').first;
}

/// Eroare de autentificare, cu mesaj gata de afișat.
class AuthException implements Exception {
  const AuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Nivelul de siguranță al unei parole noi (pentru înregistrare și resetare).
enum PasswordStrength { empty, weak, medium, strong }

/// Reguli comune de validare pentru formularele de cont și autentificare.
abstract final class AuthValidation {
  static const minPasswordLength = 8;
  static final _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');
  static final _letterPattern = RegExp(r'[A-Za-zÀ-ÿ]');
  static final _upperPattern = RegExp(r'[A-ZÀ-ÖØ-Þ]');
  static final _lowerPattern = RegExp(r'[a-zß-öø-ÿ]');
  static final _digitPattern = RegExp(r'\d');
  static final _symbolPattern = RegExp(r'[^A-Za-zÀ-ÿ0-9\s]');

  static bool isValidEmail(String raw) {
    final e = raw.trim();
    return e.length <= 254 && _emailPattern.hasMatch(e);
  }

  static bool hasMinLength(String password) => password.length >= minPasswordLength;
  static bool hasLetter(String password) => _letterPattern.hasMatch(password);
  static bool hasDigit(String password) => _digitPattern.hasMatch(password);

  static String? validateNewPassword(String password) {
    if (!hasMinLength(password)) {
      return tr('Parola trebuie să aibă cel puțin 8 caractere.');
    }
    if (!hasLetter(password) || !hasDigit(password)) {
      return tr('Parola trebuie să conțină cel puțin o literă și o cifră.');
    }
    return null;
  }

  static PasswordStrength strengthOf(String password) {
    if (password.isEmpty) return PasswordStrength.empty;
    if (!hasMinLength(password) || !hasLetter(password) || !hasDigit(password)) {
      return PasswordStrength.weak;
    }
    final hasMix = _upperPattern.hasMatch(password) && _lowerPattern.hasMatch(password);
    if (password.length >= 12 && (hasMix || _symbolPattern.hasMatch(password))) {
      return PasswordStrength.strong;
    }
    return PasswordStrength.medium;
  }

  static String? validateAge(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final n = int.tryParse(trimmed);
    if (n == null || n < 1 || n > 130) {
      return tr('Vârsta trebuie să fie între 1 și 130 de ani.');
    }
    return null;
  }
}

/// Limitare locală a încercărilor eșuate de autentificare (completează protecția serverului).
class LoginThrottle {
  LoginThrottle({this.maxAttempts = 5, this.lockout = const Duration(seconds: 30)});

  final int maxAttempts;
  final Duration lockout;
  int _failures = 0;
  DateTime? _lockedUntil;

  Duration remaining(DateTime now) {
    final until = _lockedUntil;
    if (until == null) return Duration.zero;
    final diff = until.difference(now);
    if (diff <= Duration.zero) {
      _lockedUntil = null;
      return Duration.zero;
    }
    return diff;
  }

  void recordFailure(DateTime now) {
    _failures++;
    if (_failures >= maxAttempts) {
      _failures = 0;
      _lockedUntil = now.add(lockout);
    }
  }

  void reset() {
    _failures = 0;
    _lockedUntil = null;
  }
}

/// Autentificarea. Ecranele lucrează doar cu interfața asta: conturile scrise în cod
/// ([HardcodedAuth]) când nu e server, altfel `SupabaseAuth`; ecranele nu știu diferența.
abstract class AuthRepository {
  /// Contul ținut minte de data trecută, sau null.
  AppUser? restore();
  Future<AppUser> signIn(String email, String password, {bool remember = true});
  Future<void> signOut();

  /// Se pot crea conturi noi și reseta parola (doar cu serverul).
  bool get canRegister => false;

  /// Cont nou de pacient. Rolul de medic îl dă doar administratorul.
  Future<AppUser> signUp({required String name, int? age, String diagnosis = '', required String email, required String password}) =>
      throw AuthException(tr('Conturile noi se fac doar cu serverul pornit.'));

  /// Trimite pe e-mail linkul pentru o parolă nouă. Linkul deschide aplicația pe ecranul „Parolă nouă”.
  Future<void> sendResetLink(String email) => throw AuthException(tr('Resetarea parolei merge doar cu serverul pornit.'));

  /// Aplicația a fost deschisă din linkul de resetare: urmează parola nouă.
  Stream<void> get passwordRecovery => const Stream.empty();

  /// Pune parola nouă (după linkul din e-mail) și intră în cont.
  Future<AppUser> setNewPassword(String newPassword) => throw AuthException(tr('Resetarea parolei merge doar cu serverul pornit.'));
}

/// Conturi demonstrative, scrise în cod: folosite când aplicația pornește fără server (de ex. în teste).
class HardcodedAuth extends AuthRepository {
  HardcodedAuth(this._prefs);

  final SharedPreferences _prefs;
  static const _key = 'authUserId';

  static const patient = AppUser(
    id: 'p-ion',
    name: 'Ion Popescu',
    email: 'pacient@manusa.ro',
    role: UserRole.patient,
    details: '68 ani · Parkinson',
    code: 'K7P-3QX',
  );
  static const doctor = AppUser(
    id: 'd-pavel',
    name: 'Dr. Andreea Pavel',
    email: 'medic@manusa.ro',
    role: UserRole.doctor,
    details: 'Neurolog',
  );

  static const _passwords = {'pacient@manusa.ro': 'pacient123', 'medic@manusa.ro': 'medic123'};
  static const accounts = [patient, doctor];

  @override
  AppUser? restore() {
    final id = _prefs.getString(_key);
    for (final a in accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  @override
  Future<AppUser> signIn(String email, String password, {bool remember = true}) async {
    final e = email.trim().toLowerCase();
    if (e.isEmpty || password.isEmpty) throw AuthException(tr('Scrie e-mailul și parola.'));
    final user = accounts.where((a) => a.email == e).firstOrNull;
    if (user == null || _passwords[e] != password) throw AuthException(tr('E-mailul sau parola nu se potrivesc.'));
    if (remember) {
      await _prefs.setString(_key, user.id);
    } else {
      await _prefs.remove(_key);
    }
    return user;
  }

  @override
  Future<void> signOut() => _prefs.remove(_key);
}
