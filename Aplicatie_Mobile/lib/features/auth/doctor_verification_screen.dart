import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../auth/auth.dart';
import '../../auth/doctor_verification.dart';
import '../../core/fit_words.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/language_picker.dart';
import '../../l10n/messages.dart';
import '../../services/feedback.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../settings/account_widgets.dart';
import 'register_screen.dart';

final doctorRequestProvider = FutureProvider.autoDispose<DoctorRequest?>((ref) {
  ref.watch(authProvider.select((user) => user?.id));
  return ref.watch(doctorVerificationProvider)?.request() ?? Future.value();
});

/// Ce vede personalul medical până la verificare: niciun pacient, doar starea cererii și cele două căi,
/// codul de invitație sau datele profesionale. După aprobare se deschide singură aplicația medicului.
class DoctorVerificationScreen extends ConsumerStatefulWidget {
  const DoctorVerificationScreen({super.key});

  @override
  ConsumerState<DoctorVerificationScreen> createState() => _DoctorVerificationScreenState();
}

class _DoctorVerificationScreenState extends ConsumerState<DoctorVerificationScreen> {
  AppLifecycleListener? _lifecycle;
  Timer? _timer;
  bool _editing = false;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _timer?.cancel();
    super.dispose();
  }

  /// Contul aprobat între timp trece singur în aplicația medicului (vezi `AuthGate`).
  Future<void> _refresh() async {
    await ref.read(authProvider.notifier).refresh();
    if (mounted) ref.invalidate(doctorRequestProvider);
  }

  Future<void> _check() async {
    if (_checking) return;
    setState(() => _checking = true);
    await _refresh();
    if (mounted) setState(() => _checking = false);
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final request = ref.watch(doctorRequestProvider);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 28),
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [PageTitle(tr('Verificarea contului')), const LanguagePicker()],
                ),
                const SizedBox(height: 16),
                ...request.when(
                  skipLoadingOnRefresh: true,
                  loading: () => [const SkeletonCard(lines: 4), const SizedBox(height: 14), const SkeletonCard(lines: 3)],
                  error: (e, _) => [ErrorCard(message: '$e', onRetry: () => ref.invalidate(doctorRequestProvider))],
                  data: (r) => [
                    _StatusCard(request: r, checking: _checking, onCheck: _check),
                    const SizedBox(height: 14),
                    _InviteCard(onApproved: _refresh),
                    const SizedBox(height: 14),
                    if (r != null && r.status == DoctorRequestStatus.pending && !_editing)
                      OutlineBigButton(
                        icon: Symbols.edit_rounded,
                        title: tr('Corectează datele trimise'),
                        centered: true,
                        onPressed: () => setState(() => _editing = true),
                      )
                    else
                      _RequestForm(
                        initial: r,
                        onSent: () {
                          setState(() => _editing = false);
                          ref.invalidate(doctorRequestProvider);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 22),
                const AccountSection(),
                const SizedBox(height: 22),
                const LogoutButton(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.request, required this.checking, required this.onCheck});

  final DoctorRequest? request;
  final bool checking;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final r = request;
    final (IconData icon, Color fg, Color bg, String title, String body) = switch (r?.status) {
      null => (
        Symbols.verified_user_rounded,
        AppColors.accentDark,
        AppColors.accentSoft,
        tr('Mai e un pas'),
        tr('Contul e creat, dar nu vede încă niciun pacient. Datele lor se deschid doar după ce confirmăm că lucrezi în sistemul medical.'),
      ),
      DoctorRequestStatus.rejected => (
        Symbols.cancel_rounded,
        AppColors.badFg,
        AppColors.badBg,
        tr('Cererea nu a fost aprobată'),
        r!.note.isEmpty ? tr('Verifică datele de mai jos și trimite din nou.') : r.note,
      ),
      _ => (
        Symbols.hourglass_top_rounded,
        AppColors.warningFg,
        AppColors.warningBg,
        tr('Cererea ta e în verificare'),
        tr('Când e aprobată, aplicația se deschide singură. Până atunci contul nu vede date de pacienți.'),
      ),
    };
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(18)),
                child: Icon(icon, color: fg, size: 30),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: FitWords.text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.2)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FitWords.text(body, style: const TextStyle(fontSize: 17, height: 1.4)),
          if (r != null) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: AppColors.divider),
            const SizedBox(height: 12),
            for (final (label, value) in [
              (tr('Nume'), r.fullName),
              (tr('Specialitate'), r.specialty),
              (tr('Clinică sau spital'), r.clinic),
              (tr('Cod de parafă sau legitimație'), r.licenseRef),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '$label: ',
                        style: TextStyle(color: AppColors.textMuted),
                      ),
                      TextSpan(
                        text: value,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  style: const TextStyle(fontSize: 16, height: 1.35),
                ),
              ),
            const SizedBox(height: 8),
            OutlineBigButton(
              icon: Symbols.refresh_rounded,
              title: checking ? tr('Verific…') : tr('Verifică din nou'),
              centered: true,
              onPressed: checking ? null : onCheck,
            ),
          ],
        ],
      ),
    );
  }
}

class _InviteCard extends ConsumerStatefulWidget {
  const _InviteCard({required this.onApproved});

  final Future<void> Function() onApproved;

  @override
  ConsumerState<_InviteCard> createState() => _InviteCardState();
}

class _InviteCardState extends ConsumerState<_InviteCard> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _redeem() async {
    if (_busy || _code.text.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(doctorVerificationProvider)!.redeem(_code.text);
      await widget.onApproved();
    } on AuthException catch (e) {
      Haptics.medium();
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FitWords.text(tr('Ai un cod de invitație?'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          FitWords.text(
            tr('Îl primești de la clinică și îți activează contul pe loc.'),
            style: TextStyle(fontSize: 16, color: AppColors.textMuted),
          ),
          const SizedBox(height: 12),
          // Un câmp separat și pentru cititorul de ecran, nu lipit de titlul cardului.
          Semantics(
            container: true,
            label: tr('Codul de invitație'),
            child: TextField(
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              textDirection: TextDirection.ltr,
              autocorrect: false,
              enableSuggestions: false,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 1.5),
              decoration: InputDecoration(
                hint: ExcludeSemantics(
                  child: FitWords.text(tr('Codul de invitație'), style: TextStyle(fontSize: 18, color: AppColors.textMuted)),
                ),
              ),
              onSubmitted: (_) => _redeem(),
            ),
          ),
          FormError(_error),
          GradientButton(
            label: _busy ? tr('Verific…') : tr('Activează contul'),
            icon: Symbols.key_rounded,
            onPressed: _busy ? null : _redeem,
          ),
        ],
      ),
    );
  }
}

class _RequestForm extends ConsumerStatefulWidget {
  const _RequestForm({required this.initial, required this.onSent});

  final DoctorRequest? initial;
  final VoidCallback onSent;

  @override
  ConsumerState<_RequestForm> createState() => _RequestFormState();
}

class _RequestFormState extends ConsumerState<_RequestForm> {
  late final _name = TextEditingController(text: widget.initial?.fullName ?? ref.read(authProvider)?.name);
  late final _specialty = TextEditingController(text: widget.initial?.specialty);
  late final _clinic = TextEditingController(text: widget.initial?.clinic);
  late final _license = TextEditingController(text: widget.initial?.licenseRef);
  bool _busy = false;
  String? _error;

  List<TextEditingController> get _fields => [_name, _specialty, _clinic, _license];

  @override
  void dispose() {
    for (final c in _fields) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (_fields.any((c) => c.text.trim().length < 2)) {
      Haptics.medium();
      setState(() => _error = tr('Completează toate cele patru câmpuri.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(doctorVerificationProvider)!
          .submit(DoctorRequest(fullName: _name.text, specialty: _specialty.text, clinic: _clinic.text, licenseRef: _license.text));
      if (mounted) widget.onSent();
    } on AuthException catch (e) {
      Haptics.medium();
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FitWords.text(tr('Nu ai cod? Trimite datele tale'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          FitWords.text(
            tr('Un administrator le verifică înainte să activeze contul.'),
            style: TextStyle(fontSize: 16, color: AppColors.textMuted),
          ),
          for (final (controller, label, limit) in [
            (_name, tr('Nume și prenume'), 80),
            (_specialty, tr('Specialitate'), 80),
            (_clinic, tr('Clinică sau spital'), 120),
            (_license, tr('Cod de parafă sau legitimație'), 60),
          ]) ...[
            LabeledField(
              label: label,
              child: TextField(
                controller: controller,
                maxLength: limit,
                textInputAction: controller == _license ? TextInputAction.done : TextInputAction.next,
                textCapitalization: controller == _license ? TextCapitalization.characters : TextCapitalization.words,
                style: const TextStyle(fontSize: 18),
                decoration: const InputDecoration(counterText: ''),
                onSubmitted: controller == _license ? (_) => _send() : null,
              ),
            ),
          ],
          FormError(_error),
          GradientButton(
            label: _busy ? tr('Se trimite…') : tr('Trimite cererea'),
            icon: Symbols.send_rounded,
            onPressed: _busy ? null : _send,
          ),
        ],
      ),
    );
  }
}
