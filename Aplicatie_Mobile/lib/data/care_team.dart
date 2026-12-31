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

  Future<List<CareDoctor>> doctors() async {
    final rows = await _client.rpc<List<dynamic>>('linked_doctors');
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        CareDoctor(
          id: r['id'] as String,
          name: (r['full_name'] as String? ?? '').trim(),
          details: [r['specialty'], r['clinic']].whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty).join(' · '),
        ),
    ];
  }

  /// Medicul nu mai vede nimic de acum înainte, iar codul vechi al pacientului nu mai merge.
  Future<void> revoke(String doctorId) async {
    final me = _client.auth.currentUser?.id;
    if (me == null) return;
    await _client.from('care_links').delete().match({'doctor_id': doctorId, 'patient_id': me});
  }
}
