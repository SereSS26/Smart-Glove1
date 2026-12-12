import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../state/providers.dart';

/// Persoana de contact pentru alerta „Ești bine?” (SOS) la șoc brusc detectat de mănușă.
class EmergencyContact {
  const EmergencyContact({required this.name, required this.phone});

  final String name;
  final String phone;

  bool get isValid => name.trim().isNotEmpty || phone.trim().isNotEmpty;

  Map<String, Object?> toJson() => {'name': name.trim(), 'phone': phone.trim()};

  static EmergencyContact? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = (raw['name'] as String? ?? '').trim();
    final phone = (raw['phone'] as String? ?? '').trim();
    if (name.isEmpty && phone.isEmpty) return null;
    return EmergencyContact(name: name, phone: phone);
  }
}

/// Persistă contactul de urgență în [SharedPreferences], separat pe utilizator.
class EmergencyContactStore {
  EmergencyContactStore(this._prefs, {this.userId = ''});

  final SharedPreferences _prefs;
  final String userId;

  String get _key => userId.isEmpty ? 'emergencyContact' : 'emergencyContact:$userId';

  EmergencyContact? load() {
    final raw = _prefs.getString(_key);
    if (raw == null || raw.isEmpty) return null;
    try {
      return EmergencyContact.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<void> save(EmergencyContact? contact) async {
    if (contact == null || !contact.isValid) {
      await _prefs.remove(_key);
      return;
    }
    await _prefs.setString(_key, jsonEncode(contact.toJson()));
  }
}

class EmergencyContactNotifier extends Notifier<EmergencyContact?> {
  @override
  EmergencyContact? build() {
    final prefs = ref.watch(prefsProvider);
    final userId = ref.watch(authProvider.select((u) => u?.id ?? ''));
    return EmergencyContactStore(prefs, userId: userId).load();
  }

  Future<void> set(EmergencyContact? contact) async {
    final prefs = ref.read(prefsProvider);
    final userId = ref.read(authProvider)?.id ?? '';
    await EmergencyContactStore(prefs, userId: userId).save(contact);
    state = (contact != null && contact.isValid) ? contact : null;
  }
}

final emergencyContactProvider = NotifierProvider<EmergencyContactNotifier, EmergencyContact?>(EmergencyContactNotifier.new);
