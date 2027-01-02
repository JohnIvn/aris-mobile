import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum DefaultDtrPeriod {
  current('Current period', 'Start on the active semi-monthly cutoff'),
  previous('Previous period', 'Start on the prior semi-monthly cutoff');

  const DefaultDtrPeriod(this.label, this.description);
  final String label;
  final String description;
}

enum DefaultExportFormat {
  ask('Ask each time', 'Choose PDF or DOCX when exporting'),
  pdf('PDF', 'Default to PDF format'),
  docx('DOCX', 'Default to Word (.docx) format');

  const DefaultExportFormat(this.label, this.description);
  final String label;
  final String description;
}

/// Persists user preferences for submissions & exports in [SharedPreferences].
class AppPreferencesService extends ChangeNotifier {
  static const _defaultDtrPeriodKey = 'pref_default_dtr_period';
  static const _autoFillArFromMeetKey = 'pref_auto_fill_ar_from_meet';
  static const _defaultExportFormatKey = 'pref_default_export_format';
  static const _includeTimestampKey = 'pref_include_timestamp_in_filename';
  static const _notifySubmissionsKey = 'pref_notify_submissions';
  static const _notifyStageForwardedKey = 'pref_notify_stage_forwarded';
  static const _notifyReturnedRejectedKey = 'pref_notify_returned_rejected';
  static const _notifyFinalApprovedKey = 'pref_notify_final_approved';
  static const _notifyPayrollKey = 'pref_notify_payroll';
  static const _notifyCutoffRemindersKey = 'pref_notify_cutoff_reminders';
  static const _notifyAttendanceKey = 'pref_notify_attendance';
  static const _soundEffectsKey = 'pref_sound_effects';

  DefaultDtrPeriod _defaultDtrPeriod = DefaultDtrPeriod.current;
  bool _autoFillArFromMeet = true;
  DefaultExportFormat _defaultExportFormat = DefaultExportFormat.pdf;
  bool _includeTimestampInFilename = true;
  bool _notifySubmissions = true;
  bool _notifyStageForwarded = true;
  bool _notifyReturnedRejected = true;
  bool _notifyFinalApproved = true;
  bool _notifyPayroll = true;
  bool _notifyCutoffReminders = true;
  bool _notifyAttendance = true;
  bool _soundEffects = true;

  DefaultDtrPeriod get defaultDtrPeriod => _defaultDtrPeriod;
  bool get autoFillArFromMeet => _autoFillArFromMeet;
  DefaultExportFormat get defaultExportFormat => _defaultExportFormat;
  bool get includeTimestampInFilename => _includeTimestampInFilename;
  bool get notifySubmissions => _notifySubmissions;
  bool get notifyStageForwarded => _notifyStageForwarded;
  bool get notifyReturnedRejected => _notifyReturnedRejected;
  bool get notifyFinalApproved => _notifyFinalApproved;
  bool get notifyPayroll => _notifyPayroll;
  bool get notifyCutoffReminders => _notifyCutoffReminders;
  bool get notifyAttendance => _notifyAttendance;
  bool get soundEffects => _soundEffects;

  bool allowsNotificationType(String type) {
    if (type == 'ar_forwarded') return _notifyStageForwarded;
    if (type == 'ar_returned' || type == 'ar_rejected') {
      return _notifyReturnedRejected;
    }
    if (type == 'ar_approved') return _notifyFinalApproved;
    if (type.startsWith('ar_')) return _notifySubmissions;
    if (type.startsWith('payroll_')) return _notifyPayroll;
    if (type == 'cutoff_reminder') return _notifyCutoffReminders;
    if (type == 'attendance_alert') return _notifyAttendance;
    return true;
  }

  /// Computes the initial (monthKey `YYYY-MM`, isFirstHalf) for [now]
  /// according to [defaultDtrPeriod].
  ({String monthKey, bool isFirstHalf}) initialPeriodFor(DateTime now) {
    final isCurrentFirst = now.day <= 15;
    if (_defaultDtrPeriod == DefaultDtrPeriod.current) {
      return (
        monthKey: '${now.year}-${now.month.toString().padLeft(2, '0')}',
        isFirstHalf: isCurrentFirst,
      );
    }
    if (!isCurrentFirst) {
      return (
        monthKey: '${now.year}-${now.month.toString().padLeft(2, '0')}',
        isFirstHalf: true,
      );
    }
    final prevMonth = DateTime(now.year, now.month - 1, 1);
    return (
      monthKey:
          '${prevMonth.year}-${prevMonth.month.toString().padLeft(2, '0')}',
      isFirstHalf: false,
    );
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedPeriod = prefs.getString(_defaultDtrPeriodKey);
      if (savedPeriod != null) {
        final match = DefaultDtrPeriod.values.where(
          (e) => e.name == savedPeriod,
        );
        if (match.isNotEmpty) _defaultDtrPeriod = match.first;
      }

      _autoFillArFromMeet =
          prefs.getBool(_autoFillArFromMeetKey) ?? _autoFillArFromMeet;

      final savedFormat = prefs.getString(_defaultExportFormatKey);
      if (savedFormat != null) {
        final match = DefaultExportFormat.values.where(
          (e) => e.name == savedFormat,
        );
        if (match.isNotEmpty) _defaultExportFormat = match.first;
      }

      _includeTimestampInFilename =
          prefs.getBool(_includeTimestampKey) ?? _includeTimestampInFilename;
      _notifySubmissions =
          prefs.getBool(_notifySubmissionsKey) ?? _notifySubmissions;
      _notifyStageForwarded =
          prefs.getBool(_notifyStageForwardedKey) ?? _notifyStageForwarded;
      _notifyReturnedRejected =
          prefs.getBool(_notifyReturnedRejectedKey) ?? _notifyReturnedRejected;
      _notifyFinalApproved =
          prefs.getBool(_notifyFinalApprovedKey) ?? _notifyFinalApproved;
      _notifyPayroll = prefs.getBool(_notifyPayrollKey) ?? _notifyPayroll;
      _notifyCutoffReminders =
          prefs.getBool(_notifyCutoffRemindersKey) ?? _notifyCutoffReminders;
      _notifyAttendance =
          prefs.getBool(_notifyAttendanceKey) ?? _notifyAttendance;
      _soundEffects = prefs.getBool(_soundEffectsKey) ?? _soundEffects;

      notifyListeners();
    } catch (e) {
      debugPrint('AppPreferencesService.load failed: $e');
    }
  }

  Future<void> setDefaultDtrPeriod(DefaultDtrPeriod value) async {
    if (value == _defaultDtrPeriod) return;
    _defaultDtrPeriod = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_defaultDtrPeriodKey, value.name);
    } catch (e) {
      debugPrint('AppPreferencesService.setDefaultDtrPeriod failed: $e');
    }
  }

  Future<void> setAutoFillArFromMeet(bool value) async {
    if (value == _autoFillArFromMeet) return;
    _autoFillArFromMeet = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoFillArFromMeetKey, value);
    } catch (e) {
      debugPrint('AppPreferencesService.setAutoFillArFromMeet failed: $e');
    }
  }

  Future<void> setDefaultExportFormat(DefaultExportFormat value) async {
    if (value == _defaultExportFormat) return;
    _defaultExportFormat = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_defaultExportFormatKey, value.name);
    } catch (e) {
      debugPrint('AppPreferencesService.setDefaultExportFormat failed: $e');
    }
  }

  Future<void> setIncludeTimestampInFilename(bool value) async {
    if (value == _includeTimestampInFilename) return;
    _includeTimestampInFilename = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_includeTimestampKey, value);
    } catch (e) {
      debugPrint(
        'AppPreferencesService.setIncludeTimestampInFilename failed: $e',
      );
    }
  }

  Future<void> setNotifySubmissions(bool value) async {
    if (value == _notifySubmissions) return;
    _notifySubmissions = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_notifySubmissionsKey, value);
    } catch (e) {
      debugPrint('AppPreferencesService.setNotifySubmissions failed: $e');
    }
  }

  Future<void> setNotifyStageForwarded(bool value) async {
    if (value == _notifyStageForwarded) return;
    _notifyStageForwarded = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_notifyStageForwardedKey, value);
    } catch (e) {
      debugPrint('AppPreferencesService.setNotifyStageForwarded failed: $e');
    }
  }

  Future<void> setNotifyReturnedRejected(bool value) async {
    if (value == _notifyReturnedRejected) return;
    _notifyReturnedRejected = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_notifyReturnedRejectedKey, value);
    } catch (e) {
      debugPrint('AppPreferencesService.setNotifyReturnedRejected failed: $e');
    }
  }

  Future<void> setNotifyFinalApproved(bool value) async {
    if (value == _notifyFinalApproved) return;
    _notifyFinalApproved = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_notifyFinalApprovedKey, value);
    } catch (e) {
      debugPrint('AppPreferencesService.setNotifyFinalApproved failed: $e');
    }
  }

  Future<void> setNotifyCutoffReminders(bool value) async {
    if (value == _notifyCutoffReminders) return;
    _notifyCutoffReminders = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_notifyCutoffRemindersKey, value);
    } catch (e) {
      debugPrint('AppPreferencesService.setNotifyCutoffReminders failed: $e');
    }
  }

  Future<void> setNotifyPayroll(bool value) async {
    if (value == _notifyPayroll) return;
    _notifyPayroll = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_notifyPayrollKey, value);
    } catch (e) {
      debugPrint('AppPreferencesService.setNotifyPayroll failed: $e');
    }
  }

  Future<void> setNotifyAttendance(bool value) async {
    if (value == _notifyAttendance) return;
    _notifyAttendance = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_notifyAttendanceKey, value);
    } catch (e) {
      debugPrint('AppPreferencesService.setNotifyAttendance failed: $e');
    }
  }

  Future<void> setSoundEffects(bool value) async {
    if (value == _soundEffects) return;
    _soundEffects = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_soundEffectsKey, value);
    } catch (e) {
      debugPrint('AppPreferencesService.setSoundEffects failed: $e');
    }
  }
}

/// Exposes [AppPreferencesService] down the widget tree.
class AppPreferencesScope extends InheritedNotifier<AppPreferencesService> {
  const AppPreferencesScope({
    super.key,
    required AppPreferencesService preferences,
    required super.child,
  }) : super(notifier: preferences);

  static AppPreferencesService of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<AppPreferencesScope>();
    return scope?.notifier ?? AppPreferencesService();
  }
}
