import '../core/format.dart';
import '../core/tests.dart';
import '../core/theme.dart';
import '../data/db/models.dart';
import '../data/motor_state.dart';
import '../l10n/messages.dart';
import 'voice/voice_analysis.dart';
import 'voice/voice_measures.dart';
import 'voice/voice_texts.dart';

/// Direcția generală a progresului față de sesiunile anterioare.
enum ProgressTrend { improved, stable, elevated, baseline }

/// Raport automat de după o sesiune: reguli fixe aplicate măsurătorilor pacientului, fără model de limbaj.
/// Nu inventează cifre, nu pune diagnostice și nu recomandă modificarea tratamentului.
class AiProgressReport {
  const AiProgressReport({
    required this.trend,
    required this.headline,
    required this.summary,
    required this.highlights,
    required this.guidance,
    required this.disclaimer,
    this.simulated = false,
  });

  final ProgressTrend trend;
  final String headline;
  final String summary;
  final List<String> highlights;
  final String guidance;
  final String disclaimer;
  final bool simulated;
}

/// Datele reale de intrare pentru generarea raportului de progres.
class AiSessionContext {
  const AiSessionContext({
    required this.threshold,
    this.session,
    this.results = const [],
    this.previousSessions = const [],
    this.previousTestAverages = const {},
    this.simulated = false,
    this.tookMeds,
    this.feeling,
    this.adherencePercent,
    this.motorSummary,
  });

  final int threshold;
  final SessionRecord? session;
  final List<TestResultRecord> results;
  final List<SessionRecord> previousSessions;
  final Map<TestKind, double> previousTestAverages;
  final bool simulated;
  final bool? tookMeds;
  final String? feeling;
  final int? adherencePercent;
  final MotorStateSummary? motorSummary;
}

abstract final class AiProgressReportGenerator {
  static const _stableBandPct = 8;

  static AiProgressReport generate(AiSessionContext ctx) {
    final tremorResults = <TestResultRecord>[];
    final tappingResults = <TestResultRecord>[];
    TestResultRecord? voiceResult;
    TestResultRecord? spiralResult;
    for (final r in ctx.results) {
      final kind = TestKind.byId(r.test);
      if (kind == null) continue;
      if (kind.isTremor) tremorResults.add(r);
      if (kind.isTapping) tappingResults.add(r);
      if (kind.isVoice) voiceResult = r;
      if (kind.isSpiral) spiralResult = r;
    }

    if (voiceResult != null && tremorResults.isEmpty) return _voiceReport(ctx, voiceResult);

    // Indicele curent al sesiunii: media testelor de tremor, spirala sau media sesiunii libere.
    final double? currentScore = tremorResults.isNotEmpty
        ? tremorResults.map((r) => r.value).reduce((a, b) => a + b) / tremorResults.length
        : (spiralResult?.value ?? (tappingResults.isEmpty ? ctx.session?.avgIndex.toDouble() : null));

    // Media istorică comparabilă (pe aceleași tipuri de teste, sau pe ultimele sesiuni anterioare).
    final double? baselineScore = _baselineScore(ctx, tremorResults, spiralResult);
    final int? scoreDeltaPct = _percentChange(currentScore, baselineScore);

    // Dacă sesiunea conține doar tapping, progresul se măsoară prin viteza de atingere (mai mare = mai bine).
    final TestResultRecord? primaryTap = tappingResults.isNotEmpty ? tappingResults.first : null;
    final TestKind? tapKind = primaryTap == null ? null : TestKind.byId(primaryTap.test);
    final double? tapBaseline = tapKind == null ? null : ctx.previousTestAverages[tapKind];
    final int? tapDeltaPct = primaryTap == null ? null : _percentChange(primaryTap.value, tapBaseline);

    final ProgressTrend trend;
    if (scoreDeltaPct != null) {
      if (scoreDeltaPct <= -_stableBandPct) {
        trend = ProgressTrend.improved;
      } else if (scoreDeltaPct >= _stableBandPct) {
        trend = ProgressTrend.elevated;
      } else {
        trend = ProgressTrend.stable;
      }
    } else if (tapDeltaPct != null) {
      if (tapDeltaPct >= _stableBandPct) {
        trend = ProgressTrend.improved;
      } else if (tapDeltaPct <= -_stableBandPct) {
        trend = ProgressTrend.elevated;
      } else {
        trend = ProgressTrend.stable;
      }
    } else {
      trend = ProgressTrend.baseline;
    }

    // Spirala are scara ei: nu e tremorul mediu al mâinii și nu se compară cu pragul de alertă al mănușii.
    final spiral = tremorResults.isEmpty && spiralResult != null;
    final tremorScore = spiral ? null : currentScore;

    final summary = _buildSummary(
      ctx: ctx,
      spiral: spiral,
      currentScore: currentScore,
      baselineScore: baselineScore,
      scoreDeltaPct: scoreDeltaPct,
      primaryTap: primaryTap,
      tapBaseline: tapBaseline,
      tapDeltaPct: tapDeltaPct,
    );

    final highlights = _buildHighlights(ctx: ctx, tremorResults: tremorResults, tappingResults: tappingResults, currentScore: tremorScore);

    final guidance = _buildGuidance(ctx: ctx, trend: trend, currentScore: tremorScore);

    return _report(ctx, trend: trend, summary: summary, highlights: highlights, guidance: guidance);
  }

  static AiProgressReport _report(
    AiSessionContext ctx, {
    required ProgressTrend trend,
    required String summary,
    required List<String> highlights,
    required String guidance,
  }) => AiProgressReport(
    trend: trend,
    headline: switch (trend) {
      ProgressTrend.improved => tr('Evoluție pozitivă față de media ta recentă'),
      ProgressTrend.stable => tr('Rezultat stabil față de sesiunile anterioare'),
      ProgressTrend.elevated => tr('Valori ușor mai crescute față de media ta'),
      ProgressTrend.baseline => tr('Linie de bază stabilită pentru urmărire'),
    },
    summary: summary,
    highlights: highlights,
    guidance: guidance,
    disclaimer: tr(
      'Raport orientativ generat automat din măsurătorile tale. Nu reprezintă diagnostic medical și nu înlocuiește sfatul medicului.',
    ),
    simulated: ctx.simulated,
  );

  /// Vocea are scara ei. Două înregistrări la rând diferă și fără motiv, deci contează doar o
  /// schimbare mai mare decât atât, în puncte, nu în procente.
  static AiProgressReport _voiceReport(AiSessionContext ctx, TestResultRecord voice) {
    final index = voice.value.round();
    final band = VoiceBand.of(index).label;
    final comparable = VoiceAnalysis.isComparable(voice.metrics);
    final usual = comparable ? ctx.previousTestAverages[TestKind.voice]?.round() : null;
    final change = usual == null ? 0 : index - usual;
    final noticeable = usual != null && change.abs() > VoiceScale.noticeableChange(usual);
    final trend = usual == null
        ? ProgressTrend.baseline
        : (!noticeable ? ProgressTrend.stable : (change < 0 ? ProgressTrend.improved : ProgressTrend.elevated));
    return _report(
      ctx,
      trend: trend,
      summary: switch (trend) {
        _ when !comparable => tr('Testul vocal a fost măsurat cu metoda veche și nu se compară cu cele noi.'),
        ProgressTrend.baseline => tr('Indicele vocal este {0} ({1}). Testele următoare arată dacă se schimbă.', [index, band]),
        ProgressTrend.stable => tr('Indicele vocal este {0} ({1}), ca de obicei pentru tine (media recentă: {2}).', [index, band, usual]),
        ProgressTrend.improved => tr('Indicele vocal este {0} ({1}), cu {2} puncte sub media ta recentă ({3}).', [
          index,
          band,
          -change,
          usual,
        ]),
        ProgressTrend.elevated => tr('Indicele vocal este {0} ({1}), cu {2} puncte peste media ta recentă ({3}).', [
          index,
          band,
          change,
          usual,
        ]),
      },
      highlights: [
        voiceSummary(voice.metrics),
        if (ctx.tookMeds == false) tr('Ai notat că nu ai luat încă doza de azi — acest lucru poate influența valorile măsurate.'),
        if (ctx.simulated) tr('Sesiunea a folosit date simulate (mod demonstrativ).'),
      ],
      guidance: _buildGuidance(ctx: ctx, trend: trend, currentScore: null),
    );
  }

  static double? _baselineScore(AiSessionContext ctx, List<TestResultRecord> tremorResults, TestResultRecord? spiralResult) {
    if (tremorResults.isNotEmpty) {
      final prevVals = <double>[];
      for (final r in tremorResults) {
        final k = TestKind.byId(r.test);
        final avg = k == null ? null : ctx.previousTestAverages[k];
        if (avg != null) prevVals.add(avg);
      }
      if (prevVals.isNotEmpty) {
        return prevVals.reduce((a, b) => a + b) / prevVals.length;
      }
    }
    if (spiralResult != null) return ctx.previousTestAverages[TestKind.spiral];
    // Vocea, spirala și tapping-ul au scările lor: nu intră în media tremorului mâinii.
    final comparable = ctx.previousSessions.where((s) => s.avgIndex > 0 && (s.test?.isTremor ?? true)).take(7).toList();
    if (comparable.isEmpty) return null;
    return comparable.map((s) => s.avgIndex.toDouble()).reduce((a, b) => a + b) / comparable.length;
  }

  static int? _percentChange(double? current, double? baseline) {
    if (current == null || baseline == null || baseline < 1.0) return null;
    return ((current - baseline) / baseline * 100).round();
  }

  static String _buildSummary({
    required AiSessionContext ctx,
    required bool spiral,
    required double? currentScore,
    required double? baselineScore,
    required int? scoreDeltaPct,
    required TestResultRecord? primaryTap,
    required double? tapBaseline,
    required int? tapDeltaPct,
  }) {
    if (currentScore != null) {
      final idx = currentScore.round();
      final sev = Severity.fromIndex(idx).label;
      if (scoreDeltaPct != null && baselineScore != null) {
        final usual = baselineScore.round();
        if (scoreDeltaPct.abs() < _stableBandPct) {
          return spiral
              ? tr('Indicele spiralei este {0} ({1}), ca de obicei pentru tine (media recentă: {2}).', [idx, sev, usual])
              : tr('Indicele mediu de tremor este {0} ({1}), consecvent cu media ta recentă ({2}).', [idx, sev, usual]);
        }
        final values = [idx, sev, scoreDeltaPct.abs(), usual];
        return switch ((spiral, scoreDeltaPct < 0)) {
          (true, true) => tr('Indicele spiralei este {0} ({1}), cu {2} % mai mic decât media ta recentă ({3}).', values),
          (true, false) => tr('Indicele spiralei este {0} ({1}), cu {2} % mai mare decât media ta recentă ({3}).', values),
          (false, true) => tr('Indicele mediu de tremor este {0} ({1}), cu {2} % mai mic decât media ta recentă ({3}).', values),
          (false, false) => tr('Indicele mediu de tremor este {0} ({1}), cu {2} % mai mare decât media ta recentă ({3}).', values),
        };
      }
      return spiral
          ? tr('Indicele spiralei este {0} ({1}). Testele următoare arată dacă se schimbă.', [idx, sev])
          : tr('Indicele mediu de tremor este {0} ({1}). Această sesiune devine reperul tău pentru comparațiile următoare.', [idx, sev]);
    }

    if (primaryTap != null) {
      final rate = Fmt.decimal(primaryTap.value);
      if (tapDeltaPct == null || tapBaseline == null) {
        return tr('Viteza de tapping este {0} atingeri/s. Testele următoare arată dacă se schimbă.', [rate]);
      }
      if (tapDeltaPct.abs() >= _stableBandPct) {
        return tapDeltaPct > 0
            ? tr('Viteza de tapping este {0} atingeri/s, cu {1} % mai rapidă decât media ta anterioară.', [rate, tapDeltaPct])
            : tr('Viteza de tapping este {0} atingeri/s, cu {1} % mai lentă decât media ta anterioară.', [rate, tapDeltaPct.abs()]);
      }
      return tr('Viteza de tapping este {0} atingeri/s, apropiată de media ta anterioară ({1}).', [rate, Fmt.decimal(tapBaseline)]);
    }

    return tr('Sesiunea a fost înregistrată complet și adăugată la istoricul tău de monitorizare.');
  }

  static List<String> _buildHighlights({
    required AiSessionContext ctx,
    required List<TestResultRecord> tremorResults,
    required List<TestResultRecord> tappingResults,
    required double? currentScore,
  }) {
    final items = <String>[];

    // 1. Prag și alerte.
    if (ctx.session != null && ctx.session!.alertCount > 0) {
      final SessionRecord(:alertCount, :maxIndex) = ctx.session!;
      items.add(
        alertCount == 1
            ? tr('S-a înregistrat un episod peste pragul tău de {0} (vârf {1}).', [ctx.threshold, maxIndex])
            : tr('S-au înregistrat {0} episoade peste pragul tău de {1} (vârf {2}).', [alertCount, ctx.threshold, maxIndex]),
      );
    } else if (currentScore != null) {
      if (currentScore <= ctx.threshold) {
        items.add(tr('Valorile s-au menținut sub pragul tău de alertă ({0}).', [ctx.threshold]));
      } else {
        items.add(tr('Media sesiunii a depășit pragul tău de alertă ({0}).', [ctx.threshold]));
      }
    }

    // 2. Comparație internă între tipurile de tremor (repaus vs. mișcare/postură) dacă există evaluare completă.
    if (tremorResults.length >= 2) {
      final sorted = [...tremorResults]..sort((a, b) => a.value.compareTo(b.value));
      final best = TestKind.byId(sorted.first.test);
      final highest = TestKind.byId(sorted.last.test);
      if (best != null && highest != null && (sorted.last.value - sorted.first.value) >= 10) {
        items.add(
          tr('Cel mai liniștit moment a fost la {0} ({1}), iar cel mai intens la {2} ({3}).', [
            best.title.toLowerCase(),
            sorted.first.value.round(),
            highest.title.toLowerCase(),
            sorted.last.value.round(),
          ]),
        );
      }
    }

    // 3. Dexteritate tapping.
    if (tappingResults.isNotEmpty) {
      final tap = tappingResults.first;
      final kind = TestKind.byId(tap.test);
      final prev = kind == null ? null : ctx.previousTestAverages[kind];
      final d = _percentChange(tap.value, prev);
      if (d != null && d.abs() >= _stableBandPct) {
        items.add(
          d > 0
              ? tr('Dexteritatea la tapping a crescut cu {0} % ({1} atingeri/s).', [d, Fmt.decimal(tap.value)])
              : tr('Ritmul la tapping a scăzut cu {0} % ({1} atingeri/s).', [d.abs(), Fmt.decimal(tap.value)]),
        );
      } else {
        items.add(tr('Dexteritatea la tapping: {0} atingeri/s.', [Fmt.decimal(tap.value)]));
      }
    }

    // 4. Context medicație / aderență / stări ON-OFF.
    if (ctx.tookMeds == false) {
      items.add(tr('Ai notat că nu ai luat încă doza de azi — acest lucru poate influența valorile măsurate.'));
    } else if (ctx.motorSummary != null && !ctx.motorSummary!.isEmpty && items.length < 3) {
      final m = ctx.motorSummary!;
      items.add(tr('Jurnal ON / OFF recent: {0} ON · {1} OFF.', [m.onCount, m.offCount]));
    } else if (ctx.adherencePercent != null && items.length < 3) {
      items.add(tr('Aderența recentă la programul de medicamente: {0} %.', [ctx.adherencePercent]));
    }

    if (ctx.simulated) {
      items.add(tr('Sesiunea a folosit date simulate (mod demonstrativ).'));
    }

    return items.take(3).toList();
  }

  static String _buildGuidance({required AiSessionContext ctx, required ProgressTrend trend, required double? currentScore}) {
    if (ctx.simulated) {
      return tr('Conectează mănușa prin Bluetooth ca să urmărești evoluția ta reală de la o zi la alta.');
    }
    if (trend == ProgressTrend.elevated || (currentScore != null && currentScore > ctx.threshold)) {
      return tr('Dacă aceste valori mai ridicate se repetă câteva zile la rând, trimite raportul din Istoric medicului tău.');
    }
    if (trend == ProgressTrend.baseline) {
      return tr('Repetă evaluarea aproximativ la aceeași oră din zi, pentru comparații cât mai corecte.');
    }
    if (trend == ProgressTrend.improved) {
      return tr('Continuă să măsori regulat la aceleași ore; constanța ajută medicul să vadă clar progresul.');
    }
    return tr('Evoluția ta este constantă. Păstrează ritmul obișnuit al evaluărilor și notează dozele în Rezumat.');
  }
}
