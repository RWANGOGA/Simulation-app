import 'package:flutter/material.dart';
import '../../../core/offline/local_database.dart';
import '../../../core/theme/app_page_route.dart';
import '../../../core/theme/github_kit.dart';
import '../../../core/theme/github_palette.dart';
import '../../auth/ui/login_screen.dart';
import '../../../core/network/auth_service.dart';
import 'practitioner_dashboard_screen.dart';
import 'patient_overview_pane.dart';
import 'reports_screen.dart';
import 'qr_scan_screen.dart';
import '../../report/ui/clinical_report_screen.dart';
import '../../settings/ui/accessibility_settings_screen.dart';
import '../../history/ui/practitioner_session_history_screen.dart';
import '../../profile/ui/practitioner_profile_screen.dart';
import '../../admin/ui/admin_console_screen.dart';
import '../../../core/theme/app_tokens.dart';

/// The practitioner console's left navigation, in GitHub's sidebar idiom:
/// a white rail separated by a one-pixel border, small section captions, and
/// current-page rows tinted with the accent colour.
///
/// The colours come from `GhColors` rather than `AppPalette` on purpose — this
/// rail is the practitioner's workspace, and it is meant to read as console
/// chrome, not as a patient-facing card.
class PractitionerSidebar extends StatefulWidget {
  final String currentRoute;

  const PractitionerSidebar({
    super.key,
    required this.currentRoute,
  });

  @override
  State<PractitionerSidebar> createState() => _PractitionerSidebarState();
}

class _PractitionerSidebarState extends State<PractitionerSidebar> {
  String? _doctorName;
  String? _doctorEmail;
  String? _hospitalName;
  int? _pendingSync;
  bool _isAdmin = false;

  /// True until the account fetch settles. The footer used to show a made-up
  /// "Dr. Practitioner / doctor@simtack.com" both while loading and after a
  /// failed fetch, which read as a real, different signed-in person.
  bool _doctorLoading = true;

  @override
  void initState() {
    super.initState();
    _loadDoctor();
    _loadPendingSync();
  }

  Future<void> _loadDoctor() async {
    try {
      final doctor = await AuthService.instance.getCurrentDoctor();
      if (mounted) {
        setState(() {
          _doctorName = doctor.fullName;
          _doctorEmail = doctor.email;
          _hospitalName = doctor.hospitalName;
          _isAdmin = doctor.isAdmin;
          _doctorLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _doctorLoading = false);
    }
  }

  /// How many records the device still owes the server (or would, if there
  /// were one). Shown as a status line so a practitioner knows their work is
  /// safe before they close the app.
  Future<void> _loadPendingSync() async {
    try {
      final db = await LocalDatabase.open();
      final pending = await db.read((db) => db.pendingUploadCount);
      if (mounted) setState(() => _pendingSync = pending);
    } catch (_) {
      // The status line simply stays hidden if the store cannot be read.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 264,
      decoration: BoxDecoration(
        color: GhColors.surface(context),
        border: Border(
          right: BorderSide(color: GhColors.border(context)),
        ),
      ),
      child: Column(
        children: [
          _buildHeader(context),
          const GhRule(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                _sectionLabel(context, 'Workspace'),
                _buildNavItem(
                  context,
                  icon: Icons.dashboard_outlined,
                  label: 'Dashboard',
                  route: '/dashboard',
                ),
                _buildNavItem(
                  context,
                  icon: Icons.people_outline,
                  label: 'Patients',
                  route: '/patients',
                ),
                _buildNavItem(
                  context,
                  icon: Icons.monitor_heart_outlined,
                  label: 'Triage Sessions',
                  route: '/sessions',
                ),
                _buildNavItem(
                  context,
                  icon: Icons.insert_chart_outlined,
                  label: 'Reports',
                  route: '/reports',
                ),
                _buildNavItem(
                  context,
                  icon: Icons.qr_code_scanner,
                  label: 'Scan QR',
                  route: '/scan',
                  onNavigate: _scanQR,
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: GhRule(),
                ),
                if (_isAdmin) ...[
                  _sectionLabel(context, 'Administration'),
                  _buildNavItem(
                    context,
                    icon: Icons.admin_panel_settings_outlined,
                    label: 'Admin Console',
                    route: '/admin',
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: GhRule(),
                  ),
                ],
                _sectionLabel(context, 'Account'),
                _buildNavItem(
                  context,
                  icon: Icons.person_outline,
                  label: 'Profile',
                  route: '/profile',
                ),
                _buildNavItem(
                  context,
                  icon: Icons.tune,
                  label: 'Settings',
                  route: '/settings',
                ),
                _buildNavItem(
                  context,
                  icon: Icons.help_outline,
                  label: 'Help & Support',
                  route: '/help',
                  onNavigate: _showHelp,
                ),
              ],
            ),
          ),
          _buildFooter(context),
        ],
      ),
    );
  }

  Widget _sectionLabel(BuildContext context, String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Text(
        label.toUpperCase(),
        style: GhType.meta.copyWith(
          color: GhColors.fgMuted(context),
          fontWeight: FontWeight.w600,
          fontSize: AppFont.xs,
          letterSpacing: 0.6,
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: GhColors.headerBg(context),
              borderRadius: BorderRadius.circular(AppRadius.chip),
            ),
            child: Icon(
              Icons.monitor_heart_outlined,
              size: 16,
              color: GhColors.headerFg(context),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Simtack',
                  overflow: TextOverflow.ellipsis,
                  style: GhType.bodyStrong.copyWith(
                    color: GhColors.fg(context),
                  ),
                ),
                Text(
                  'Practitioner',
                  overflow: TextOverflow.ellipsis,
                  style: GhType.meta.copyWith(
                    color: GhColors.fgMuted(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String route,
    void Function(NavigatorState navigator)? onNavigate,
  }) {
    final isActive = widget.currentRoute == route;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Material(
        color: isActive ? GhColors.accentSubtle(context) : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.chip),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.chip),
          hoverColor: GhColors.surfaceHover(context),
          onTap: () {
            // Resolve the navigator before closing the drawer. On a narrow
            // screen this widget lives inside the drawer, so its context is
            // unmounted once the drawer closes; "Scan QR" awaited the scanner
            // and then checked `context.mounted`, which was false by then, so
            // the report never opened on phones.
            final navigator = Navigator.of(context);
            if (Scaffold.maybeOf(context)?.isDrawerOpen ?? false) {
              navigator.pop();
            }
            if (onNavigate != null) {
              onNavigate(navigator);
            } else if (!isActive) {
              _navigateToRoute(navigator, route);
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: isActive
                      ? GhColors.accent(context)
                      : GhColors.fgMuted(context),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: GhType.body.copyWith(
                      color: isActive
                          ? GhColors.accent(context)
                          : GhColors.fg(context),
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFooter(BuildContext context) {
    final displayName = _doctorName?.trim().isNotEmpty == true
        ? _doctorName!.trim()
        : (_doctorLoading ? 'Loading account…' : 'Account unavailable');
    final displayEmail = _doctorEmail?.trim().isNotEmpty == true
        ? _doctorEmail!.trim()
        : (_doctorLoading ? '' : 'Reconnect to load your profile');
    final displayHospital =
        _hospitalName?.trim().isNotEmpty == true ? _hospitalName!.trim() : null;
    final pending = _pendingSync;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: GhColors.surfaceSubtle(context),
        border: Border(top: BorderSide(color: GhColors.border(context))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              GhAvatar(name: displayName, size: 28),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      displayName,
                      overflow: TextOverflow.ellipsis,
                      style: GhType.meta.copyWith(
                        color: GhColors.fg(context),
                        fontWeight: FontWeight.w600,
                        fontSize: AppFont.md,
                      ),
                    ),
                    if ((displayHospital ?? displayEmail).isNotEmpty)
                    Text(
                      displayHospital ?? displayEmail,
                      overflow: TextOverflow.ellipsis,
                      style: GhType.meta.copyWith(
                        color: GhColors.fgMuted(context),
                        fontSize: AppFont.xs,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (pending != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                GhDot(
                  size: 7,
                  tone: pending == 0 ? GhTone.success : GhTone.attention,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    pending == 0
                        ? 'Everything saved on this device'
                        : '$pending waiting to sync',
                    overflow: TextOverflow.ellipsis,
                    style: GhType.meta.copyWith(
                      color: GhColors.fgMuted(context),
                      fontSize: AppFont.xs,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          GhButton(
            'Logout',
            icon: Icons.logout,
            variant: GhButtonVariant.secondary,
            expanded: true,
            onPressed: () => _logout(context),
          ),
        ],
      ),
    );
  }

  /// Workspace pages replace each other above the dashboard instead of
  /// stacking: Patients → Reports → Patients used to leave three pages to back
  /// out of. Account pages (profile, settings) still push, because they are
  /// visited and left.
  void _navigateToRoute(NavigatorState navigator, String route) {
    Widget? workspace;
    switch (route) {
      case '/dashboard':
        navigator.pushAndRemoveUntil(
          AppPageRoute(builder: (_) => const PractitionerDashboardScreen()),
          (route) => false,
        );
        return;
      case '/patients':
        workspace = const PatientOverviewScreen();
      case '/sessions':
        workspace = const PractitionerSessionHistoryScreen();
      case '/reports':
        workspace = const ReportsScreen();
      case '/admin':
        workspace = const AdminConsoleScreen();
      case '/settings':
        navigator.push(
          AppPageRoute(builder: (_) => const AccessibilitySettingsScreen()),
        );
        return;
      case '/profile':
        navigator.push(
          AppPageRoute(builder: (_) => const PractitionerProfileScreen()),
        );
        return;
    }
    if (workspace == null) return;
    final page = workspace;
    navigator.pushAndRemoveUntil(
      AppPageRoute(builder: (_) => page),
      (existing) => existing.isFirst,
    );
  }

  Future<void> _scanQR(NavigatorState navigator) async {
    // QrScanScreen pops a QrScanResult. Typing this route as <String> made the
    // pop throw ("QrScanResult is not a subtype of String?") on every scan.
    final result = await navigator.push<QrScanResult>(
      AppPageRoute(builder: (_) => const QrScanScreen()),
    );
    if (result == null || !navigator.mounted) return;
    await navigator.push(
      AppPageRoute(
        builder: (_) => ClinicalReportScreen(
          patientId: result.code,
          practitionerMode: true,
        ),
      ),
    );
  }

  /// Was a snackbar saying "/help is not built yet".
  void _showHelp(NavigatorState navigator) {
    showDialog<void>(
      context: navigator.context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Help & Support'),
        content: const SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Open a patient',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              Text('Tap a row in the worklist, search by patient code '
                  '(P-…), or use Scan QR on the patient\'s passport.'),
              SizedBox(height: 12),
              Text('Passport QR codes',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              Text('A sealed passport asks for the six letters printed under '
                  'the code. It opens without internet; the full report needs '
                  'a connection.'),
              SizedBox(height: 12),
              Text('Working offline',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              Text('Sessions are saved on this device and sync when you '
                  'reconnect. The footer of this menu shows how many are '
                  'waiting.'),
              SizedBox(height: 12),
              Text('Account problems',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              Text('Approval, access level and deactivation are managed by '
                  'your facility\'s administrator in the Admin Console.'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _logout(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Logout'),
        content: const Text('Are you sure you want to logout?'),
        actions: [
          GhButton(
            'Cancel',
            variant: GhButtonVariant.secondary,
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          GhButton(
            'Logout',
            variant: GhButtonVariant.danger,
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      await AuthService.instance.logout();
      if (context.mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          AppPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
        );
      }
    }
  }
}
