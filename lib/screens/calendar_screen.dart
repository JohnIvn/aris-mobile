import 'package:flutter/material.dart';

import '../models/attendance_transaction.dart';
import '../models/meet_item.dart';
import '../services/auth_scope.dart';
import '../services/dtr_service.dart';
import '../services/faculty_load_service.dart';
import '../services/meet_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_scope.dart';

enum _ScheduleMode { online, f2f, hybrid, none }

enum _ScheduleStatus { attended, absent, upcoming }

enum _AttendedVia { online, f2f, both, none }

enum _PunchKind { inPunch, outPunch, other }

class _ScheduledClass {
  const _ScheduledClass({
    required this.id,
    required this.courseCode,
    required this.courseTitle,
    required this.section,
    required this.expectedMode,
    required this.room,
    required this.dayOfWeek,
    required this.startTime,
    required this.endTime,
    required this.startMin,
    required this.endMin,
    this.termStartDate,
    this.termEndDate,
  });

  final String id;
  final String courseCode;
  final String courseTitle;
  final String section;
  final _ScheduleMode expectedMode;
  final String? room;
  final String dayOfWeek;
  final String startTime;
  final String endTime;
  final int startMin;
  final int endMin;
  final String? termStartDate;
  final String? termEndDate;
}

class _EvaluatedClass {
  const _EvaluatedClass({
    required this.cls,
    required this.status,
    required this.attendedVia,
    required this.modeMismatch,
  });

  final _ScheduledClass cls;
  final _ScheduleStatus status;
  final _AttendedVia attendedVia;
  final bool modeMismatch;
}

class _DayPunchSummary {
  const _DayPunchSummary({
    required this.checkIns,
    required this.checkOuts,
    required this.missingCheckOut,
    required this.isPastMissingCheckOut,
  });

  final int checkIns;
  final int checkOuts;
  final bool missingCheckOut;
  final bool isPastMissingCheckOut;
}

class _PairedPunch {
  _PairedPunch({this.checkIn, this.checkOut});

  AttendanceTransaction? checkIn;
  AttendanceTransaction? checkOut;
}

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  static const _weekdays = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];
  static const _weekdayKeys = [
    'SUN',
    'MON',
    'TUE',
    'WED',
    'THU',
    'FRI',
    'SAT',
  ];
  static const _monthNames = [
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
  static const _weekdayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  final _dtrService = DtrService();
  final _meetService = MeetService();
  final _searchController = TextEditingController();

  late DateTime _month;
  late String _selectedDay;
  bool _isCalendarView = true;
  String _listQuery = '';

  bool _loading = false;
  String? _error;
  bool _initialized = false;

  List<AttendanceTransaction> _records = const [];
  List<ScheduledClassItem> _scheduleItems = const [];
  List<MeetItem> _meetings = const [];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month, 1);
    _selectedDay = _dateKey(now);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _loadAll();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Data loading
  // ---------------------------------------------------------------------------

  Future<void> _loadAll() async {
    await Future.wait([
      _loadMonthTransactions(),
      _loadScheduleAndMeetings(),
    ]);
  }

  Future<void> _loadScheduleAndMeetings() async {
    final auth = AuthScope.of(context);
    final role = auth.user?.role.toLowerCase() ?? 'professor';

    final futures = <Future<void>>[
      _meetService.load().catchError((_) {}),
    ];

    List<ScheduledClassItem> loadedSchedule = const [];
    if (role == 'professor') {
      futures.add(
        FacultyLoadService(auth: auth)
            .getMyScheduleClasses()
            .then((items) => loadedSchedule = items)
            .catchError((_) => <ScheduledClassItem>[]),
      );
    }

    await Future.wait(futures);
    if (!mounted) return;
    setState(() {
      _meetings = _meetService.items;
      _scheduleItems = loadedSchedule;
    });
  }

  Future<void> _loadMonthTransactions() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final start = DateTime(_month.year, _month.month, 1);
    final end = DateTime(_month.year, _month.month + 1, 0);

    try {
      final list = await _dtrService.fetchTransactions(
        startDate: _dateKey(start),
        endDate: _dateKey(end),
      );
      if (!mounted) return;
      setState(() {
        _records = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _records = const [];
        _loading = false;
      });
    }
  }

  void _changeMonth(int delta) {
    final next = DateTime(_month.year, _month.month + delta, 1);
    final now = DateTime.now();
    final isCurrentMonth = next.year == now.year && next.month == now.month;
    setState(() {
      _month = next;
      _selectedDay = isCurrentMonth ? _dateKey(now) : _dateKey(next);
    });
    _loadMonthTransactions();
  }

  void _goToToday() {
    final now = DateTime.now();
    final targetMonth = DateTime(now.year, now.month, 1);
    final monthChanged =
        targetMonth.year != _month.year || targetMonth.month != _month.month;
    setState(() {
      _month = targetMonth;
      _selectedDay = _dateKey(now);
    });
    if (monthChanged) {
      _loadMonthTransactions();
    }
  }

  Future<void> _pickDate(AppColors colors) async {
    final initial = DateTime.tryParse('${_selectedDay}T00:00:00') ?? _month;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(2035, 12, 31),
      builder: (ctx, child) {
        final base = Theme.of(ctx);
        return Theme(
          data: base.copyWith(
            colorScheme: base.colorScheme.copyWith(
              primary: colors.accentActive,
              onPrimary: Colors.white,
              surface: colors.surface,
              onSurface: colors.text,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked == null || !mounted) return;
    final targetMonth = DateTime(picked.year, picked.month, 1);
    final monthChanged =
        targetMonth.year != _month.year || targetMonth.month != _month.month;
    setState(() {
      _month = targetMonth;
      _selectedDay = _dateKey(picked);
    });
    if (monthChanged) {
      _loadMonthTransactions();
    }
  }

  // ---------------------------------------------------------------------------
  // Date & Attendance evaluation helpers (mirrored from aris-app DtrLogs.tsx)
  // ---------------------------------------------------------------------------

  static String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static int _parseTimeToMinutes(String timeStr) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(timeStr.trim());
    if (match == null) return 0;
    return int.parse(match.group(1)!) * 60 + int.parse(match.group(2)!);
  }

  static String _formatTime12h(String timeStr) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(timeStr.trim());
    if (match == null) return timeStr;
    final h24 = int.parse(match.group(1)!);
    final m = match.group(2)!;
    final suffix = h24 >= 12 ? 'PM' : 'AM';
    final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
    return '$h12:$m $suffix';
  }

  static String _formatDateTime12h(DateTime dt) {
    final suffix = dt.hour >= 12 ? 'PM' : 'AM';
    final h12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h12:$m $suffix';
  }

  static _ScheduleMode _toScheduleMode(String? classType) {
    if (classType == null || classType.isEmpty) return _ScheduleMode.none;
    final lower = classType.toLowerCase();
    if (lower.contains('online')) return _ScheduleMode.online;
    if (lower.contains('hybrid')) return _ScheduleMode.hybrid;
    if (lower.contains('f2f') || lower.contains('face')) {
      return _ScheduleMode.f2f;
    }
    return _ScheduleMode.none;
  }

  static String _modeLabel(_ScheduleMode mode) {
    switch (mode) {
      case _ScheduleMode.online:
        return 'Online';
      case _ScheduleMode.f2f:
        return 'F2F';
      case _ScheduleMode.hybrid:
        return 'Hybrid';
      case _ScheduleMode.none:
        return '';
    }
  }

  static String _normalizeCourseCode(String? v) =>
      (v ?? '').replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();

  static String _effectivePunchState(AttendanceTransaction r) {
    final display = r.punchStateDisplay?.trim() ?? '';
    if (display.isNotEmpty) return display;
    return r.punchState.trim();
  }

  static _PunchKind _classifyPunchState(String? state) {
    if (state == null || state.trim().isEmpty) return _PunchKind.other;
    final s = state.trim();
    if (s == '1' || s == '5') return _PunchKind.outPunch;
    if (s == '0' || s == '4') return _PunchKind.inPunch;
    if (RegExp(r'\bout\b|time\s*out', caseSensitive: false).hasMatch(s)) {
      return _PunchKind.outPunch;
    }
    if (RegExp(r'\bin\b|time\s*in', caseSensitive: false).hasMatch(s)) {
      return _PunchKind.inPunch;
    }
    return _PunchKind.other;
  }

  static List<_PairedPunch> _pairDayPunches(
    List<AttendanceTransaction> dayRecords,
  ) {
    final sorted = List<AttendanceTransaction>.from(dayRecords)
      ..sort((a, b) => a.punchTime.compareTo(b.punchTime));

    final hasExplicitOut = sorted.any(
      (r) => _classifyPunchState(_effectivePunchState(r)) == _PunchKind.outPunch,
    );

    final pairs = <_PairedPunch>[];
    _PairedPunch? openPair;

    for (final r in sorted) {
      final kind = _classifyPunchState(_effectivePunchState(r));
      if (kind == _PunchKind.outPunch) {
        if (openPair != null && openPair.checkOut == null) {
          openPair.checkOut = r;
          openPair = null;
        } else {
          pairs.add(_PairedPunch(checkOut: r));
        }
      } else if (!hasExplicitOut &&
          openPair != null &&
          openPair.checkOut == null) {
        // Terminal buttons are not toggled by users; alternate taps pair as Out.
        openPair.checkOut = r;
        openPair = null;
      } else {
        final pair = _PairedPunch(checkIn: r);
        pairs.add(pair);
        openPair = pair;
      }
    }

    return pairs.reversed.toList();
  }

  static _DayPunchSummary _getDayPunchSummary(
    List<AttendanceTransaction> dayRecords,
    String day,
    String todayKey,
  ) {
    final pairs = _pairDayPunches(dayRecords);
    var checkIns = 0;
    var checkOuts = 0;
    for (final p in pairs) {
      if (p.checkIn != null) checkIns++;
      if (p.checkOut != null) checkOuts++;
    }
    final hasAny = dayRecords.isNotEmpty;
    final missingOut = hasAny && pairs.any((p) => p.checkIn != null && p.checkOut == null);
    final isPast = day.compareTo(todayKey) < 0;
    return _DayPunchSummary(
      checkIns: checkIns,
      checkOuts: checkOuts,
      missingCheckOut: missingOut,
      isPastMissingCheckOut: missingOut && isPast,
    );
  }

  static String? _meetingDateKey(MeetItem m) {
    final raw = m.date.trim();
    if (raw.isEmpty) return null;
    if (RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(raw)) {
      return raw.substring(0, 10);
    }
    final dt = DateTime.tryParse(raw);
    if (dt != null) return _dateKey(dt);

    // Handle "January 15, 2026" or "Jan 15, 2026"
    final lower = raw.toLowerCase();
    for (var i = 0; i < _monthNames.length; i++) {
      final full = _monthNames[i].toLowerCase();
      final short = full.substring(0, 3);
      if (lower.contains(full) || lower.contains(short)) {
        final yearMatch = RegExp(r'\b(20\d\d)\b').firstMatch(raw);
        final dayMatch = RegExp(r'\b(\d{1,2})\b').firstMatch(raw);
        if (yearMatch != null && dayMatch != null) {
          final y = yearMatch.group(1)!;
          final mo = (i + 1).toString().padLeft(2, '0');
          final d = dayMatch.group(1)!.padLeft(2, '0');
          return '$y-$mo-$d';
        }
      }
    }
    return null;
  }

  static ({int start, int end})? _meetingTimeRangeMinutes(MeetItem m) {
    final t = m.time.trim();
    if (t.isNotEmpty) {
      final parts = t.split(RegExp(r'\s*[–\-]\s*'));
      final start = _parse12Or24Minutes(parts.first);
      if (parts.length > 1) {
        final end = _parse12Or24Minutes(parts[1]);
        if (start != null && end != null) {
          return (start: start, end: end > start ? end : start + 30);
        }
      }
      if (start != null) {
        final dur = _parseDurationMinutes(m.duration);
        return (start: start, end: start + (dur > 0 ? dur : 30));
      }
    }
    return null;
  }

  static int? _parse12Or24Minutes(String s) {
    final m = RegExp(
      r'(\d{1,2}):(\d{2})\s*(AM|PM)?',
      caseSensitive: false,
    ).firstMatch(s.trim());
    if (m == null) return null;
    var h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    final ampm = m.group(3)?.toUpperCase();
    if (ampm == 'PM' && h < 12) h += 12;
    if (ampm == 'AM' && h == 12) h = 0;
    return h * 60 + min;
  }

  static int _parseDurationMinutes(String d) {
    var total = 0;
    final hMatch = RegExp(r'(\d+)\s*h', caseSensitive: false).firstMatch(d);
    final mMatch = RegExp(r'(\d+)\s*m', caseSensitive: false).firstMatch(d);
    if (hMatch != null) total += int.parse(hMatch.group(1)!) * 60;
    if (mMatch != null) total += int.parse(mMatch.group(1)!);
    return total;
  }

  static bool _hasBiometricAttendance(
    _ScheduledClass cls,
    List<AttendanceTransaction> dayRecords,
  ) {
    if (dayRecords.isEmpty) return false;
    final mins = dayRecords
        .map((r) => r.punchTime.hour * 60 + r.punchTime.minute)
        .toList();
    if (mins.length == 1) {
      final p = mins.first;
      return p <= cls.endMin + 30 && p + 240 >= cls.startMin;
    }
    mins.sort();
    final first = mins.first;
    final last = mins.last;
    return first <= cls.endMin + 30 && last >= cls.startMin - 30;
  }

  static bool _hasOnlineMeetAttendance(
    _ScheduledClass cls,
    List<MeetItem> dayMeetings,
  ) {
    final targetCode = _normalizeCourseCode(cls.courseCode);
    return dayMeetings.any((m) {
      final meetCode = _normalizeCourseCode(m.course);
      if (meetCode.isNotEmpty && targetCode.isNotEmpty) {
        return meetCode.contains(targetCode) || targetCode.contains(meetCode);
      }
      final range = _meetingTimeRangeMinutes(m);
      if (range == null) return false;
      return range.start <= cls.endMin + 30 && range.end >= cls.startMin - 30;
    });
  }

  static _EvaluatedClass _evaluateScheduledClass(
    _ScheduledClass cls,
    String day,
    List<AttendanceTransaction> dayRecords,
    List<MeetItem> dayMeetings,
    String todayKey,
    int nowMinutes,
  ) {
    final f2f = _hasBiometricAttendance(cls, dayRecords);
    final online = _hasOnlineMeetAttendance(cls, dayMeetings);
    final via = (f2f && online)
        ? _AttendedVia.both
        : online
        ? _AttendedVia.online
        : f2f
        ? _AttendedVia.f2f
        : _AttendedVia.none;

    final _ScheduleStatus status;
    if (via != _AttendedVia.none) {
      status = _ScheduleStatus.attended;
    } else if (day.compareTo(todayKey) > 0 ||
        (day == todayKey && nowMinutes < cls.endMin)) {
      status = _ScheduleStatus.upcoming;
    } else {
      status = _ScheduleStatus.absent;
    }

    final mismatch =
        status == _ScheduleStatus.attended &&
        ((cls.expectedMode == _ScheduleMode.online &&
                via == _AttendedVia.f2f) ||
            (cls.expectedMode == _ScheduleMode.f2f &&
                via == _AttendedVia.online));

    return _EvaluatedClass(
      cls: cls,
      status: status,
      attendedVia: via,
      modeMismatch: mismatch,
    );
  }

  // ---------------------------------------------------------------------------
  // Grouped data getters
  // ---------------------------------------------------------------------------

  Map<String, List<AttendanceTransaction>> get _recordsByDay {
    final map = <String, List<AttendanceTransaction>>{};
    for (final r in _records) {
      final key = _dateKey(r.punchTime);
      map.putIfAbsent(key, () => []).add(r);
    }
    return map;
  }

  Map<String, List<MeetItem>> get _meetingsByDay {
    final map = <String, List<MeetItem>>{};
    for (final m in _meetings) {
      final key = _meetingDateKey(m);
      if (key == null) continue;
      map.putIfAbsent(key, () => []).add(m);
    }
    return map;
  }

  Map<String, List<_ScheduledClass>> get _scheduleByWeekday {
    final map = <String, List<_ScheduledClass>>{};
    for (final item in _scheduleItems) {
      final cls = _ScheduledClass(
        id: item.id,
        courseCode: item.courseCode,
        courseTitle: item.courseTitle,
        section: item.section,
        expectedMode: _toScheduleMode(item.classType),
        room: item.room,
        dayOfWeek: item.dayOfWeek,
        startTime: item.startTime,
        endTime: item.endTime,
        startMin: _parseTimeToMinutes(item.startTime),
        endMin: _parseTimeToMinutes(item.endTime),
        termStartDate: item.termStartDate,
        termEndDate: item.termEndDate,
      );
      map.putIfAbsent(item.dayOfWeek, () => []).add(cls);
    }
    for (final list in map.values) {
      list.sort((a, b) => a.startMin.compareTo(b.startMin));
    }
    return map;
  }

  static bool _isClassActiveOnDay(_ScheduledClass cls, String dayKey) {
    final start = cls.termStartDate;
    if (start != null && start.isNotEmpty && dayKey.compareTo(start) < 0) {
      return false;
    }
    final end = cls.termEndDate;
    if (end != null && end.isNotEmpty && dayKey.compareTo(end) > 0) {
      return false;
    }
    return true;
  }

  List<String?> _buildMonthCells() {
    final year = _month.year;
    final monthIndex = _month.month;
    final firstDay = DateTime(year, monthIndex, 1);
    final leadingDays = firstDay.weekday % 7; // Sunday = 0
    final daysInMonth = DateTime(year, monthIndex + 1, 0).day;
    final cellCount = ((leadingDays + daysInMonth) / 7).ceil() * 7;

    return List<String?>.generate(cellCount, (index) {
      final day = index - leadingDays + 1;
      if (day < 1 || day > daysInMonth) return null;
      return _dateKey(DateTime(year, monthIndex, day));
    });
  }

  String _formatSelectedDayTitle(String dayKey) {
    final dt = DateTime.parse('${dayKey}T00:00:00');
    final weekday = _weekdayNames[dt.weekday - 1];
    final monthName = _monthNames[dt.month - 1];
    return '$weekday, $monthName ${dt.day}, ${dt.year}';
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);
    final now = DateTime.now();
    final todayKey = _dateKey(now);
    final nowMinutes = now.hour * 60 + now.minute;

    final recordsByDay = _recordsByDay;
    final meetingsByDay = _meetingsByDay;
    final scheduleByWeekday = _scheduleByWeekday;

    return Container(
      color: colors.canvas,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(colors),
          if (_error != null) _buildErrorBanner(colors, _error!),
          Expanded(
            child: _isCalendarView
                ? _buildCalendarBody(
                    colors,
                    todayKey: todayKey,
                    nowMinutes: nowMinutes,
                    recordsByDay: recordsByDay,
                    meetingsByDay: meetingsByDay,
                    scheduleByWeekday: scheduleByWeekday,
                  )
                : _buildListBody(
                    colors,
                    todayKey: todayKey,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(AppColors colors) {
    final monthLabel = _monthNames[_month.month - 1];
    final yearLabel = '${_month.year}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // iPhone Calendar style large month + year header (tap to pick date)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _pickDate(colors),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Flexible(
                              child: Text(
                                monthLabel,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.text,
                                  fontSize: 26,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.6,
                                ),
                              ),
                            ),
                            const SizedBox(width: 7),
                            Text(
                              yearLabel,
                              style: TextStyle(
                                color: colors.accentActive,
                                fontSize: 22,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 22,
                        color: colors.accentActive,
                      ),
                    ],
                  ),
                ),
              ),
              // Today pill
              TextButton(
                onPressed: _goToToday,
                style: TextButton.styleFrom(
                  foregroundColor: colors.accentActive,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Today',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              // Calendar / List toggle (iPhone Calendar list icon style)
              IconButton(
                tooltip: _isCalendarView ? 'List view' : 'Calendar view',
                onPressed: () =>
                    setState(() => _isCalendarView = !_isCalendarView),
                icon: Icon(
                  _isCalendarView
                      ? Icons.view_agenda_outlined
                      : Icons.calendar_month_rounded,
                  color: colors.accentActive,
                  size: 22,
                ),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                '${_records.length} F2F log${_records.length == 1 ? '' : 's'}',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (scheduleByWeekdayCount > 0) ...[
                Text(
                  '  ·  ',
                  style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
                ),
                _legendDot(colors.success, 'Attended', colors),
                const SizedBox(width: 8),
                _legendDot(colors.error, 'Absent', colors),
                const SizedBox(width: 8),
                _legendDot(colors.info, 'Meet', colors),
              ],
              const Spacer(),
              // Month steppers
              _monthStepperButton(
                colors: colors,
                icon: Icons.chevron_left_rounded,
                onTap: _loading ? null : () => _changeMonth(-1),
              ),
              const SizedBox(width: 6),
              _monthStepperButton(
                colors: colors,
                icon: Icons.chevron_right_rounded,
                onTap: _loading ? null : () => _changeMonth(1),
              ),
            ],
          ),
        ],
      ),
    );
  }

  int get scheduleByWeekdayCount => _scheduleItems.length;

  Widget _legendDot(Color dotColor, String label, AppColors colors) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _monthStepperButton({
    required AppColors colors,
    required IconData icon,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 32,
        height: 30,
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colors.border.withValues(alpha: 0.55)),
        ),
        child: Icon(icon, size: 20, color: colors.text),
      ),
    );
  }

  Widget _buildErrorBanner(AppColors colors, String message) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.error.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.error.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: colors.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: colors.error, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Calendar View (iPhone Calendar month grid + Day Agenda)
  // ---------------------------------------------------------------------------

  Widget _buildCalendarBody(
    AppColors colors, {
    required String todayKey,
    required int nowMinutes,
    required Map<String, List<AttendanceTransaction>> recordsByDay,
    required Map<String, List<MeetItem>> meetingsByDay,
    required Map<String, List<_ScheduledClass>> scheduleByWeekday,
  }) {
    final cells = _buildMonthCells();
    final weekRows = cells.length ~/ 7;

    final selectedRecords = recordsByDay[_selectedDay] ?? const [];
    final selectedMeetings = meetingsByDay[_selectedDay] ?? const [];
    final selectedDt = DateTime.parse('${_selectedDay}T00:00:00');
    final selectedWeekdayKey = _weekdayKeys[selectedDt.weekday % 7];
    final selectedRawSchedule =
        (scheduleByWeekday[selectedWeekdayKey] ?? const [])
            .where((cls) => _isClassActiveOnDay(cls, _selectedDay))
            .toList();
    final selectedSchedule = selectedRawSchedule
        .map(
          (cls) => _evaluateScheduledClass(
            cls,
            _selectedDay,
            selectedRecords,
            selectedMeetings,
            todayKey,
            nowMinutes,
          ),
        )
        .toList();

    final selectedPunchSummary = _getDayPunchSummary(
      selectedRecords,
      _selectedDay,
      todayKey,
    );

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          // iPhone Calendar month container with swipe support
          GestureDetector(
            onHorizontalDragEnd: (details) {
              final v = details.primaryVelocity ?? 0;
              if (v < -250) {
                _changeMonth(1);
              } else if (v > 250) {
                _changeMonth(-1);
              }
            },
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: colors.border.withValues(alpha: 0.45),
                ),
              ),
              child: Column(
                children: [
                  // Weekday headers: S M T W T F S
                  Row(
                    children: List.generate(7, (i) {
                      final isWeekend = i == 0 || i == 6;
                      return Expanded(
                        child: Center(
                          child: Text(
                            _weekdays[i],
                            style: TextStyle(
                              color: isWeekend
                                  ? colors.textSecondary.withValues(alpha: 0.7)
                                  : colors.textSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 6),
                  // Month grid rows with iOS hairline dividers
                  for (var r = 0; r < weekRows; r++) ...[
                    Divider(
                      height: 1,
                      thickness: 0.6,
                      color: colors.border.withValues(alpha: 0.35),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: List.generate(7, (c) {
                          final dayKey = cells[r * 7 + c];
                          if (dayKey == null) {
                            return const Expanded(child: SizedBox(height: 44));
                          }

                          final dayNum = int.parse(dayKey.substring(8, 10));
                          final isSelected = dayKey == _selectedDay;
                          final isToday = dayKey == todayKey;

                          final dayRecords = recordsByDay[dayKey] ?? const [];
                          final dayMeetings = meetingsByDay[dayKey] ?? const [];
                          final dayDt = DateTime.parse('${dayKey}T00:00:00');
                          final wk = _weekdayKeys[dayDt.weekday % 7];
                          final daySched = (scheduleByWeekday[wk] ?? const [])
                              .where((cls) => _isClassActiveOnDay(cls, dayKey))
                              .toList();

                          final evaluated = daySched
                              .map(
                                (cls) => _evaluateScheduledClass(
                                  cls,
                                  dayKey,
                                  dayRecords,
                                  dayMeetings,
                                  todayKey,
                                  nowMinutes,
                                ),
                              )
                              .toList();

                          final dots = _buildDayDots(
                            colors: colors,
                            dayKey: dayKey,
                            todayKey: todayKey,
                            dayRecords: dayRecords,
                            dayMeetings: dayMeetings,
                            evaluated: evaluated,
                          );

                          return Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => setState(() => _selectedDay = dayKey),
                              child: SizedBox(
                                height: 44,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      width: 30,
                                      height: 30,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: isSelected
                                            ? colors.accentActive
                                            : isToday
                                            ? colors.accentActive.withValues(
                                                alpha: 0.14,
                                              )
                                            : Colors.transparent,
                                      ),
                                      child: Text(
                                        '$dayNum',
                                        style: TextStyle(
                                          color: isSelected
                                              ? Colors.white
                                              : isToday
                                              ? colors.accentActive
                                              : (c == 0 || c == 6)
                                              ? colors.textSecondary
                                              : colors.text,
                                          fontSize: 15,
                                          fontWeight: (isSelected || isToday)
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    SizedBox(
                                      height: 6,
                                      child: dots.isEmpty
                                          ? null
                                          : Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                for (
                                                  var i = 0;
                                                  i < dots.length;
                                                  i++
                                                ) ...[
                                                  if (i > 0)
                                                    const SizedBox(width: 2.5),
                                                  Container(
                                                    width: 5,
                                                    height: 5,
                                                    decoration: BoxDecoration(
                                                      color: dots[i],
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Selected Day Agenda Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _formatSelectedDayTitle(_selectedDay),
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
                if (selectedRecords.isNotEmpty ||
                    selectedMeetings.isNotEmpty ||
                    selectedSchedule.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: colors.border.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Text(
                      [
                        if (selectedSchedule.isNotEmpty)
                          '${selectedSchedule.length} class${selectedSchedule.length == 1 ? '' : 'es'}',
                        if (selectedRecords.isNotEmpty)
                          '${selectedRecords.length} F2F',
                        if (selectedMeetings.isNotEmpty)
                          '${selectedMeetings.length} Online',
                      ].join(' · '),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Day Agenda Content
          if (selectedSchedule.isEmpty &&
              selectedMeetings.isEmpty &&
              selectedRecords.isEmpty)
            _emptyDayCard(colors)
          else ...[
            if (selectedSchedule.isNotEmpty) ...[
              _agendaSectionLabel(
                colors,
                icon: Icons.school_outlined,
                label: 'FACULTY LOAD SCHEDULE',
              ),
              for (final item in selectedSchedule)
                _buildScheduleCard(colors, item),
            ],
            if (selectedMeetings.isNotEmpty) ...[
              _agendaSectionLabel(
                colors,
                icon: Icons.videocam_outlined,
                label: 'GOOGLE MEET ATTENDANCE',
              ),
              for (final m in selectedMeetings) _buildMeetingCard(colors, m),
            ],
            if (selectedRecords.isNotEmpty) ...[
              _agendaSectionLabel(
                colors,
                icon: Icons.fingerprint_rounded,
                label: 'F2F PUNCH LOGS',
              ),
              if (selectedPunchSummary.isPastMissingCheckOut)
                _missingCheckOutBanner(colors),
              for (final pair in _pairDayPunches(selectedRecords))
                _buildPairedPunchCard(
                  colors,
                  pair,
                  isPastMissingCheckOut:
                      selectedPunchSummary.isPastMissingCheckOut,
                ),
            ],
          ],
        ],
      ),
    );
  }

  List<Color> _buildDayDots({
    required AppColors colors,
    required String dayKey,
    required String todayKey,
    required List<AttendanceTransaction> dayRecords,
    required List<MeetItem> dayMeetings,
    required List<_EvaluatedClass> evaluated,
  }) {
    final dots = <Color>[];
    if (evaluated.isNotEmpty) {
      final hasAttended = evaluated.any(
        (e) => e.status == _ScheduleStatus.attended,
      );
      final hasAbsent = evaluated.any(
        (e) => e.status == _ScheduleStatus.absent,
      );
      final hasMismatch = evaluated.any((e) => e.modeMismatch);
      final hasUpcoming = evaluated.any(
        (e) => e.status == _ScheduleStatus.upcoming,
      );

      if (hasAttended) {
        dots.add(hasMismatch ? colors.warning : colors.success);
      }
      if (hasAbsent) {
        dots.add(colors.error);
      }
      if (hasUpcoming && !hasAttended && !hasAbsent) {
        dots.add(colors.textSecondary.withValues(alpha: 0.55));
      }
    } else if (dayRecords.isNotEmpty) {
      final summary = _getDayPunchSummary(dayRecords, dayKey, todayKey);
      dots.add(
        summary.isPastMissingCheckOut ? colors.warning : colors.success,
      );
    }

    if (dayMeetings.isNotEmpty) {
      dots.add(colors.info);
    }
    return dots.take(3).toList();
  }

  Widget _agendaSectionLabel(
    AppColors colors, {
    required IconData icon,
    required String label,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
      child: Row(
        children: [
          Icon(icon, size: 14, color: colors.textSecondary),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyDayCard(AppColors colors) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border.withValues(alpha: 0.45)),
      ),
      child: Column(
        children: [
          Icon(
            Icons.event_available_outlined,
            size: 30,
            color: colors.textSecondary.withValues(alpha: 0.6),
          ),
          const SizedBox(height: 8),
          Text(
            _loading ? 'Loading attendance…' : 'No classes or logs for this day',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScheduleCard(AppColors colors, _EvaluatedClass item) {
    final cls = item.cls;
    final Color barColor;
    final String statusLabel;

    final viaLabel = item.attendedVia == _AttendedVia.both
        ? 'Online & F2F'
        : item.attendedVia == _AttendedVia.online
        ? 'Online'
        : item.attendedVia == _AttendedVia.f2f
        ? 'F2F'
        : '';

    switch (item.status) {
      case _ScheduleStatus.attended:
        barColor = item.modeMismatch ? colors.warning : colors.success;
        statusLabel = 'Attended ($viaLabel)';
      case _ScheduleStatus.absent:
        barColor = colors.error;
        statusLabel = 'Absent';
      case _ScheduleStatus.upcoming:
        barColor = colors.textSecondary;
        statusLabel = 'Upcoming';
    }

    final modeText = _modeLabel(cls.expectedMode);

    return _eventCard(
      colors: colors,
      accentColor: barColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      cls.courseCode,
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (cls.section.isNotEmpty)
                      Text(
                        cls.section,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    if (modeText.isNotEmpty)
                      _pill(
                        label: modeText,
                        color: cls.expectedMode == _ScheduleMode.online
                            ? colors.info
                            : colors.textSecondary,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _pill(label: statusLabel, color: barColor),
            ],
          ),
          if (item.modeMismatch) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: colors.warning.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Mode mismatch: scheduled $modeText, attended $viaLabel',
                style: TextStyle(
                  color: colors.warning,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                Icons.access_time_rounded,
                size: 13.5,
                color: colors.textSecondary,
              ),
              const SizedBox(width: 5),
              Text(
                '${_formatTime12h(cls.startTime)} – ${_formatTime12h(cls.endTime)}',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (cls.room != null && cls.room!.isNotEmpty) ...[
                Text(
                  '  ·  ${cls.room}',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMeetingCard(AppColors colors, MeetItem m) {
    return _eventCard(
      colors: colors,
      accentColor: colors.info,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.videocam_rounded, size: 16, color: colors.info),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  m.course.isNotEmpty ? m.course : m.title,
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _pill(label: 'Online', color: colors.info),
            ],
          ),
          if (m.title.isNotEmpty && m.course.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              m.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                m.time.isNotEmpty ? m.time : m.duration,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (m.authIn) _pill(label: 'Auth In', color: colors.success),
              if (m.authOut) _pill(label: 'Auth Out', color: colors.success),
            ],
          ),
        ],
      ),
    );
  }

  Widget _missingCheckOutBanner(AppColors colors) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, size: 17, color: colors.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Missing check-out punch recorded for this day.',
              style: TextStyle(
                color: colors.warning,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPairedPunchCard(
    AppColors colors,
    _PairedPunch pair, {
    required bool isPastMissingCheckOut,
  }) {
    final checkIn = pair.checkIn;
    final checkOut = pair.checkOut;
    final primary = checkIn ?? checkOut!;

    final inTime = checkIn != null ? _formatDateTime12h(checkIn.punchTime) : '—';
    final outTime = checkOut != null
        ? _formatDateTime12h(checkOut.punchTime)
        : null;

    final inLabel = checkIn?.punchStateDisplay?.trim().isNotEmpty == true
        ? checkIn!.punchStateDisplay!
        : 'Check In';
    final outLabel = checkOut?.punchStateDisplay?.trim().isNotEmpty == true
        ? checkOut!.punchStateDisplay!
        : 'Check Out';

    final meta = [
      if (primary.verifyTypeDisplay?.isNotEmpty == true)
        primary.verifyTypeDisplay!
      else if (checkOut?.verifyTypeDisplay?.isNotEmpty == true)
        checkOut!.verifyTypeDisplay!,
      if (primary.areaAlias?.isNotEmpty == true)
        primary.areaAlias!
      else if (checkOut?.areaAlias?.isNotEmpty == true)
        checkOut!.areaAlias!,
      if (primary.terminalAlias?.isNotEmpty == true)
        primary.terminalAlias!
      else if (primary.terminalSn.isNotEmpty)
        primary.terminalSn
      else if (checkOut?.terminalSn.isNotEmpty == true)
        checkOut!.terminalSn,
    ].join(' · ');

    final accentColor = checkOut != null
        ? colors.success
        : isPastMissingCheckOut
        ? colors.warning
        : colors.accentActive;

    return _eventCard(
      colors: colors,
      accentColor: accentColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _pill(label: inLabel, color: colors.success),
                    const SizedBox(height: 5),
                    Text(
                      inTime,
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (outTime != null) ...[
                      _pill(label: outLabel, color: colors.info),
                      const SizedBox(height: 5),
                      Text(
                        outTime,
                        style: TextStyle(
                          color: colors.text,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ] else ...[
                      _pill(
                        label: isPastMissingCheckOut
                            ? 'No Check Out'
                            : 'Pending Out',
                        color: isPastMissingCheckOut
                            ? colors.warning
                            : colors.textSecondary,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '—',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (meta.isNotEmpty) ...[
            const SizedBox(height: 8),
            Divider(
              height: 1,
              thickness: 0.6,
              color: colors.border.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 6),
            Text(
              meta,
              style: TextStyle(color: colors.textSecondary, fontSize: 11.5),
            ),
          ],
        ],
      ),
    );
  }

  Widget _eventCard({
    required AppColors colors,
    required Color accentColor,
    required Widget child,
  }) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border.withValues(alpha: 0.45)),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Container(
              width: 4.5,
              decoration: BoxDecoration(
                color: accentColor,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(14),
                  bottomLeft: Radius.circular(14),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pill({required String label, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // List View (mirrored from aris-app DtrLogs.tsx TransactionTable)
  // ---------------------------------------------------------------------------

  Widget _buildListBody(AppColors colors, {required String todayKey}) {
    final monthPrefix =
        '${_month.year.toString().padLeft(4, '0')}-${_month.month.toString().padLeft(2, '0')}';

    final monthMeetings = _meetings.where((m) {
      final k = _meetingDateKey(m);
      return k != null && k.startsWith(monthPrefix);
    }).toList();

    final q = _listQuery.trim().toLowerCase();

    final filteredPunches = q.isEmpty
        ? _records
        : _records.where((r) {
            final hay = [
              _dateKey(r.punchTime),
              _formatDateTime12h(r.punchTime),
              r.punchStateDisplay ?? '',
              r.verifyTypeDisplay ?? '',
              r.areaAlias ?? '',
              r.terminalAlias ?? '',
              r.terminalSn,
            ].join(' ').toLowerCase();
            return hay.contains(q);
          }).toList();

    final filteredMeets = q.isEmpty
        ? monthMeetings
        : monthMeetings.where((m) {
            final hay = [
              m.course,
              m.title,
              m.date,
              m.time,
              m.duration,
            ].join(' ').toLowerCase();
            return hay.contains(q);
          }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: TextField(
            controller: _searchController,
            onChanged: (v) => setState(() => _listQuery = v),
            style: TextStyle(color: colors.text, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Search F2F punches or Google Meets…',
              hintStyle: TextStyle(color: colors.textSecondary, fontSize: 13.5),
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 20,
                color: colors.textSecondary,
              ),
              suffixIcon: _listQuery.isNotEmpty
                  ? IconButton(
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: colors.textSecondary,
                      ),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _listQuery = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: colors.surface,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: colors.border.withValues(alpha: 0.5),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: colors.border.withValues(alpha: 0.5),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: colors.accentActive),
              ),
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadAll,
            child: (filteredPunches.isEmpty && filteredMeets.isEmpty)
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 60),
                      Center(
                        child: Text(
                          _loading
                              ? 'Loading transactions…'
                              : 'No attendance records found.',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  )
                : ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      if (filteredMeets.isNotEmpty) ...[
                        _agendaSectionLabel(
                          colors,
                          icon: Icons.videocam_outlined,
                          label: 'ONLINE GOOGLE MEETS (${filteredMeets.length})',
                        ),
                        for (final m in filteredMeets)
                          _buildMeetingCard(colors, m),
                      ],
                      if (filteredPunches.isNotEmpty) ...[
                        _agendaSectionLabel(
                          colors,
                          icon: Icons.fingerprint_rounded,
                          label: 'F2F PUNCH LOGS (${filteredPunches.length})',
                        ),
                        for (final r in filteredPunches)
                          _buildListPunchRow(colors, r, todayKey),
                      ],
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildListPunchRow(
    AppColors colors,
    AttendanceTransaction r,
    String todayKey,
  ) {
    final dayKey = _dateKey(r.punchTime);
    final effectiveState = _effectivePunchState(r);
    final kind = _classifyPunchState(effectiveState);
    final accent = kind == _PunchKind.outPunch
        ? colors.info
        : kind == _PunchKind.inPunch
        ? colors.success
        : colors.accentActive;
    final stateLabel = effectiveState.isNotEmpty
        ? (kind == _PunchKind.outPunch &&
                  (effectiveState == '1' || effectiveState == '5')
              ? 'Check Out'
              : kind == _PunchKind.inPunch &&
                    (effectiveState == '0' || effectiveState == '4')
              ? 'Check In'
              : effectiveState)
        : 'Punch';

    return _eventCard(
      colors: colors,
      accentColor: accent,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: colors.bgSecondary,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              children: [
                Text(
                  _monthNames[r.punchTime.month - 1].substring(0, 3),
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${r.punchTime.day}',
                  style: TextStyle(
                    color: dayKey == todayKey
                        ? colors.accentActive
                        : colors.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _formatDateTime12h(r.punchTime),
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (r.verifyTypeDisplay?.isNotEmpty == true)
                      r.verifyTypeDisplay!,
                    if (r.areaAlias?.isNotEmpty == true) r.areaAlias!,
                    if (r.terminalAlias?.isNotEmpty == true) r.terminalAlias!,
                  ].join(' · '),
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          _pill(label: stateLabel, color: accent),
        ],
      ),
    );
  }
}
