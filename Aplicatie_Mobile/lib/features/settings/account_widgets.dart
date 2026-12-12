import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../auth/auth.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../app.dart' show showMessage;
import '../../state/clinic_providers.dart';
import '../../state/providers.dart';
import '../../state/sync_providers.dart';
import '../../ui/settings_rows.dart';

/// Cercul cu inițialele utilizatorului.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.initials, this.size = 48, this.background, this.foreground});

  final String initials;
  final double size;
  final Color? background;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: background ?? AppColors.accentSoft),
      alignment: Alignment.center,
      child: Text(
        initials,
        style: TextStyle(fontSize: size * 0.36, fontWeight: FontWeight.w800, color: foreground ?? AppColors.accentDark),
      ),
    );
  }
}

/// Cartonașul de profil din Setări: inițiale, nume, e-mail și, la pacient, medicul și codul.
class ProfileCard extends StatelessWidget {
  const ProfileCard({super.key, required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    Widget row(String label, Widget value) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
          ),
          value,
        ],
      ),
    );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Avatar(initials: user.initials, size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(user.name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                    Text('${user.details} · ${user.email}', style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
                  ],
                ),
              ),
            ],
          ),
          if (!user.isDoctor) ...[
            const SizedBox(height: 10),
            Divider(color: AppColors.divider),
            const _MyDoctors(),
            row(
              tr(S.myCode),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: user.code == null
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: user.code!));
                        showMessage(tr('Cod copiat: {0}', [user.code!]));
                      },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.accentSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        user.code ?? '—',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: AppColors.accentDark),
                      ),
                      if (user.code != null) ...[
                        const SizedBox(width: 6),
                        Icon(Symbols.content_copy_rounded, size: 16, color: AppColors.accentDark),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Întreabă „Ieși din cont?” și, la confirmare, iese.
Future<void> confirmLogout(BuildContext context, WidgetRef ref) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(tr(S.logoutConfirm)),
      content: Text(tr(S.logoutBody)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr(S.cancel))),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(120, 52)),
          onPressed: () => Navigator.pop(c, true),
          child: Text(tr(S.logout)),
        ),
      ],
    ),
  );
  if (ok == true) await ref.read(authProvider.notifier).signOut();
}

/// Butonul „Ieși din cont”, cu confirmare.
class LogoutButton extends ConsumerWidget {
  const LogoutButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.recording,
        side: BorderSide(color: AppColors.recordingBorder, width: 1.5),
        minimumSize: const Size.fromHeight(56),
      ),
      onPressed: () => confirmLogout(context, ref),
      icon: const Icon(Symbols.logout_rounded),
      label: Text(tr(S.logout)),
    );
  }
}

/// Starea sincronizării cu serverul; o apăsare sincronizează acum.
class SyncRow extends ConsumerWidget {
  const SyncRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final status = ref.watch(syncProvider);
    return SettingsGroup(
      children: [
        NavRow(
          icon: status.error != null ? Symbols.cloud_off_rounded : Symbols.cloud_done_rounded,
          title: tr('Sincronizare cu contul'),
          subtitle: status.label,
          onTap: () => ref.read(syncProvider.notifier).syncNow(),
        ),
      ],
    );
  }
}

/// „Medicul meu”: fără server, medicul demo; cu server, medicii legați prin cod, fiecare cu „Oprește accesul”.
class _MyDoctors extends ConsumerWidget {
  const _MyDoctors();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    const strong = TextStyle(fontSize: 16, fontWeight: FontWeight.w800);
    Widget line(Widget value) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Text(tr(S.myDoctor), style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
          const SizedBox(width: 12),
          Expanded(
            child: Align(alignment: Alignment.centerRight, child: value),
          ),
        ],
      ),
    );
    if (ref.watch(careTeamProvider) == null) return line(const Text('Dr. Andreea Pavel', style: strong));
    final async = ref.watch(myDoctorsProvider);
    final doctors = async.value;
    if (doctors == null) {
      return line(Text(async.hasError ? tr('fără internet') : '…', style: TextStyle(fontSize: 16, color: AppColors.textMuted)));
    }
    if (doctors.isEmpty) {
      return line(
        Text(
          tr('încă niciunul · dă-i codul de mai jos'),
          textAlign: TextAlign.end,
          style: TextStyle(fontSize: 15, color: AppColors.textMuted),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final d in doctors) ...[
          line(Text(d.name, textAlign: TextAlign.end, style: strong)),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: AppColors.recording),
              onPressed: () => _revoke(context, ref, d.id, d.name),
              icon: const Icon(Symbols.person_remove_rounded, size: 20),
              label: Text(tr('Oprește accesul')),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _revoke(BuildContext context, WidgetRef ref, String id, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Oprești accesul pentru {0}?', [name])),
        content: Text(tr('Medicul nu îți mai vede sesiunile, testele și medicamentele. Îi poți da din nou codul oricând.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr(S.cancel))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(120, 52)),
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('Oprește')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(careTeamProvider)!.revoke(id);
      ref.invalidate(myDoctorsProvider);
      showMessage(tr('Accesul pentru {0} e oprit.', [name]));
    } catch (_) {
      showMessage(tr('Nu a mers. Verifică internetul și încearcă din nou.'));
    }
  }
}
