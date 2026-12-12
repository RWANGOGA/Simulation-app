/// What goes inside an encrypted passport, in the compact field names the byte
/// budget is measured against.
///
/// Captured patient demographics and submitted symptom details are retained so
/// the offline reader can show the same intake information as the online report.
/// SHAP internals and later practitioner review fields are deliberately omitted.
///
/// The field names are short for the same reason. They are documented here once
/// so the reader of a decrypted record is not guessing what `g` meant.
library;

import '../network/api_client.dart';
import 'passport_cipher.dart';
import 'qr_passport.dart';

/// One pain point as a passport carries it.
class PassportPoint {
  const PassportPoint({
    required this.bodyRegion,
    required this.severity,
    required this.painType,
    this.tier,
    this.direction,
    this.depth,
    this.expansionBehavior,
    this.symptomDescription,
    this.triggers = const [],
    this.relievers = const [],
    this.dailyLimitations = const [],
    this.questionAnswers = const {},
  });

  final String bodyRegion;
  final int severity;
  final String painType;

  /// The SATS category of this point. The visit's own category is derived from
  /// the most urgent point, which is how a station acts on a triage category.
  final String? tier;
  final String? direction;
  final String? depth;
  final String? expansionBehavior;
  final String? symptomDescription;
  final List<String> triggers;
  final List<String> relievers;
  final List<String> dailyLimitations;
  final Map<String, String> questionAnswers;

  Map<String, dynamic> toMap() => {
        'r': bodyRegion,
        's': severity,
        'y': painType,
        if (tier != null) 'g': tier,
        if (_hasText(direction)) 'd': direction,
        if (_hasText(depth)) 'h': depth,
        if (_hasText(expansionBehavior)) 'b': expansionBehavior,
        if (_hasText(symptomDescription)) 'n': symptomDescription,
        if (triggers.isNotEmpty) 'w': triggers,
        if (relievers.isNotEmpty) 'l': relievers,
        if (dailyLimitations.isNotEmpty) 'f': dailyLimitations,
        if (questionAnswers.isNotEmpty) 'q': questionAnswers,
      };

  factory PassportPoint.fromMap(Map<String, dynamic> map) => PassportPoint(
        bodyRegion: (map['r'] as String?) ?? '',
        severity: (map['s'] as num?)?.toInt() ?? 0,
        painType: (map['y'] as String?) ?? '',
        tier: map['g'] as String?,
        direction: map['d'] as String?,
        depth: map['h'] as String?,
        expansionBehavior: map['b'] as String?,
        symptomDescription: map['n'] as String?,
        triggers: _stringList(map['w']),
        relievers: _stringList(map['l']),
        dailyLimitations: _stringList(map['f']),
        questionAnswers: _stringMap(map['q']),
      );
}

/// The clinical essentials of one finished visit.
class PassportRecord {
  const PassportRecord({
    required this.patientCode,
    required this.points,
    this.visitId,
    this.createdAt,
    this.riskScore,
    this.tier,
    this.escalationLevel,
    this.escalationAction,
    this.patientAge,
    this.patientGender,
    this.patientWeight,
    this.patientHeight,
    this.patientName,
    this.patientDateOfBirth,
    this.patientPhone,
    this.patientAddress,
    this.patientNextOfKinName,
    this.patientNextOfKinPhone,
    this.patientHospitalName,
  });

  final String patientCode;
  final List<PassportPoint> points;
  final String? visitId;
  final String? createdAt;

  /// The visit's headline numbers: the highest score, the most urgent category,
  /// and the red-flag verdict that outranks both.
  final double? riskScore;
  final String? tier;
  final String? escalationLevel;
  final String? escalationAction;
  final int? patientAge;
  final String? patientGender;
  final double? patientWeight;
  final double? patientHeight;
  final String? patientName;
  final String? patientDateOfBirth;
  final String? patientPhone;
  final String? patientAddress;
  final String? patientNextOfKinName;
  final String? patientNextOfKinPhone;
  final String? patientHospitalName;

  /// Builds the record from what the patient's device just submitted.
  ///
  /// The worst point wins on every axis rather than the last one submitted: a
  /// visit with one Red and three Greens is a Red patient, and a card that
  /// averaged them would send that patient to the back of the queue.
  factory PassportRecord.fromResults({
    required String patientCode,
    required List<TriageResult> results,
  }) {
    if (results.isEmpty) {
      return PassportRecord(patientCode: patientCode, points: const []);
    }

    final first = results.first;
    final worstScore =
        results.map((r) => r.riskScore ?? 0.0).reduce((a, b) => a >= b ? a : b);
    final worstTier = _worstTier(results);

    // The red-flag instruction the same way the category is chosen: the most
    // dangerous finding of the visit speaks for it, and nothing above routine is
    // ever dropped because another point was calmer.
    TriageEscalation? flag;
    for (final result in results) {
      final escalation = result.escalation;
      if (escalation == null) continue;
      if (escalation.isEmergency) {
        flag = escalation;
        break;
      }
      if (escalation.isUrgent && flag == null) flag = escalation;
    }

    return PassportRecord(
      patientCode: patientCode,
      visitId: first.visitId,
      createdAt: first.createdAt.toUtc().toIso8601String(),
      // Two decimals is what every screen shows. Unrounded, a score such as
      // 0.7166666666666667 cost 18 bytes of the QR budget for digits no one
      // ever reads.
      riskScore: (worstScore * 100).round() / 100,
      tier: worstTier,
      escalationLevel: flag?.level,
      escalationAction: flag?.action,
      patientAge: first.patientAge,
      patientGender: first.patientGender,
      patientWeight: first.patientWeight,
      patientHeight: first.patientHeight,
      patientName: first.patientName,
      patientDateOfBirth: first.patientDateOfBirth,
      patientPhone: first.patientPhone,
      patientAddress: first.patientAddress,
      patientNextOfKinName: first.patientNextOfKinName,
      patientNextOfKinPhone: first.patientNextOfKinPhone,
      patientHospitalName: first.patientHospitalName,
      points: [
        for (final r in results)
          PassportPoint(
            bodyRegion: r.bodyRegion,
            severity: r.severity,
            painType: r.painType,
            tier: r.tier?.tier,
            direction: r.direction,
            depth: r.depth,
            expansionBehavior: r.expansionBehavior,
            symptomDescription: r.symptomDescription,
            triggers: r.triggers,
            relievers: r.relievers,
            dailyLimitations: r.dailyLimitations,
            questionAnswers: r.questionAnswers ?? const {},
          ),
      ],
    );
  }

  static String? _worstTier(List<TriageResult> results) {
    String? worst;
    for (final result in results) {
      final tier = result.tier?.tier;
      if (tier == null) continue;
      final rank = TriageTier.order.indexOf(tier);
      if (rank < 0) continue;
      if (worst == null || rank < TriageTier.order.indexOf(worst)) worst = tier;
    }
    return worst;
  }

  Map<String, dynamic> toMap() => {
        'c': patientCode,
        if (visitId != null) 'i': visitId,
        if (createdAt != null) 't': createdAt,
        if (riskScore != null) 'k': riskScore,
        if (tier != null) 'g': tier,
        if (escalationLevel != null) 'e': escalationLevel,
        if (escalationAction != null) 'a': escalationAction,
        if (_hasDemographics)
          'd': {
            if (patientAge != null) 'a': patientAge,
            if (_hasText(patientGender)) 'g': patientGender,
            if (patientWeight != null) 'w': patientWeight,
            if (patientHeight != null) 'h': patientHeight,
            if (_hasText(patientName)) 'n': patientName,
            if (_hasText(patientDateOfBirth)) 'b': patientDateOfBirth,
            if (_hasText(patientPhone)) 'p': patientPhone,
            if (_hasText(patientAddress)) 'x': patientAddress,
            if (_hasText(patientNextOfKinName)) 'k': patientNextOfKinName,
            if (_hasText(patientNextOfKinPhone)) 'j': patientNextOfKinPhone,
            if (_hasText(patientHospitalName)) 'o': patientHospitalName,
          },
        'p': [for (final point in points) point.toMap()],
      };

  bool get _hasDemographics =>
      patientAge != null ||
      _hasText(patientGender) ||
      patientWeight != null ||
      patientHeight != null ||
      _hasText(patientName) ||
      _hasText(patientDateOfBirth) ||
      _hasText(patientPhone) ||
      _hasText(patientAddress) ||
      _hasText(patientNextOfKinName) ||
      _hasText(patientNextOfKinPhone) ||
      _hasText(patientHospitalName);

  /// Tolerant by design: the passport is read by a device that may be a version
  /// behind the one that printed it, and a station with a printed card cannot
  /// update the app before it acts on what is written on it.
  factory PassportRecord.fromMap(Map<String, dynamic> map) {
    final raw = map['p'];
    final demographics = map['d'] is Map
        ? Map<String, dynamic>.from(map['d'] as Map)
        : const <String, dynamic>{};
    return PassportRecord(
      patientCode: (map['c'] as String?) ?? '',
      visitId: map['i'] as String?,
      createdAt: map['t'] as String?,
      riskScore: (map['k'] as num?)?.toDouble(),
      tier: TriageTier.order.contains(map['g']) ? map['g'] as String : null,
      escalationLevel: map['e'] as String?,
      escalationAction: map['a'] as String?,
      patientAge: (demographics['a'] as num?)?.toInt(),
      patientGender: demographics['g'] as String?,
      patientWeight: (demographics['w'] as num?)?.toDouble(),
      patientHeight: (demographics['h'] as num?)?.toDouble(),
      patientName: demographics['n'] as String?,
      patientDateOfBirth: demographics['b'] as String?,
      patientPhone: demographics['p'] as String?,
      patientAddress: demographics['x'] as String?,
      patientNextOfKinName: demographics['k'] as String?,
      patientNextOfKinPhone: demographics['j'] as String?,
      patientHospitalName: demographics['o'] as String?,
      points: [
        if (raw is List)
          for (final point in raw)
            if (point is Map<String, dynamic>) PassportPoint.fromMap(point),
      ],
    );
  }

  /// The raw `ABP1:` envelope for this record — the bytes that go *inside* a
  /// QR payload. Wrapping them in the scannable web link is the job of
  /// [passportPayloadFor], so tests of the cipher can work on the envelope
  /// alone and the success screen decides the printed shape once.
  /// The red-flag instruction as a sentence a station can act on, or null.
  ///
  /// The action was always sealed into the card but neither reader showed it,
  /// so the one line a clinic most needs from an emergency card was dropped on
  /// the floor. Server codes are spelled out; any other text (older servers,
  /// the offline risk engine) is shown as written rather than hidden.
  String? get escalationInstruction {
    final action = escalationAction?.trim();
    if (action == null || action.isEmpty) return null;
    return switch (action) {
      'seek_emergency_care' => 'Seek emergency care now',
      'seek_urgent_care' => 'Seek urgent care today',
      'routine_review' => 'Routine review',
      _ => action,
    };
  }

  String seal(String phrase) => sealPassport(toMap(), phrase);
}

bool _hasText(String? value) => value?.trim().isNotEmpty ?? false;

List<String> _stringList(dynamic value) => value is List
    ? value.whereType<String>().toList(growable: false)
    : const [];

Map<String, String> _stringMap(dynamic value) => value is Map
    ? {
        for (final entry in value.entries)
          if (entry.key is String && entry.value is String)
            entry.key as String: entry.value as String,
      }
    : const {};
