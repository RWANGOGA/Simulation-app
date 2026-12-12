import 'dart:async';

import 'package:flutter/material.dart';
import '../../../l10n/app_localizations.dart';
import '../../../core/theme/github_palette.dart';
import '../../../core/theme/github_kit.dart';
import '../../../core/theme/app_header_bar.dart';
import '../../../core/theme/app_page.dart';
import '../../../core/offline/offline_repository.dart';
import '../data/practitioner_analytics.dart';
import '../../report/ui/clinical_report_screen.dart';
import '../../settings/ui/accessibility_settings_screen.dart';
import '../../../core/theme/app_page_route.dart';
import 'qr_scan_screen.dart';
import 'practitioner_scaffold.dart';
import 'session_format.dart';
import 'session_table.dart';
import '../../patient_info/ui/patient_info_screen.dart';

/// The practitioner's home: key figures in one strip, then the triage worklist.
///
/// Laid out against `docs/design-standard.md` (Epic / Cerner density, one
/// visible primary action, no card mosaic). The previous version stacked four
/// stat tiles, two action cards, a "recent activity" box that repeated the
/// first five rows of the session list below it, and a footer with a second,
/// different "new patient" button plus a "Home" button that wiped the
/// practitioner's stack into the patient welcome flow.
class PractitionerDashboardScreen extends StatefulWidget {
  const PractitionerDashboardScreen({super.key});

  @override
  State<PractitionerDashboardScreen> createState() =>
      _PractitionerDashboardScreenState();
}

class _PractitionerDashboardScreenState
    extends State<PractitionerDashboardScreen> {
  Map<String, dynamic>? _stats;
  List<Map<String, dynamic>> _sessions = [];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  String? _loadError;
  String _searchQuery = '';
  RiskBand? _selectedRisk;
  String? _selectedStatus;
  int _offset = 0;
  static const int _limit = 15;
  bool _hasMore = true;

  /// Bumped on every reload. A slow response for an old search or filter must
  /// not overwrite the rows for the current one.
  int _loadToken = 0;

  Timer? _searchDebounce;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _fetch(int offset) =>
      OfflineRepository.instance.getTriageList(
        limit: _limit,
        offset: offset,
        patientCode: _searchQuery.isEmpty ? null : _searchQuery,
        riskLevel: _selectedRisk?.filterKey,
        status: _selectedStatus,
      );

  Future<void> _loadData() async {
    final token = ++_loadToken;
    setState(() {
      _isLoading = _sessions.isEmpty && _stats == null;
      _loadError = null;
    });
    try {
      final results = await Future.wait([
        PractitionerAnalytics.instance.stats(),
        _fetch(0),
      ]);
      if (!mounted || token != _loadToken) return;
      final sessions = results[1] as List<Map<String, dynamic>>;
      setState(() {
        _stats = results[0] as Map<String, dynamic>;
        _sessions = sessions;
        _offset = sessions.length;
        _hasMore = sessions.length >= _limit;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _isLoading = false;
        _loadError = 'The worklist could not be loaded from this device. '
            'Pull to refresh or try again.';
      });
      debugPrint('PractitionerDashboard: load failed: $error');
    }
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore || !_hasMore) return;
    final token = _loadToken;
    setState(() => _isLoadingMore = true);
    try {
      final more = await _fetch(_offset);
      if (!mounted || token != _loadToken) return;
      setState(() {
        _sessions = [..._sessions, ...more];
        _offset += more.length;
        _hasMore = more.length >= _limit;
        _isLoadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _isLoadingMore = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('More sessions could not be loaded.'),
          backgroundColor: GhColors.danger(context),
        ),
      );
    }
  }

  void _setRisk(RiskBand? band) {
    setState(() => _selectedRisk = band);
    _loadData();
  }

  Future<void> _openSession(Map<String, dynamic> session) async {
    final code = session['anonymous_code'];
    if (code is! String || code.isEmpty) return;
    await Navigator.of(context).push(
      AppPageRoute(
        builder: (_) =>
            ClinicalReportScreen(patientId: code, practitionerMode: true),
      ),
    );
    if (mounted) _loadData();
  }

  Future<void> _scanQr() async {
    // The scanner pops a QrScanResult (code + any record decrypted from the
    // card). This used to cast it `as String?`, which threw a TypeError on
    // every successful scan, so the dashboard's scan button never opened a
    // report.
    final result = await Navigator.of(context).push<QrScanResult>(
      AppPageRoute(builder: (_) => const QrScanScreen()),
    );
    if (result == null || !mounted) return;
    await Navigator.of(context).push(
      AppPageRoute(
        builder: (_) => ClinicalReportScreen(
            patientId: result.code, practitionerMode: true),
      ),
    );
    if (mounted) _loadData();
  }

  void _startTriage() {
    Navigator.of(context).push(
      AppPageRoute(builder: (_) => const PatientInfoScreen()),
    );
  }

  void _openAllSessions() {
    Navigator.of(context).push(
      AppPageRoute(
        builder: (_) => SessionListScreen(
          initialRiskLevel: _selectedRisk?.filterKey,
          initialStatus: _selectedStatus,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return PractitionerScaffold(
      currentRoute: '/dashboard',
      contentBuilder: (context, openDrawer) => Column(
        children: [
          AppHeaderBar(
            title: t.dashboardTitle,
            subtitle: t.dashboardSubtitle,
            onMenuTap: openDrawer,
            actions: [
              AppHeaderIconButton(
                icon: Icons.refresh,
                tooltip: t.refreshDataTooltip,
                onPressed: _loadData,
              ),
              AppHeaderIconButton(
                icon: Icons.tune,
                tooltip: t.displayAccessibilityTooltip,
                onPressed: () {
                  Navigator.of(context).push(
                    AppPageRoute(
                        builder: (_) => const AccessibilitySettingsScreen()),
                  );
                },
              ),
            ],
          ),
          Expanded(
            child: _isLoading
                ? Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: GhColors.accent(context),
                    ),
                  )
                : _buildMainContent(context),
          ),
        ],
      ),
    );
  }

  Widget _buildMainContent(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return RefreshIndicator(
      onRefresh: _loadData,
      child: AppPage(
        scrollable: true,
        physics: const AlwaysScrollableScrollPhysics(),
        maxWidth: AppContentWidth.wide,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_stats != null) ...[
              _buildSummary(context, t),
              const SizedBox(height: 20),
            ],
            if (_loadError != null) ...[
              GhBanner(
                _loadError!,
                tone: GhTone.danger,
                icon: Icons.error_outline,
                actions: [GhButton('Retry', onPressed: _loadData)],
              ),
              const SizedBox(height: 16),
            ],
            _buildToolbar(context, t),
            const SizedBox(height: 12),
            GhBox(
              header: t.navTriageSessions,
              flush: true,
              headerActions: [
                GhCounter('${_sessions.length}${_hasMore ? '+' : ''}'),
                GhButton(
                  t.viewAllButton,
                  variant: GhButtonVariant.link,
                  onPressed: _openAllSessions,
                ),
              ],
              child: _sessions.isEmpty
                  ? GhEmptyState(
                      icon: Icons.inbox_outlined,
                      message: _hasActiveFilter
                          ? 'No sessions match these filters.'
                          : t.noTriageSessionsFoundMessage,
                      action: _hasActiveFilter
                          ? GhButton('Clear filters', onPressed: _clearFilters)
                          : null,
                    )
                  : SessionTable(sessions: _sessions, onOpen: _openSession),
            ),
            if (_hasMore && _sessions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Center(
                  child: GhButton(
                    _isLoadingMore ? t.loadingEllipsis : t.loadMoreButton,
                    variant: GhButtonVariant.secondary,
                    busy: _isLoadingMore,
                    onPressed: _isLoadingMore ? null : _loadMore,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  bool get _hasActiveFilter =>
      _searchQuery.isNotEmpty || _selectedRisk != null || _selectedStatus != null;

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _selectedRisk = null;
      _selectedStatus = null;
    });
    _loadData();
  }

  Widget _buildSummary(BuildContext context, AppLocalizations t) {
    final stats = _stats!;
    String count(Object? value) => value is num ? '${value.toInt()}' : '0';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: GhLabel(
            switch (stats['source']) {
              'system' => 'System-wide · live from server',
              'cached' => 'System-wide · last saved snapshot',
              _ => 'This device only · connect for system totals',
            },
            tone: stats['source'] == 'system'
                ? GhTone.success
                : GhTone.attention,
          ),
        ),
        // Tapping a figure filters the worklist below in place, rather than
        // opening another screen with its own copy of the same list.
        GhSummaryStrip(
          metrics: [
            GhMetric(
              label: t.statTotalLabel,
              value: count(stats['total']),
              selected: _selectedRisk == null,
              onTap: () => _setRisk(null),
            ),
            for (final band in const [
              RiskBand.high,
              RiskBand.medium,
              RiskBand.low,
            ])
              GhMetric(
                label: band.label(context),
                value: count(stats[switch (band) {
                  RiskBand.high => 'high_risk',
                  RiskBand.medium => 'medium_risk',
                  _ => 'low_risk',
                }]),
                tone: band.tone,
                selected: _selectedRisk == band,
                onTap: () => _setRisk(_selectedRisk == band ? null : band),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildToolbar(BuildContext context, AppLocalizations t) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        GhTextField(
          controller: _searchController,
          width: 260,
          hint: t.searchPatientIdHint,
          prefixIcon: Icons.search,
          onChanged: (value) {
            _searchQuery = value.trim().toUpperCase();
            _searchDebounce?.cancel();
            _searchDebounce =
                Timer(const Duration(milliseconds: 350), _loadData);
          },
        ),
        GhSelect(
          value: _selectedRisk?.filterKey,
          icon: Icons.filter_list,
          options: [
            const GhOption('All risk levels'),
            GhOption(RiskBand.high.label(context), 'HIGH'),
            GhOption(RiskBand.medium.label(context), 'MEDIUM'),
            GhOption(RiskBand.low.label(context), 'LOW'),
          ],
          onChanged: (value) => _setRisk(RiskBand.fromFilterKey(value)),
        ),
        GhSelect(
          value: _selectedStatus,
          icon: Icons.folder_open,
          options: [
            const GhOption('Any status'),
            GhOption(t.statusOpenLabel, 'open'),
            GhOption(t.statusClosedLabel, 'closed'),
          ],
          onChanged: (value) {
            setState(() => _selectedStatus = value);
            _loadData();
          },
        ),
        GhButton(
          'Scan QR',
          icon: Icons.qr_code_scanner,
          onPressed: _scanQr,
        ),
        // The one primary action on this screen.
        GhButton(
          t.actionNewTriageTitle,
          icon: Icons.add,
          variant: GhButtonVariant.primary,
          onPressed: _startTriage,
        ),
      ],
    );
  }
}

class SessionListScreen extends StatefulWidget {
  final String? initialRiskLevel;
  final String? initialStatus;

  const SessionListScreen({
    super.key,
    this.initialRiskLevel,
    this.initialStatus,
  });

  @override
  State<SessionListScreen> createState() => _SessionListScreenState();
}

/// Every triage session, filtered in place.
///
/// The filters used to live in a bottom sheet whose choices were written to the
/// screen's state as they were tapped, so closing the sheet without pressing
/// Apply left the filter pills saying one thing and the rows another. They are
/// now inline selects that apply immediately, like the dashboard's.
class _SessionListScreenState extends State<SessionListScreen> {
  List<Map<String, dynamic>> _sessions = [];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  String? _loadError;
  int _offset = 0;
  RiskBand? _selectedRisk;
  String? _selectedStatus;
  static const int _limit = 25;
  bool _hasMore = true;
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    _selectedRisk = RiskBand.fromFilterKey(widget.initialRiskLevel);
    _selectedStatus = widget.initialStatus;
    _loadSessions();
  }

  Future<List<Map<String, dynamic>>> _fetch(int offset) =>
      OfflineRepository.instance.getTriageList(
        limit: _limit,
        offset: offset,
        riskLevel: _selectedRisk?.filterKey,
        status: _selectedStatus,
      );

  Future<void> _loadSessions() async {
    final token = ++_loadToken;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final sessions = await _fetch(0);
      if (!mounted || token != _loadToken) return;
      setState(() {
        _sessions = sessions;
        _offset = sessions.length;
        _hasMore = sessions.length >= _limit;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _isLoading = false;
        _loadError = 'Sessions could not be loaded from this device.';
      });
      debugPrint('SessionListScreen: load failed: $error');
    }
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore || !_hasMore) return;
    final token = _loadToken;
    setState(() => _isLoadingMore = true);
    try {
      final more = await _fetch(_offset);
      if (!mounted || token != _loadToken) return;
      setState(() {
        _sessions = [..._sessions, ...more];
        _offset += more.length;
        _hasMore = more.length >= _limit;
        _isLoadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingMore = false);
    }
  }

  Future<void> _openSession(Map<String, dynamic> session) async {
    final code = session['anonymous_code'];
    if (code is! String || code.isEmpty) return;
    await Navigator.of(context).push(
      AppPageRoute(
        builder: (_) =>
            ClinicalReportScreen(patientId: code, practitionerMode: true),
      ),
    );
    if (mounted) _loadSessions();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return Scaffold(
      backgroundColor: GhColors.canvas(context),
      body: Column(
        children: [
          AppHeaderBar(
            title: t.allTriageSessionsTitle,
            subtitle: _sessions.isEmpty
                ? t.filterSessionsTitle
                : '${_sessions.length}${_hasMore ? '+' : ''} sessions',
            onBackTap: () => Navigator.of(context).pop(),
            actions: [
              AppHeaderIconButton(
                icon: Icons.refresh,
                tooltip: t.refreshDataTooltip,
                onPressed: _loadSessions,
              ),
            ],
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadSessions,
              child: AppPage(
                scrollable: true,
                physics: const AlwaysScrollableScrollPhysics(),
                maxWidth: AppContentWidth.wide,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        GhSelect(
                          value: _selectedRisk?.filterKey,
                          icon: Icons.filter_list,
                          options: [
                            const GhOption('All risk levels'),
                            GhOption(RiskBand.high.label(context), 'HIGH'),
                            GhOption(RiskBand.medium.label(context), 'MEDIUM'),
                            GhOption(RiskBand.low.label(context), 'LOW'),
                          ],
                          onChanged: (value) {
                            setState(() =>
                                _selectedRisk = RiskBand.fromFilterKey(value));
                            _loadSessions();
                          },
                        ),
                        GhSelect(
                          value: _selectedStatus,
                          icon: Icons.folder_open,
                          options: [
                            const GhOption('Any status'),
                            GhOption(t.statusOpenLabel, 'open'),
                            GhOption(t.statusClosedLabel, 'closed'),
                          ],
                          onChanged: (value) {
                            setState(() => _selectedStatus = value);
                            _loadSessions();
                          },
                        ),
                        if (_selectedRisk != null || _selectedStatus != null)
                          GhButton(
                            t.clearAllButton,
                            variant: GhButtonVariant.link,
                            onPressed: () {
                              setState(() {
                                _selectedRisk = null;
                                _selectedStatus = null;
                              });
                              _loadSessions();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_loadError != null) ...[
                      GhBanner(
                        _loadError!,
                        tone: GhTone.danger,
                        icon: Icons.error_outline,
                        actions: [
                          GhButton('Retry', onPressed: _loadSessions),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (_isLoading)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Center(
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: GhColors.accent(context),
                          ),
                        ),
                      )
                    else
                      GhBox(
                        flush: true,
                        child: _sessions.isEmpty
                            ? GhEmptyState(
                                icon: Icons.inbox_outlined,
                                message: t.noSessionsFoundMessage,
                              )
                            : SessionTable(
                                sessions: _sessions,
                                onOpen: _openSession,
                                showYear: true,
                              ),
                      ),
                    if (!_isLoading && _hasMore && _sessions.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Center(
                          child: GhButton(
                            t.loadMoreButton,
                            variant: GhButtonVariant.secondary,
                            busy: _isLoadingMore,
                            onPressed: _isLoadingMore ? null : _loadMore,
                          ),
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
}
