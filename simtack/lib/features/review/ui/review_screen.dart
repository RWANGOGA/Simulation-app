import 'dart:math';
import 'package:flutter/material.dart';
import 'package:simtack/core/theme/app_accent.dart';
import 'package:simtack/core/theme/app_palette.dart';
import 'package:simtack/core/theme/app_page.dart';
import 'package:simtack/core/theme/app_tokens.dart';
import 'package:flutter/services.dart';
import '../../../core/network/api_client.dart';
import '../../../core/offline/offline_repository.dart';
import '../../../core/storage/draft_storage.dart';
import '../../../core/storage/triage_draft.dart';
import '../../success/ui/success_screen.dart';
import '../../../core/theme/app_page_route.dart';
import '../../../core/theme/app_card.dart';
import '../../body_map/ui/pain_point.dart';
import '../../../core/widgets/flow_progress_bar.dart';
import '../../../l10n/app_localizations.dart';

class ReviewScreen extends StatefulWidget {
  final List<PainPoint> painPoints;
  final int patientId;
  final String? patientCode;

  const ReviewScreen({
    super.key,
    required this.painPoints,
    required this.patientId,
    this.patientCode,
  });

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  bool _isSubmitting = false;
  bool _isSavingDraft = false;

  final String _timestamp =
      DateTime.now().toString().substring(0, 16).replaceAll('T', ', ');

  // A patient can mark several pain points in one visit; each becomes its
  // own TriageReport row on the backend, but they're tagged with this same
  // visit_id so the QR / patient-code lookup can group them back together.
  // No `uuid` package dependency needed — timestamp + random suffix is
  // unique enough for this purpose.
  String _generateVisitId() {
    final rand = Random();
    final suffix =
        List.generate(6, (_) => rand.nextInt(36).toRadixString(36)).join();
    return '${DateTime.now().millisecondsSinceEpoch}-$suffix';
  }

  Future<void> _submitToDoctor() async {
    // A second tap while the first is still writing would record every point
    // again under a new visit id: two visits for one patient.
    if (_isSubmitting) return;
    HapticFeedback.heavyImpact();
    setState(() => _isSubmitting = true);

    // Declared outside the try so the catch block below can tell how many
    // pain points already made it into the record before a failure — only
    // the remainder should ever be saved/retried, or a retry would
    // resubmit points that already succeeded as duplicates.
    final results = <TriageResult>[];

    try {
      final visitId = _generateVisitId();

      // One report per pain point (the record is per-region), all sharing
      // visitId and patientId so they're recognized as one visit. Each point
      // is scored aware of whatever other regions were already recorded
      // earlier in this same loop (see RiskEngine.compute's siblingRegions),
      // so collecting every result — not just the last one — is what lets the
      // patient see the full picture, including any connectivity findings.
      //
      // This writes to the device, not to a server: submitting works with no
      // signal, and the outbox carries the same reports to a server whenever
      // one becomes reachable.
      for (final point in widget.painPoints) {
        results.add(await OfflineRepository.instance.sendTriage(TriageReport(
          bodyRegion: point.region,
          painType: point.painType,
          severity: point.severity,
          direction: point.direction,
          depth: point.depth,
          expansionBehavior: point.expansionBehavior,
          symptomDescription: point.symptomDescription,
          triggers: point.triggers,
          relievers: point.relievers,
          dailyLimitations: point.dailyLimitations,
          patientId: widget.patientId,
          patientCode: widget.patientCode,
          visitId: visitId,
          questionAnswers:
              point.questionAnswers.isEmpty ? null : point.questionAnswers,
        )));
      }

      if (results.isEmpty) {
        throw Exception('No pain points to submit.');
      }

      // A submitted report supersedes any saved draft.
      await DraftStorage.clear();

      if (!mounted) return;

      Navigator.of(context).pushReplacement(
        AppPageRoute(
          builder: (_) => SuccessScreen(
            patientId: results.first.anonymousCode ?? 'P-UNKNOWN',
            allResults: results,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      // Save automatically on failure — the draft is retried the next time the
      // app opens, so a patient who reached this screen never loses the answers
      // they already gave.
      try {
        // Only the pain points NOT already in `results` — everything up
        // to `results.length` is already recorded.
        final remaining = widget.painPoints.skip(results.length).toList();
        if (remaining.isNotEmpty) {
          await DraftStorage.save(TriageDraft(
            painPoints: remaining,
            patientId: widget.patientId,
            patientCode: widget.patientCode,
            savedAt: DateTime.now(),
          ));
        }
      } catch (_) {
        // If even the local save fails, fall through to the plain error
        // below rather than hiding the original submit failure.
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!
              .submitFailedSavedOfflineSnackbar('$e')),
          backgroundColor: AppAccent.warning(context),
          duration: const Duration(seconds: 5),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _saveDraft() async {
    HapticFeedback.lightImpact();
    setState(() => _isSavingDraft = true);

    try {
      await DraftStorage.save(TriageDraft(
        painPoints: widget.painPoints,
        patientId: widget.patientId,
        patientCode: widget.patientCode,
        savedAt: DateTime.now(),
      ));

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.draftSavedSnackbar),
          backgroundColor: AppAccent.success(context),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Could not save draft: $e'),
            backgroundColor: AppAccent.warning(context)),
      );
    } finally {
      if (mounted) setState(() => _isSavingDraft = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return Scaffold(
      backgroundColor: AppPalette.scaffold(context),
      appBar: AppBar(
        backgroundColor: AppPalette.surface(context),
        elevation: 0,
        leading: IconButton(
            icon: Icon(Icons.arrow_back, color: AppAccent.primary(context)),
            onPressed: () => Navigator.of(context).pop()),
        title: Text(t.reviewSubmitTitle,
            style: TextStyle(
                color: AppPalette.textPrimary(context),
                fontWeight: FontWeight.bold,
                fontSize: AppFont.xl)),
        centerTitle: true,
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(Icons.edit_outlined,
                color: AppAccent.primary(context), size: 18),
            label: Text(t.editButton,
                style: TextStyle(
                    color: AppAccent.primary(context),
                    fontWeight: FontWeight.bold)),
          ),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(20),
          child: FlowProgressBar(totalSteps: 6, currentStep: 5),
        ),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: AppPalette.surface(context),
            // Full-bleed surface, centred content: the bar's own colour runs
            // edge to edge, but what sits on it keeps the page measure so it
            // lines up with the cards below instead of drifting to the window
            // edge on a wide viewport.
            child: AppPage(
              verticalPadding: AppSpacing.lg,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.anonymousPatientLabel,
                          style: TextStyle(
                              fontSize: AppFont.xs,
                              color: AppPalette.textMuted(context))),
                      Text(t.idGeneratedOnSubmitLabel,
                          style: TextStyle(
                              fontSize: AppFont.base,
                              fontWeight: FontWeight.w600,
                              color: AppAccent.primary(context))),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(t.timestampLabel,
                          style: TextStyle(
                              fontSize: AppFont.xs,
                              color: AppPalette.textMuted(context))),
                      Text(_timestamp,
                          style: TextStyle(
                              fontSize: AppFont.base,
                              fontWeight: FontWeight.w600,
                              color: AppPalette.textSecondary(context))),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: AppPage(
              scrollable: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.clinicalSummaryTitle,
                      style: TextStyle(
                          fontSize: AppFont.h3,
                          fontWeight: FontWeight.bold,
                          color: AppPalette.textPrimary(context))),
                  const SizedBox(height: 16),
                  ...widget.painPoints.asMap().entries.map((entry) {
                    final index = entry.key;
                    final point = entry.value;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: AppCard(
                        width: double.infinity,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t.painPointNumberLabel(index + 1),
                              style: TextStyle(
                                  fontSize: AppFont.md,
                                  fontWeight: FontWeight.bold,
                                  color: AppAccent.primary(context)),
                            ),
                            const SizedBox(height: 12),
                            _buildSummaryRow(t.locationLabel, point.region,
                                Icons.location_on),
                            const Divider(height: 24),
                            _buildSummaryRow(
                                t.painTypeLabel, point.painType, Icons.sick),
                            const Divider(height: 24),
                            _buildSummaryRow(t.intensityLabel,
                                '${point.severity} / 10', Icons.straighten),
                            const Divider(height: 24),
                            _buildSummaryRow(t.directionLabel, point.direction,
                                Icons.arrow_right_alt),
                            const Divider(height: 24),
                            _buildSummaryRow(
                                t.depthLabel, point.depth, Icons.layers),
                            const Divider(height: 24),
                            _buildSummaryRow('Expansion',
                                point.expansionBehavior, Icons.open_in_full),
                            if (point.triggers.isNotEmpty) ...[
                              const Divider(height: 24),
                              _buildSummaryRow(
                                  'Triggers (Worse)',
                                  point.triggers.join(', '),
                                  Icons.warning_amber_rounded),
                            ],
                            if (point.relievers.isNotEmpty) ...[
                              const Divider(height: 24),
                              _buildSummaryRow(
                                  'Relievers (Better)',
                                  point.relievers.join(', '),
                                  Icons.health_and_safety_outlined),
                            ],
                            if (point.dailyLimitations.isNotEmpty) ...[
                              const Divider(height: 24),
                              _buildSummaryRow(
                                  'Daily Limitations',
                                  point.dailyLimitations.join(', '),
                                  Icons.block),
                            ],
                            if (point.questionAnswers.isNotEmpty) ...[
                              const Divider(height: 24),
                              ...point.questionAnswers.entries.map((entry) {
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Icon(Icons.question_answer_outlined,
                                          size: 16,
                                          color: AppAccent.primary(context)),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(entry.key,
                                                style: TextStyle(
                                                    fontSize: AppFont.xs,
                                                    color: AppPalette.textMuted(
                                                        context))),
                                            Text(entry.value,
                                                style: TextStyle(
                                                    fontSize: AppFont.md,
                                                    fontWeight: FontWeight.w600,
                                                    color:
                                                        AppPalette.textPrimary(
                                                            context))),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                            ],
                          ],
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
                  const SizedBox(height: 24),
                  Text(
                    t.consentSubmitNotice,
                    style: TextStyle(
                        fontSize: AppFont.md,
                        color: AppPalette.textMuted(context),
                        fontStyle: FontStyle.italic),
                  ),
                ],
              ),
            ),
          ),
          Container(
            width: double.infinity,
            color: AppPalette.surface(context),
            child: SafeArea(
              top: false,
              child: AppPage.bar(
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _isSavingDraft ? null : _saveDraft,
                        child: _isSavingDraft
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                            : Text(t.saveDraftButton),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.lg),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        onPressed: _isSubmitting ? null : _submitToDoctor,
                        // was: elevation 3 plus a violet shadowColor, which is
                        // the glow that reads as decorative rather than
                        // engineered. A flat deep fill carries the emphasis on
                        // its own, and `primaryFill` is the shade white text
                        // clears 7.10:1 on in both themes.
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppAccent.primaryFill,
                          foregroundColor: AppAccent.onPrimary,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.lg),
                          shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.md)),
                        ),
                        child: _isSubmitting
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                    color: AppAccent.onPrimary, strokeWidth: 3))
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                    Text(t.submitButton,
                                        style: const TextStyle(
                                            fontSize: AppFont.lg,
                                            fontWeight: FontWeight.bold,
                                            color: AppAccent.onPrimary)),
                                    const SizedBox(width: AppSpacing.sm),
                                    const Icon(Icons.send,
                                        color: AppAccent.onPrimary, size: 20),
                                  ]),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, IconData icon) {
    return Row(
      children: [
        Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
                color: AppAccent.primary(context).withOpacity(0.1),
                shape: BoxShape.circle),
            child: Icon(icon, color: AppAccent.primary(context), size: 20)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(
                      fontSize: AppFont.sm,
                      color: AppPalette.textMuted(context),
                      fontWeight: FontWeight.w500)),
              Text(value,
                  style: TextStyle(
                      fontSize: AppFont.lg,
                      fontWeight: FontWeight.bold,
                      color: AppPalette.textPrimary(context))),
            ],
          ),
        ),
      ],
    );
  }
}
