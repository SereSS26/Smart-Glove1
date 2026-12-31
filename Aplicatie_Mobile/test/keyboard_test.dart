import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/auth/doctor_verification.dart';
import 'package:manusa_app/data/prescription_parser.dart';
import 'package:manusa_app/features/auth/login_screen.dart';
import 'package:manusa_app/features/auth/register_screen.dart';
import 'package:manusa_app/features/auth/reset_password_screen.dart';
import 'package:manusa_app/features/doctor/add_patient_screen.dart';
import 'package:manusa_app/features/medications/import_text_screen.dart';
import 'package:manusa_app/features/medications/review_medications_screen.dart';
import 'package:manusa_app/features/reminders/medication_form.dart';
import 'package:manusa_app/features/reminders/reminder_edit_screen.dart';
import 'package:manusa_app/features/settings/delete_account_screen.dart';
import 'package:manusa_app/features/settings/emergency_contact_screen.dart';
import 'package:manusa_app/state/providers.dart';

import 'helpers.dart';

class _Verification implements DoctorVerification {
  @override
  Future<DoctorRequest?> request() async => null;
  @override
  Future<void> submit(DoctorRequest r) async {}
  @override
  Future<void> redeem(String code) async {}
}

/// Tastatura deschisă nu acoperă câmpul în care se scrie și nu strică așezarea, nici cu text mărit pe un telefon mic.
void main() {
  setUpAll(loadFonts);

  const phone = Size(360, 740);
  const keyboard = 320.0;

  Future<void> checkFields(WidgetTester tester, String screen) async {
    final scope = find.byType(TextField);
    expect(scope, findsWidgets, reason: screen);
    var checked = 0;
    for (var i = 0; i < 12; i++) {
      final fields = find.byType(TextField).evaluate().toList();
      if (i >= fields.length) break;
      final field = find.byType(TextField).at(i);
      if (tester.widget<TextField>(field).enabled == false) continue;
      await tester.ensureVisible(field);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.showKeyboard(field);
      tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
      for (var k = 0; k < 6; k++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // Cursorul, nu tot câmpul: un text lung poate fi mai înalt decât spațiul rămas.
      final editable = tester.state<EditableTextState>(find.descendant(of: field, matching: find.byType(EditableText)));
      final caret = editable.renderEditable.getLocalRectForCaret(editable.textEditingValue.selection.extent);
      final top = editable.renderEditable.localToGlobal(caret.topLeft).dy,
          bottom = editable.renderEditable.localToGlobal(caret.bottomLeft).dy;
      expect(top, greaterThanOrEqualTo(0), reason: '$screen, câmpul ${i + 1}');
      expect(bottom, lessThanOrEqualTo(phone.height - keyboard), reason: '$screen, câmpul ${i + 1} e sub tastatură');
      expect(tester.takeException(), isNull, reason: '$screen, câmpul ${i + 1}');
      tester.view.viewInsets = FakeViewPadding.zero;
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump(const Duration(milliseconds: 300));
      checked++;
    }
    expect(checked, greaterThan(0), reason: screen);
  }

  testWidgets('conturile: autentificare, cont nou, parolă nouă, verificarea medicului', (tester) async {
    await pumpApp(tester, auth: FakeAuth(), size: phone, textScale: 1.35);
    expect(find.byType(LoginScreen), findsOneWidget);
    await checkFields(tester, 'autentificarea');
    for (final (name, screen) in <(String, Widget)>[
      ('contul de pacient', const RegisterScreen()),
      ('contul de medic', const RegisterScreen(medicalStaff: true)),
      ('resetarea parolei', const ResetPasswordScreen()),
      ('parola nouă', const NewPasswordScreen()),
    ]) {
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => screen)));
      await settle(tester, times: 4);
      await checkFields(tester, name);
      navigator.pop();
      await settle(tester, times: 4);
    }

    await pumpApp(
      tester,
      auth: FakeAuth(current: FakeAuth.pending),
      size: phone,
      textScale: 1.35,
      overrides: [doctorVerificationProvider.overrideWithValue(_Verification())],
    );
    await checkFields(tester, 'verificarea medicului');
  });

  testWidgets('pacientul și medicul: medicamente, remindere, contact, cod, ștergerea contului', (tester) async {
    await pumpApp(
      tester,
      auth: FakeAuth(current: FakeAuth.patient),
      prefs: {'rem.exactAsked': true},
      size: phone,
      textScale: 1.35,
    );
    for (final (name, screen) in <(String, Widget)>[
      ('medicament nou', const MedicationEditScreen()),
      ('reminder', const ReminderEditScreen()),
      ('import din text', const ImportTextScreen()),
      ('verificarea medicamentelor', ReviewMedicationsScreen(found: parsePrescription('Madopar 250 mg 1-1-1 (100)'))),
      ('contactul de urgență', const EmergencyContactScreen()),
      ('codul unui pacient', const AddPatientScreen()),
      ('ștergerea contului', const DeleteAccountScreen()),
    ]) {
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => screen)));
      await settle(tester, times: 4);
      await checkFields(tester, name);
      navigator.pop();
      await settle(tester, times: 4);
    }
  });
}
