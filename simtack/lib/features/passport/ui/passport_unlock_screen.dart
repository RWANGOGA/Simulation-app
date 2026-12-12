import 'package:flutter/material.dart';

import '../../../core/offline/passport_cipher.dart';
import '../../../core/offline/passport_phrase_input.dart';
import '../../../core/offline/passport_record.dart';
import '../../../core/offline/qr_passport.dart';
import '../../../core/theme/app_accent.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_page.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../l10n/app_localizations.dart';
import '../../dashboard/ui/session_format.dart' show riskBands;

/// The page a generic QR scanner opens.
///
/// The QR carries the encrypted record inside a fragment URL. A camera app
/// opens this static page; the practitioner types the phrase printed on the
/// card, and [openPassport] verifies and decrypts the bytes on the device.
/// There is deliberately no `ApiClient` call here: a passport is readable by
/// someone who has never signed in and has no connection.
class PassportUnlockScreen extends StatefulWidget {
  const PassportUnlockScreen({super.key, required this.payload});

  final String payload;

  @override
  State<PassportUnlockScreen> createState() => _PassportUnlockScreenState();
}

class _PassportUnlockScreenState extends State<PassportUnlockScreen> {
  final TextEditingController _phrase = TextEditingController();
  final TextEditingController _manual = TextEditingController();
  late String _payload = widget.payload;
  bool _manualMode = false;
  PassportRecord? _record;
  PassportFailure? _failure;
  String? _lockMessage;

  /// True while the phrase is being checked. Key stretching runs 20 000 PBKDF2
  /// rounds on the UI thread (compute() is synchronous on the web, so an
  /// isolate would not help there); without this the button simply froze.
  bool _busy = false;

  /// Wrong phrases on this card since it was loaded. After three, each further
  /// try waits longer. This slows someone guessing at the screen; it is not a
  /// defence against an attacker who copies the QR and guesses offline — see
  /// docs/threat-model.md for what actually limits that.
  int _wrongAttempts = 0;
  DateTime? _lockedUntil;

  @override
  void dispose() {
    _phrase.dispose();
    _manual.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_busy) return;
    final lockedUntil = _lockedUntil;
    if (lockedUntil != null && DateTime.now().isBefore(lockedUntil)) {
      final wait = lockedUntil.difference(DateTime.now()).inSeconds + 1;
      setState(() => _lockMessage = 'Too many wrong tries. Wait $wait s.');
      return;
    }
    _lockMessage = null;
    final envelope = passportEnvelope(_payload);
    if (envelope == null) {
      setState(() => _failure = PassportFailure.notAPassport);
      return;
    }
    // Paint "Unlocking…" before the expensive, synchronous key derivation.
    setState(() => _busy = true);
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    final result = openPassport(envelope, _phrase.text);
    if (result.failure == PassportFailure.authenticationFailed) {
      _wrongAttempts++;
      if (_wrongAttempts >= 3) {
        // 5 s, 10 s, 15 s … capped at 60 s.
        final seconds = ((_wrongAttempts - 2) * 5).clamp(5, 60).toInt();
        _lockedUntil = DateTime.now().add(Duration(seconds: seconds));
      }
    } else if (result.isOpened) {
      _wrongAttempts = 0;
      _lockedUntil = null;
    }
    setState(() {
      _busy = false;
      _record = result.isOpened ? PassportRecord.fromMap(result.record!) : null;
      _failure = result.failure;
    });
  }

  /// A camera app can misread a dense symbol and hand us a broken URL. Most
  /// scanners let the user copy what they read, so accepting that text here
  /// recovers the visit without a rescan or a server round trip.
  void _usePastedCode() {
    final pasted = _manual.text.trim();
    if (pasted.isEmpty) return;
    setState(() {
      _payload = pasted;
      _manualMode = false;
      _failure = null;
      _record = null;
      _phrase.clear();
    });
  }

  String _message(PassportFailure failure) => switch (failure) {
        PassportFailure.malformed =>
          'We could not read this code. Ask for a fresh card, or copy the full '
              'text from your scanner and paste it below.',
        PassportFailure.authenticationFailed =>
          'Those six letters do not match this card. Look under the QR and '
              'try again.',
        PassportFailure.notAPassport => _payload.contains(reportRouteMarker)
            ? 'This is a report link, not an offline passport. It needs an '
                'internet connection: open the link in a browser and sign in.'
            : 'This is not a patient passport. Scan the QR printed on the '
                'card.',
      };

  @override
  Widget build(BuildContext context) {
    final record = _record;
    return Scaffold(
      backgroundColor: AppPalette.scaffold(context),
      appBar: AppBar(
        title: const Text('Simtack Care · Patient passport'),
        backgroundColor: AppAccent.primaryFill,
        foregroundColor: AppAccent.onPrimary,
      ),
      body: AppPage(
        maxWidth: AppContentWidth.form,
        child: Card(
          color: AppPalette.surface(context),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: record == null ? _entry(context) : _recordView(context, record),
          ),
        ),
      ),
    );
  }

  Widget _entry(BuildContext context) => SingleChildScrollView(
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppAccent.primaryTint(context),
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Text(
              '1. Find the six letters printed under the patient\'s QR.  '
              '2. Type them below.  '
              '3. The record opens here — no internet or account needed.',
              style: TextStyle(color: AppPalette.textPrimary(context)),
            ),
          ),
          const SizedBox(height: 16),
          Icon(Icons.lock_outline, size: 40, color: AppAccent.primary(context)),
          const SizedBox(height: 12),
          Text(
            'Unlock this passport',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: AppPalette.textPrimary(context),
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'This QR carries the patient record inside it. Enter the six '
            'characters printed under the code to read it here — no internet '
            'or account is needed.',
            style: TextStyle(color: AppPalette.textMuted(context)),
          ),
          if (_failure != null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => setState(() => _manualMode = !_manualMode),
              icon: const Icon(Icons.paste),
              label: const Text('Paste the full scanned code instead'),
            ),
          ],
          if (_manualMode) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _manual,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Paste the full text your scanner showed',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.tonal(
              onPressed: _usePastedCode,
              child: const Text('Use this code'),
            ),
            const SizedBox(height: 16),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _phrase,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.characters,
            maxLength: passportPhraseLength,
            inputFormatters: passportPhraseInputFormatters,
            decoration: InputDecoration(
              labelText: 'Unlock phrase',
              border: const OutlineInputBorder(),
              counterText: '',
              errorText: _lockMessage ??
                  (_failure == null ? null : _message(_failure!)),
            ),
            onSubmitted: (_) => _open(),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _open,
            child: Text(_busy ? 'Unlocking…' : 'Show patient record'),
          ),
        ],
      ));

  Widget _recordView(BuildContext context, PassportRecord record) =>
      Stack(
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
                      key: const Key('passport_record_watermark'),
                      style:
                          Theme.of(context).textTheme.displayLarge?.copyWith(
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
          SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      color: AppAccent.success(context),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Patient record — opened offline',
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  color: AppPalette.textPrimary(context),
                                ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Patient ${record.patientCode}',
                  style: TextStyle(color: AppPalette.textPrimary(context)),
                ),
                if (record.patientName != null ||
                    record.patientDateOfBirth != null ||
                    record.patientAge != null ||
                    record.patientGender != null ||
                    record.patientWeight != null ||
                    record.patientHeight != null ||
                    record.patientPhone != null ||
                    record.patientAddress != null ||
                    record.patientNextOfKinName != null ||
                    record.patientNextOfKinPhone != null ||
                    record.patientHospitalName != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Patient details',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: AppPalette.textPrimary(context),
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  if (record.patientName != null)
                    _detail(context, 'Name', record.patientName!),
                  if (record.patientDateOfBirth != null)
                    _detail(context, 'Date of birth', record.patientDateOfBirth!),
                  if (record.patientAge != null)
                    _detail(context, 'Age', '${record.patientAge}'),
                  if (record.patientGender != null)
                    _detail(context, 'Gender', record.patientGender!),
                  if (record.patientWeight != null)
                    _detail(context, 'Weight', '${record.patientWeight} kg'),
                  if (record.patientHeight != null)
                    _detail(context, 'Height', '${record.patientHeight} cm'),
                  if (record.patientPhone != null)
                    _detail(context, 'Phone', record.patientPhone!),
                  if (record.patientAddress != null)
                    _detail(context, 'Address', record.patientAddress!),
                  if (record.patientNextOfKinName != null)
                    _detail(context, 'Next of kin', record.patientNextOfKinName!),
                  if (record.patientNextOfKinPhone != null)
                    _detail(
                      context,
                      'Next of kin phone',
                      record.patientNextOfKinPhone!,
                    ),
                  if (record.patientHospitalName != null)
                    _detail(context, 'Hospital', record.patientHospitalName!),
                ],
                if (record.tier != null)
                  Text(
                    'Triage category: ${record.tier}',
                    style: TextStyle(
                      color: AppAccent.triageTier(context, record.tier!) ??
                          AppPalette.textSecondary(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                if (record.riskScore != null)
                  _riskSummary(context, record.riskScore!),
                if (record.createdAt != null)
                  _detail(context, 'Recorded', record.createdAt!),
                if (record.visitId != null)
                  _detail(context, 'Visit ID', record.visitId!),
                if (record.escalationLevel != null)
                  Text(
                    'Red flag: ${record.escalationLevel}',
                    style: TextStyle(color: AppPalette.textSecondary(context)),
                  ),
                if (record.escalationInstruction != null)
                  Text(
                    'Action: ${record.escalationInstruction}',
                    style: TextStyle(
                      color: AppAccent.danger(context),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                const SizedBox(height: 16),
                for (final point in record.points) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 4),
                    child: Text(
                      '${point.bodyRegion} · ${point.severity}/10'
                      '${point.painType.isEmpty ? '' : ' · ${point.painType}'}',
                      style: TextStyle(
                        color: AppPalette.textPrimary(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (point.tier != null)
                    Text(
                      'Point triage category: ${point.tier}',
                      style: TextStyle(
                        color: AppAccent.triageTier(context, point.tier!) ??
                            AppPalette.textSecondary(context),
                      ),
                    ),
                  if (point.direction != null)
                    _detail(context, 'Direction', point.direction!),
                  if (point.depth != null) _detail(context, 'Depth', point.depth!),
                  if (point.expansionBehavior != null)
                    _detail(context, 'Spread', point.expansionBehavior!),
                  if (point.symptomDescription != null)
                    _detail(context, 'Description', point.symptomDescription!),
                  if (point.triggers.isNotEmpty)
                    _detail(context, 'Worsened by', point.triggers.join(', ')),
                  if (point.relievers.isNotEmpty)
                    _detail(context, 'Relieved by', point.relievers.join(', ')),
                  if (point.dailyLimitations.isNotEmpty)
                    _detail(
                      context,
                      'Daily limitations',
                      point.dailyLimitations.join(', '),
                    ),
                  for (final answer in point.questionAnswers.entries)
                    _detail(context, answer.key, answer.value),
                ],
                const SizedBox(height: 20),
                OutlinedButton(
                  onPressed: () => setState(() {
                    _record = null;
                    _failure = null;
                    _phrase.clear();
                  }),
                  child: const Text('Try another phrase'),
                ),
              ],
            ),
          ),
        ],
      );

  Widget _riskSummary(BuildContext context, double score) {
    final t = AppLocalizations.of(context)!;
    final (highBand, mediumBand) = riskBands;
    final isHigh = score >= highBand;
    final isMedium = score >= mediumBand && !isHigh;
    final label = isHigh
        ? t.statHighRiskLabel
        : isMedium
            ? t.statMediumRiskLabel
            : t.statLowRiskLabel;
    final color = isHigh
        ? AppAccent.danger(context)
        : isMedium
            ? AppAccent.warning(context)
            : AppAccent.success(context);
    final tint = isHigh
        ? AppAccent.dangerTint(context)
        : isMedium
            ? AppAccent.warningTint(context)
            : AppAccent.successTint(context);

    return Container(
      key: const Key('passport_risk_summary'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tint,
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Row(
        children: [
          Icon(
            isHigh
                ? Icons.warning_amber_rounded
                : Icons.health_and_safety_outlined,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              t.aiAssessmentLabel('$label (${(score * 100).toInt()}%)'),
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _detail(BuildContext context, String label, String value) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          '$label: $value',
          style: TextStyle(color: AppPalette.textSecondary(context)),
        ),
      );
}
