import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:simtack/core/theme/app_tokens.dart';
import 'package:simtack/core/theme/app_accent.dart';
import 'package:simtack/core/theme/app_page.dart';
import 'package:simtack/core/theme/app_palette.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:universal_html/html.dart' as html; // For web downloads
import 'package:url_launcher/url_launcher.dart';
import '../../../core/network/api_client.dart';
import '../../../core/offline/passport_cipher.dart';
import '../../../core/offline/passport_record.dart';
import '../../../core/offline/qr_passport.dart';
import '../../dashboard/ui/session_format.dart' show riskBands;
import '../../history/ui/patient_history_screen.dart';
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import '../../../core/theme/app_page_route.dart';
import '../../../core/theme/app_card.dart';
import '../../../core/widgets/shap_explanation_card.dart';
import '../../../l10n/app_localizations.dart';

class SuccessScreen extends StatefulWidget {
  final String patientId;
  final List<TriageResult> allResults;

  const SuccessScreen({
    super.key,
    required this.patientId,
    required this.allResults,
  });

  // The main risk banner should reflect the patient's worst finding across
  // the whole visit, not whichever pain point happened to submit last.
  TriageResult get worstResult => allResults.reduce(
        (a, b) => (a.riskScore ?? 0.0) >= (b.riskScore ?? 0.0) ? a : b,
      );

  @override
  State<SuccessScreen> createState() => _SuccessScreenState();
}

class _SuccessScreenState extends State<SuccessScreen> {
  final GlobalKey _qrKey = GlobalKey();
  bool _isProcessing = false;

  /// The encrypted passport printed as the QR, and the phrase that opens it.
  ///
  /// Built once, in [initState]: sealing runs PBKDF2 at 20 000 rounds, which
  /// measures around half a second on a debug VM and is not something to repeat
  /// on every rebuild. The phrase is generated here and printed below the code
  /// and goes nowhere else — not to the server, not into the shared link, not
  /// into local storage. A station reads it off the card.
  late final String _passportPhrase;
  late final String _passportData;
  late final String? _passportTier;

  String get _reportUrl => passportPayload(widget.patientId);

  @override
  void initState() {
    super.initState();
    _passportPhrase = generatePassportPhrase();
    final record = PassportRecord.fromResults(
      patientCode: widget.patientId,
      results: widget.allResults,
    );
    _passportTier = record.tier;
    _passportData = passportPayloadFor(
      record: record.toMap(),
      phrase: _passportPhrase,
      patientCode: widget.patientId,
    );
  }

  /// Captures the passport card once, at print resolution. Download, share
  /// and print all use the same bytes so the printed card cannot drift from
  /// the one the patient saved.
  Future<Uint8List> _captureQrBytes() async {
    final RenderRepaintBoundary boundary =
        _qrKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
    final ByteData? byteData =
        await image.toByteData(format: ui.ImageByteFormat.png);
    final Uint8List? bytes = byteData?.buffer.asUint8List();
    if (bytes == null) throw Exception('Could not capture image');
    return bytes;
  }

  Future<void> _printQr() async {
    final t = AppLocalizations.of(context)!;
    setState(() => _isProcessing = true);
    try {
      final bytes = await _captureQrBytes();
      final document = pw.Document();
      final image = pw.MemoryImage(bytes);
      final sealed = passportCarriesRecord(_passportData);
      document.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a5,
          margin: const pw.EdgeInsets.all(32),
          build: (context) => pw.Center(
            child: pw.Column(
              mainAxisSize: pw.MainAxisSize.min,
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Text('Simtack Care',
                    style: pw.TextStyle(
                        fontSize: AppFont.h3, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 8),
                pw.Text('Patient passport · ${widget.patientId}'),
                pw.SizedBox(height: 20),
                pw.Image(image, width: 300),
                pw.SizedBox(height: 12),
                pw.Text(t.showQrToHealthWorkerHint,
                    textAlign: pw.TextAlign.center),
                pw.SizedBox(height: 12),
                if (sealed)
                  pw.Text('Unlock phrase: $_passportPhrase',
                      style: pw.TextStyle(
                          fontSize: AppFont.xl, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 4),
                pw.Text(passportHint(
                    payload: _passportData,
                    offlinePassport: t.qrOfflinePassportHint,
                    needsInternet: t.qrNeedsInternetHint)),
              ],
            ),
          ),
        ),
      );
      await Printing.layoutPdf(onLayout: (_) async => document.save());
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not print passport: $error'),
            backgroundColor: AppAccent.danger(context),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _captureAndShare({required bool isSave}) async {
    setState(() => _isProcessing = true);

    try {
      final Uint8List imageBytes = await _captureQrBytes();

      if (isSave) {
        // SAVE LOGIC: Different for Web vs Mobile
        if (kIsWeb) {
          // Web: Trigger browser download
          final blob = html.Blob([imageBytes], 'image/png');
          final url = html.Url.createObjectUrlFromBlob(blob);
          html.AnchorElement(href: url)
            ..setAttribute('download', '${widget.patientId}_QR.png')
            ..click();
          html.Url.revokeObjectUrl(url);
        } else {
          // Mobile: Use share_plus to save
          await Share.shareXFiles(
            [
              XFile.fromData(imageBytes,
                  name: '${widget.patientId}_QR.png', mimeType: 'image/png')
            ],
            subject: 'Patient QR Code - ${widget.patientId}',
          );
        }
      } else {
        // SHARE LOGIC
        if (kIsWeb) {
          // Web has no native share tray on plain HTTP LAN addresses
          // (Web Share API requires HTTPS or localhost). Show our own
          // "choose an app" sheet instead, so the experience still
          // feels like the native share tray.
          if (mounted) await _showWebShareSheet(context);
        } else {
          // Mobile: real native OS share tray, handled entirely by share_plus.
          await Share.share(
            'Clinical Report for Patient ${widget.patientId}:\n$_reportUrl',
            subject: 'Simtack Care Clinical Report',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: AppAccent.danger(context),
            duration: const Duration(seconds: 4),
          ),
        );
        debugPrint('DEBUG ERROR: $e');
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  // --- WEB SHARE FALLBACK ---
  // A bottom sheet listing common apps, since browsers over plain HTTP
  // can't invoke the OS-level share tray. Each option deep-links out to
  // the relevant app/service using url_launcher.
  Future<void> _showWebShareSheet(BuildContext context) async {
    final message =
        'Clinical Report for Patient ${widget.patientId}: $_reportUrl';
    final t = AppLocalizations.of(context)!;

    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  t.shareReportSheetTitle,
                  style: TextStyle(
                      fontSize: AppFont.lg,
                      fontWeight: FontWeight.bold,
                      color: AppPalette.textPrimary(context)),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _shareOption(
                      icon: Icons.chat,
                      label: t.whatsappLabel,
                      color: AppAccent.success(context),
                      onTap: () => _launchAndClose(
                        sheetContext,
                        'https://wa.me/?text=${Uri.encodeComponent(message)}',
                      ),
                    ),
                    _shareOption(
                      icon: Icons.email,
                      label: t.emailLabel,
                      color: AppAccent.primary(context),
                      onTap: () => _launchAndClose(
                        sheetContext,
                        'mailto:?subject=${Uri.encodeComponent('Simtack Care Clinical Report')}&body=${Uri.encodeComponent(message)}',
                      ),
                    ),
                    _shareOption(
                      icon: Icons.sms,
                      label: t.smsLabel,
                      color: AppAccent.info(context),
                      onTap: () => _launchAndClose(
                        sheetContext,
                        'sms:?body=${Uri.encodeComponent(message)}',
                      ),
                    ),
                    _shareOption(
                      icon: Icons.copy,
                      label: t.copyLinkLabel,
                      color: AppPalette.textMuted(context),
                      onTap: () async {
                        await Clipboard.setData(ClipboardData(text: message));
                        if (sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        }
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(t.linkCopiedSnackbar)),
                          );
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _shareOption({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: color.withOpacity(0.1),
              child: Icon(icon, color: color, size: 26),
            ),
            const SizedBox(height: 6),
            Text(label,
                style: TextStyle(
                    fontSize: AppFont.sm, color: AppPalette.textSecondary(context))),
          ],
        ),
      ),
    );
  }

  Future<void> _launchAndClose(BuildContext sheetContext, String url) async {
    final uri = Uri.parse(url);
    Navigator.of(sheetContext).pop();
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Could not open: $e'),
              backgroundColor: AppAccent.danger(context)),
        );
      }
    }
  }

  /// The escalation the patient must act on: emergency beats urgent beats none.
  ///
  /// A visit can hold several pain points, so the most serious verdict wins and
  /// only that level's findings are listed — the banner must never mix "go to
  /// an emergency department" with a finding that merely needs a checkup today.
  TriageEscalation? _topEscalation() {
    final found = widget.allResults
        .map((result) => result.escalation)
        .whereType<TriageEscalation>()
        .toList();
    if (found.isEmpty) return null;

    final emergencies = found.where((e) => e.isEmergency).toList();
    final urgent = found.where((e) => e.isUrgent).toList();
    final winners = emergencies.isNotEmpty ? emergencies : urgent;
    if (winners.isEmpty) return null;

    return TriageEscalation(
      level: winners.first.level,
      action: winners.first.action,
      // A set: the same red flag reported on two pain points is one line.
      reasons:
          {for (final escalation in winners) ...escalation.reasons}.toList(),
    );
  }

  Widget _escalationBanner(AppLocalizations t, TriageEscalation escalation) {
    final isEmergency = escalation.isEmergency;
    final accent =
        isEmergency ? AppAccent.danger(context) : AppAccent.warning(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: accent.withOpacity(0.12),
        borderRadius: BorderRadius.circular(AppRadius.md),
        // A border, not just a tint: this has to survive a rushed glance at a
        // cheap screen in daylight.
        border: Border.all(color: accent, width: isEmergency ? 2 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(isEmergency ? Icons.emergency : Icons.schedule,
                  color: accent, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isEmergency ? t.emergencyBannerTitle : t.urgentBannerTitle,
                  style: TextStyle(
                      fontSize: AppFont.lg, fontWeight: FontWeight.w800, color: accent),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isEmergency ? t.emergencyBannerBody : t.urgentBannerBody,
            style: TextStyle(
                fontSize: AppFont.md,
                height: 1.35,
                color: AppPalette.textPrimary(context)),
          ),
          if (escalation.reasons.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              t.escalationReasonsLabel,
              style: TextStyle(
                  fontSize: AppFont.sm, fontWeight: FontWeight.w700, color: accent),
            ),
            const SizedBox(height: 4),
            // Clinical findings stay in the server's wording, matching how the
            // score factors below are shown.
            ...escalation.reasons.map((reason) => Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('- $reason',
                      style: TextStyle(
                          fontSize: 12.5,
                          height: 1.3,
                          color: AppPalette.textSecondary(context))),
                )),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final escalation = _topEscalation();
    final worst = widget.worstResult;
    final riskScore = worst.riskScore;
    final hasScore = riskScore != null;
    // The same cut-offs the risk engine and every practitioner screen use.
    final (highBand, mediumBand) = riskBands;
    final isHighRisk = hasScore && riskScore >= highBand;
    final riskColor = !hasScore
        ? AppAccent.info(context)
        : riskScore >= highBand
            ? AppAccent.danger(context)
            : riskScore >= mediumBand
                ? AppAccent.warning(context)
                : AppAccent.success(context);
    final riskTint = !hasScore
        ? AppAccent.infoTint(context)
        : riskScore >= highBand
            ? AppAccent.dangerTint(context)
            : riskScore >= mediumBand
                ? AppAccent.warningTint(context)
                : AppAccent.successTint(context);
    // worst.riskLevel already reads "HIGH RISK"/"MEDIUM RISK"/"LOW RISK" —
    // build the localized level word from the same thresholds directly
    // rather than appending another translated "Risk" onto that string.
    final riskWord = !hasScore
        ? null
        : riskScore >= highBand
            ? t.statHighRiskLabel
            : riskScore >= mediumBand
                ? t.statMediumRiskLabel
                : t.statLowRiskLabel;
    final riskLabel = hasScore
        ? '$riskWord (${(riskScore * 100).toInt()}%)'
        : t.riskAssessmentPendingLabel;
    final tierColor = _passportTier == null
        ? null
        : AppAccent.triageTier(context, _passportTier!);

    return Scaffold(
      backgroundColor: AppPalette.scaffold(context),
      body: SafeArea(
        child: AppPage(
          scrollable: true,
          child: Column(
            children: [
              const SizedBox(height: 20),

              // Success Icon
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppAccent.success(context).withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.check_circle,
                    color: AppAccent.success(context), size: 48),
              ),

              const SizedBox(height: 16),

              Text(
                t.reportSubmittedTitle,
                style: TextStyle(
                    fontSize: AppFont.h2,
                    fontWeight: FontWeight.bold,
                    color: AppPalette.textPrimary(context)),
              ),

              const SizedBox(height: 24),

              // Patient ID & Timestamp Card
              AppCard(
                width: double.infinity,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t.patientIdLabel,
                            style: TextStyle(
                                fontSize: AppFont.xs,
                                color: AppPalette.textMuted(context))),
                        Text(widget.patientId,
                            style: TextStyle(
                                fontSize: AppFont.lg,
                                fontWeight: FontWeight.bold,
                                color: AppPalette.textPrimary(context))),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(t.timestampLabel,
                            style: TextStyle(
                                fontSize: AppFont.xs,
                                color: AppPalette.textMuted(context))),
                        Text(DateTime.now().toString().substring(0, 16),
                            style: TextStyle(
                                fontSize: AppFont.base,
                                fontWeight: FontWeight.w600,
                                color: AppPalette.textSecondary(context))),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              // QR CODE SECTION
              RepaintBoundary(
                key: _qrKey,
                child: KeyedSubtree(
                  key: const Key('passport_card_capture'),
                  child: AppCard(
                    padding: const EdgeInsets.all(20),
                    borderColor: AppAccent.primary(context),
                    borderWidth: 2,
                    child: Stack(
                      fit: StackFit.passthrough,
                      children: [
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Center(
                            child: Transform.rotate(
                              angle: -0.3,
                              child: Transform.scale(
                                scale: 1.3,
                                child: Text(
                                  'SIMTACK',
                                  key: const Key('passport_watermark'),
                                  style: Theme.of(context)
                                      .textTheme
                                      .displayLarge
                                      ?.copyWith(
                                        fontWeight: FontWeight.bold,
                                        color: AppPalette.textPrimary(context)
                                            .withOpacity(0.055),
                                        letterSpacing: 8,
                                      ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                        Column(
                        children: [
                          Text(
                            t.qrPassportLabel,
                            style: TextStyle(
                              fontSize: AppFont.sm,
                              fontWeight: FontWeight.bold,
                              color: AppAccent.primary(context),
                              letterSpacing: 1,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Patient ID: ${widget.patientId}',
                            key: const Key('passport_patient_id'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: AppPalette.textPrimary(context),
                            ),
                          ),
                          const SizedBox(height: 12),
                          QrImageView(
                            data: _passportData,
                            version: QrVersions.auto,
                            size: 280.0,
                            backgroundColor: Colors.white,
                            errorCorrectionLevel: QrErrorCorrectLevel.Q,
                            eyeStyle: const QrEyeStyle(
                              eyeShape: QrEyeShape.square,
                              color: Colors.black,
                            ),
                            dataModuleStyle: const QrDataModuleStyle(
                              dataModuleShape: QrDataModuleShape.square,
                              color: Colors.black,
                            ),
                            embeddedImage: const AssetImage(
                              'assets/branding/simtack_qr_logo.png',
                            ),
                            embeddedImageStyle: const QrEmbeddedImageStyle(
                              size: Size(28, 28),
                            ),
                            embeddedImageEmitsError: false,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            t.showQrToHealthWorkerHint,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: AppFont.sm,
                              fontWeight: FontWeight.bold,
                              color: AppAccent.primary(context),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Container(
                            key: const Key('passport_risk_summary'),
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: riskTint,
                              borderRadius:
                                  BorderRadius.circular(AppRadius.sm),
                              border: Border.all(color: riskColor),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isHighRisk ||
                                          (hasScore &&
                                              riskScore >= mediumBand)
                                      ? Icons.warning_amber_rounded
                                      : Icons.health_and_safety_outlined,
                                  color: riskColor,
                                  size: 20,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    t.aiAssessmentLabel(riskLabel),
                                    style: TextStyle(
                                      fontSize: AppFont.base,
                                      fontWeight: FontWeight.bold,
                                      color: riskColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_passportTier != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Triage category: $_passportTier',
                              key: const Key('passport_triage_category'),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: tierColor ??
                                    AppPalette.textSecondary(context),
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          if (passportCarriesRecord(_passportData)) ...[
                            SelectableText.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '${t.qrPassportKeyLabel}: ',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: AppPalette.textMuted(context),
                                        ),
                                  ),
                                  TextSpan(
                                    text: _passportPhrase,
                                    style: const TextStyle(
                                      letterSpacing: 3,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              t.qrPassportKeyHint,
                              textAlign: TextAlign.center,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: AppPalette.textMuted(context),
                                  ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              t.qrOfflineFallbackHint,
                              textAlign: TextAlign.center,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: AppPalette.textMuted(context),
                                  ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          Text(
                            passportHint(
                              payload: _passportData,
                              offlinePassport: t.qrOfflinePassportHint,
                              needsInternet: t.qrNeedsInternetHint,
                            ),
                            style: TextStyle(
                              fontSize: AppFont.xs,
                              color: AppPalette.textMuted(context),
                            ),
                          ),
                        ],
                      ),
                    ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 24),

              // Red-flag escalation, above the score on purpose: when a finding
              // needs care now, the instruction is the headline and the
              // percentage is only context.
              if (escalation != null) ...[
                _escalationBanner(t, escalation),
                const SizedBox(height: 16),
              ],

              // "Why this score" — includes anatomical connectivity findings
              // (e.g. chest + left arm reported together) when relevant.
              if (widget.allResults.length > 1) ...[
                const SizedBox(height: 12),
                ...widget.allResults.map((r) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ShapExplanationCard(
                        shapExplanation: r.shapExplanation,
                        title: r.bodyRegion.toUpperCase(),
                      ),
                    )),
              ] else ...[
                const SizedBox(height: 12),
                ShapExplanationCard(shapExplanation: worst.shapExplanation),
              ],

              const SizedBox(height: 24),

              // SAVE & SHARE BUTTONS
              Row(
                children: [
                  // SAVE BUTTON
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _isProcessing
                          ? null
                          : () => _captureAndShare(isSave: true),
                      icon: _isProcessing
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                  color: Colors.white, strokeWidth: 2))
                          : const Icon(Icons.download, size: 20),
                      label: Text(t.saveButton,
                          style: const TextStyle(
                              fontSize: AppFont.lg, fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        // White on `primary` is 1.9:1 in dark mode, where
                        // primary resolves to lavender; the fill token is
                        // 7.10:1 in both themes.
                        backgroundColor: AppAccent.primaryFill,
                        foregroundColor: AppAccent.onPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  // PRINT BUTTON
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isProcessing ? null : _printQr,
                      icon: const Icon(Icons.print, size: 20),
                      label: Text(t.qrPrintButton),
                    ),
                  ),
                  const SizedBox(width: 16),
                  // SHARE BUTTON
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isProcessing
                          ? null
                          : () => _captureAndShare(isSave: false),
                      icon: const Icon(Icons.share, size: 20),
                      label: Text(t.shareButton),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // --- VIEW MY HISTORY BUTTON ---
              SizedBox(
                width: double.infinity,
                height: 54,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      AppPageRoute(
                        builder: (_) =>
                            PatientHistoryScreen(patientId: widget.patientId),
                      ),
                    );
                  },
                  icon: const Icon(Icons.history, size: 22),
                  label: Text(t.viewHistoryButton),
                ),
              ),

              const SizedBox(height: 12),

              // --- START NEW TRIAGE ---
              TextButton(
                onPressed: () =>
                    Navigator.of(context).popUntil((route) => route.isFirst),
                child: Text(t.startNewTriageButton,
                    style: TextStyle(
                        color: AppPalette.textMuted(context),
                        fontSize: AppFont.base,
                        fontWeight: FontWeight.w500)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
