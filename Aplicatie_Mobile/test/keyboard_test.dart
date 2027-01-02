import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/auth/doctor_verification.dart';
import 'package:manusa_app/data/prescription_parser.dart';
import 'package:manusa_app/features/assistant/assistant_screen.dart';
import 'package:manusa_app/features/auth/login_screen.dart';
import 'package:manusa_app/features/auth/register_screen.dart';
import 'package:manusa_app/features/auth/reset_password_screen.dart';
import 'package:manusa_app/features/doctor/add_patient_screen.dart';
import 'package:manusa_app/features/medications/import_text_screen.dart';
import 'package:manusa_app/features/medications/review_medications_screen.dart';
import 'package:manusa_app/features/reminders/medication_form.dart';
import 'package:manusa_app/features/reminders/reminder_edit_screen.dart';
import 'package:manusa_app/features/reminders/time_dialog.dart';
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

  testWidgets('asistentul: cât se scrie, câmpul stă deasupra tastaturii, oricât de puțin loc ar rămâne', (tester) async {
    for (final (size, text, keyboard) in const [
      (Size(360, 740), 1.35, 320.0),
      (Size(874, 402), 1.0, 210.0),
      (Size(320, 568), 2.0, 250.0),
      (Size(568, 320), 2.0, 180.0),
    ]) {
      final reason = '${size.width.round()}x${size.height.round()}, text $text';
      await pumpApp(
        tester,
        auth: FakeAuth(current: FakeAuth.patient),
        size: size,
        textScale: text,
      );
      unawaited(
        tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => const AssistantScreen())),
      );
      await settle(tester);
      await tester.tap(find.text('Scriu'));
      await settle(tester, times: 4);
      expect(tester.takeException(), isNull, reason: reason);
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await settle(tester, times: 4);
      expect(tester.takeException(), isNull, reason: '$reason, cu tastatura');
      final field = tester.getRect(find.byType(TextField));
      expect(field.top >= 0 && field.bottom <= size.height - keyboard, isTrue, reason: '$reason: $field');
      tester.view.viewInsets = FakeViewPadding.zero;
      await settle(tester, times: 4);
      expect(find.text('Ajutor').hitTestable(), findsOneWidget, reason: reason);
    }
  });

  testWidgets('ora dozei: câmpurile și „Gata” încap deasupra tastaturii, iar o oră greșită nu se salvează', (tester) async {
    for (final (size, text, keyboard) in const [
      (Size(360, 740), 1.35, 320.0),
      (Size(874, 402), 1.35, 210.0),
      (Size(320, 568), 2.0, 250.0),
    ]) {
      final reason = '${size.width.round()}x${size.height.round()}, text $text';
      await pumpApp(
        tester,
        auth: FakeAuth(current: FakeAuth.patient),
        size: size,
        textScale: text,
      );
      String? chosen;
      unawaited(pickTime(tester.element(find.byType(Navigator).first), '08:00').then((time) => chosen = time));
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await settle(tester, times: 4);
      final hour = find.byType(TextField).first, minute = find.byType(TextField).last, done = find.text('Gata');

      // După două cifre, cursorul trece singur la minute.
      await tester.enterText(hour, '25');
      await settle(tester, times: 2);
      expect(tester.widget<TextField>(minute).focusNode!.hasFocus, isTrue, reason: reason);
      expect(tester.getRect(done).bottom, lessThanOrEqualTo(size.height - keyboard), reason: reason);
      await tester.tap(done);
      await settle(tester, times: 4);
      expect(tester.takeException(), isNull, reason: reason);
      expect(find.text('Scrie o oră între 00:00 și 23:59.'), findsOneWidget, reason: reason);

      // Și cifrele arabe sunt cifre.
      await tester.enterText(hour, '٧');
      await tester.enterText(minute, '٣٠');
      await settle(tester, times: 2);
      await tester.tap(done);
      await settle(tester, times: 4);
      expect(chosen, '07:30', reason: reason);
      tester.view.viewInsets = FakeViewPadding.zero;
    }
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
