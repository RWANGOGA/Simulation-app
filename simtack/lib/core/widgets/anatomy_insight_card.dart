import 'package:flutter/material.dart';
import 'package:simtack/core/theme/app_tokens.dart';
import 'package:simtack/core/theme/app_accent.dart';
import 'package:simtack/core/theme/app_palette.dart';

import '../clinical/organ_lookup.dart';
import '../network/api_client.dart';

/// Renders one region's anatomy insight returned by /anatomy/ask.
///
/// Suggested questions are interactive: tapping a question opens a small
/// bottom sheet with quick-select chips (Yes / No / Sometimes / Not sure)
/// and a free-text field. Answers are stored locally and emitted through
/// [onAnswersChanged] so the parent can persist them with the triage payload.
class AnatomyInsightCard extends StatefulWidget {
  final String region;
  final Future<AnatomyInsight>? future;
  final Map<String, String>? initialAnswers;
  final ValueChanged<Map<String, String>>? onAnswersChanged;
  final String? selectedCondition;
  final ValueChanged<String>? onConditionSelected;

  const AnatomyInsightCard({
    super.key,
    required this.region,
    required this.future,
    this.initialAnswers,
    this.onAnswersChanged,
    this.selectedCondition,
    this.onConditionSelected,
  });

  @override
  State<AnatomyInsightCard> createState() => _AnatomyInsightCardState();
}

class _AnatomyInsightCardState extends State<AnatomyInsightCard> {
  late Map<String, String> _answers;
  String? _selectedCondition;

  @override
  void initState() {
    super.initState();
    _answers = Map.from(widget.initialAnswers ?? {});
    _selectedCondition = widget.selectedCondition;
  }

  void _emitAnswers() {
    widget.onAnswersChanged?.call(Map.unmodifiable(_answers));
  }

  Future<void> _answerQuestion(String question) async {
    final controller = TextEditingController();
    final selected = ValueNotifier<String?>(_answers[question]);

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
              ),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        question,
                        style: TextStyle(
                          fontSize: AppFont.lead,
                          fontWeight: FontWeight.w600,
                          color: AppPalette.textPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ['Yes', 'No', 'Sometimes', 'Not sure']
                            .map((option) {
                          final isSelected = selected.value == option;
                          return ChoiceChip(
                            label: Text(option,
                                style: const TextStyle(fontSize: AppFont.md)),
                            selected: isSelected,
                            selectedColor: AppAccent.info(context),
                            backgroundColor: AppPalette.subtleFill(context),
                            onSelected: (picked) {
                              setSheetState(() {
                                selected.value = picked ? option : null;
                                if (picked) controller.clear();
                              });
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: controller,
                        decoration: InputDecoration(
                          hintText: 'Or type your own answer...',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            borderSide:
                                BorderSide(color: AppPalette.border(context)),
                          ),
                          contentPadding: const EdgeInsets.all(12),
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () {
                            final text = controller.text.trim();
                            final answer = selected.value ??
                                (text.isNotEmpty ? text : null);
                            if (answer != null) {
                              setState(() => _answers[question] = answer);
                              _emitAnswers();
                            }
                            Navigator.of(sheetContext).pop();
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppAccent.info(context),
                            foregroundColor: Colors.white,
                          ),
                          child: Text(
                            _answers[question] != null
                                ? 'Update answer'
                                : 'Save answer',
                          ),
                        ),
                      ),
                      if (_answers[question] != null)
                        TextButton(
                          onPressed: () {
                            setState(() => _answers.remove(question));
                            _emitAnswers();
                            Navigator.of(sheetContext).pop();
                          },
                          child: Text('Clear answer',
                              style:
                                  TextStyle(color: AppAccent.danger(context))),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _selectOrEditCondition(AnatomyCondition condition) async {
    final controller = TextEditingController(text: condition.name);
    final isAlreadySelected = _selectedCondition == condition.name;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (sheetContext) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
          ),
          child: Container(
            padding: const EdgeInsets.all(20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.medical_services_outlined,
                          color: AppAccent.info(context)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Selected Pain Condition',
                          style: TextStyle(
                            fontSize: AppFont.lg,
                            fontWeight: FontWeight.bold,
                            color: AppPalette.textPrimary(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Reference for ${widget.region}:',
                    style: TextStyle(
                        fontSize: AppFont.sm, color: AppPalette.textMuted(context)),
                  ),
                  const SizedBox(height: 6),
                  Container(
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
                          condition.name,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: AppFont.base,
                            color: AppPalette.textPrimary(context),
                          ),
                        ),
                        if (condition.rationale.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              condition.rationale,
                              style: TextStyle(
                                  fontSize: AppFont.sm,
                                  color: AppPalette.textSecondary(context)),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Customize description for your visit:',
                    style: TextStyle(
                        fontSize: AppFont.md,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.textSecondary(context)),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: controller,
                    maxLines: 2,
                    decoration: InputDecoration(
                      hintText: 'e.g. Sharp pain when bending or lifting...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        borderSide:
                            BorderSide(color: AppPalette.border(context)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        borderSide: BorderSide(
                            color: AppAccent.info(context), width: 2),
                      ),
                      contentPadding: const EdgeInsets.all(12),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: () {
                        final text = controller.text.trim();
                        final val = text.isNotEmpty ? text : condition.name;
                        setState(() => _selectedCondition = val);
                        widget.onConditionSelected?.call(val);
                        Navigator.of(sheetContext).pop();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppAccent.info(context),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md)),
                      ),
                      child: Text(
                        isAlreadySelected
                            ? 'Update Description'
                            : 'Select for Visit',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: AppFont.lead),
                      ),
                    ),
                  ),
                  if (isAlreadySelected)
                    Center(
                      child: TextButton(
                        onPressed: () {
                          setState(() => _selectedCondition = null);
                          widget.onConditionSelected?.call('');
                          Navigator.of(sheetContext).pop();
                        },
                        child: Text(
                          'Remove selection',
                          style: TextStyle(
                              color: AppAccent.danger(context),
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppPalette.border(context)),
      ),
      child: Material(
        color: AppPalette.inputFill(context),
        borderRadius: BorderRadius.circular(AppRadius.md),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            initiallyExpanded: false,
            leading: Icon(Icons.medical_information_outlined,
                color: AppPalette.textPrimary(context)),
            title: Text(
              'Clinical Insight: ${widget.region}',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: AppFont.base,
                color: AppPalette.textPrimary(context),
              ),
            ),
            subtitle: FutureBuilder<AnatomyInsight>(
              future: widget.future,
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppPalette.textSecondary(context)),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          OrganLookup.useRag
                              ? 'Retrieving clinical context...'
                              : 'Loading body part information...',
                          style: TextStyle(
                              fontSize: AppFont.sm,
                              color: AppPalette.textMuted(context)),
                        ),
                      ],
                    ),
                  );
                }
                if (snap.hasError) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Clinical context unavailable',
                      style: TextStyle(
                          fontSize: AppFont.sm,
                          color: AppPalette.textDisabled(context)),
                    ),
                  );
                }
                final insight = snap.data;
                if (insight == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: _SourceBadge(insight: insight),
                );
              },
            ),
            children: [
              FutureBuilder<AnatomyInsight>(
                future: widget.future,
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const _ShimmerLines(lines: 4);
                  }
                  if (snap.hasError || snap.data == null) {
                    return const SizedBox.shrink();
                  }
                  return _InsightBody(
                    insight: snap.data!,
                    answers: _answers,
                    onQuestionTap: _answerQuestion,
                    selectedCondition: _selectedCondition,
                    onConditionTap: _selectOrEditCondition,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceBadge extends StatelessWidget {
  final AnatomyInsight insight;
  const _SourceBadge({required this.insight});

  @override
  Widget build(BuildContext context) {
    // An abstention is not a degraded answer - it is the system declining to
    // invent context. Say so plainly rather than labelling it a clinical
    // reference the clinician might then trust.
    final (label, textColor, bgColor) = !insight.answered
        ? (
            'Not covered',
            AppAccent.danger(context),
            AppAccent.dangerTint(context)
          )
        // Retrieval sources on an organ answer mean it filled gaps
        // (AnatomyInsight.combine); without a report it is the whole answer,
        // so it is labelled as the clinical reference it is.
        : insight.organ != null &&
                (insight.organ!.hasReport || insight.sources.isEmpty)
            ? insight.organ!.hasReport
                ? (
                    insight.sources.isEmpty
                        ? 'Organ reference'
                        : 'Organ + clinical reference',
                    AppAccent.info(context),
                    AppAccent.infoTint(context)
                  )
                : (
                    'Coming soon',
                    AppPalette.textSecondary(context),
                    AppPalette.subtleFill(context)
                  )
            : insight.cached
                ? (
                    'Cached reference',
                    AppAccent.info(context),
                    AppAccent.infoTint(context)
                  )
                : (
                    'Clinical reference',
                    AppPalette.textSecondary(context),
                    AppPalette.subtleFill(context)
                  );
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(AppRadius.xs),
            border: Border.all(color: textColor.withOpacity(0.3)),
          ),
          child: Text(
            label,
            style: TextStyle(
                fontSize: AppFont.micro, fontWeight: FontWeight.bold, color: textColor),
          ),
        ),
        if (insight.sources.isNotEmpty) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Sources: ${insight.sources.map((s) => s.region).take(2).join(", ")}'
              '${insight.sources.length > 2 ? "..." : ""}',
              style:
                  TextStyle(fontSize: AppFont.xs, color: AppPalette.textMuted(context)),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    );
  }
}

class _InsightBody extends StatelessWidget {
  final AnatomyInsight insight;
  final Map<String, String> answers;
  final ValueChanged<String> onQuestionTap;
  final String? selectedCondition;
  final ValueChanged<AnatomyCondition> onConditionTap;

  const _InsightBody({
    required this.insight,
    required this.answers,
    required this.onQuestionTap,
    required this.selectedCondition,
    required this.onConditionTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (insight.organ != null) _OrganSection(organ: insight.organ!),
        // Below an organ report, a retrieval summary is the region's overview
        // (AnatomyInsight.combine) and is headed as such.
        if (insight.organ != null &&
            insight.sources.isNotEmpty &&
            insight.summary.isNotEmpty) ...[
          const _SectionLabel('Region Overview'),
          const SizedBox(height: 6),
        ],
        if (insight.summary.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              insight.summary,
              style: TextStyle(
                  fontSize: AppFont.md,
                  color: AppPalette.textPrimary(context),
                  height: 1.45),
            ),
          ),
        if (insight.structures.isNotEmpty) ...[
          const _SectionLabel('Anatomical Structures'),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: insight.structures
                .take(6)
                .map((s) => Chip(
                      label: Text(s,
                          style: TextStyle(
                              fontSize: AppFont.xs,
                              color: AppPalette.textPrimary(context),
                              fontWeight: FontWeight.w500)),
                      backgroundColor: Colors.white,
                      side: BorderSide(color: AppPalette.border(context)),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ))
                .toList(),
          ),
          const SizedBox(height: 12),
        ],
        if (insight.likelyConditions.isNotEmpty) ...[
          const _SectionLabel('Suggested Conditions (Tap to Select or Edit)'),
          const SizedBox(height: 6),
          ...insight.likelyConditions.map(
            (c) {
              final isSelected = selectedCondition == c.name;
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: InkWell(
                  onTap: () => onConditionTap(c),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppAccent.infoTint(context)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      border: Border.all(
                        color: isSelected
                            ? AppAccent.info(context)
                            : AppPalette.border(context),
                        width: isSelected ? 1.5 : 1.0,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2, right: 8),
                          child: Icon(
                            isSelected
                                ? Icons.check_circle
                                : Icons.add_circle_outline,
                            size: 16,
                            color: isSelected
                                ? AppAccent.info(context)
                                : AppPalette.textMuted(context),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.name,
                                style: TextStyle(
                                  fontSize: AppFont.sm,
                                  fontWeight: FontWeight.w700,
                                  color: isSelected
                                      ? AppAccent.info(context)
                                      : AppPalette.textPrimary(context),
                                ),
                              ),
                              if (c.rationale.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    c.rationale,
                                    style: TextStyle(
                                        fontSize: AppFont.xs,
                                        color:
                                            AppPalette.textSecondary(context),
                                        height: 1.3),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Icon(Icons.edit_note,
                            size: 18, color: AppAccent.info(context)),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
        ],
        if (insight.redFlags.isNotEmpty) ...[
          _SectionLabel('Clinical Red Flags', color: AppAccent.danger(context)),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppAccent.dangerTint(context),
              borderRadius: BorderRadius.circular(AppRadius.sm),
              border: Border.all(color: AppAccent.danger(context)),
            ),
            child: Text(
              insight.redFlags.join(' • '),
              style: TextStyle(
                  fontSize: AppFont.sm,
                  color: AppAccent.danger(context),
                  fontWeight: FontWeight.w500,
                  height: 1.4),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (insight.suggestedQuestions.isNotEmpty) ...[
          const _SectionLabel('Patient Assessment Questions'),
          const SizedBox(height: 6),
          ...insight.suggestedQuestions.take(5).map(
            (q) {
              final answer = answers[q];
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: InkWell(
                  onTap: () => onQuestionTap(q),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: answer != null
                          ? AppAccent.infoTint(context)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      border: Border.all(
                        color: answer != null
                            ? AppAccent.info(context)
                            : AppPalette.border(context),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          answer != null
                              ? Icons.check_circle
                              : Icons.help_outline,
                          size: 16,
                          color: answer != null
                              ? AppAccent.info(context)
                              : AppPalette.textMuted(context),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                q,
                                style: TextStyle(
                                  fontSize: AppFont.sm,
                                  color: answer != null
                                      ? AppPalette.textPrimary(context)
                                      : AppPalette.textSecondary(context),
                                  fontWeight: answer != null
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                ),
                              ),
                              if (answer != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    'Recorded answer: $answer',
                                    style: TextStyle(
                                        fontSize: AppFont.xs,
                                        color: AppAccent.info(context),
                                        fontWeight: FontWeight.w600),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          size: 16,
                          color: AppPalette.textDisabled(context),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
        ],
        // A contradiction between the tap and the narrative, stated rather than
        // quietly resolved: everything below this line is about the other side of
        // the body than the one that was selected. Amber, not the grey of the
        // standing disclaimer, because it is specific to this patient's answer.
        if (insight.lateralityNote != null)
          Container(
            padding: const EdgeInsets.all(10),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: AppAccent.warningTint(context),
              borderRadius: BorderRadius.circular(AppRadius.chip),
              border: Border.all(color: AppAccent.warning(context)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1, right: 8),
                  child: Icon(Icons.swap_horiz,
                      size: 14, color: AppAccent.warning(context)),
                ),
                Expanded(
                  child: Text(
                    insight.lateralityNote!,
                    style: TextStyle(
                        fontSize: AppFont.xs,
                        color: AppAccent.warning(context),
                        fontWeight: FontWeight.w600,
                        height: 1.35),
                  ),
                ),
              ],
            ),
          ),
        if (insight.disclaimer.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppPalette.subtleFill(context),
              borderRadius: BorderRadius.circular(AppRadius.chip),
              border: Border.all(color: AppPalette.border(context)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1, right: 8),
                  child: Icon(Icons.info_outline,
                      size: 14, color: AppPalette.textSecondary(context)),
                ),
                Expanded(
                  child: Text(
                    insight.disclaimer,
                    style: TextStyle(
                        fontSize: AppFont.xs,
                        color: AppPalette.textSecondary(context),
                        fontStyle: FontStyle.italic,
                        height: 1.35),
                  ),
                ),
              ],
            ),
          ),
        if (insight.citations.isNotEmpty) ...[
          const SizedBox(height: 12),
          _SectionLabel('Clinical Sources & Citations',
              color: AppPalette.textSecondary(context)),
          const SizedBox(height: 6),
          ...insight.citations.map(
            (c) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppRadius.chip),
                  border: Border.all(color: AppPalette.border(context)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.text,
                      style: TextStyle(
                          fontSize: AppFont.xs,
                          color: AppPalette.textSecondary(context),
                          height: 1.4),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '— Reference: ${c.region} (${c.system})',
                      style: TextStyle(
                          fontSize: AppFont.micro,
                          color: AppPalette.textMuted(context),
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The organ report a tap resolved to: what the part is and does, its
/// sub-parts, and the disorders the textbooks name for it, each with the
/// sentence it came from. Empty fields are left out.
class _OrganSection extends StatelessWidget {
  final OrganInfo organ;
  const _OrganSection({required this.organ});

  @override
  Widget build(BuildContext context) {
    final body = TextStyle(
        fontSize: AppFont.md, color: AppPalette.textPrimary(context), height: 1.45);
    final muted = TextStyle(
        fontSize: AppFont.sm, color: AppPalette.textSecondary(context), height: 1.4);
    final system = organ.system.replaceAll('_', ' ');
    return Column(
      key: const ValueKey('organ-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          OrganInfo.humanize(organ.part),
          style: TextStyle(
            fontSize: AppFont.lead,
            fontWeight: FontWeight.w700,
            color: AppPalette.textPrimary(context),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          [
            if (organ.about != null) 'About: ${OrganInfo.humanize(organ.about!)}',
            if (system.isNotEmpty) '$system system',
          ].join(' · '),
          style: muted,
        ),
        const SizedBox(height: 10),
        if (organ.description.isNotEmpty) ...[
          Text(organ.description, style: body),
          const SizedBox(height: 12),
        ],
        if (organ.functions.isNotEmpty) ...[
          const _SectionLabel('Functions'),
          const SizedBox(height: 6),
          ...organ.functions.map((f) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('• $f', style: body),
              )),
          const SizedBox(height: 8),
        ],
        if (organ.subparts.isNotEmpty) ...[
          const _SectionLabel('Parts'),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: organ.subparts
                .map((s) => Chip(
                      label: Text(s,
                          style: TextStyle(
                              fontSize: AppFont.xs,
                              color: AppPalette.textPrimary(context),
                              fontWeight: FontWeight.w500)),
                      backgroundColor: Colors.white,
                      side: BorderSide(color: AppPalette.border(context)),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ))
                .toList(),
          ),
          const SizedBox(height: 12),
        ],
        if (organ.disorders.isNotEmpty) ...[
          const _SectionLabel('Related Disorders'),
          const SizedBox(height: 6),
          ...organ.disorders.map((d) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      OrganInfo.humanize(d.name),
                      style: TextStyle(
                        fontSize: AppFont.sm,
                        fontWeight: FontWeight.w700,
                        color: AppPalette.textPrimary(context),
                      ),
                    ),
                    if (d.evidence.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(d.evidence, style: muted),
                      ),
                  ],
                ),
              )),
          const SizedBox(height: 4),
        ],
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  final Color? color;
  const _SectionLabel(this.text, {this.color});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
          fontSize: AppFont.xs,
          fontWeight: FontWeight.bold,
          color: color ?? AppAccent.info(context),
          letterSpacing: 0.5),
    );
  }
}

class _ShimmerLines extends StatelessWidget {
  final int lines;
  const _ShimmerLines({required this.lines});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: List.generate(
        lines,
        (i) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Container(
            height: 10,
            width: i == lines - 1 ? 180 : double.infinity,
            decoration: BoxDecoration(
              color: AppAccent.info(context).withOpacity(0.10),
              borderRadius: BorderRadius.circular(AppRadius.xs),
            ),
          ),
        ),
      ),
    );
  }
}
