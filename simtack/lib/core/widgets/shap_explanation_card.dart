import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:simtack/core/theme/app_accent.dart';
import 'package:simtack/core/theme/app_palette.dart';
import '../clinical/retired_factors.dart';
import '../clinical/risk_engine.dart';
import '../theme/app_tokens.dart';

/// Renders the backend's risk-score breakdown (the `shap_explanation` JSON
/// on a TriageResult) as a readable "why this score" list. Anatomical
/// connectivity factors from body_graph.py (e.g. "Connected to reported
/// Chest / Heart pain") are visually highlighted so they stand out from
/// ordinary single-region factors — those are the ones worth a second look.
///
/// Shared between the doctor's clinical report and the patient's success
/// screen so both see the exact same reasoning behind a score.
class ShapExplanationCard extends StatelessWidget {
  final String? shapExplanation;
  final String title;

  const ShapExplanationCard({
    super.key,
    required this.shapExplanation,
    this.title = 'CLINICAL RISK FACTORS',
  });

  @override
  Widget build(BuildContext context) {
    final raw = shapExplanation;
    if (raw == null || raw.isEmpty) return const SizedBox.shrink();

    List<dynamic> factors;
    try {
      factors = jsonDecode(raw) as List<dynamic>;
    } catch (_) {
      return const SizedBox.shrink();
    }
    if (factors.isEmpty) return const SizedBox.shrink();

    // A record filed by an older version can still name a factor the app no
    // longer measures. The stored breakdown is left as written for the audit
    // trail, but it is not shown as if it were current reasoning.
    final visible = factors
        .where((f) =>
            f is! Map || !isRetiredRiskFactor((f['factor'] ?? '').toString()))
        .toList();
    if (visible.isEmpty) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppPalette.inputFill(context),
        borderRadius: BorderRadius.circular(AppRadius.tile),
        border: Border.all(color: AppPalette.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
                fontSize: AppFont.xs,
                fontWeight: FontWeight.bold,
                color: AppPalette.textMuted(context),
                letterSpacing: 1),
          ),
          const SizedBox(height: 8),
          ...visible.map((f) {
            final factor = f as Map<String, dynamic>;
            final label = factor['factor'] as String? ?? '';
            final shap = RiskContribution.valueOf(factor);
            final isConnection = label.startsWith('Connected to reported');
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    isConnection ? Icons.link : Icons.circle,
                    size: isConnection ? 16 : 6,
                    color: isConnection
                        ? AppAccent.info(context)
                        : AppPalette.textDisabled(context),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: AppFont.md,
                        color: isConnection
                            ? AppPalette.textPrimary(context)
                            : AppPalette.textSecondary(context),
                        fontWeight:
                            isConnection ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                  ),
                  Text(
                    // The sign follows the number. This used to prepend '+'
                    // unconditionally, which was harmless while every weight in
                    // the model was non-negative and became visible the moment the
                    // score cap was recorded as its own negative factor: the row
                    // read "+-30%".
                    '${shap >= 0 ? '+' : '-'}${(shap.abs() * 100).round()}%',
                    style: TextStyle(
                        fontSize: AppFont.sm,
                        fontWeight: FontWeight.bold,
                        color: shap >= 0
                            ? AppPalette.textMuted(context)
                            : AppPalette.textSecondary(context)),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
