import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../l10n/messages.dart';
import 'auth.dart';
import 'supabase_auth.dart' show authMessage;

enum DoctorRequestStatus { pending, approved, rejected }

/// Cererea de verificare trimisă de un medic fără cod de invitație.
class DoctorRequest {
  const DoctorRequest({
    required this.fullName,
    required this.specialty,
    required this.clinic,
    required this.licenseRef,
    this.status = DoctorRequestStatus.pending,
    this.note = '',
  });

  final String fullName;
  final String specialty;
  final String clinic;
  final String licenseRef;
  final DoctorRequestStatus status;

  /// Motivul scris de administrator la respingere.
  final String note;
}

/// Verificarea personalului medical. Rolul de medic îl dă doar serverul: pe loc, pentru un cod de
/// invitație valabil, sau după ce administratorul aprobă cererea.
class DoctorVerification {
  DoctorVerification(this._client);

  final sb.SupabaseClient _client;
  static const _table = 'doctor_verification_requests';

  Future<DoctorRequest?> request() => _guard(() async {
    final row = await _client.from(_table).select().maybeSingle();
    if (row == null) return null;
    return DoctorRequest(
      fullName: row['full_name'] as String? ?? '',
      specialty: row['specialty'] as String? ?? '',
      clinic: row['clinic'] as String? ?? '',
      licenseRef: row['license_ref'] as String? ?? '',
      status: DoctorRequestStatus.values.asNameMap()[row['status']] ?? DoctorRequestStatus.pending,
      note: row['note'] as String? ?? '',
    );
  });

  /// Trimite sau corectează cererea.
  Future<void> submit(DoctorRequest r) => _guard(
    () => _client.from(_table).upsert({
      'user_id': _client.auth.currentUser!.id,
      'full_name': r.fullName.trim(),
      'specialty': r.specialty.trim(),
      'clinic': r.clinic.trim(),
      'license_ref': r.licenseRef.trim(),
    }),
  );

  /// Folosește un cod de invitație. Fără eroare = contul e acum de medic.
  Future<void> redeem(String code) => _guard(() async {
    final reply = await _client.rpc<Map<String, dynamic>>('redeem_doctor_invite', params: {'invite_code': code.trim()});
    switch (reply['status']) {
      case 'approved' || 'already_doctor':
        return;
      case 'rate_limited':
        throw AuthException(tr('Prea multe încercări. Mai încearcă peste câteva minute.'));
      case 'not_medical_staff':
        throw AuthException(tr('Codul merge doar pentru conturile de personal medical.'));
      default:
        throw AuthException(tr('Codul nu e bun sau a expirat. Cere altul de la clinică.'));
    }
  });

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
