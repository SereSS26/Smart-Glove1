import '../core/format.dart';
import '../core/tests.dart';
import '../core/theme.dart';
import '../data/db/models.dart';
import '../data/motor_state.dart';
import '../l10n/messages.dart';

/// Direcția generală a progresului față de sesiunile anterioare.
enum ProgressTrend { improved, stable, elevated, baseline }

/// Raport AI orientativ de progres post-sesiune, bazat strict pe măsurătorile reale ale pacientului.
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

    // Indicele curent al sesiunii: media testelor de tremor, scorul vocal, spirala sau media sesiunii libere.
    final double? currentScore = tremorResults.isNotEmpty
        ? tremorResults.map((r) => r.value).reduce((a, b) => a + b) / tremorResults.length
        : (voiceResult != null
              ? voiceResult.value
              : (spiralResult != null ? spiralResult.value : ctx.session?.avgIndex.toDouble()));

    // Media istorică comparabilă (pe aceleași tipuri de teste, sau pe ultimele sesiuni anterioare).
    final double? baselineScore = _baselineScore(ctx, tremorResults, voiceResult, spiralResult);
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

    final headline = switch (trend) {
      ProgressTrend.improved => tr('Evoluție pozitivă față de media ta recentă'),
      ProgressTrend.stable => tr('Rezultat stabil față de sesiunile anterioare'),
      ProgressTrend.elevated => tr('Valori ușor mai crescute față de media ta'),
      ProgressTrend.baseline => tr('Linie de bază stabilită pentru urmărire'),
    };

    final summary = _buildSummary(
      ctx: ctx,
      currentScore: currentScore,
      baselineScore: baselineScore,
      scoreDeltaPct: scoreDeltaPct,
      primaryTap: primaryTap,
      tapDeltaPct: tapDeltaPct,
      voiceResult: voiceResult,
    );

    final highlights = _buildHighlights(
      ctx: ctx,
      tremorResults: tremorResults,
      tappingResults: tappingResults,
      voiceResult: voiceResult,
      currentScore: currentScore,
    );

    final guidance = _buildGuidance(ctx: ctx, trend: trend, currentScore: currentScore);

    return AiProgressReport(
      trend: trend,
      headline: headline,
      summary: summary,
      highlights: highlights,
      guidance: guidance,
      disclaimer: tr('Raport orientativ generat automat din măsurătorile tale. Nu reprezintă diagnostic medical și nu înlocuiește sfatul medicului.'),
      simulated: ctx.simulated,
    );
  }

  static double? _baselineScore(
    AiSessionContext ctx,
    List<TestResultRecord> tremorResults,
    TestResultRecord? voiceResult,
    TestResultRecord? spiralResult,
  ) {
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
    if (voiceResult != null) {
      final avg = ctx.previousTestAverages[TestKind.voice];
      if (avg != null) return avg;
    }
    if (spiralResult != null) {
      final avg = ctx.previousTestAverages[TestKind.spiral];
      if (avg != null) return avg;
    }
    final comparable = ctx.previousSessions.where((s) => s.avgIndex > 0).take(7).toList();
    if (comparable.isEmpty) return null;
    return comparable.map((s) => s.avgIndex.toDouble()).reduce((a, b) => a + b) / comparable.length;
  }

  static int? _percentChange(double? current, double? baseline) {
    if (current == null || baseline == null || baseline < 1.0) return null;
    return ((current - baseline) / baseline * 100).round();
  }

  static String _buildSummary({
    required AiSessionContext ctx,
    required double? currentScore,
    required double? baselineScore,
    required int? scoreDeltaPct,
    required TestResultRecord? primaryTap,
    required int? tapDeltaPct,
    required TestResultRecord? voiceResult,
  }) {
    if (voiceResult != null) {
      final idx = voiceResult.value.round();
      final sev = Severity.fromIndex(idx).label;
      if (scoreDeltaPct != null && baselineScore != null) {
        if (scoreDeltaPct <= -_stableBandPct) {
          return tr('Indicele vocal este {0} ({1}), cu {2} % mai bun decât media ta anterioară ({3}).', [
            idx,
            sev,
            scoreDeltaPct.abs(),
            baselineScore.round(),
          ]);
        }
        if (scoreDeltaPct >= _stableBandPct) {
          return tr('Indicele vocal este {0} ({1}), cu {2} % mai ridicat decât media ta anterioară ({3}).', [
            idx,
            sev,
            scoreDeltaPct.abs(),
            baselineScore.round(),
          ]);
        }
        return tr('Indicele vocal este {0} ({1}), la un nivel apropiat de media ta anterioară ({2}).', [
          idx,
          sev,
          baselineScore.round(),
        ]);
      }
      return tr('Indicele vocal măsurat este {0} ({1}). Următoarele teste vor arăta automat evoluția față de acest reper.', [idx, sev]);
    }

    if (currentScore != null) {
      final idx = currentScore.round();
      final sev = Severity.fromIndex(idx).label;
      if (scoreDeltaPct != null && baselineScore != null) {
        if (scoreDeltaPct <= -_stableBandPct) {
          return tr('Indicele mediu de tremor este {0} ({1}), cu {2} % mai mic decât media ta recentă ({3}).', [
            idx,
            sev,
            scoreDeltaPct.abs(),
            baselineScore.round(),
          ]);
        }
        if (scoreDeltaPct >= _stableBandPct) {
          return tr('Indicele mediu de tremor este {0} ({1}), cu {2} % mai mare decât media ta recentă ({3}).', [
            idx,
            sev,
            scoreDeltaPct.abs(),
            baselineScore.round(),
          ]);
        }
        return tr('Indicele mediu de tremor este {0} ({1}), consecvent cu media ta recentă ({2}).', [
          idx,
          sev,
          baselineScore.round(),
        ]);
      }
      return tr('Indicele mediu de tremor este {0} ({1}). Această sesiune devine reperul tău pentru comparațiile următoare.', [idx, sev]);
    }

    if (primaryTap != null) {
      final rate = Fmt.decimal(primaryTap.value);
      if (tapDeltaPct != null && tapDeltaPct.abs() >= _stableBandPct) {
        return tapDeltaPct > 0
            ? tr('Viteza de tapping este {0} atingeri/s, cu {1} % mai rapidă decât media ta anterioară.', [rate, tapDeltaPct])
            : tr('Viteza de tapping este {0} atingeri/s, cu {1} % mai lentă decât media ta anterioară.', [rate, tapDeltaPct.abs()]);
      }
      return tr('Viteza de tapping este {0} atingeri/s, menținându-se la un ritm constant.', [rate]);
    }

    return tr('Sesiunea a fost înregistrată complet și adăugată la istoricul tău de monitorizare.');
  }

  static List<String> _buildHighlights({
    required AiSessionContext ctx,
    required List<TestResultRecord> tremorResults,
    required List<TestResultRecord> tappingResults,
    required TestResultRecord? voiceResult,
    required double? currentScore,
  }) {
    final items = <String>[];

    // 1. Prag și alerte.
    if (ctx.session != null && ctx.session!.alertCount > 0) {
      items.add(
        tr('S-au înregistrat {0} episoade peste pragul tău de {1} (vârf {2}).', [
          ctx.session!.alertCount,
          ctx.threshold,
          ctx.session!.maxIndex,
        ]),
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

    // 4. Detalii vocale relevante.
    if (voiceResult != null) {
      final trHz = (voiceResult.metrics['vocal_tremor_hz'] ?? 0).toDouble();
      final hnr = (voiceResult.metrics['hnr_db'] ?? 0).toDouble();
      if (trHz >= 3.0 && trHz <= 8.0) {
        items.add(tr('S-a observat o modulație vocală în jurul a {0} Hz (claritate HNR {1} dB).', [Fmt.hz(trHz), hnr.toStringAsFixed(1)]));
      } else if (hnr > 0) {
        items.add(tr('Claritatea armonică a vocii (HNR) este {0} dB.', [hnr.toStringAsFixed(1)]));
      }
    }

    // 5. Context medicație / aderență / stări ON-OFF.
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

  static String _buildGuidance({
    required AiSessionContext ctx,
    required ProgressTrend trend,
    required double? currentScore,
  }) {
    if (ctx.simulated) {
      return tr('Conectează mănușa prin Wi-Fi pentru a urmări evoluția ta reală de la o zi la alta.');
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
    return tr('Evoluția ta este constantă. Păstrează ritmul obișnuit al evaluărilor și notează dozele în Notificări.');
  }
}
