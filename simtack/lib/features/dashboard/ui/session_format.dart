/// How a triage session row is read on every practitioner and admin screen.
///
/// The dashboard, the full session list and the admin console each carried a
/// private copy of "score → HIGH/MEDIUM/LOW" with hard-coded 0.7/0.4 cut-offs,
/// while the offline repository filtered with the thresholds from the shipped
/// risk rules. When the rules moved, a row could be labelled MEDIUM and still be
/// returned by the HIGH filter. The dashboard's own filter also sent
/// `High`/`Med`/`Low`, which the repository does not recognise, so choosing a
/// risk level silently returned every session. One mapping lives here now.
library;

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../../../core/clinical/clinical_data.dart';
import '../../../core/theme/github_palette.dart';
import '../../../l10n/app_localizations.dart';

enum RiskBand {
  high,
  medium,
  low,
  unknown;

  /// The value `OfflineRepository.getTriageList(riskLevel:)` filters on.
  String? get filterKey => switch (this) {
        RiskBand.high => 'HIGH',
        RiskBand.medium => 'MEDIUM',
        RiskBand.low => 'LOW',
        RiskBand.unknown => null,
      };

  GhTone get tone => switch (this) {
        RiskBand.high => GhTone.danger,
        RiskBand.medium => GhTone.attention,
        RiskBand.low => GhTone.success,
        RiskBand.unknown => GhTone.neutral,
      };

  String label(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return switch (this) {
      RiskBand.high => t.statHighRiskLabel,
      RiskBand.medium => t.statMediumRiskLabel,
      RiskBand.low => t.statLowRiskLabel,
      RiskBand.unknown => t.unknownLabel,
    };
  }

  static RiskBand? fromFilterKey(String? key) => switch (key?.toUpperCase()) {
        'HIGH' => RiskBand.high,
        'MEDIUM' => RiskBand.medium,
        'LOW' => RiskBand.low,
        _ => null,
      };
}

/// The thresholds the risk engine is using right now.
(double, double) get riskBands {
  final rules = ClinicalData.isLoaded ? ClinicalData.instance.rules : null;
  return (rules?.highBand ?? 0.7, rules?.mediumBand ?? 0.4);
}

/// Accepts whatever the JSON held. A whole-number score arrives as an `int`
/// on mobile, and the old `double?` parameter threw on it.
RiskBand riskBandFor(Object? score) {
  if (score is! num) return RiskBand.unknown;
  final (high, medium) = riskBands;
  if (score >= high) return RiskBand.high;
  if (score >= medium) return RiskBand.medium;
  return RiskBand.low;
}

/// A session timestamp in the reader's own time zone, or a dash.
///
/// `DateTime.parse` on every row meant one malformed value crashed the whole
/// list, and formatting without `toLocal()` printed UTC — three hours behind
/// for a clinic in Kampala.
String formatSessionTime(Object? raw, {bool withYear = false}) {
  final parsed = raw is DateTime ? raw : DateTime.tryParse('${raw ?? ''}');
  if (parsed == null) return '—';
  final pattern = withYear ? 'd MMM yyyy, HH:mm' : 'd MMM, HH:mm';
  return DateFormat(pattern).format(parsed.toLocal());
}

/// A field for display: missing values become a dash instead of "null".
String sessionText(Object? value, {String fallback = '—'}) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty || text == 'null' ? fallback : text;
}
