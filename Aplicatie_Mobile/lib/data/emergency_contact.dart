import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/providers.dart';
import 'secure_store.dart';

/// Persoana de contact pentru alerta „Ești bine?” (SOS) la șoc brusc detectat de mănușă.
class EmergencyContact {
  const EmergencyContact({required this.name, required this.phone});

  final String name;
  final String phone;

  bool get isValid => name.trim().isNotEmpty || phone.trim().isNotEmpty;

  /// Are un număr la care se poate suna (cel puțin șase cifre).
  bool get hasPhone => RegExp(r'\d').allMatches(phone).length >= 6;

  Map<String, Object?> toJson() => {'name': name.trim(), 'phone': phone.trim()};

  static EmergencyContact? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = (raw['name'] as String? ?? '').trim();
    final phone = (raw['phone'] as String? ?? '').trim();
    if (name.isEmpty && phone.isEmpty) return null;
    return EmergencyContact(name: name, phone: phone);
  }
}

/// Contactul de urgență al contului curent, păstrat criptat pe telefon.
class EmergencyContactNotifier extends Notifier<EmergencyContact?> {
  static String _key(String userId) => userId.isEmpty ? 'emergencyContact' : 'emergencyContact:$userId';

  @override
  EmergencyContact? build() {
    final userId = ref.watch(authProvider.select((user) => user?.id ?? ''));
    final raw = ref.watch(secureStoreProvider).read(_key(userId));
    if (raw == null) return null;
    try {
      return EmergencyContact.fromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  Future<void> set(EmergencyContact? contact) async {
    final valid = contact != null && contact.isValid ? contact : null;
    await ref.read(secureStoreProvider).write(_key(ref.read(authProvider)?.id ?? ''), valid == null ? null : jsonEncode(valid.toJson()));
    state = valid;
  }
}

final emergencyContactProvider = NotifierProvider<EmergencyContactNotifier, EmergencyContact?>(EmergencyContactNotifier.new);
