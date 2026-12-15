import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/attendance_transaction.dart';
import '../models/ar_item.dart';
import '../models/dtr_entry.dart';
import '../models/report_item.dart';
import '../models/status.dart';
import '../models/workflow_stage.dart';
import '../services/ar_service.dart';
import '../services/auth_service.dart';
import '../services/history_service.dart';
import '../services/dtr_export_service.dart';
import '../services/dtr_service.dart';
import '../services/app_env.dart';
import '../services/meet_service.dart';
import '../models/meet_item.dart';

class ArPeriodAlreadySubmitted implements Exception {
  final String period;
  const ArPeriodAlreadySubmitted(this.period);

  @override
  String toString() => 'An AR has already been submitted for $period.';
}

class DtrPreviewData {
  final List<AttendanceTransaction> punches;
  final DtrExportResult document;
  final String facultyName;
  final String facultyNumber;
  final String college;

  const DtrPreviewData({
    required this.punches,
    required this.document,
    required this.facultyName,
    required this.facultyNumber,
    required this.college,
  });
}

/// Single source of truth for reports. Fetches
/// `GET {SERVER_URL}/reports/mobile?offset=&limit=` with the backend JWT from
/// [AuthService], converts each payload into a [ReportItem] and loads its ARs
/// into [ArService].
class ReportsStore extends ChangeNotifier {
  static final ReportsStore _instance = ReportsStore._();
  factory ReportsStore() => _instance;
  ReportsStore._();

  static const _pageSize = 20;

  /// AR-AP-STG-1..4
  static const stageLabels = ['Pending', 'Department', 'HR', 'Accounting'];
  static String stageLabel(int stage) =>
      stage == 0 ? 'Not submitted' : stageLabels[stage - 1];

  /// Set once, before runApp, with the SAME instance that signs in:
  /// `ReportsStore().auth = authService;`
  AuthService? auth;

  List<ReportItem> _reports = const [];
  List<ReportItem> _weeklyCache = const [];
  final Map<String, int> _stageNo = {};
  final Map<String, List<DtrEntry>> _dtr = {};
  final Map<String, String> _periodMonths = {};
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _offset = 0;
  String? _error;

  List<ReportItem> get reports => _reports;
  bool get loading => _loading;
  bool get loadingMore => _loadingMore;
  bool get hasMore => _hasMore;
  String? get error => _error;

  /// Backend stage of a report: 1 pending, 2 department, 3 HR, 4 accounting.
  int stageOf(ReportItem r) {
    final arCount = ArService().forReport(r).length;
    final dtrCount = dtrEntriesOf(r).length;
    if (arCount == 0 && dtrCount == 0 && r.dtrStatus == null) return 0;
    if (r.stages.isNotEmpty) {
      return r.activeStageNumber;
    }
    return _stageNo[r.id] ?? 1;
  }

  String stageNameOf(ReportItem r) {
    final s = stageOf(r);
    if (s == 0) return 'Not submitted';
    if (r.isDisapproved) return 'Disapproved';
    return r.activeStageName;
  }

  /// Daily DTR rows of a report, oldest first.
  List<DtrEntry> dtrEntriesOf(ReportItem r) => _dtr[r.id] ?? const [];

  ReportItem? byId(String id) {
    for (final r in _reports) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// Reloads from the first page.
  Future<void> load() => _fetch(reset: true);

  /// Appends the next page.
  Future<void> loadMore() {
    if (!_hasMore || _reports.isEmpty) return Future.value();
    return _fetch(reset: false);
  }

  /// `PATCH {SERVER_URL}/reports/mobile/payroll?report_id=<id>`
  /// Marks the report's payroll as received. Throws on failure.
  Future<void> markPayrollReceived(String reportId) async {
    final base = AppEnv.serverUrl;
    if (base.isEmpty) {
      throw StateError('SERVER_URL is not set in .env');
    }
    final a = auth;
    final token = a?.token;
    if (a == null || token == null || token.isEmpty) {
      throw Exception('Not signed in.');
    }

    final uri = Uri.parse(
      '${base.replaceAll(RegExp(r'/+$'), '')}/reports/mobile/payroll',
    ).replace(queryParameters: {'report_id': reportId});

    final res = await http
        .patch(
          uri,
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
            ...{'Authorization': 'Bearer $token'},
            ...{'Authorization': 'Bearer $token'},
          },
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode == 401) {
      await a.signOut();
      throw Exception('Session expired. Please sign in again.');
    }

    Object? body;
    try {
      body = jsonDecode(res.body);
    } catch (_) {}

    final failed =
        body is Map && (body['ok'] == false || body['status'] == 'failure');
    if (res.statusCode >= 300 || failed) {
      final msg = body is Map
          ? (body['error'] ?? body['message'] ?? 'unknown')
          : 'status ${res.statusCode}';
      throw Exception('Could not update payroll: $msg');
    }

    // Patch locally so the UI updates without refetching pages.
    final i = _reports.indexWhere((r) => r.id == reportId);
    if (i != -1) {
      final r = _reports[i];
      _reports = [..._reports]
        ..[i] = ReportItem(
          id: r.id,
          periodLabel: r.periodLabel,
          stage: r.stage,
          dtrStage: r.dtrStage,
          dtrStatus: r.dtrStatus,
          updatedAt: r.updatedAt,
          rejectionRemarks: r.rejectionRemarks,
          professorName: r.professorName,
          professorId: r.professorId,
          department: r.department,
          position: r.position,
          shiftDate: r.shiftDate,
          reportNarrative: r.reportNarrative,
          dtrTally: r.dtrTally,
          arTaskTally: r.arTaskTally,
          payrollStatus: PayrollStatus.received,
          payrollAvailableAt: r.payrollAvailableAt,
          payrollReceivedAt: r.payrollReceivedAt,
          periodStart: r.periodStart,
          periodEnd: r.periodEnd,
          stages: r.stages,
          isPastFlow: r.isPastFlow,
          currentStageIndex: r.currentStageIndex,
          currentStageLabel: r.currentStageLabel,
          dtrStages: r.dtrStages,
          dtrIsPastFlow: r.dtrIsPastFlow,
          dtrCurrentStageIndex: r.dtrCurrentStageIndex,
          dtrCurrentStageLabel: r.dtrCurrentStageLabel,
        );
      notifyListeners();
    }
  }

  /// Submits every DTR row in [report]'s payroll period for review.
  Future<void> submitDtrMonth(ReportItem report) async {
    final entries = dtrEntriesOf(report);
    if (entries.isEmpty) {
      throw Exception('There are no DTR records for ${report.periodLabel}.');
    }
    final year = report.periodStart?.year ?? report.shiftDate.year;
    final month = report.periodStart?.month ?? report.shiftDate.month;
    final isFirstHalf =
        report.periodLabel.toUpperCase().contains(' I') ||
        report.periodStart?.day == 1;
    final firstDay = report.periodStart ?? DateTime(year, month, 1);
    final lastDay =
        report.periodEnd ??
        (isFirstHalf
            ? DateTime(year, month, 15)
            : DateTime(year, month + 1, 0));
    await submitDtrPeriod(
      periodStart: firstDay,
      periodEnd: lastDay,
      periodLabel: report.periodLabel,
    );
  }

  /// Finds the signed-in professor's DTR for this half-month.
  Future<Map?> findDtrSubmission(String periodLabel, String startDate) async {
    final base = AppEnv.serverUrl;
    if (base.isEmpty) {
      throw StateError('SERVER_URL is not set in .env');
    }
    final a = auth;
    final token = a?.token;
    if (a == null || token == null || token.isEmpty) {
      throw Exception('Not signed in.');
    }

    final uri = Uri.parse('${base.replaceAll(RegExp(r'/+$'), '')}/audit')
        .replace(queryParameters: {'email': a.user?.email ?? ''});
    final response = await http
        .get(
          uri,
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await a.signOut();
      throw Exception('Session expired. Please sign in again.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        'Could not check previous DTR submissions (${response.statusCode}).',
      );
    }

    final body = jsonDecode(response.body);
    final payload = body is Map && body.containsKey('data') ? body['data'] : body;
    final logs = payload is Map ? payload['logs'] : payload;
    if (logs is! List) throw const FormatException('Unable to read DTR submission history.');
    final start = DateTime.parse(startDate);
    final dateLabel = '${_monthName(start.month).substring(0, 3)} ${start.day}, ${start.year}';
    for (final entry in logs.whereType<Map>()) {
      final record = entry['record'];
      if (entry['type'] == 'DTR' &&
          record is Map &&
          (record['periodStart'] != null
              ? record['periodStart'] == startDate
              : record['period'] == periodLabel ||
                  record['period'].toString().split(RegExp(r'\s+[–-]\s+')).first == dateLabel)) {
        return entry;
      }
    }
    return null;
  }

  /// Builds the same filled DTR document that is attached during submission.
  Future<DtrPreviewData> buildDtrPreview({
    required DateTime periodStart,
    required DateTime periodEnd,
    required String periodLabel,
  }) async {
    final prepared = await _prepareDtrExport(
      periodStart: periodStart,
      periodEnd: periodEnd,
      periodLabel: periodLabel,
    );
    return prepared;
  }

  Future<DtrPreviewData> _prepareDtrExport({
    required DateTime periodStart,
    required DateTime periodEnd,
    required String periodLabel,
  }) async {
    final base = AppEnv.serverUrl;
    if (base.isEmpty) {
      throw StateError('SERVER_URL is not set in .env');
    }
    final a = auth;
    final token = a?.token;
    if (a == null || token == null || token.isEmpty) {
      throw Exception('Not signed in.');
    }
    String dateOnly(DateTime date) =>
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    final startDate = dateOnly(periodStart);
    final endDate = dateOnly(periodEnd);
    final punches = await DtrService().fetchTransactions(
      startDate: startDate,
      endDate: endDate,
    );
    if (punches.isEmpty) {
      throw Exception('No biometric transactions found for $periodLabel.');
    }

    final profile = await _dtrProfile(base, token, a);
    final facultyName = a.user?.name.toUpperCase() ?? 'FACULTY';
    final facultyNumber = a.user?.employeeId ?? '—';
    final college = profile['department']?.toString().trim().isNotEmpty == true
        ? profile['department'].toString().trim()
        : a.user?.department?.trim() ?? '';
    final campus = profile['default_campus']?.toString() ?? '';
    final document = await DtrExportService.build(
      auth: a,
      period: periodLabel,
      periodStart: startDate,
      facultyName: facultyName,
      facultyNumber: facultyNumber,
      college: college,
      campus: campus,
      punches: punches,
    );
    return DtrPreviewData(
      punches: punches,
      document: document,
      facultyName: facultyName,
      facultyNumber: facultyNumber,
      college: college,
    );
  }

  /// Submits DTR transactions, the filled DTR document, and review metadata.
  Future<void> submitDtrPeriod({
    required DateTime periodStart,
    required DateTime periodEnd,
    required String periodLabel,
    String? revisionId,
  }) async {
    final base = AppEnv.serverUrl;
    if (base.isEmpty) {
      throw StateError('SERVER_URL is not set in .env');
    }
    final a = auth;
    final token = a?.token;
    if (a == null || token == null || token.isEmpty) {
      throw Exception('Not signed in.');
    }

    final prepared = await _prepareDtrExport(
      periodStart: periodStart,
      periodEnd: periodEnd,
      periodLabel: periodLabel,
    );
    final punches = prepared.punches;
    final stage = await _dtrInitialStage(base, token, a);
    final facultyName = prepared.facultyName;
    final facultyNumber = prepared.facultyNumber;
    final college = prepared.college;
    final rows = DtrExportService.punchRows(punches);
    final export = prepared.document;
    String dateOnly(DateTime date) =>
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    final startDate = dateOnly(periodStart);
    final endDate = dateOnly(periodEnd);
    final reference = 'DTR-${DateTime.now().millisecondsSinceEpoch}';
    final now = DateTime.now();
    final nowText = now.toIso8601String();
    final punchCountLabel =
        '${punches.length} punch record${punches.length == 1 ? '' : 's'}';
    final reviewer = stage['role_name']?.toString().isNotEmpty == true
        ? stage['role_name'].toString()
        : stage['label'].toString();
    final stageKey = stage['stage_key'].toString();
    final stageLabel = stage['label'].toString();
    final stageOrder = _asInt(stage['stage_order'], 1);
    final payload = <String, Object?>{
      'id': revisionId ?? reference,
      'reference': reference,
      'is_revision': revisionId != null,
      'type': 'DTR',
      'period': periodLabel,
      'units': punchCountLabel,
      'submitted': now.toLocal().toString(),
      'status': 'Pending',
      'stage': stageLabel,
      'currentStage': stageLabel,
      'stage_key': stageKey,
      'approval_stage': stageKey,
      'stage_order': stageOrder,
      'email': a.user?.email,
      'facultyEmail': a.user?.email,
      'facultyName': facultyName,
      'facultyNumber': facultyNumber,
      'event': 'DTR submitted · $periodLabel',
      'periodStart': startDate,
      'periodEnd': endDate,
      'record': {
        'period': periodLabel,
        'reference': reference,
        'email': a.user?.email,
        'facultyEmail': a.user?.email,
        'facultyName': facultyName,
        'facultyNumber': facultyNumber,
        'college': college,
        'tables': [
          {
            'title': 'DTR Log Summary — $startDate – $endDate',
            'meta': '$punchCountLabel logged',
            'columns': const ['Date', 'Time In', 'Time Out', 'Hours'],
            'rows': rows,
          },
        ],
        'reviewer': reviewer,
        'reviewedAt': nowText,
        'remark': 'Received and queued for review.',
        'templateFields': export.templateFields,
        'exportFile': {
          'name': DtrExportService.fileName(facultyName, periodLabel),
          'mimetype': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          'content': base64Encode(export.bytes),
        },
      },
    };
    final uri = Uri.parse(
      '${base.replaceAll(RegExp(r'/+$'), '')}/professor/dtr-submissions',
    );
    final res = await http
        .post(
          uri,
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 401) {
      await a.signOut();
      throw Exception('Session expired. Please sign in again.');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      Object? body;
      try {
        body = jsonDecode(res.body);
      } catch (_) {}
      final message = body is Map
          ? (body['message'] ?? body['error'] ?? 'unknown')
          : 'status ${res.statusCode}';
      throw Exception('Could not submit DTR: $message');
    }

    await load();
  }

  Future<Map<String, Object?>> _dtrInitialStage(
    String base,
    String token,
    AuthService a,
  ) async {
    final fallback = <String, Object?>{
      'stage_key': 'DTR-AP-STG-1',
      'label': 'Checker',
      'role_name': 'Checker',
      'stage_order': 1,
    };
    final response = await http
        .get(
          Uri.parse('${base.replaceAll(RegExp(r'/+$'), '')}/approvals/stages')
              .replace(queryParameters: {'document_type': 'DTR'}),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await a.signOut();
      throw Exception('Session expired. Please sign in again.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return fallback;
    }
    final body = jsonDecode(response.body);
    final rawStages = body is List
        ? body
        : body is Map && body['data'] is List
        ? body['data'] as List
        : const [];
    final stages =
        rawStages.whereType<Map>().where((stage) {
          final type = stage['document_type']?.toString();
          return stage['is_active'] != false &&
              (type == null || type.isEmpty || type == 'DTR' || type == 'ALL');
        }).toList()..sort(
          (left, right) =>
              _asInt(left['stage_order'])
                  .compareTo(_asInt(right['stage_order'])),
        );
    if (stages.isEmpty) return fallback;
    final first = Map<String, dynamic>.from(stages.first);
    return {
      'stage_key': first['stage_key']?.toString() ?? fallback['stage_key'],
      'label': first['label']?.toString() ?? fallback['label'],
      'role_name': first['role_name']?.toString() ?? fallback['role_name'],
      'stage_order': _asInt(first['stage_order'], 1),
    };
  }

  Future<Map<String, dynamic>> _dtrProfile(
    String base,
    String token,
    AuthService a,
  ) async {
    final response = await http
        .get(
          Uri.parse('${base.replaceAll(RegExp(r'/+$'), '')}/users/me/profile'),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await a.signOut();
      throw Exception('Session expired. Please sign in again.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return const {};
    }
    final body = jsonDecode(response.body);
    if (body is Map && body['data'] is Map) {
      return Map<String, dynamic>.from(body['data'] as Map);
    }
    return body is Map ? Map<String, dynamic>.from(body) : const {};
  }

  int _asInt(Object? value, [int fallback = 0]) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? fallback;

  /// Submits completed Google Meet sessions as an AR for one payroll period.
  Future<void> submitArPeriod(ReportItem report) async {
    final base = AppEnv.serverUrl;
    if (base.isEmpty) {
      throw StateError('SERVER_URL is not set in .env');
    }
    final a = auth;
    final token = a?.token;
    if (a == null || token == null || token.isEmpty) {
      throw Exception('Not signed in.');
    }

    final meetService = MeetService();
    meetService.auth = a;
    if (meetService.items.isEmpty && !meetService.loading) {
      await meetService.load();
    }
    if (meetService.error != null) {
      throw Exception(meetService.error);
    }

    final start =
        report.periodStart ??
        DateTime(report.shiftDate.year, report.shiftDate.month, 1);
    final end =
        report.periodEnd ??
        (start.day <= 15
            ? DateTime(start.year, start.month, 15)
            : DateTime(start.year, start.month + 1, 0));

    final sessions = meetService.items.where((item) {
      final date = _meetDate(item);
      return date != null &&
          !date.isBefore(DateTime(start.year, start.month, start.day)) &&
          !date.isAfter(DateTime(end.year, end.month, end.day));
    }).toList();

    if (sessions.isEmpty) {
      throw Exception(
        'No completed Google Meet sessions found for ${report.periodLabel}.',
      );
    }

    String dateOnly(DateTime date) =>
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';

    final reference = 'AR-${DateTime.now().millisecondsSinceEpoch}';
    final period = report.periodLabel;
    final now = DateTime.now().toIso8601String();
    final facultyName = a.user?.name ?? 'Faculty';
    final facultyNumber = a.user?.employeeId ?? '—';
    final combinedTopics = sessions
        .map(
          (item) =>
              '${item.course}: ${item.overview.isNotEmpty ? item.overview : item.title}',
        )
        .join(' · ');
    final combinedTasks = sessions
        .map(
          (item) =>
              '${item.course}: ${item.actions.isEmpty ? 'Lecture and Discussion, Activity' : item.actions.map((action) => action.task).join(', ')}',
        )
        .join(' · ');

    final tables = [
      for (final item in sessions)
        () {
          final date = _meetDate(item);
          final courseText = item.course.trim();
          final codeMatch = RegExp(
            r'([A-Z]{2,10}\s*-?\s*\d+[A-Z]*)',
            caseSensitive: true,
          ).firstMatch(courseText);
          final code =
              codeMatch?.group(1)?.replaceAll(RegExp(r'\s+'), ' ') ??
              courseText.split(RegExp(r'\s+')).firstOrNull ??
              'COURSE';
          final title = courseText
              .replaceFirst(
                RegExp(r'^[A-Z]{2,10}\s*-?\s*\d+[A-Z]*\s*[—:-]?\s*'),
                '',
              )
              .trim();
          final heldDate = date == null
              ? ''
              : '${_monthName(date.month)} ${date.day}, ${date.year}';
          final time = item.time.trim();
          final shiftTime = time.isNotEmpty ? time : '08:00 AM–11:00 AM';

          return <String, Object?>{
            'title': title.isNotEmpty ? '$code — $title' : code,
            'meta': heldDate,
            'datesHeld': heldDate,
            'topics': item.overview.isNotEmpty ? item.overview : item.title,
            'tasks': item.actions.isEmpty
                ? 'Lecture and Discussion, Activity'
                : item.actions.map((action) => action.task).join(', '),
            'columns': [
              'Code',
              'Program, Year & Section',
              'Units',
              'Days',
              'Time',
              'Campus',
            ],
            'rows': [
              [
                code,
                'BSIT',
                3,
                date == null ? '' : _dayName(date.weekday),
                shiftTime,
                'CONGRESS',
              ],
            ],
          };
        }(),
    ];

    final payload = {
      'id': reference,
      'reference': reference,
      'is_revision': false,
      'type': 'AR',
      'period': period,
      'periodStart': dateOnly(start),
      'periodEnd': dateOnly(end),
      'units': '${sessions.length} course${sessions.length == 1 ? '' : 's'}',
      'submitted': now,
      'status': 'Pending',
      'stage': 'Checker',
      'currentStage': 'Checker',
      'stage_key': 'AR-AP-STG-1',
      'approval_stage': 'AR-AP-STG-1',
      'stage_order': 1,
      'email': a.user?.email,
      'facultyEmail': a.user?.email,
      'facultyName': facultyName,
      'facultyNumber': facultyNumber,
      'event': 'AR submitted · $period',
      'record': {
        'id': null,
        'report_id': null,
        'period': period,
        'reference': reference,
        'email': a.user?.email,
        'facultyEmail': a.user?.email,
        'facultyName': facultyName,
        'facultyNumber': facultyNumber,
        'college': 'COLLEGE OF LIBERAL ARTS AND SCIENCES',
        'tables': tables,
        'topics': combinedTopics.isNotEmpty
            ? combinedTopics
            : 'Course instruction',
        'tasks': combinedTasks.isNotEmpty
            ? combinedTasks
            : 'Lecture and Discussion, Activity',
        'notes': 'Submitted from ARIS Mobile.',
        'reviewer': 'Faculty Checker',
        'reviewedAt': now,
        'remark': 'Received and queued for review.',
      },
    };

    await submitArPayload(payload);
  }

  Future<Set<String>> activeArPeriods() async {
    final session = auth;
    final token = session?.token;
    if (session == null || token == null || token.isEmpty) throw Exception('Not signed in.');
    final base = AppEnv.serverUrl.replaceAll(RegExp(r'/+$'), '');
    final response = await http.get(
      Uri.parse('$base/professor/accomplishment-reports/active-periods'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 404) {
      if (session.user?.email.trim().isNotEmpty != true) {
        throw Exception('Sign in again to check your submitted AR periods.');
      }
      final history = await HistoryService.fetch(session);
      final periods = <String>{};
      const returned = {'rejected', 'returned', 'disapproved', 'declined'};
      for (final report in history) {
        if (report.type != 'AR' || returned.contains(report.status.trim().toLowerCase())) continue;
        final parts = RegExp(r'^([A-Za-z]+)\s+(\d{4})\s+(II?)$', caseSensitive: false)
            .firstMatch(report.period.trim());
        if (parts == null) throw Exception('Unable to identify the period of a submitted AR.');
        final month = List.generate(12, (i) => _monthName(i + 1).toLowerCase())
            .indexOf(parts[1]!.toLowerCase()) + 1;
        if (month == 0) throw Exception('Unable to identify the month of a submitted AR.');
        final day = parts[3]!.toUpperCase() == 'I' ? '01' : '16';
        periods.add('${parts[2]}-${month.toString().padLeft(2, '0')}-$day');
      }
      return periods;
    }
    if (response.statusCode == 401) {
      await auth?.signOut();
      throw Exception('Session expired. Please sign in again.');
    }
    if (response.statusCode != 200) {
      throw Exception('Unable to check submitted AR periods. Please try again.');
    }
    return (jsonDecode(response.body) as List).cast<String>().toSet();
  }

  /// Submits an Accomplishment Report payload to
  /// `POST /professor/accomplishment-reports` and reloads reports.
  Future<void> submitArPayload(Map<String, Object?> payload) async {
    final base = AppEnv.serverUrl;
    if (base.isEmpty) {
      throw StateError('SERVER_URL is not set in .env');
    }
    final a = auth;
    final token = a?.token;
    if (a == null || token == null || token.isEmpty) {
      throw Exception('Not signed in.');
    }

    final isNew = payload['is_revision'] != true;
    final period = payload['period'].toString();
    if (isNew && (await activeArPeriods()).contains(payload['periodStart'])) {
      throw ArPeriodAlreadySubmitted(period);
    }
    final uri = Uri.parse(
      '${base.replaceAll(RegExp(r'/+$'), '')}/professor/accomplishment-reports',
    );
    final res = await http
        .post(
          uri,
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode == 401) {
      await a.signOut();
      throw Exception('Session expired. Please sign in again.');
    }

    if (isNew && res.statusCode == 409) throw ArPeriodAlreadySubmitted(period);
    Object? body;
    try {
      body = jsonDecode(res.body);
    } catch (_) {}
    if (res.statusCode < 200 || res.statusCode >= 300 || (body is Map && body['ok'] == false)) {
      final message = body is Map
          ? (body['message'] ?? body['error'] ?? 'unknown')
          : 'status ${res.statusCode}';
      throw Exception('Could not submit AR: $message');
    }

    await load();
  }

  Future<void> _fetch({required bool reset}) async {
    if (_loading || _loadingMore) return;
    if (reset) {
      _loading = true;
    } else {
      _loadingMore = true;
    }
    _error = null;
    notifyListeners();

    try {
      final base = AppEnv.serverUrl;
      if (base.isEmpty) {
        throw StateError('SERVER_URL is not set in .env');
      }

      final a = auth;
      if (a == null) {
        throw StateError('ReportsStore.auth was never set (wiring issue)');
      }
      final token = a.token;
      if (token == null || token.isEmpty) {
        throw StateError(
          'Not signed in (auth status: ${a.status.name}, user: ${a.user != null})',
        );
      }

      final uri =
          Uri.parse('${base.replaceAll(RegExp(r'/+$'), '')}/reports/mobile')
              .replace(
                queryParameters: {
                  'offset': '${reset ? 0 : _offset}',
                  'limit': '$_pageSize',
                },
              );

      final res = await http
          .get(
            uri,
            headers: {
              'Accept': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 401) {
        await a.signOut();
        throw Exception('Session expired. Please sign in again.');
      }
      if (res.statusCode != 200) {
        throw Exception('Server responded ${res.statusCode}');
      }

      final body = jsonDecode(res.body);

      // Backend ErrorHandler shape: {status, ok: false, code, error, data}
      if (body is Map && (body['ok'] == false || body['status'] == 'failure')) {
        throw Exception(
          'Server error ${body['code'] ?? ''}: '
          '${body['error'] ?? body['message'] ?? 'unknown'}',
        );
      }
      final rows = _extractRows(body);
      debugPrint(
        '[ReportsStore] offset=${reset ? 0 : _offset} rows=${rows.length}',
      );

      final parsed = [
        for (final row in rows) _parse(Map<String, dynamic>.from(row as Map)),
      ];

      if (reset) {
        _weeklyCache = parsed;
        _reports = _groupByPeriod(parsed);
        _offset = rows.length;
      } else {
        final known = _weeklyCache.map((r) => r.id).toSet();
        _weeklyCache = [
          ..._weeklyCache,
          ...parsed.where((r) => !known.contains(r.id)),
        ];
        _reports = _groupByPeriod(_weeklyCache);
        _offset += rows.length;
      }
      _hasMore = rows.length >= _pageSize;
    } catch (e, st) {
      debugPrint('[ReportsStore] $e\n$st');
      _error = e.toString();
    } finally {
      _loading = false;
      _loadingMore = false;
      notifyListeners();
    }
  }

  List<ReportItem> _groupByPeriod(List<ReportItem> reports) {
    final grouped = <String, List<ReportItem>>{};
    for (final report in reports) {
      final period = _periodKey(report);
      grouped.putIfAbsent(period, () => []).add(report);
    }

    final now = DateTime.now();
    final curYm =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';
    grouped.putIfAbsent('$curYm-I', () => <ReportItem>[]);
    grouped.putIfAbsent('$curYm-II', () => <ReportItem>[]);

    final periods = <ReportItem>[];
    for (final entry in grouped.entries) {
      final periodId = 'period-${entry.key}';
      final range = _periodRange(entry.key);
      final defaultDate = range.$1;

      if (entry.value.isEmpty) {
        final activeReport = ReportItem(
          id: periodId,
          periodLabel: _periodLabel(entry.key),
          stage: PipelineStage.notSubmitted,
          dtrStage: 1,
          dtrStatus: null,
          updatedAt: defaultDate,
          rejectionRemarks: null,
          professorName: auth?.user?.name ?? 'Faculty',
          professorId: auth?.user?.id ?? '',
          department: auth?.user?.department ?? '—',
          position: auth?.user?.position ?? '—',
          shiftDate: defaultDate,
          reportNarrative: '',
          dtrTally: 0.0,
          arTaskTally: 0,
          payrollStatus: PayrollStatus.notAvailable,
          periodStart: range.$1,
          periodEnd: range.$2,
        );
        _periodMonths[periodId] = entry.key;
        _dtr.putIfAbsent(periodId, () => const []);
        periods.add(activeReport);
        continue;
      }

      final items = List<ReportItem>.from(entry.value)
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      final latest = items.first;
      final ars = <ArItem>[];
      final dtr = <DtrEntry>[];
      for (final item in items) {
        ars.addAll(ArService().forReport(item));
        dtr.addAll(
          dtrEntriesOf(item).where(
            (e) => !e.date.isBefore(range.$1) && !e.date.isAfter(range.$2),
          ),
        );
      }
      final rejectedItem = items
          .where((r) => r.stage == PipelineStage.rejected)
          .firstOrNull;
      final stage = rejectedItem != null
          ? PipelineStage.rejected
          : latest.stage;
      final rejectionRemarks =
          rejectedItem?.rejectionRemarks ?? latest.rejectionRemarks;
      final payrollStatus = rejectedItem != null
          ? PayrollStatus.disapproved
          : latest.payrollStatus;

      final periodReport = ReportItem(
        id: periodId,
        periodLabel: _periodLabel(entry.key),
        stage: stage,
        dtrStage: latest.dtrStage,
        dtrStatus: latest.dtrStatus,
        updatedAt: latest.updatedAt,
        rejectionRemarks: rejectionRemarks,
        professorName: latest.professorName,
        professorId: latest.professorId,
        department: latest.department,
        position: latest.position,
        shiftDate: range.$1,
        reportNarrative: latest.reportNarrative,
        dtrTally: items.fold(0.0, (sum, r) => sum + r.dtrTally),
        arTaskTally: ars.length,
        payrollStatus: payrollStatus,
        payrollAvailableAt: latest.payrollAvailableAt,
        payrollReceivedAt: latest.payrollReceivedAt,
        periodStart: range.$1,
        periodEnd: range.$2,
        stages: latest.stages,
        isPastFlow: latest.isPastFlow,
        currentStageIndex: latest.currentStageIndex,
        currentStageLabel: latest.currentStageLabel,
        dtrStages: latest.dtrStages,
        dtrIsPastFlow: latest.dtrIsPastFlow,
        dtrCurrentStageIndex: latest.dtrCurrentStageIndex,
        dtrCurrentStageLabel: latest.dtrCurrentStageLabel,
      );
      _periodMonths[periodId] = entry.key;
      ArService().setForReport(periodId, ars);
      _dtr[periodId] = dtr;
      periods.add(periodReport);
    }
    periods.sort((a, b) => b.periodStart!.compareTo(a.periodStart!));
    return periods;
  }

  String _monthKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}';

  String _periodKey(ReportItem report) {
    final mapped = _periodMonths[report.id];
    if (mapped != null) return mapped;
    final periodStart = report.periodStart ?? report.shiftDate;
    final month = _monthKey(periodStart);
    final half =
        periodStart.day <= 15 || report.periodLabel.toUpperCase().contains(' I')
        ? 'I'
        : 'II';
    return '$month-$half';
  }

  (DateTime, DateTime) _periodRange(String key) {
    final parts = key.split('-');
    final year = int.tryParse(parts[0]) ?? DateTime.now().year;
    final month = int.tryParse(parts[1]) ?? DateTime.now().month;
    final firstHalf = parts.length < 3 || parts[2] == 'I';
    final start = DateTime(year, month, firstHalf ? 1 : 16);
    final end = firstHalf
        ? DateTime(year, month, 15)
        : DateTime(year, month + 1, 0);
    return (start, end);
  }

  String _periodLabel(String key) {
    final parts = key.split('-');
    final year = int.tryParse(parts[0]) ?? DateTime.now().year;
    final month = int.tryParse(parts[1]) ?? DateTime.now().month;
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final half = parts.length > 2 ? parts[2] : 'I';
    return '${months[month - 1]} $year $half';
  }

  DateTime? _meetDate(MeetItem item) {
    final iso = DateTime.tryParse(item.date);
    if (iso != null) return iso.toLocal();

    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final match = RegExp(r'([A-Za-z]+)\s+(\d{1,2}),?\s+(\d{4})')
        .firstMatch(item.date);
    if (match == null) return null;
    final month = months.indexWhere(
      (name) => name.toLowerCase() == match.group(1)!.toLowerCase(),
    );
    if (month < 0) return null;
    return DateTime(
      int.parse(match.group(3)!),
      month + 1,
      int.parse(match.group(2)!),
    );
  }

  String _monthName(int month) {
    const names = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return names[month - 1];
  }

  String _dayName(int weekday) {
    const names = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    return names[weekday - 1];
  }

  // ---- parsing ------------------------------------------------------------

  /// Finds the list of reports whether the body is a bare list or wrapped,
  /// e.g. `{data: [...]}` or `{data: {reports: [...]}}`.
  List _extractRows(Object? body) {
    if (body is List) return body;
    if (body is Map) {
      for (final key in const ['data', 'reports', 'items', 'results']) {
        final v = body[key];
        if (v is List) return v;
        if (v is Map) {
          try {
            return _extractRows(v);
          } on FormatException {
            // try the next key
          }
        }
      }
      if (body.containsKey('periodLabel')) return [body];
    }
    throw FormatException(
      'Unexpected response shape: '
      '${body is Map ? 'keys ${body.keys.toList()}' : body.runtimeType}',
    );
  }

  /// 'AR-AP-STG-2' -> 2
  int _stageNumber(String code) =>
      int.tryParse(RegExp(r'(\d+)$').firstMatch(code)?.group(1) ?? '') ?? 1;

  /// Backend stage code -> pipeline stage. Adjust to match your backend.
  PipelineStage _pipelineStage(int n) => switch (n) {
    1 => PipelineStage.submitted,
    2 => PipelineStage.department,
    3 => PipelineStage.hr,
    _ => PipelineStage.accounting,
  };

  String _hm(String t) => t.length >= 5 ? t.substring(0, 5) : t;

  /// '13:30' / '13:30:00' -> '1:30 PM'
  String? _ampm(Object? v) {
    final t = _s(v);
    if (t.isEmpty) return null;
    final p = t.split(':');
    final h = int.tryParse(p[0]);
    if (h == null) return t;
    final m = p.length > 1 ? p[1].padLeft(2, '0') : '00';
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '$h12:$m ${h < 12 ? 'AM' : 'PM'}';
  }

  DtrEntry _dtrEntry(Map<String, dynamic> e, DateTime fallback) => DtrEntry(
    date: _dt(e['date'], fallback),
    timeIn: _ampm(e['time_in']),
    timeOut: _ampm(e['time_out']),
    status: DtrDayStatus.values.firstWhere(
      (s) => s.name == e['status'],
      orElse: () => DtrDayStatus.present,
    ),
  );

  bool _b(Object? v) => v == true || '$v'.toLowerCase() == 'true';

  String _s(Object? v, [String fallback = '']) => v?.toString() ?? fallback;
  int _i(Object? v, [int fallback = 0]) =>
      v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? fallback;
  double _d(Object? v, [double fallback = 0]) =>
      v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? fallback;
  DateTime _dt(Object? v, DateTime fallback) =>
      DateTime.tryParse('${v ?? ''}')?.toLocal() ?? fallback;

  ReportItem _parse(Map<String, dynamic> j) {
    final id = _s(j['id']);
    final updatedAt = _dt(j['updatedAt'], DateTime.now());
    final periodStart = _dt(j['periodStart'], updatedAt);
    final periodEndFallback = periodStart.day <= 15
        ? DateTime(periodStart.year, periodStart.month, 15)
        : DateTime(periodStart.year, periodStart.month + 1, 0);
    final periodEnd = _dt(j['periodEnd'], periodEndFallback);
    final periodHalf = periodStart.day <= 15 ? 'I' : 'II';
    final periodKey = '${_monthKey(periodStart)}-$periodHalf';
    _periodMonths[id] = periodKey;

    final dynamic stagesRaw = j['stages'] ?? j['workflow_snapshot'];
    final List<WorkflowStage> stages = [];
    if (stagesRaw is List) {
      for (final s in stagesRaw) {
        if (s is Map) {
          stages.add(WorkflowStage.fromJson(Map<String, dynamic>.from(s)));
        }
      }
    }
    final isPastFlow = _b(j['isPastFlow'] ?? j['is_past_flow']);
    final currentStageIndex = _i(
      j['currentStageIndex'] ?? j['current_stage_index'],
      0,
    );
    final currentStageLabel = _s(j['current_stage'] ?? j['currentStage']);

    final dynamic dtrStagesRaw =
        j['dtr_stages'] ?? j['dtrStages'] ?? j['dtr_workflow_snapshot'];
    final List<WorkflowStage> dtrStages = [];
    if (dtrStagesRaw is List) {
      for (final s in dtrStagesRaw) {
        if (s is Map) {
          dtrStages.add(WorkflowStage.fromJson(Map<String, dynamic>.from(s)));
        }
      }
    }
    final dtrIsPastFlow = _b(j['dtr_isPastFlow'] ?? j['dtr_is_past_flow']);
    final dtrCurrentStageIndex = _i(
      j['dtrCurrentStageIndex'] ?? j['dtr_current_stage_index'],
      0,
    );
    final dtrCurrentStageLabel = _s(
      j['dtr_current_stage'] ?? j['dtrCurrentStage'],
    );

    final stageNo = stages.isNotEmpty
        ? (currentStageIndex + 1).clamp(1, stages.length)
        : _stageNumber(_s(j['stage'])).clamp(1, 4);
    _stageNo[id] = stageNo;

    final dtrStage = dtrStages.isNotEmpty
        ? (dtrCurrentStageIndex + 1).clamp(1, dtrStages.length)
        : _stageNumber(_s(j['dtr_approval_stage'] ?? j['dtrApprovalStage']))
              .clamp(1, 4);
    final dtrStageValue = _s(j['dtr_approval_stage'] ?? j['dtrApprovalStage']);
    final dtrStatusValue = _s(j['dtr_status'] ?? j['dtrStatus']);

    final arTally = j['arTally'] as Map?;
    final entries =
        ((j['arEntries'] as List?) ??
                (j['entries'] as List?) ??
                (arTally?['entries'] as List?) ??
                const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();

    // Backend sends no per-AR approvals: stages before the report's current
    // stage count as approved, the rest are pending.
    final defaultApprovalStages = ApprovalStage.values;
    final totalStageCount = stages.isNotEmpty
        ? stages.length
        : defaultApprovalStages.length;
    final approvedCount = (stageNo - 1).clamp(0, totalStageCount);

    final ars = <ArItem>[
      for (final e in entries)
        ArItem(
          id: _s(e['id']),
          reportId: id,
          course: _s(e['course']),
          code: _s(e['code']),
          program: _s(e['program']),
          year: _i(e['year']),
          section: _s(e['section']),
          units: _i(e['units']),
          day: _s(e['day']),
          shiftHours: _d(e['shift_hours']),
          shiftStart: _hm(_s(e['shift_start'])),
          shiftEnd: _hm(_s(e['shift_end'])),
          campus: _s(e['campus']),
          classDate: _dt(e['class_date'], updatedAt),
          topics: _s(e['topics']),
          description: _s(e['description']),
          submittedAt: _dt(e['created_at'], updatedAt),
          approvals: [
            for (var s = 0; s < totalStageCount; s++)
              if (s < approvedCount)
                ArApproval(
                  stage: s < defaultApprovalStages.length
                      ? defaultApprovalStages[s]
                      : ApprovalStage.accounting,
                  label: stages.isNotEmpty && s < stages.length
                      ? stages[s].label
                      : null,
                  decision: ApprovalDecision.approved,
                  decidedAt: updatedAt,
                )
              else
                ArApproval(
                  stage: s < defaultApprovalStages.length
                      ? defaultApprovalStages[s]
                      : ApprovalStage.accounting,
                  label: stages.isNotEmpty && s < stages.length
                      ? stages[s].label
                      : null,
                ),
          ],
        ),
    ];
    ArService().setForReport(id, ars);

    // dtrTally is now a plain number (hours); older/error shapes are a map.
    final dtr = j['dtrTally'];
    final dtrHours = dtr is Map
        ? ((dtr['ok'] != false && dtr['status'] != 'failure')
              ? _d(dtr['total_hours'])
              : 0.0)
        : _d(dtr);

    _dtr[id] = [
      for (final e in (j['dtrEntries'] as List?) ?? const [])
        _dtrEntry(Map<String, dynamic>.from(e as Map), updatedAt),
    ];

    final shiftDate = ars.isEmpty
        ? updatedAt
        : ars.map((a) => a.classDate).reduce((a, b) => a.isBefore(b) ? a : b);

    final subStatus = _s(j['submission_status'] ?? j['status']).toLowerCase();
    final isDisapproved =
        subStatus == 'disapproved' ||
        subStatus == 'rejected' ||
        dtrStatusValue.toLowerCase() == 'disapproved' ||
        dtrStatusValue.toLowerCase() == 'rejected' ||
        (_s(j['remarks']).toLowerCase().contains('disapprov') &&
            !_s(j['remarks']).toLowerCase().contains('resubmit'));

    final rejectionRemarks = isDisapproved
        ? (_s(j['submission_notes']).isNotEmpty
              ? _s(j['submission_notes'])
              : _s(j['remarks'], 'Returned for correction'))
        : null;

    // Disapproved reports are blocked from payroll; received wins over available;
    // neither means not available yet.
    final payrollStatus = isDisapproved
        ? PayrollStatus.disapproved
        : _b(j['payroll_received'])
        ? PayrollStatus.received
        : _b(j['payroll_availability'])
        ? PayrollStatus.available
        : PayrollStatus.notAvailable;

    final rawPeriodLabel = _s(j['periodLabel']);
    final normalizedPeriodLabel =
        rawPeriodLabel.toUpperCase().contains(' I') ||
            rawPeriodLabel.toUpperCase().contains(' II')
        ? rawPeriodLabel
        : _periodLabel(periodKey);

    return ReportItem(
      id: id,
      periodLabel: normalizedPeriodLabel,
      stage: isDisapproved ? PipelineStage.rejected : _pipelineStage(stageNo),
      dtrStage: dtrStage,
      dtrStatus: dtrStatusValue.isNotEmpty
          ? dtrStatusValue
          : dtrStageValue.startsWith('DTR-AP-STG-')
          ? 'pending'
          : null,
      updatedAt: updatedAt,
      rejectionRemarks: rejectionRemarks,
      professorName: _s(j['professorName']),
      professorId: _s(j['professorId']),
      department: _s(j['department'], '—'),
      position: _s(j['position'], '—'),
      shiftDate: shiftDate,
      reportNarrative: _s(j['remarks']),
      dtrTally: dtrHours,
      arTaskTally: ars.length,
      payrollStatus: payrollStatus,
      periodStart: periodStart,
      periodEnd: periodEnd,
      stages: stages,
      isPastFlow: isPastFlow,
      currentStageIndex: currentStageIndex,
      currentStageLabel: currentStageLabel,
      dtrStages: dtrStages,
      dtrIsPastFlow: dtrIsPastFlow,
      dtrCurrentStageIndex: dtrCurrentStageIndex,
      dtrCurrentStageLabel: dtrCurrentStageLabel,
    );
  }
}
