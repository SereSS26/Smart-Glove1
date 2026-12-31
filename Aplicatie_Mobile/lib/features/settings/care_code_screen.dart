import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app.dart' show showMessage;
import '../../auth/auth.dart';
import '../../core/leave_guard.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/care_team.dart';
import '../../l10n/messages.dart';
import '../../state/clinic_providers.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';

/// Codul pe care pacientul îl dă medicului, scris mare și ca QR. Codul QR conține doar cele șase
/// caractere: fără nume, e-mail sau alte date.
class CareCodeCard extends StatelessWidget {
  const CareCodeCard({super.key, required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Semantics(
            // Litera cu literă, ca să se poată dicta la telefon.
            label: tr('Codul tău: {0}', [code.split('').join(' ')]),
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                code,
                textDirection: TextDirection.ltr,
                style: TextStyle(fontSize: 44, fontWeight: FontWeight.w800, letterSpacing: 4, color: AppColors.accentDark),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
            child: QrImageView(data: code, size: 176, padding: EdgeInsets.zero, semanticsLabel: tr('Codul tău ca QR')),
          ),
          const SizedBox(height: 14),
          Text(
            tr('Medicul scrie codul în aplicația lui sau îl scanează de pe acest ecran.'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 17, height: 1.35, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}

/// Codul pentru medic și medicii care văd datele acum, fiecare cu oprirea accesului.
class CareCodeScreen extends ConsumerWidget {
  const CareCodeScreen({super.key});

  Future<void> _newCode(BuildContext context, WidgetRef ref) async {
    final ok = await confirmDialog(
      context,
      title: tr('Faci un cod nou?'),
      body: tr('Codul vechi nu mai merge. Medicii care te urmăresc deja rămân în listă.'),
      confirmLabel: tr('Cod nou'),
    );
    if (!ok) return;
    try {
      await ref.read(authProvider.notifier).newPatientCode();
      showMessage(tr('Ai un cod nou.'));
    } on AuthException catch (e) {
      showMessage(e.message);
    }
  }

  Future<void> _revoke(BuildContext context, WidgetRef ref, CareDoctor doctor) async {
    final ok = await confirmDialog(
      context,
      title: tr('Oprești accesul pentru {0}?', [doctor.name]),
      body: tr('Medicul nu îți mai vede datele, iar codul tău se schimbă. Îi poți da oricând codul nou.'),
      confirmLabel: tr('Oprește'),
      danger: true,
    );
    if (!ok) return;
    try {
      await ref.read(careTeamProvider)!.revoke(doctor.id);
      await ref.read(authProvider.notifier).refresh();
      ref.invalidate(myDoctorsProvider);
      showMessage(tr('Accesul pentru {0} e oprit.', [doctor.name]));
    } catch (_) {
      showMessage(tr('Nu a mers. Verifică internetul și încearcă din nou.'));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final user = ref.watch(authProvider);
    final code = user?.code;
    final online = ref.watch(careTeamProvider) != null;
    final doctors = ref.watch(myDoctorsProvider);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 24),
              children: [
                BackHeader(title: tr('Codul pentru medic')),
                const SizedBox(height: 16),
                if (code != null) ...[
                  CareCodeCard(code: code),
                  const SizedBox(height: 12),
                  GradientButton(
                    label: tr('Copiază codul'),
                    icon: Symbols.content_copy_rounded,
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: code));
                      showMessage(tr('Cod copiat: {0}', [code]));
                    },
                  ),
                  if (online) ...[
                    const SizedBox(height: 10),
                    OutlineBigButton(
                      icon: Symbols.autorenew_rounded,
                      title: tr('Fă un cod nou'),
                      centered: true,
                      onPressed: () => _newCode(context, ref),
                    ),
                  ],
                ],
                const SizedBox(height: 24),
                SectionLabel(tr('Cine îmi vede datele')),
                const SizedBox(height: 10),
                if (!online)
                  AppCard(
                    child: Text(
                      tr('În modul demonstrativ datele rămân pe acest telefon.'),
                      style: const TextStyle(fontSize: 17, height: 1.4),
                    ),
                  )
                else
                  doctors.when(
                    skipLoadingOnRefresh: true,
                    loading: () => const SkeletonCard(lines: 2),
                    error: (_, _) => ErrorCard(
                      message: tr('Nu am putut citi lista. Verifică internetul.'),
                      onRetry: () => ref.invalidate(myDoctorsProvider),
                    ),
                    data: (list) => list.isEmpty
                        ? AppCard(
                            child: Text(
                              tr('Niciun medic încă. Apare aici după ce folosește codul tău.'),
                              style: const TextStyle(fontSize: 17, height: 1.4),
                            ),
                          )
                        : Column(
                            children: [
                              for (final d in list) ...[
                                _DoctorRow(doctor: d, onRevoke: () => _revoke(context, ref, d)),
                                const SizedBox(height: 10),
                              ],
                            ],
                          ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DoctorRow extends StatelessWidget {
  const _DoctorRow({required this.doctor, required this.onRevoke});

  final CareDoctor doctor;
  final VoidCallback onRevoke;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Symbols.stethoscope_rounded, size: 28, color: AppColors.accentDark),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(doctor.name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                    if (doctor.details.isNotEmpty) Text(doctor.details, style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.recording,
              side: BorderSide(color: AppColors.recordingBorder, width: 1.5),
              minimumSize: const Size.fromHeight(AppSizes.touchTarget),
            ),
            onPressed: onRevoke,
            icon: const Icon(Symbols.person_remove_rounded),
            label: Text(tr('Oprește accesul')),
          ),
        ],
      ),
    );
  }
}
