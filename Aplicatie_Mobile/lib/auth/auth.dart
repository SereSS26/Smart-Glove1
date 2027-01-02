import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/messages.dart';

/// Rolul contului. Îl dă serverul; alegerea de pe ecran spune doar ce fel de cont se cere.
enum UserRole {
  patient,
  doctor,

  /// Personal medical neverificat încă: nu vede datele niciunui pacient.
  pendingDoctor;

  static UserRole fromServer(Object? role) => switch (role) {
    'doctor' => doctor,
    'pending_doctor' => pendingDoctor,
    _ => patient,
  };
}

/// Utilizatorul autentificat.
class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.details,
    this.code,
    this.isDemo = false,
  });

  final String id;
  final String name;
  final String email;
  final UserRole role;

  /// Pacient: vârsta și diagnosticul; medic: specialitatea.
  final String details;

  /// Codul pacientului pentru legarea de medic.
  final String? code;

  /// Cont demonstrativ: date inventate, ținute doar pe acest telefon.
  final bool isDemo;

  bool get isDoctor => role == UserRole.doctor;
  bool get isPatient => role == UserRole.patient;

  AppUser copyWith({String? code}) =>
      AppUser(id: id, name: name, email: email, role: role, details: details, code: code ?? this.code, isDemo: isDemo);

  /// „Ion Popescu” → „IP”.
  String get initials => name.replaceAll('Dr. ', '').split(' ').where((p) => p.isNotEmpty).take(2).map((p) => p[0]).join().toUpperCase();

  /// „Ion Popescu” → „Ion”; la medic, „Dr. Pavel”.
  String get shortName => !isPatient ? 'Dr. ${name.split(' ').last}' : name.split(' ').first;
}

/// Eroare de autentificare, cu mesaj gata de afișat.
class AuthException implements Exception {
  const AuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Contul există, dar adresa nu e confirmată: urmează linkul din e-mail.
class ConfirmEmailException extends AuthException {
  ConfirmEmailException(this.email) : super(tr('Confirmă întâi adresa, din e-mailul primit.'));
  final String email;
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

/// Conturile. Cu server: `SupabaseAuth`. Fără server (de exemplu în teste): [OfflineAuth], unde merge
/// doar modul demonstrativ. Ecranele nu știu diferența.
abstract class AuthRepository {
  /// Contul ținut minte de data trecută, sau null.
  AppUser? restore();
  Future<AppUser> signIn(String email, String password, {bool remember = true});
  Future<void> signOut();

  /// Se pot crea conturi și reseta parola (doar cu serverul).
  bool get canRegister => false;

  /// Cont nou. Cu [medicalStaff], contul așteaptă verificarea; rolul de medic îl dă doar serverul.
  /// Aruncă [ConfirmEmailException] dacă adresa trebuie confirmată întâi.
  Future<AppUser> signUp({
    required String name,
    int? age,
    String diagnosis = '',
    required String email,
    required String password,
    bool medicalStaff = false,
  }) => throw AuthException(_needsServer);

  Future<void> resendConfirmation(String email) => throw AuthException(_needsServer);

  /// Trimite pe e-mail linkul pentru o parolă nouă. Linkul deschide aplicația pe ecranul „Parolă nouă”.
  Future<void> sendResetLink(String email) => throw AuthException(_needsServer);

  /// Aplicația a fost deschisă din linkul de resetare: urmează parola nouă.
  Stream<void> get passwordRecovery => const Stream.empty();

  /// Sesiunea s-a deschis dintr-un link din e-mail (`true`) sau a fost închisă de server (`false`).
  Stream<bool> get sessionEvents => const Stream.empty();

  /// Pune parola nouă (după linkul din e-mail) și intră în cont.
  Future<AppUser> setNewPassword(String newPassword) => throw AuthException(_needsServer);

  /// Recitește profilul de pe server: rolul sau codul se pot schimba cât timp aplicația e deschisă.
  Future<AppUser> refresh() => throw AuthException(_needsServer);

  /// Un cod nou pentru medic; cel vechi nu mai merge.
  Future<String> newPatientCode() => throw AuthException(_needsServer);

  /// Șterge definitiv contul și toate datele de pe server. Cere parola încă o dată.
  Future<void> deleteAccount(String password) => throw AuthException(_needsServer);

  /// Tokenul sesiunii, pentru serverul vocal.
  Future<String?> accessToken({bool refresh = false}) async => null;

  static String get _needsServer => tr('Conturile merg doar cu serverul pornit. Poți încerca modul demonstrativ.');
}

class OfflineAuth extends AuthRepository {
  @override
  AppUser? restore() => null;

  @override
  Future<AppUser> signIn(String email, String password, {bool remember = true}) async => throw AuthException(AuthRepository._needsServer);

  @override
  Future<void> signOut() async {}
}

/// Modul demonstrativ: fără parolă și fără server. Lucrează doar cu date inventate de pe acest telefon,
/// deci nu poate ajunge la datele unui om adevărat.
class DemoSession {
  DemoSession(this._prefs);

  final SharedPreferences _prefs;
  static const _key = 'authUserId';

  static const patient = AppUser(
    id: 'p-ion',
    name: 'Ion Popescu',
    email: '',
    role: UserRole.patient,
    details: '68 de ani · Parkinson',
    code: 'K7P-3QX',
    isDemo: true,
  );
  static const doctor = AppUser(
    id: 'd-pavel',
    name: 'Dr. Andreea Pavel',
    email: '',
    role: UserRole.doctor,
    details: 'Neurolog',
    isDemo: true,
  );

  AppUser? restore() {
    final id = _prefs.getString(_key);
    return [patient, doctor].where((u) => u.id == id).firstOrNull;
  }

  Future<AppUser> enter(UserRole role) async {
    final user = role == UserRole.doctor ? doctor : patient;
    await _prefs.setString(_key, user.id);
    return user;
  }

  Future<void> leave() => _prefs.remove(_key);
}
