import 'package:flutter/material.dart';

import '../../../core/theme/github_kit.dart';
import '../../../core/theme/github_palette.dart';
import '../../../l10n/app_localizations.dart';
import 'session_format.dart';

/// The triage worklist: one row per session, every field in the same column
/// on every row, so a clinician can scan the risk column top to bottom.
///
/// Shared by the dashboard and the full session list, which used to draw the
/// same rows two different ways with two different subtitles.
class SessionTable extends StatelessWidget {
  const SessionTable({
    super.key,
    required this.sessions,
    required this.onOpen,
    this.showYear = false,
  });

  final List<Map<String, dynamic>> sessions;
  final ValueChanged<Map<String, dynamic>> onOpen;
  final bool showYear;

  static String? demographics(Map<String, dynamic> session) {
    final age = session['patient_age'];
    final gender = session['patient_gender'];
    final parts = <String>[
      if (age != null && '$age'.isNotEmpty) '$age yrs',
      if (gender is String && gender.isNotEmpty) gender,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final muted = GhType.meta.copyWith(color: GhColors.fgMuted(context));
    final body = GhType.body.copyWith(color: GhColors.fg(context));

    return GhTable(
      columns: const [
        GhColumn('Patient', flex: 3),
        GhColumn('Complaint', flex: 4),
        GhColumn('Severity', width: 72, numeric: true),
        GhColumn('Risk', width: 120),
        GhColumn('Status', width: 96),
        GhColumn('Time', width: 128),
      ],
      rows: [
        for (final session in sessions) _row(context, t, session, muted, body),
      ],
    );
  }

  static Widget _fit(Widget child) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: child,
      );

  GhTableRow _row(
    BuildContext context,
    AppLocalizations t,
    Map<String, dynamic> session,
    TextStyle muted,
    TextStyle body,
  ) {
    final code = sessionText(session['anonymous_code'], fallback: t.unknownIdLabel);
    final region = sessionText(session['body_region']);
    final pain = sessionText(session['pain_type'], fallback: '');
    final severity = session['severity'];
    final band = riskBandFor(session['risk_score']);
    final closed = session['status'] == 'closed';
    final demo = demographics(session);
    final time = formatSessionTime(session['created_at'], withYear: showYear);
    final status = closed ? t.statusClosedLabel : t.statusOpenLabel;

    return GhTableRow(
      onTap: session['anonymous_code'] == null ? null : () => onOpen(session),
      semanticLabel: '$code, $region${pain.isEmpty ? '' : ', $pain'}, '
          'severity ${severity ?? 'unknown'} of 10, '
          '${band.label(context)} risk, $status, $time',
      cells: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              code,
              overflow: TextOverflow.ellipsis,
              style: GhType.code.copyWith(
                color: GhColors.fg(context),
                fontWeight: FontWeight.w600,
              ),
            ),
            if (demo != null)
              Text(demo, overflow: TextOverflow.ellipsis, style: muted),
          ],
        ),
        Text(
          pain.isEmpty ? region : '$region · $pain',
          overflow: TextOverflow.ellipsis,
          maxLines: 2,
          style: body,
        ),
        Text(
          severity == null ? '—' : '$severity/10',
          style: body.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
        // Scaled down rather than overflowing: "AKABI EKIRIWAKATI" (Luganda
        // for medium risk) is far wider than "MEDIUM RISK".
        _fit(GhLabel(band.label(context).toUpperCase(), tone: band.tone)),
        _fit(GhLabel(status, tone: closed ? GhTone.done : GhTone.success)),
        Text(time, overflow: TextOverflow.ellipsis, style: muted),
      ],
    );
  }
}
