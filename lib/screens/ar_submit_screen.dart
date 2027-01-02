import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/history_record.dart';
import '../models/meet_item.dart';
import '../services/app_preferences.dart';
import '../services/auth_scope.dart';
import '../services/faculty_load_service.dart';
import '../services/meet_service.dart';
import '../stores/report_stores.dart';
import '../theme/app_colors.dart';
import '../theme/theme_scope.dart';
import '../widgets/ar_document_preview.dart';
import '../widgets/section_card.dart';

enum _ArHalf { first, second }

class _ScheduleRowDraft {
  String code;
  String section;
  String units;
  String days;
  String time;
  String campus;

  _ScheduleRowDraft({
    required this.code,
    required this.section,
    required this.units,
    required this.days,
    required this.time,
    required this.campus,
  });

  List<Object> toPayloadRow() => [
    code.trim(),
    section.trim(),
    int.tryParse(units.trim()) ?? units.trim(),
    days.trim(),
    time.trim(),
    campus.trim(),
  ];

  List<String> toStringRow() => [
    code.trim(),
    section.trim(),
    units.trim(),
    days.trim(),
    time.trim(),
    campus.trim(),
  ];
}

class _CourseBlockDraft {
  final TextEditingController codeCtrl;
  final TextEditingController titleCtrl;
  final TextEditingController datesHeldCtrl;
  final TextEditingController topicsCtrl;
  final TextEditingController tasksCtrl;
  final List<_ScheduleRowDraft> rows;
  final bool locked;

  _CourseBlockDraft({
    String code = '',
    String title = '',
    String datesHeld = '',
    String topics = '',
    String tasks = '',
    List<_ScheduleRowDraft>? rows,
    this.locked = false,
  }) : codeCtrl = TextEditingController(text: code),
       titleCtrl = TextEditingController(text: title),
       datesHeldCtrl = TextEditingController(text: datesHeld),
       topicsCtrl = TextEditingController(text: topics),
       tasksCtrl = TextEditingController(text: tasks),
       rows = rows ?? [];

  String get displayTitle {
    final c = codeCtrl.text.trim();
    final t = titleCtrl.text.trim();
    if (c.isNotEmpty && t.isNotEmpty) return '$c — $t';
    if (c.isNotEmpty) return c;
    if (t.isNotEmpty) return t;
    return 'Untitled Course';
  }

  void dispose() {
    codeCtrl.dispose();
    titleCtrl.dispose();
    datesHeldCtrl.dispose();
    topicsCtrl.dispose();
    tasksCtrl.dispose();
  }
}

class ArSubmitScreen extends StatefulWidget {
  const ArSubmitScreen({super.key});

  @override
  State<ArSubmitScreen> createState() => _ArSubmitScreenState();
}

class _ArSubmitScreenState extends State<ArSubmitScreen> {
  static const _months = [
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

  late String _selectedMonth;
  late _ArHalf _half;
  late List<String> _monthOptions;

  final _facultyNameCtrl = TextEditingController();
  final _facultyNumberCtrl = TextEditingController();
  final _collegeCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final List<_CourseBlockDraft> _courses = [];

  bool _initialized = false;
  bool _syncingMeet = false;
  bool _submitting = false;
  List<LoadRow> _allocations = const [];
  Set<String>? _submittedPeriods;
  bool _periodLookupFailed = false;

  String get _selectedPeriodStart =>
      '$_selectedMonth-${_half == _ArHalf.first ? '01' : '16'}';

  Future<void> _loadAllocations() async {
    try {
      final svc = FacultyLoadService(auth: AuthScope.of(context));
      final res = await svc.getMyAllocations();
      if (mounted) setState(() => _allocations = res.rows);
    } catch (_) {
      // Fall back to manual/empty options if allocations fail to load.
    }
  }

  Future<void> _loadSubmittedPeriods() async {
    if (_periodLookupFailed) setState(() => _periodLookupFailed = false);
    try {
      final periods = await ReportsStore().activeArPeriods();
      if (mounted) setState(() => _submittedPeriods = periods);
    } catch (_) {
      if (mounted) setState(() => _periodLookupFailed = true);
    }
  }

  static const _maxAttachments = 5;
  static const _maxAttachmentBytes = 5 * 1024 * 1024;
  static const _allowedAttachmentExts = [
    'pdf',
    'docx',
    'xls',
    'xlsx',
    'jpg',
    'png',
  ];

  final List<Map<String, Object?>> _attachments = [];
  String? _attachmentError;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedMonth = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    _half = now.day <= 15 ? _ArHalf.first : _ArHalf.second;
    _monthOptions = List.generate(12, (i) {
      final d = DateTime(now.year, now.month - i, 1);
      return '${d.year}-${d.month.toString().padLeft(2, '0')}';
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final prefs = AppPreferencesScope.of(context);
      final initial = prefs.initialPeriodFor(DateTime.now());
      _selectedMonth = initial.monthKey;
      if (!_monthOptions.contains(_selectedMonth)) {
        _monthOptions = [_selectedMonth, ..._monthOptions];
      }
      _half = initial.isFirstHalf ? _ArHalf.first : _ArHalf.second;
      _loadSubmittedPeriods();
      _loadAllocations();
      final user = AuthScope.of(context).user;
      _facultyNameCtrl.text = user?.name ?? '';
      _facultyNumberCtrl.text = user?.employeeId ?? '';
      _collegeCtrl.text =
          (user?.department != null && user!.department!.trim().isNotEmpty)
          ? user.department!.trim()
          : 'COLLEGE OF LIBERAL ARTS AND SCIENCES';
      if (prefs.autoFillArFromMeet) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _courses.isEmpty && !_syncingMeet) {
            _syncFromMeet(silent: true);
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _facultyNameCtrl.dispose();
    _facultyNumberCtrl.dispose();
    _collegeCtrl.dispose();
    _notesCtrl.dispose();
    for (final c in _courses) {
      c.dispose();
    }
    super.dispose();
  }

  ({DateTime start, DateTime end, String label, String rangeText})
  _periodInfo() {
    final parts = _selectedMonth.split('-').map(int.parse).toList();
    final year = parts[0];
    final month = parts[1];
    final startDay = _half == _ArHalf.first ? 1 : 16;
    final endDay = _half == _ArHalf.first
        ? 15
        : DateTime(year, month + 1, 0).day;
    final start = DateTime(year, month, startDay);
    final end = DateTime(year, month, endDay);
    final halfStr = _half == _ArHalf.first ? 'I' : 'II';
    final label = '${_months[month - 1]} $year $halfStr';
    final shortMonth = _months[month - 1].substring(0, 3);
    final rangeText = '$shortMonth $startDay – $shortMonth $endDay, $year';
    return (start: start, end: end, label: label, rangeText: rangeText);
  }

  String _formatMonthOption(String ym) {
    final parts = ym.split('-').map(int.tryParse).toList();
    if (parts.length != 2 || parts[0] == null || parts[1] == null) return ym;
    return '${_months[parts[1]! - 1]} ${parts[0]}';
  }

  DateTime? _parseMeetDate(MeetItem item) {
    final raw = item.date.trim();
    if (raw.isEmpty) return null;

    final iso = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(raw);
    if (iso != null) {
      return DateTime.tryParse(
        '${iso.group(1)}-${iso.group(2)}-${iso.group(3)}',
      );
    }

    // Matches "January 2, 2027" or "Jan 2, 2027" (returned by /meetings/summaries).
    final mdy = RegExp(
      r'^([A-Za-z]+)\s+(\d{1,2}),?\s+(\d{4})$',
    ).firstMatch(raw);
    if (mdy != null) {
      final monName = mdy.group(1)!.toLowerCase();
      final monIdx = _months.indexWhere(
        (m) =>
            m.toLowerCase() == monName ||
            m.substring(0, 3).toLowerCase() == monName,
      );
      final day = int.tryParse(mdy.group(2)!);
      final year = int.tryParse(mdy.group(3)!);
      if (monIdx >= 0 && day != null && year != null) {
        return DateTime(year, monIdx + 1, day);
      }
    }

    return DateTime.tryParse(raw);
  }

  String _dayAbbrev(int weekday) {
    const names = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    return names[(weekday - 1).clamp(0, 6)];
  }

  Future<void> _syncFromMeet({bool silent = false}) async {
    final auth = AuthScope.of(context);
    final info = _periodInfo();
    setState(() => _syncingMeet = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final meetService = MeetService();
      meetService.auth = auth;
      await meetService.load();
      if (meetService.error != null) {
        throw Exception(meetService.error);
      }

      final sessions = meetService.items.where((item) {
        final d = _parseMeetDate(item);
        return d != null &&
            !d.isBefore(
              DateTime(info.start.year, info.start.month, info.start.day),
            ) &&
            !d.isAfter(DateTime(info.end.year, info.end.month, info.end.day));
      }).toList();

      if (!mounted) return;
      if (sessions.isEmpty) {
        if (!silent) {
          messenger.showSnackBar(
            SnackBar(
              content: Text('No Google Meet sessions found for ${info.label}.'),
            ),
          );
        }
        return;
      }

      setState(() {
        for (final item in sessions) {
          final d = _parseMeetDate(item);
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
          final heldDate = d == null
              ? ''
              : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
          final time = item.time.trim().isNotEmpty
              ? item.time.trim()
              : '08:00 AM–11:00 AM';

          _courses.add(
            _CourseBlockDraft(
              code: code,
              title: title,
              datesHeld: heldDate,
              topics: item.overview.isNotEmpty ? item.overview : item.title,
              tasks: item.actions.isEmpty
                  ? 'Lecture and Discussion, Activity'
                  : item.actions.map((a) => a.task).join(', '),
              rows: [
                _ScheduleRowDraft(
                  code: code,
                  section: 'BSIT',
                  units: '3',
                  days: d == null ? '' : _dayAbbrev(d.weekday),
                  time: time,
                  campus: 'CONGRESS',
                ),
              ],
            ),
          );
        }
      });

      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Added ${sessions.length} course${sessions.length == 1 ? '' : 's'} from Google Meet.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _syncingMeet = false);
    }
  }

  String _formatAllocationTimeRange(String raw) {
    final ranges = FacultyLoadService.toTimes(raw);
    if (ranges.isEmpty) return raw.trim();
    String fmt(String hhmm) {
      final norm = FacultyLoadService.to24HourTime(hhmm);
      final parts = norm.split(':');
      final h = int.tryParse(parts[0]) ?? 8;
      final m = parts.length > 1 ? parts[1] : '00';
      final suffix = h >= 12 ? 'PM' : 'AM';
      final h12 = h % 12 == 0 ? 12 : h % 12;
      return '${h12.toString().padLeft(2, '0')}:$m $suffix';
    }

    return ranges
        .map((r) {
          final norm = FacultyLoadService.normalize24Range(r);
          final parts = norm.split('-');
          if (parts.length != 2) return r;
          return '${fmt(parts[0])}–${fmt(parts[1])}';
        })
        .join(' | ');
  }

  String _formatAllocationDays(String raw) {
    const map = {
      'M': 'MON',
      'MON': 'MON',
      'T': 'TUE',
      'TUE': 'TUE',
      'W': 'WED',
      'WED': 'WED',
      'TH': 'THU',
      'THU': 'THU',
      'F': 'FRI',
      'FRI': 'FRI',
      'S': 'SAT',
      'SAT': 'SAT',
      'SU': 'SUN',
      'SUN': 'SUN',
    };
    return FacultyLoadService.toDays(raw).map((d) => map[d] ?? d).join(' | ');
  }

  Future<void> _addCourseFromAllocations() async {
    if (_allocations.isEmpty) {
      _addEmptyCourse();
      return;
    }

    final grouped = <String, List<LoadRow>>{};
    for (final row in _allocations) {
      final code = row.subjectCode.trim().toUpperCase();
      if (code.isEmpty) continue;
      grouped.putIfAbsent(code, () => []).add(row);
    }

    final colors = ThemeScope.colorsOf(context);
    final selectedCode = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        final entries = grouped.entries.toList()
          ..sort((a, b) => a.key.compareTo(b.key));
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Add Allocated Course',
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Choose from your assigned courses.',
                  style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final code = entries[i].key;
                      final list = entries[i].value;
                      final first = list.first;
                      final sections = list
                          .map((r) => '${r.program} ${r.yearSection}'.trim())
                          .join(', ');
                      return InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => Navigator.of(ctx).pop(code),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: colors.bgSecondary,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: colors.border),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '$code · ${first.units} units',
                                      style: TextStyle(
                                        color: colors.accentActive,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      first.description,
                                      style: TextStyle(
                                        color: colors.text,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      sections,
                                      style: TextStyle(
                                        color: colors.textSecondary,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.add_circle_outline_rounded,
                                color: colors.accentActive,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: () => Navigator.of(ctx).pop('__BLANK__'),
                  child: const Text('Add Blank Course'),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || selectedCode == null) return;
    if (selectedCode == '__BLANK__') {
      _addEmptyCourse();
      return;
    }

    final list = grouped[selectedCode] ?? const [];
    if (list.isEmpty) return;
    final first = list.first;
    final defaultCampus = _collegeCtrl.text.trim().isNotEmpty
        ? 'CONGRESS'
        : 'CONGRESS';
    setState(() {
      _courses.add(
        _CourseBlockDraft(
          code: first.subjectCode,
          title: first.description,
          topics: '${first.subjectCode} LECTURE & DISCUSSION',
          tasks: 'Lecture and Discussion, Activity',
          locked: true,
          rows: [
            for (final a in list)
              _ScheduleRowDraft(
                code: a.subjectCode,
                section: '${a.program} ${a.yearSection}'.trim(),
                units: a.units,
                days: _formatAllocationDays(a.days),
                time: _formatAllocationTimeRange(a.times),
                campus: defaultCampus,
              ),
          ],
        ),
      );
    });
  }

  void _addEmptyCourse() {
    setState(() {
      _courses.add(_CourseBlockDraft());
    });
  }

  Future<void> _editScheduleRow(_CourseBlockDraft course, int rowIndex) async {
    final row = course.rows[rowIndex];
    final unitsCtrl = TextEditingController(text: row.units);
    final daysCtrl = TextEditingController(text: row.days);
    final timeCtrl = TextEditingController(text: row.time);

    var selectedCode = row.code.trim().toUpperCase();
    final secMatch = RegExp(
      r'^([A-Z0-9-]+)\s+([1-4])\s*-\s*([A-Z])$',
      caseSensitive: false,
    ).firstMatch(row.section.trim());
    var selectedProgram = secMatch?.group(1)?.toUpperCase() ?? '';
    var selectedYear = secMatch?.group(2) ?? '';
    var selectedSection = secMatch?.group(3)?.toUpperCase() ?? '';
    const campusChoices = ['CONGRESS', 'SOUTH', 'CAMARIN', 'BAGONG SILANG'];
    var selectedCampus = campusChoices.contains(row.campus.trim().toUpperCase())
        ? row.campus.trim().toUpperCase()
        : campusChoices.first;

    final colors = ThemeScope.colorsOf(context);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final courseAllocations = _allocations.where((a) {
              if (selectedCode.isEmpty) return true;
              return a.subjectCode.trim().toUpperCase() == selectedCode;
            }).toList();
            final effectiveAllocations = courseAllocations.isNotEmpty
                ? courseAllocations
                : _allocations;

            final codeOptions = {
              for (final a in _allocations) a.subjectCode.trim().toUpperCase(),
              if (selectedCode.isNotEmpty) selectedCode,
            }.where((e) => e.isNotEmpty).toList()..sort();

            final programOptions = {
              for (final a in effectiveAllocations)
                a.program.trim().toUpperCase(),
              if (selectedProgram.isNotEmpty) selectedProgram,
            }.where((e) => e.isNotEmpty).toList()..sort();
            if (programOptions.isEmpty) programOptions.add('BSIT');

            final yearOptions = {
              for (final a in effectiveAllocations)
                if (selectedProgram.isEmpty ||
                    a.program.trim().toUpperCase() == selectedProgram)
                  FacultyLoadService.parseYearSection(a.yearSection)?.year
                      .toString(),
            }.whereType<String>().toList()..sort();
            if (yearOptions.isEmpty) yearOptions.addAll(['1', '2', '3', '4']);
            if (selectedYear.isNotEmpty &&
                !yearOptions.contains(selectedYear)) {
              yearOptions.insert(0, selectedYear);
            }

            final sectionOptions = {
              for (final a in effectiveAllocations)
                if ((selectedProgram.isEmpty ||
                        a.program.trim().toUpperCase() == selectedProgram) &&
                    (selectedYear.isEmpty ||
                        FacultyLoadService.parseYearSection(a.yearSection)?.year
                                .toString() ==
                            selectedYear))
                  FacultyLoadService.parseYearSection(a.yearSection)?.section,
            }.whereType<String>().toList()..sort();
            if (sectionOptions.isEmpty) {
              sectionOptions.addAll(['A', 'B', 'C', 'D']);
            }
            if (selectedSection.isNotEmpty &&
                !sectionOptions.contains(selectedSection)) {
              sectionOptions.insert(0, selectedSection);
            }

            void applyMatchedAllocation(String prog, String yr, String sec) {
              final match = effectiveAllocations.where((a) {
                final ys = FacultyLoadService.parseYearSection(a.yearSection);
                return a.program.trim().toUpperCase() == prog &&
                    ys?.year.toString() == yr &&
                    ys?.section == sec;
              }).firstOrNull;
              if (match != null) {
                unitsCtrl.text = match.units;
                daysCtrl.text = _formatAllocationDays(match.days);
                timeCtrl.text = _formatAllocationTimeRange(match.times);
              }
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Edit Schedule Row',
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: DropdownButtonFormField<String>(
                            initialValue: codeOptions.contains(selectedCode)
                                ? selectedCode
                                : (codeOptions.isNotEmpty
                                      ? codeOptions.first
                                      : null),
                            isExpanded: true,
                            decoration: _inputDecoration(colors, 'Course Code'),
                            items: codeOptions
                                .map(
                                  (c) => DropdownMenuItem(
                                    value: c,
                                    child: Text(c),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setModalState(() {
                                selectedCode = v;
                                final firstMatch = _allocations
                                    .where(
                                      (a) =>
                                          a.subjectCode.trim().toUpperCase() ==
                                          v,
                                    )
                                    .firstOrNull;
                                if (firstMatch != null) {
                                  selectedProgram = firstMatch.program
                                      .trim()
                                      .toUpperCase();
                                  final ys =
                                      FacultyLoadService.parseYearSection(
                                        firstMatch.yearSection,
                                      );
                                  selectedYear = ys?.year.toString() ?? '';
                                  selectedSection = ys?.section ?? '';
                                  unitsCtrl.text = firstMatch.units;
                                  daysCtrl.text = _formatAllocationDays(
                                    firstMatch.days,
                                  );
                                  timeCtrl.text = _formatAllocationTimeRange(
                                    firstMatch.times,
                                  );
                                }
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _field(
                            colors,
                            unitsCtrl,
                            'Units',
                            keyboardType: TextInputType.number,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: DropdownButtonFormField<String>(
                            initialValue:
                                programOptions.contains(selectedProgram)
                                ? selectedProgram
                                : programOptions.first,
                            isExpanded: true,
                            decoration: _inputDecoration(colors, 'Program'),
                            items: programOptions
                                .map(
                                  (p) => DropdownMenuItem(
                                    value: p,
                                    child: Text(p),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setModalState(() {
                                selectedProgram = v;
                                applyMatchedAllocation(
                                  selectedProgram,
                                  selectedYear,
                                  selectedSection,
                                );
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: yearOptions.contains(selectedYear)
                                ? selectedYear
                                : yearOptions.first,
                            isExpanded: true,
                            decoration: _inputDecoration(colors, 'Year'),
                            items: yearOptions
                                .map(
                                  (y) => DropdownMenuItem(
                                    value: y,
                                    child: Text(y),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setModalState(() {
                                selectedYear = v;
                                applyMatchedAllocation(
                                  selectedProgram,
                                  selectedYear,
                                  selectedSection,
                                );
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue:
                                sectionOptions.contains(selectedSection)
                                ? selectedSection
                                : sectionOptions.first,
                            isExpanded: true,
                            decoration: _inputDecoration(colors, 'Sec'),
                            items: sectionOptions
                                .map(
                                  (s) => DropdownMenuItem(
                                    value: s,
                                    child: Text(s),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setModalState(() {
                                selectedSection = v;
                                applyMatchedAllocation(
                                  selectedProgram,
                                  selectedYear,
                                  selectedSection,
                                );
                              });
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _field(
                            colors,
                            daysCtrl,
                            'Days',
                            hint: 'MON, THU',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: selectedCampus,
                            isExpanded: true,
                            decoration: _inputDecoration(colors, 'Campus'),
                            items: campusChoices
                                .map(
                                  (c) => DropdownMenuItem(
                                    value: c,
                                    child: Text(c),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setModalState(() => selectedCampus = v);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _field(colors, timeCtrl, 'Time', hint: '08:00 AM–11:00 AM'),
                    const SizedBox(height: 16),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.accentActive,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: const Text('Save Row'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (saved == true && mounted) {
      final finalProg = selectedProgram.isNotEmpty ? selectedProgram : 'BSIT';
      final finalYrSec = (selectedYear.isNotEmpty && selectedSection.isNotEmpty)
          ? '$selectedYear-$selectedSection'
          : '';
      setState(() {
        row.code = selectedCode;
        row.section = [
          finalProg,
          finalYrSec,
        ].where((s) => s.isNotEmpty).join(' ');
        row.units = unitsCtrl.text.trim();
        row.days = daysCtrl.text.trim();
        row.time = timeCtrl.text.trim();
        row.campus = selectedCampus;
      });
    }

    unitsCtrl.dispose();
    daysCtrl.dispose();
    timeCtrl.dispose();
  }

  HistoryRecord _buildPreviewRecord() {
    final info = _periodInfo();
    final combinedTopics = _courses
        .map((c) => '${c.displayTitle}: ${c.topicsCtrl.text.trim()}')
        .where((s) => s.trim().isNotEmpty)
        .join(' · ');
    final combinedTasks = _courses
        .map((c) => '${c.displayTitle}: ${c.tasksCtrl.text.trim()}')
        .where((s) => s.trim().isNotEmpty)
        .join(' · ');

    return HistoryRecord(
      id: 'PREVIEW',
      type: 'AR',
      period: info.label,
      reference: 'AR-PREVIEW',
      submitted: DateTime.now().toIso8601String(),
      status: 'Draft',
      stage: 'Checker',
      stages: const [],
      currentStageIndex: 0,
      isPastFlow: false,
      event: 'Draft preview',
      facultyName: _facultyNameCtrl.text.trim(),
      facultyNumber: _facultyNumberCtrl.text.trim(),
      college: _collegeCtrl.text.trim(),
      tables: _courses
          .map(
            (c) => HistoryTable(
              title: c.displayTitle,
              meta: c.datesHeldCtrl.text.trim(),
              datesHeld: c.datesHeldCtrl.text.trim(),
              topics: c.topicsCtrl.text.trim(),
              tasks: c.tasksCtrl.text.trim(),
              columns: const [
                'Code',
                'Program, Year & Section',
                'Units',
                'Days',
                'Time',
                'Campus',
              ],
              rows: c.rows.map((r) => r.toStringRow()).toList(),
            ),
          )
          .toList(),
      topics: combinedTopics,
      tasks: combinedTasks,
      notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
      attachment: _attachments.isEmpty
          ? null
          : _attachments.map((a) => a['name'] as String).join(', '),
      reviewer: 'Checker',
      reviewedAt: '—',
      remark: 'Draft preview',
    );
  }

  void _openPreview() {
    if (_courses.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add at least one course before previewing.'),
        ),
      );
      return;
    }
    final colors = ThemeScope.colorsOf(context);
    final record = _buildPreviewRecord();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: colors.canvas,
          appBar: AppBar(
            backgroundColor: colors.canvas,
            elevation: 0,
            title: Text(
              'AR Draft Preview',
              style: TextStyle(
                color: colors.text,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [ArDocumentPreview(record: record)],
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_submitting ||
        _submittedPeriods?.contains(_selectedPeriodStart) != false) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    if (_facultyNameCtrl.text.trim().isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Please enter your Faculty Name.')),
      );
      return;
    }
    if (_courses.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Add at least one course or sync from Google Meet.'),
        ),
      );
      return;
    }

    final auth = AuthScope.of(context);
    final info = _periodInfo();
    final now = DateTime.now().toIso8601String();
    final reference = 'AR-${DateTime.now().millisecondsSinceEpoch}';

    String dateOnly(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';

    final tables = _courses.map((c) {
      return <String, Object?>{
        'title': c.displayTitle,
        'meta': c.datesHeldCtrl.text.trim(),
        'datesHeld': c.datesHeldCtrl.text.trim(),
        'topics': c.topicsCtrl.text.trim().isNotEmpty
            ? c.topicsCtrl.text.trim()
            : 'Course instruction',
        'tasks': c.tasksCtrl.text.trim().isNotEmpty
            ? c.tasksCtrl.text.trim()
            : 'Lecture and Discussion, Activity',
        'columns': const [
          'Code',
          'Program, Year & Section',
          'Units',
          'Days',
          'Time',
          'Campus',
        ],
        'rows': c.rows.map((r) => r.toPayloadRow()).toList(),
      };
    }).toList();

    final combinedTopics = _courses
        .map((c) => '${c.displayTitle}: ${c.topicsCtrl.text.trim()}')
        .where((s) => s.trim().isNotEmpty)
        .join(' · ');
    final combinedTasks = _courses
        .map((c) => '${c.displayTitle}: ${c.tasksCtrl.text.trim()}')
        .where((s) => s.trim().isNotEmpty)
        .join(' · ');
    final notes = _notesCtrl.text.trim();

    final payload = <String, Object?>{
      'id': reference,
      'reference': reference,
      'is_revision': false,
      'type': 'AR',
      'period': info.label,
      'periodStart': dateOnly(info.start),
      'periodEnd': dateOnly(info.end),
      'units': '${_courses.length} course${_courses.length == 1 ? '' : 's'}',
      'submitted': now,
      'status': 'Pending',
      'stage': 'Checker',
      'currentStage': 'Checker',
      'stage_key': 'AR-AP-STG-1',
      'approval_stage': 'AR-AP-STG-1',
      'stage_order': 1,
      'email': auth.user?.email,
      'facultyEmail': auth.user?.email,
      'facultyName': _facultyNameCtrl.text.trim(),
      'facultyNumber': _facultyNumberCtrl.text.trim(),
      'event': 'AR submitted · ${info.label}',
      'record': {
        'id': null,
        'report_id': null,
        'period': info.label,
        'reference': reference,
        'email': auth.user?.email,
        'facultyEmail': auth.user?.email,
        'facultyName': _facultyNameCtrl.text.trim(),
        'facultyNumber': _facultyNumberCtrl.text.trim(),
        'college': _collegeCtrl.text.trim(),
        'tables': tables,
        'topics': combinedTopics.isNotEmpty
            ? combinedTopics
            : 'Course instruction',
        'tasks': combinedTasks.isNotEmpty
            ? combinedTasks
            : 'Lecture and Discussion, Activity',
        'notes': notes.isNotEmpty ? notes : 'Submitted from ARIS Mobile.',
        if (_attachments.isNotEmpty)
          'attachment': _attachments.map((a) => a['name'] as String).join(', '),
        if (_attachments.isNotEmpty) 'attachmentFile': _attachments.first,
        if (_attachments.isNotEmpty) 'attachmentFiles': _attachments,
        'reviewer': 'Faculty Checker',
        'reviewedAt': now,
        'remark': 'Received and queued for review.',
      },
    };

    setState(() => _submitting = true);
    final nav = Navigator.of(context);
    try {
      await ReportsStore().submitArPayload(payload);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('${info.label} AR submitted for review.')),
      );
      nav.pop(true);
    } on ArPeriodAlreadySubmitted catch (error) {
      if (!mounted) return;
      setState(() => _submittedPeriods?.add(dateOnly(info.start)));
      messenger.showSnackBar(SnackBar(content: Text(error.toString())));
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _mimeTypeForExt(String ext) {
    switch (ext) {
      case 'pdf':
        return 'application/pdf';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'xls':
        return 'application/vnd.ms-excel';
      case 'xlsx':
        return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      case 'jpg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      default:
        return 'application/octet-stream';
    }
  }

  String _formatFileSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / 1024).round().clamp(1, 1024)} KB';
  }

  Future<void> _pickAttachment() async {
    final remaining = _maxAttachments - _attachments.length;
    if (remaining <= 0) {
      setState(() {
        _attachmentError = 'Maximum of $_maxAttachments attachments reached.';
      });
      return;
    }

    try {
      List<PlatformFile> files;
      try {
        files = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: _allowedAttachmentExts,
        );
      } on PlatformException {
        files = await FilePicker.pickFiles(type: FileType.any);
      }
      if (files.isEmpty) return;

      final errors = <String>[];
      final added = <Map<String, Object?>>[];

      for (final file in files.take(remaining)) {
        final ext = file.name.split('.').last.toLowerCase();
        if (!_allowedAttachmentExts.contains(ext)) {
          errors.add('${file.name}: unsupported file type.');
          continue;
        }
        final knownLen = file.lengthSync();
        if (knownLen != null && knownLen > _maxAttachmentBytes) {
          errors.add('${file.name}: exceeds 5 MB limit.');
          continue;
        }
        final bytes = await file.readAsBytes();
        if (bytes.length > _maxAttachmentBytes) {
          errors.add('${file.name}: exceeds 5 MB limit.');
          continue;
        }
        added.add({
          'name': file.name,
          'mimetype': _mimeTypeForExt(ext),
          'size': bytes.length,
          'content': base64Encode(bytes),
        });
      }

      if (files.length > remaining) {
        errors.add('Only up to $_maxAttachments attachments can be added.');
      }

      if (!mounted) return;
      setState(() {
        _attachments.addAll(added);
        _attachmentError = errors.isEmpty ? null : errors.join(' ');
      });
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        _attachmentError =
            'File picker plugin not loaded. Please stop and rebuild the app.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _attachmentError = 'Could not pick files: $e';
      });
    }
  }

  Widget _supportingAttachmentCard(AppColors colors) {
    final isFull = _attachments.length >= _maxAttachments;

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _sectionTitle(colors, '04 · Supporting Attachment'),
              ),
              Text(
                '${_attachments.length}/$_maxAttachments',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Upload up to $_maxAttachments files (max 5 MB each).',
            style: TextStyle(color: colors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 10),
          InkWell(
            onTap: (_submitting || isFull) ? null : _pickAttachment,
            borderRadius: BorderRadius.circular(12),
            child: Opacity(
              opacity: isFull ? 0.6 : 1,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  color: colors.bgSecondary,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.border),
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.upload_file_rounded,
                      color: colors.accentActive,
                      size: 26,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isFull
                          ? 'Maximum $_maxAttachments attachments added'
                          : 'Tap to add files',
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'PDF · DOCX · XLS · XLSX · JPG · PNG (Max 5 MB each)',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_attachments.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (var i = 0; i < _attachments.length; i++)
              _attachmentTile(colors, _attachments[i], i),
          ],
          if (_attachmentError != null) ...[
            const SizedBox(height: 8),
            Text(
              _attachmentError!,
              style: TextStyle(
                color: colors.error,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _attachmentTile(
    AppColors colors,
    Map<String, Object?> file,
    int index,
  ) {
    final name = (file['name'] as String?) ?? 'Attachment';
    final size = (file['size'] as int?) ?? 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.accentActive.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.accentActive.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.insert_drive_file_outlined,
            size: 18,
            color: colors.accentActive,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  _formatFileSize(size),
                  style: TextStyle(color: colors.textSecondary, fontSize: 11),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: _submitting
                ? null
                : () => setState(() {
                    _attachments.removeAt(index);
                    _attachmentError = null;
                  }),
            icon: Icon(Icons.close_rounded, size: 18, color: colors.error),
            visualDensity: VisualDensity.compact,
            tooltip: 'Remove file',
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);
    final info = _periodInfo();

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.canvas,
        elevation: 0,
        title: Text(
          'Submit AR',
          style: TextStyle(
            color: colors.text,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  Text(
                    'Complete your Accomplishment Report details, sync Google Meet sessions, or add courses manually.',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionTitle(colors, '01 · Record Information'),
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String>(
                          initialValue: _selectedMonth,
                          isExpanded: true,
                          decoration: _inputDecoration(colors, 'Month'),
                          dropdownColor: colors.surface,
                          items: _monthOptions
                              .map(
                                (m) => DropdownMenuItem(
                                  value: m,
                                  child: Text(_formatMonthOption(m)),
                                ),
                              )
                              .toList(),
                          onChanged: _submitting
                              ? null
                              : (val) {
                                  if (val != null) {
                                    setState(() => _selectedMonth = val);
                                  }
                                },
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _halfButton(
                                colors,
                                label: 'Period I (1–15)',
                                selected: _half == _ArHalf.first,
                                onTap: () =>
                                    setState(() => _half = _ArHalf.first),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _halfButton(
                                colors,
                                label: 'Period II (16–end)',
                                selected: _half == _ArHalf.second,
                                onTap: () =>
                                    setState(() => _half = _ArHalf.second),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Coverage: ${info.rangeText}',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionTitle(colors, '02 · Faculty Information'),
                        const SizedBox(height: 10),
                        _field(colors, _facultyNameCtrl, 'Faculty Name'),
                        const SizedBox(height: 10),
                        _field(
                          colors,
                          _facultyNumberCtrl,
                          'Faculty / Employee #',
                        ),
                        const SizedBox(height: 10),
                        _field(colors, _collegeCtrl, 'College / Department'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionTitle(
                          colors,
                          '03 · Teaching Load (${_courses.length})',
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Sync completed Google Meet sessions for this period or add courses manually.',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: (_syncingMeet || _submitting)
                                    ? null
                                    : _syncFromMeet,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: colors.accentActive,
                                  side: BorderSide(color: colors.accentActive),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 10,
                                  ),
                                ),
                                icon: _syncingMeet
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.sync_rounded, size: 17),
                                label: Text(
                                  _syncingMeet ? 'Syncing...' : 'Sync Meet',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _submitting
                                    ? null
                                    : _addCourseFromAllocations,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: colors.text,
                                  side: BorderSide(color: colors.border),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 10,
                                  ),
                                ),
                                icon: const Icon(Icons.add_rounded, size: 17),
                                label: const Text(
                                  'Add Course',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_courses.isEmpty) ...[
                          const SizedBox(height: 16),
                          Center(
                            child: Text(
                              'No courses added yet.',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ] else
                          for (var i = 0; i < _courses.length; i++)
                            _courseCard(colors, _courses[i], i),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _supportingAttachmentCard(colors),
                  const SizedBox(height: 12),
                  SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionTitle(colors, '05 · Remarks & Notes'),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _notesCtrl,
                          maxLines: 3,
                          decoration: _inputDecoration(
                            colors,
                            'Optional memo for checker / HR',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            _bottomBar(colors, info.label),
          ],
        ),
      ),
    );
  }

  Widget _courseCard(AppColors colors, _CourseBlockDraft course, int index) {
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.bgSecondary,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Course ${index + 1}',
                  style: TextStyle(
                    color: colors.accentActive,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                onPressed: _submitting
                    ? null
                    : () => setState(() {
                        _courses.removeAt(index).dispose();
                      }),
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 19,
                  color: colors.error,
                ),
                visualDensity: VisualDensity.compact,
                tooltip: 'Remove course',
              ),
            ],
          ),
          if (course.locked)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: colors.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      course.codeCtrl.text.trim(),
                      style: TextStyle(
                        color: colors.accentActive,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    course.titleCtrl.text.trim(),
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            )
          else ...[
            if (_allocations.isNotEmpty) ...[
              Builder(
                builder: (context) {
                  final profCodes = {
                    for (final a in _allocations)
                      a.subjectCode.trim().toUpperCase(),
                  }.where((c) => c.isNotEmpty).toList()
                    ..sort();
                  final curCode = course.codeCtrl.text.trim().toUpperCase();
                  return DropdownButtonFormField<String>(
                    initialValue: profCodes.contains(curCode) ? curCode : '',
                    isExpanded: true,
                    decoration: _inputDecoration(colors, 'Code'),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Select course code'),
                      ),
                      for (final c in profCodes)
                        DropdownMenuItem(value: c, child: Text(c)),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() {
                        course.codeCtrl.text = v;
                        final matching = _allocations
                            .where(
                              (a) =>
                                  a.subjectCode.trim().toUpperCase() == v,
                            )
                            .toList();
                        if (matching.isNotEmpty) {
                          course.titleCtrl.text = matching.first.description;
                          course.rows
                            ..clear()
                            ..addAll([
                              for (final a in matching)
                                _ScheduleRowDraft(
                                  code: a.subjectCode,
                                  section: '${a.program} ${a.yearSection}'.trim(),
                                  units: a.units,
                                  days: _formatAllocationDays(a.days),
                                  time: _formatAllocationTimeRange(a.times),
                                  campus: 'CONGRESS',
                                ),
                            ]);
                        }
                      });
                    },
                  );
                },
              ),
            ] else
              _field(colors, course.codeCtrl, 'Code'),
            const SizedBox(height: 8),
            TextField(
              controller: course.titleCtrl,
              minLines: 1,
              maxLines: 3,
              decoration: _inputDecoration(colors, 'Course Title'),
            ),
          ],
          const SizedBox(height: 8),
          _datesHeldPicker(colors, course),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Schedule Rows (${course.rows.length})',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _submitting
                    ? null
                    : () => setState(() {
                        course.rows.add(
                          _ScheduleRowDraft(
                            code: course.codeCtrl.text.trim(),
                            section: 'BSIT',
                            units: '3',
                            days: 'MON',
                            time: '08:00 AM–11:00 AM',
                            campus: 'CONGRESS',
                          ),
                        );
                      }),
                icon: Icon(Icons.add, size: 15, color: colors.accentActive),
                label: Text(
                  'Add Row',
                  style: TextStyle(
                    color: colors.accentActive,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          for (var r = 0; r < course.rows.length; r++)
            _scheduleRowTile(colors, course, r),
          const SizedBox(height: 8),
          TextField(
            controller: course.topicsCtrl,
            maxLines: 2,
            decoration: _inputDecoration(colors, 'Topics Discussed'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: course.tasksCtrl,
            maxLines: 2,
            decoration: _inputDecoration(colors, 'Task / Activity Description'),
          ),
        ],
      ),
    );
  }

  Widget _scheduleRowTile(
    AppColors colors,
    _CourseBlockDraft course,
    int rowIndex,
  ) {
    final row = course.rows[rowIndex];

    Widget detailCell(String label, String value) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value.isEmpty ? '—' : value,
            style: TextStyle(
              color: colors.text,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      );
    }

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: _submitting ? null : () => _editScheduleRow(course, rowIndex),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 12),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.border.withValues(alpha: 0.85)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (row.code.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: colors.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      row.code,
                      style: TextStyle(
                        color: colors.accentActive,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  )
                else
                  Text(
                    'Schedule Row ${rowIndex + 1}',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                const Spacer(),
                IconButton(
                  tooltip: 'Edit row',
                  visualDensity: VisualDensity.compact,
                  onPressed: _submitting
                      ? null
                      : () => _editScheduleRow(course, rowIndex),
                  icon: Icon(
                    Icons.edit_outlined,
                    size: 17,
                    color: colors.accentActive,
                  ),
                ),
                IconButton(
                  tooltip: 'Remove row',
                  visualDensity: VisualDensity.compact,
                  onPressed: _submitting
                      ? null
                      : () => setState(() => course.rows.removeAt(rowIndex)),
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 17,
                    color: colors.error,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: detailCell('Program / Sec', row.section),
                ),
                const SizedBox(width: 10),
                Expanded(child: detailCell('Units', row.units)),
                const SizedBox(width: 10),
                Expanded(flex: 2, child: detailCell('Campus', row.campus)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: detailCell('Days', row.days)),
                const SizedBox(width: 10),
                Expanded(flex: 2, child: detailCell('Time', row.time)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _bottomBar(AppColors colors, String periodLabel) {
    final alreadySubmitted =
        _submittedPeriods?.contains(_selectedPeriodStart) == true;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$periodLabel · ${_courses.length} course${_courses.length == 1 ? '' : 's'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _submitting ? null : _openPreview,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.accentActive,
                    side: BorderSide(color: colors.accentActive),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  icon: const Icon(Icons.visibility_outlined, size: 17),
                  label: const Text('Preview'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _periodLookupFailed
                        ? _loadSubmittedPeriods
                        : _submitting ||
                              _submittedPeriods == null ||
                              alreadySubmitted
                        ? null
                        : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.accentActive,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: _submitting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.send_rounded, size: 17),
                    label: Text(
                      _submitting
                          ? 'Submitting...'
                          : _periodLookupFailed
                          ? 'Retry period check'
                          : _submittedPeriods == null
                          ? 'Checking period...'
                          : alreadySubmitted
                          ? 'Already submitted'
                          : 'Submit AR',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _halfButton(
    AppColors colors, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: _submitting ? null : onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: selected
              ? colors.accentActive.withValues(alpha: 0.12)
              : colors.bgSecondary,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? colors.accentActive : colors.border,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: selected ? colors.accentActive : colors.textSecondary,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(AppColors colors, String text) {
    return Text(
      text,
      style: TextStyle(
        color: colors.text,
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  List<String> _parseHeldDates(String raw) {
    final out = <String>[];
    final tokenPattern = RegExp(
      r'\d{4}-\d{2}-\d{2}|[A-Za-z]+\s+\d{1,2},?\s+\d{4}',
    );
    for (final match in tokenPattern.allMatches(raw)) {
      final t = match.group(0)!.trim();
      if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(t)) {
        if (!out.contains(t)) out.add(t);
        continue;
      }
      final m = RegExp(
        r'^([A-Za-z]+)\s+(\d{1,2}),?\s+(\d{4})$',
      ).firstMatch(t);
      if (m != null) {
        final monIdx = _months.indexWhere(
          (name) => name.toLowerCase().startsWith(m.group(1)!.toLowerCase()),
        );
        if (monIdx >= 0) {
          final iso =
              '${m.group(3)}-${(monIdx + 1).toString().padLeft(2, '0')}-${m.group(2)!.padLeft(2, '0')}';
          if (!out.contains(iso)) out.add(iso);
        }
      }
    }
    out.sort();
    return out;
  }

  String _formatHeldDateChip(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    return '${_months[d.month - 1].substring(0, 3)} ${d.day}, ${d.year}';
  }

  Future<void> _pickHeldDate(_CourseBlockDraft course) async {
    final info = _periodInfo();
    final existing = _parseHeldDates(course.datesHeldCtrl.text);
    final initial = existing.isNotEmpty
        ? (DateTime.tryParse(existing.last) ?? info.start)
        : info.start;
    final clampedInitial = initial.isBefore(info.start)
        ? info.start
        : (initial.isAfter(info.end) ? info.end : initial);

    final picked = await showDatePicker(
      context: context,
      initialDate: clampedInitial,
      firstDate: info.start,
      lastDate: info.end,
      helpText: 'Select class date (${info.rangeText})',
    );
    if (picked == null || !mounted) return;
    final iso =
        '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    final next = {...existing, iso}.toList()..sort();
    setState(() {
      course.datesHeldCtrl.text = next.join(',');
    });
  }

  Widget _datesHeldPicker(AppColors colors, _CourseBlockDraft course) {
    final info = _periodInfo();
    final dates = _parseHeldDates(course.datesHeldCtrl.text);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Dates / Classes Held',
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Allowed: ${info.rangeText}',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: _submitting ? null : () => _pickHeldDate(course),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.accentActive,
                  side: BorderSide(color: colors.accentActive),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.calendar_today_rounded, size: 14),
                label: const Text(
                  'Pick Date',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          if (dates.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final d in dates)
                  Chip(
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    backgroundColor: colors.accent.withValues(alpha: 0.14),
                    side: BorderSide(
                      color: colors.accent.withValues(alpha: 0.4),
                    ),
                    label: Text(
                      _formatHeldDateChip(d),
                      style: TextStyle(
                        color: colors.accentActive,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    deleteIcon: Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: colors.accentActive,
                    ),
                    onDeleted: _submitting
                        ? null
                        : () {
                            final next = dates.where((x) => x != d).toList();
                            setState(() {
                              course.datesHeldCtrl.text = next.join(',');
                            });
                          },
                  ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 4),
            Text(
              'No dates selected yet.',
              style: TextStyle(color: colors.textSecondary, fontSize: 11.5),
            ),
          ],
        ],
      ),
    );
  }

  Widget _field(
    AppColors colors,
    TextEditingController controller,
    String label, {
    String? hint,
    TextInputType? keyboardType,
    bool enabled = true,
  }) {
    return TextField(
      controller: controller,
      enabled: enabled,
      keyboardType: keyboardType,
      decoration: _inputDecoration(colors, label, hint: hint),
    );
  }

  InputDecoration _inputDecoration(
    AppColors colors,
    String label, {
    String? hint,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: colors.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: colors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: colors.border),
      ),
    );
  }
}
