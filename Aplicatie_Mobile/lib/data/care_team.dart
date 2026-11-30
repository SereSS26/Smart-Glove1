import 'package:supabase_flutter/supabase_flutter.dart' as sb;

/// Un medic care îl urmărește pe pacient.
class CareDoctor {
  const CareDoctor({required this.id, required this.name, required this.details});
  final String id;
  final String name;
  final String details;
}

/// Medicii pacientului: cine îi vede datele și oprirea accesului.
class CareTeam {
  CareTeam(this._client);

  final sb.SupabaseClient _client;

  /// Regulile din bază îi arată pacientului doar medicii legați de el.
  Future<List<CareDoctor>> doctors() async {
    final rows = await _client.from('profiles').select('id, full_name, details').eq('role', 'doctor').order('full_name');
    return [
      for (final r in rows)
        CareDoctor(id: r['id'] as String, name: (r['full_name'] as String? ?? '').trim(), details: (r['details'] as String? ?? '').trim()),
    ];
  }

  /// Medicul nu mai vede nimic din datele pacientului de acum înainte.
  Future<void> revoke(String doctorId) async {
    final me = _client.auth.currentUser?.id;
    if (me == null) return;
    await _client.from('care_links').delete().match({'doctor_id': doctorId, 'patient_id': me});
  }
}
