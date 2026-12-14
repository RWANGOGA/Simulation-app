import 'package:flutter/material.dart';
import 'package:simtack/core/theme/app_tokens.dart';
import 'package:simtack/core/theme/app_accent.dart';
import 'package:simtack/core/theme/app_palette.dart';
import 'package:simtack/core/theme/app_page.dart';
import 'package:flutter/services.dart';
import '../../../core/theme/app_page_route.dart';
import '../../review/ui/review_screen.dart';
import 'pain_point.dart';

class PainProfileFunctionalImpactScreen extends StatefulWidget {
  final List<PainPoint> painPoints;
  final int patientId;
  final String? patientCode;

  const PainProfileFunctionalImpactScreen({
    super.key,
    required this.painPoints,
    required this.patientId,
    this.patientCode,
  });

  @override
  State<PainProfileFunctionalImpactScreen> createState() {
    return _PainProfileFunctionalImpactScreenState();
  }
}

class _PainProfileFunctionalImpactScreenState
    extends State<PainProfileFunctionalImpactScreen> {
  // Currently active pain point index if there are multiple, or global selection applied to points
  int _currentPointIndex = 0;

  // Static constant definitions
  final List<Map<String, dynamic>> _expansionOptions = [
    {
      'id': 'Stays Small',
      'title': 'STAYS SMALL',
      'subtitle': '(Pinpoint Spot)',
      'icon': Icons.radio_button_unchecked,
    },
    {
      'id': 'Spreading',
      'title': 'SPREADING',
      'subtitle': '(Grows Wider)',
      'icon': Icons.radio_button_on,
    },
    {
      'id': 'Multiplying',
      'title': 'MULTIPLYING',
      'subtitle': '(New Red Spots)',
      'icon': Icons.copy_all,
    },
  ];

  final List<Map<String, dynamic>> _triggerOptions = [
    {
      'id': 'Walking / Moving',
      'label': 'Walking / Moving',
      'icon': Icons.directions_walk
    },
    {'id': 'Deep Coughing', 'label': 'Deep Coughing', 'icon': Icons.healing},
    {'id': 'Sitting Down', 'label': 'Sitting Down', 'icon': Icons.chair},
    {
      'id': 'Pressing the Spot',
      'label': 'Pressing the Spot',
      'icon': Icons.touch_app
    },
  ];

  final List<Map<String, dynamic>> _relieverOptions = [
    {'id': 'Resting Flat', 'label': 'Resting Flat', 'icon': Icons.bedtime},
    {
      'id': 'Ice / Cold Compact',
      'label': 'Ice / Cold Compact',
      'icon': Icons.ac_unit
    },
    {'id': 'Heating Pad', 'label': 'Heating Pad', 'icon': Icons.whatshot},
    {
      'id': 'Taking Medication',
      'label': 'Taking Medication',
      'icon': Icons.medication
    },
  ];

  final List<Map<String, dynamic>> _limitationOptions = [
    {'id': 'Cannot Sleep', 'label': 'CANNOT SLEEP', 'icon': Icons.bedtime_off},
    {
      'id': 'Cannot Walk',
      'label': 'CANNOT WALK',
      'icon': Icons.directions_walk
    },
    {'id': 'Cannot Shower', 'label': 'CANNOT SHOWER', 'icon': Icons.shower},
    {'id': 'Cannot Eat', 'label': 'CANNOT EAT', 'icon': Icons.restaurant},
    {'id': 'Cannot Dress', 'label': 'CANNOT DRESS', 'icon': Icons.checkroom},
    {
      'id': 'Cannot Concentrate',
      'label': 'CANNOT CONCENTRATE',
      'icon': Icons.psychology
    },
  ];

  PainPoint get _currentPoint => widget.painPoints.isNotEmpty
      ? widget.painPoints[_currentPointIndex]
      : PainPoint(region: 'General', x: 0.5, y: 0.5);

  void _toggleTrigger(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_currentPoint.triggers.contains(id)) {
        _currentPoint.triggers.remove(id);
      } else {
        _currentPoint.triggers.add(id);
      }
    });
  }

  void _toggleReliever(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_currentPoint.relievers.contains(id)) {
        _currentPoint.relievers.remove(id);
      } else {
        _currentPoint.relievers.add(id);
      }
    });
  }

  void _toggleLimitation(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_currentPoint.dailyLimitations.contains(id)) {
        _currentPoint.dailyLimitations.remove(id);
      } else {
        _currentPoint.dailyLimitations.add(id);
      }
    });
  }

  void _proceedToReview() {
    HapticFeedback.mediumImpact();
    Navigator.of(context).push(
      AppPageRoute(
        builder: (_) => ReviewScreen(
          painPoints: widget.painPoints,
          patientId: widget.patientId,
          patientCode: widget.patientCode,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppPalette.scaffold(context),
      appBar: AppBar(
        backgroundColor: AppPalette.surface(context),
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: AppAccent.primary(context)),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          '4 & 5. PAIN PROFILE & FUNCTIONAL IMPACT',
          style: TextStyle(
            color: AppPalette.textPrimary(context),
            fontWeight: FontWeight.bold,
            fontSize: AppFont.lead,
          ),
        ),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child:
                Icon(Icons.shield_outlined, color: AppAccent.primary(context)),
          ),
        ],
      ),
      body: Column(
        children: [
          // Step Progress Bar
          Container(
            width: double.infinity,
            color: AppPalette.surface(context),
            child: AppPage(
              verticalPadding: AppSpacing.md,
              child: Row(
                children: [
                  Text(
                    'Step Progress: ',
                    style: TextStyle(
                      fontSize: AppFont.sm,
                      fontWeight: FontWeight.w600,
                      color: AppPalette.textMuted(context),
                    ),
                  ),
                  Expanded(
                    child: Row(
                      children: List.generate(6, (index) {
                        final isCompletedOrCurrent = index <= 4;
                        return Expanded(
                          child: Container(
                            height: 8,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: isCompletedOrCurrent
                                  ? AppAccent.primary(context)
                                  : AppPalette.border(context),
                              borderRadius: BorderRadius.circular(AppRadius.xs),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),

          // Location Selector Tab Bar if multiple pain points marked
          if (widget.painPoints.length > 1)
            Container(
              height: 48,
              color: AppPalette.surface(context),
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                itemCount: widget.painPoints.length,
                itemBuilder: (context, i) {
                  final isSelected = i == _currentPointIndex;
                  return GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _currentPointIndex = i);
                    },
                    child: Container(
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        // Selected chip is a fill carrying white text, so it is
                        // primaryFill — primary is the light lavender that
                        // carries text, and white on it is about 1.9:1.
                        color: isSelected
                            ? AppAccent.primaryFill
                            : AppPalette.subtleFill(context),
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                      ),
                      child: Text(
                        'Spot ${i + 1}: ${widget.painPoints[i].region}',
                        style: TextStyle(
                          color: isSelected
                              ? AppAccent.onPrimary
                              : AppPalette.textPrimary(context),
                          fontWeight: FontWeight.bold,
                          fontSize: AppFont.sm,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

          Expanded(
            child: SingleChildScrollView(
              child: AppPage(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // SECTION A: PAIN EXPANSION BEHAVIOR
                    _buildSectionHeader(
                      'SECTION A: PAIN EXPANSION BEHAVIOR',
                      'Does your pain stay in one tiny spot, or is it growing larger?',
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: _expansionOptions.map((opt) {
                        final isSelected =
                            _currentPoint.expansionBehavior == opt['id'];
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() => _currentPoint.expansionBehavior =
                                    opt['id']!);
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                constraints: const BoxConstraints(
                                    minHeight: 110, minWidth: 85),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? AppAccent.primaryTint(context)
                                      : AppPalette.surface(context),
                                  border: Border.all(
                                    color: isSelected
                                        ? AppAccent.primary(context)
                                        : AppPalette.border(context),
                                    width: isSelected ? 2 : 1,
                                  ),
                                  borderRadius: BorderRadius.circular(AppRadius.card),
                                  boxShadow: isSelected
                                      ? [
                                          BoxShadow(
                                            color: AppAccent.primary(context)
                                                .withOpacity(0.15),
                                            blurRadius: 8,
                                            offset: const Offset(0, 3),
                                          ),
                                        ]
                                      : [],
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      opt['icon'] as IconData,
                                      size: 24,
                                      color: isSelected
                                          ? AppAccent.primary(context)
                                          : AppPalette.textSecondary(context),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      opt['title']!,
                                      style: TextStyle(
                                        fontSize: AppFont.sm,
                                        fontWeight: FontWeight.bold,
                                        color: isSelected
                                            ? AppAccent.primary(context)
                                            : AppPalette.textPrimary(context),
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      opt['subtitle']!,
                                      style: TextStyle(
                                        fontSize: AppFont.micro,
                                        color: isSelected
                                            ? AppAccent.primary(context)
                                                .withOpacity(0.8)
                                            : AppPalette.textMuted(context),
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 24),

                    // SECTION B: ACTIONS & TRIGGERS
                    _buildSectionHeader(
                      'SECTION B: ACTIONS & TRIGGERS',
                      'What changes your pain? Tap to select.',
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Column 1: MAKES IT WORSE (Triggers)
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  children: [
                                    Icon(Icons.thumb_down,
                                        size: 14,
                                        color: AppAccent.danger(context)),
                                    const SizedBox(width: 4),
                                    Text(
                                      'MAKES IT WORSE (Triggers)',
                                      style: TextStyle(
                                        fontSize: AppFont.sm,
                                        fontWeight: FontWeight.bold,
                                        color: AppAccent.danger(context),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              ..._triggerOptions.map((trig) {
                                final isSelected =
                                    _currentPoint.triggers.contains(trig['id']);
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: GestureDetector(
                                    onTap: () => _toggleTrigger(trig['id']!),
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 150),
                                      constraints: const BoxConstraints(
                                          minHeight: 52, minWidth: 85),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 12),
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? AppAccent.dangerTint(context)
                                            : AppPalette.surface(context),
                                        border: Border.all(
                                          color: isSelected
                                              ? AppAccent.danger(context)
                                              : AppPalette.border(context),
                                          width: isSelected ? 2 : 1,
                                        ),
                                        borderRadius:
                                            BorderRadius.circular(AppRadius.md),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(trig['icon'] as IconData,
                                              size: 18,
                                              color: isSelected
                                                  ? AppAccent.danger(context)
                                                  : AppPalette.textMuted(
                                                      context)),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              trig['label']!,
                                              style: TextStyle(
                                                fontSize: AppFont.sm,
                                                fontWeight: isSelected
                                                    ? FontWeight.bold
                                                    : FontWeight.w600,
                                                color: isSelected
                                                    ? AppAccent.danger(context)
                                                    : AppPalette.textPrimary(
                                                        context),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),

                        // Column 2: MAKES IT BETTER (Relievers)
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  children: [
                                    Icon(Icons.thumb_up,
                                        size: 14,
                                        color: AppAccent.primary(context)),
                                    const SizedBox(width: 4),
                                    Text(
                                      'MAKES IT BETTER (Relievers)',
                                      style: TextStyle(
                                        fontSize: AppFont.sm,
                                        fontWeight: FontWeight.bold,
                                        color: AppAccent.primary(context),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              ..._relieverOptions.map((rel) {
                                final isSelected =
                                    _currentPoint.relievers.contains(rel['id']);
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: GestureDetector(
                                    onTap: () => _toggleReliever(rel['id']!),
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 150),
                                      constraints: const BoxConstraints(
                                          minHeight: 52, minWidth: 85),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 12),
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? AppAccent.primary(context)
                                            : AppPalette.surface(context),
                                        border: Border.all(
                                          color: isSelected
                                              ? AppAccent.primary(context)
                                              : AppPalette.border(context),
                                          width: isSelected ? 2 : 1,
                                        ),
                                        borderRadius:
                                            BorderRadius.circular(AppRadius.md),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(rel['icon'] as IconData,
                                              size: 18,
                                              color: isSelected
                                                  ? Colors.white
                                                  : AppAccent.primary(context)),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              rel['label']!,
                                              style: TextStyle(
                                                fontSize: AppFont.sm,
                                                fontWeight: isSelected
                                                    ? FontWeight.bold
                                                    : FontWeight.w600,
                                                color: isSelected
                                                    ? Colors.white
                                                    : AppPalette.textPrimary(
                                                        context),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // SECTION C: DAILY LIFE LIMITATIONS
                    _buildSectionHeader(
                      'SECTION C: DAILY LIFE LIMITATIONS',
                      'What is this pain completely preventing you from doing right now?',
                    ),
                    const SizedBox(height: 12),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisExtent: 90,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                      ),
                      itemCount: _limitationOptions.length,
                      itemBuilder: (context, idx) {
                        final item = _limitationOptions[idx];
                        final isSelected =
                            _currentPoint.dailyLimitations.contains(item['id']);
                        return GestureDetector(
                          onTap: () => _toggleLimitation(item['id']!),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppAccent.dangerTint(context)
                                  : AppPalette.surface(context),
                              border: Border.all(
                                color: isSelected
                                    ? AppAccent.danger(context)
                                    : AppPalette.border(context),
                                width: isSelected ? 2 : 1,
                              ),
                              borderRadius: BorderRadius.circular(AppRadius.card),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (isSelected)
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(right: 4),
                                        child: Icon(Icons.block,
                                            size: 14,
                                            color: AppAccent.danger(context)),
                                      ),
                                    Icon(item['icon'] as IconData,
                                        size: 24,
                                        color: isSelected
                                            ? AppAccent.danger(context)
                                            : AppPalette.textSecondary(
                                                context)),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  item['label']!,
                                  style: TextStyle(
                                    fontSize: AppFont.sm,
                                    fontWeight: FontWeight.bold,
                                    color: isSelected
                                        ? AppAccent.danger(context)
                                        : AppPalette.textPrimary(context),
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: AppSpacing.lg),
                  ],
                ),
              ),
            ),
          ),

          // Bottom Action Button
          Container(
            width: double.infinity,
            color: AppPalette.surface(context),
            child: SafeArea(
              top: false,
              child: AppPage.bar(
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: ElevatedButton(
                    onPressed: _proceedToReview,
                    // Flat deep fill instead of elevation 3 plus a violet glow.
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppAccent.primaryFill,
                      foregroundColor: AppAccent.onPrimary,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'PROCEED TO REVIEW & SUBMIT',
                          style: TextStyle(
                            fontSize: AppFont.lead,
                            fontWeight: FontWeight.bold,
                            color: AppAccent.onPrimary,
                            letterSpacing: 0.5,
                          ),
                        ),
                        SizedBox(width: AppSpacing.sm),
                        Icon(Icons.arrow_forward,
                            color: AppAccent.onPrimary, size: 20),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, String subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: AppFont.md,
            fontWeight: FontWeight.bold,
            color: AppAccent.primary(context),
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 2),
        Container(
            height: 2,
            width: double.infinity,
            color: AppAccent.primary(context).withOpacity(0.2)),
        const SizedBox(height: 6),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: AppFont.md,
            color: AppPalette.textPrimary(context),
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
