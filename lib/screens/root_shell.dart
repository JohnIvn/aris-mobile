import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_preferences.dart';
import '../services/auth_scope.dart';
import '../services/local_notifications_service.dart';
import '../services/notifications_scope.dart';
import '../services/notifications_service.dart';
import '../stores/notification_stores.dart';
import '../theme/theme_scope.dart';
import '../widgets/app_bottom_nav.dart';
import 'calendar_screen.dart';
import 'home_screen.dart';
import 'notifications_screen.dart';
import 'payroll_screen.dart';
import 'profile_screen.dart';
import 'reports_screen.dart';
import 'submit_screen.dart';

/// Top-level scaffold: owns the 6-item bottom nav and swaps between
/// Home, Reports (Current + History), Calendar, Payroll, Submit, and Profile.
class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  int _index = 0;
  String? _focusedReportId;
  int _reportFocusNonce = 0;
  NotificationStore? _notifications;
  Timer? _pollTimer;
  Set<String>? _seenNotificationIds;

  void _handleNotificationPayload(String payload) {
    if (!mounted) return;
    if (payload.startsWith('report:')) {
      final id = payload.substring('report:'.length);
      if (id.isNotEmpty) goToReports(reportId: id);
    } else if (payload == 'history') {
      goToReports(openHistory: true);
    } else if (payload == 'payroll') {
      goToPayroll();
    }
  }

  void _onNotificationsChanged() {
    final store = _notifications;
    if (store == null || !store.hasLoaded || !mounted) return;

    final currentIds = store.items.map((n) => n.id).toSet();
    if (_seenNotificationIds == null) {
      _seenNotificationIds = currentIds;
      return;
    }

    final prefs = AppPreferencesScope.of(context);
    final newlyArrived = store.items
        .where(
          (n) =>
              !n.isRead &&
              !_seenNotificationIds!.contains(n.id) &&
              prefs.allowsNotificationType(n.type),
        )
        .toList();

    _seenNotificationIds = currentIds;

    for (final n in newlyArrived.take(3)) {
      final payload = n.deepLinkReportId != null
          ? 'report:${n.deepLinkReportId}'
          : (n.opensPayroll
                ? 'payroll'
                : (n.type.startsWith('ar_') ? 'history' : null));
      LocalNotificationsService().show(
        id: n.id,
        title: n.title,
        body: n.body.isEmpty ? 'You have a new update in ARIS.' : n.body,
        payload: payload,
        playSound: prefs.soundEffects,
      );
    }
  }

  void goToReports({String? reportId, bool openHistory = false}) {
    setState(() {
      _index = 1;
      _focusedReportId = reportId;
      if (reportId != null || openHistory) _reportFocusNonce++;
    });
  }

  void goToPayroll() {
    setState(() {
      _index = 3;
    });
  }

  void _openNotifications() {
    final store = _notifications!;
    store.load();

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NotificationScope(
          store: store,
          child: NotificationsScreen(
            onOpenReport: (id) {
              Navigator.of(context).pop();
              goToReports(reportId: id);
            },
            onOpenPayroll: () {
              Navigator.of(context).pop();
              goToPayroll();
            },
          ),
        ),
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_notifications == null) {
      final auth = AuthScope.of(context);
      _notifications = NotificationStore(
        NotificationService(tokenProvider: () => auth.token),
      )
        ..addListener(_onNotificationsChanged)
        ..load();
      LocalNotificationsService().onNotificationTap = _handleNotificationPayload;
      LocalNotificationsService().ensureInitialized();
      _pollTimer?.cancel();
      _pollTimer = Timer.periodic(const Duration(seconds: 10), (_) {
        _notifications?.load();
      });
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _notifications?.removeListener(_onNotificationsChanged);
    _notifications?.dispose();
    super.dispose();
  }

  void _onTabTap(int i) {
    setState(() {
      _index = i;
      _focusedReportId = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);
    final store = _notifications!;
    final user = AuthScope.of(context).user;
    final name = user?.name ?? '';

    final screens = [
      HomeScreen(
        notificationStore: store,
        onSeeReports: goToReports,
        onSeePayroll: goToPayroll,
        onSeeNotifications: _openNotifications,
      ),
      ReportsScreen(
        focusedReportId: _focusedReportId,
        focusNonce: _reportFocusNonce,
      ),
      const CalendarScreen(),
      const PayrollScreen(),
      const SubmitScreen(),
      const ProfileScreen(),
    ];

    return NotificationScope(
      store: store,
      child: Scaffold(
        backgroundColor: colors.canvas,
        body: SafeArea(
          bottom: false,
          child: IndexedStack(index: _index, children: screens),
        ),
        bottomNavigationBar: AppBottomNav(
          currentIndex: _index,
          profileInitial: name.isEmpty ? '?' : name[0].toUpperCase(),
          profileAvatarUrl: user?.avatarUrl,
          onTap: _onTabTap,
        ),
      ),
    );
  }
}