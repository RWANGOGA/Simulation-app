import 'package:flutter/material.dart';
import 'package:simtack/core/theme/app_tokens.dart';
import 'package:simtack/core/theme/app_accent.dart';
import 'package:simtack/core/theme/app_palette.dart';
import 'package:simtack/core/theme/app_page.dart';
import '../../../core/network/api_client.dart';
import '../../../core/offline/offline_repository.dart';
import '../../../core/network/auth_service.dart';
import '../../auth/ui/login_screen.dart';
import '../../report/ui/clinical_report_screen.dart';
import '../../dashboard/ui/session_format.dart';
import '../../../core/theme/app_page_route.dart';

class PatientHistoryScreen extends StatefulWidget {
  final String patientId;

  const PatientHistoryScreen({super.key, required this.patientId});

  @override
  State<PatientHistoryScreen> createState() => _PatientHistoryScreenState();
}

class _PatientHistoryScreenState extends State<PatientHistoryScreen> {
  List<Map<String, dynamic>> _history = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    setState(() => _isLoading = true);
    try {
      // Patient-scoped lookup (the anonymous code is the credential).
      // The doctor-facing /triage/list endpoint is JWT-guarded now, and
      // this screen belongs to the patient flow, which has no token.
      final visits =
          await OfflineRepository.instance.getLatestVisit(widget.patientId);
      setState(() {
        _history = visits
            .map((r) => <String, dynamic>{
                  'body_region': r.bodyRegion,
                  'risk_score': r.riskScore,
                  'created_at': r.createdAt.toIso8601String(),
                  'triggers': r.triggers,
                  'relievers': r.relievers,
                  'daily_limitations': r.dailyLimitations,
                })
            .toList();
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        // 404 simply means this patient has no report yet — show the
        // empty state instead of a scary error.
        _history = [];
      });
      if (mounted && !e.toString().contains('404')) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Error loading history: $e'),
              backgroundColor: AppAccent.danger(context)),
        );
      }
    }
  }

  String _getRiskLevel(Object? score) =>
      riskBandFor(score).filterKey ?? 'UNKNOWN';

  /// Profile tab: shows the signed-in practitioner's account details and
  /// the logout action.
  void _showProfileSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppPalette.surface(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (sheetContext) {
        Doctor? doctor;
        String? error;
        var loaded = false;

        Future<void> fetch() async {
          try {
            doctor = await AuthService.instance.getCurrentDoctor();
          } catch (e) {
            error = 'Could not load account details.';
          }
          loaded = true;
        }

        return FutureBuilder(
          future: fetch(),
          builder: (context, _) {
            if (!loaded) {
              return const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppPalette.border(context),
                      borderRadius: BorderRadius.circular(AppRadius.xxs),
                    ),
                  ),
                  const SizedBox(height: 20),
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: AppAccent.primaryTint(context),
                    child: Icon(Icons.person,
                        size: 30, color: AppAccent.primary(context)),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    doctor?.fullName ?? 'Practitioner',
                    style: TextStyle(
                      fontSize: AppFont.xl,
                      fontWeight: FontWeight.bold,
                      color: AppPalette.textPrimary(context),
                    ),
                  ),
                  Text(
                    doctor?.email ?? error ?? '',
                    style: TextStyle(
                        fontSize: AppFont.md, color: AppPalette.textMuted(context)),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        await AuthService.instance.logout();
                        if (!sheetContext.mounted) return;
                        Navigator.of(sheetContext).pushAndRemoveUntil(
                          AppPageRoute(builder: (_) => const LoginScreen()),
                          (route) => false,
                        );
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppAccent.danger(context),
                        side: BorderSide(color: AppAccent.danger(context)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                      ),
                      icon: const Icon(Icons.logout, size: 18),
                      label: const Text('Log out',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Color _getRiskColor(String level) {
    switch (level) {
      case 'HIGH':
        return AppAccent.danger(context);
      case 'MEDIUM':
        return AppAccent.warning(context);
      case 'LOW':
        return AppAccent.success(context);
      default:
        return AppPalette.textMuted(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppPalette.scaffold(context),
      appBar: AppBar(
        backgroundColor: AppPalette.surface(context),
        elevation: 0,
        title: Text('My Triage History',
            style: TextStyle(
                color: AppPalette.textPrimary(context),
                fontWeight: FontWeight.bold)),
        centerTitle: true,
        actions: [
          IconButton(
              icon: Icon(Icons.refresh, color: AppAccent.primary(context)),
              onPressed: _loadHistory),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _history.isEmpty
              ? AppPage(
                  child: Text('No past history found.',
                      style: TextStyle(color: AppPalette.textMuted(context))))
              : AppPage(
                  scrollable: true,
                  child: ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    itemCount: _history.length,
                    itemBuilder: (context, index) {
                      final session = _history[index];
                      final riskLevel = _getRiskLevel(session['risk_score']);
                      final riskColor = _getRiskColor(riskLevel);
                      // tryParse + toLocal: one bad timestamp no longer
                      // crashes the list, and 24-hour time no longer carries
                      // a stray AM/PM.
                      final formattedDate = formatSessionTime(
                          session['created_at'],
                          withYear: true);

                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        elevation: 1,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md)),
                        child: ListTile(
                          contentPadding: const EdgeInsets.all(16),
                          title: Text(
                            session['body_region'] ?? 'Unknown Location',
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: AppFont.lg,
                                color: AppPalette.textPrimary(context)),
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              formattedDate,
                              style: TextStyle(
                                  fontSize: AppFont.md,
                                  color: AppPalette.textMuted(context)),
                            ),
                          ),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: riskColor.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                              border:
                                  Border.all(color: riskColor.withOpacity(0.3)),
                            ),
                            child: Text(
                              riskLevel,
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: riskColor,
                                  fontSize: AppFont.sm),
                            ),
                          ),
                          onTap: () {
                            Navigator.of(context).push(
                              AppPageRoute(
                                builder: (_) => ClinicalReportScreen(
                                    patientId: widget.patientId),
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
      // Bottom Navigation Bar (Matching Blueprint)
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: 2, // Highlight the History tab
        type: BottomNavigationBarType.fixed,
        selectedItemColor: AppAccent.primary(context),
        unselectedItemColor: AppPalette.textMuted(context),
        items: const [
          BottomNavigationBarItem(
              icon: Icon(Icons.home_outlined), label: 'Home'),
          BottomNavigationBarItem(
              icon: Icon(Icons.add_circle_outline), label: 'New'),
          BottomNavigationBarItem(icon: Icon(Icons.history), label: 'History'),
          BottomNavigationBarItem(
              icon: Icon(Icons.person_outline), label: 'Profile'),
        ],
        onTap: (index) {
          if (index == 0) {
            Navigator.of(context).popUntil((route) => route.isFirst);
          } else if (index == 1) {
            Navigator.of(context).popUntil((route) => route.isFirst);
          } else if (index == 3) {
            _showProfileSheet();
          }
        },
      ),
    );
  }
}
