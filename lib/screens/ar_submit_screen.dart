import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/history_record.dart';
import '../models/meet_item.dart';
import '../services/auth_scope.dart';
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

  _CourseBlockDraft({
    String code = '',
    String title = '',
    String datesHeld = '',
    String topics = '',
    String tasks = '',
    List<_ScheduleRowDraft>? rows,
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
  Set<String>? _submittedPeriods;
  bool _periodLookupFailed = false;

  String get _selectedPeriodStart =>
      '$_selectedMonth-${_half == _ArHalf.first ? '01' : '16'}';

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
      _loadSubmittedPeriods();
      final user = AuthScope.of(context).user;
      _facultyNameCtrl.text = user?.name ?? '';
      _facultyNumberCtrl.text = user?.employeeId ?? '';
      _collegeCtrl.text =
          (user?.department != null && user!.department!.trim().isNotEmpty)
          ? user.department!.trim()
          : 'COLLEGE OF LIBERAL ARTS AND SCIENCES';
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
    final iso = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(item.date);
    if (iso != null) {
      return DateTime.tryParse('${iso.group(1)}-${iso.group(2)}-${iso.group(3)}');
    }
    return DateTime.tryParse(item.date);
  }

  String _dayAbbrev(int weekday) {
    const names = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    return names[(weekday - 1).clamp(0, 6)];
  }

  Future<void> _syncFromMeet() async {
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
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'No Google Meet sessions found for ${info.label}.',
            ),
          ),
        );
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
              : '${_months[d.month - 1].substring(0, 3)} ${d.day}, ${d.year}';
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

  void _addEmptyCourse() {
    setState(() {
      _courses.add(
        _CourseBlockDraft(
          rows: [
            _ScheduleRowDraft(
              code: '',
              section: 'BSIT',
              units: '3',
              days: 'MON',
              time: '08:00 AM–11:00 AM',
              campus: 'CONGRESS',
            ),
          ],
        ),
      );
    });
  }

  Future<void> _editScheduleRow(
    _CourseBlockDraft course,
    int rowIndex,
  ) async {
    final row = course.rows[rowIndex];
    final codeCtrl = TextEditingController(text: row.code);
    final sectionCtrl = TextEditingController(text: row.section);
    final unitsCtrl = TextEditingController(text: row.units);
    final daysCtrl = TextEditingController(text: row.days);
    final timeCtrl = TextEditingController(text: row.time);
    final campusCtrl = TextEditingController(text: row.campus);

    final colors = ThemeScope.colorsOf(context);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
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
                      child: _field(colors, codeCtrl, 'Course Code'),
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
                _field(colors, sectionCtrl, 'Program, Year & Section'),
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
                    Expanded(child: _field(colors, campusCtrl, 'Campus')),
                  ],
                ),
                const SizedBox(height: 10),
                _field(
                  colors,
                  timeCtrl,
                  'Time',
                  hint: '08:00 AM–11:00 AM',
                ),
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

    if (saved == true && mounted) {
      setState(() {
        row.code = codeCtrl.text.trim();
        row.section = sectionCtrl.text.trim();
        row.units = unitsCtrl.text.trim();
        row.days = daysCtrl.text.trim();
        row.time = timeCtrl.text.trim();
        row.campus = campusCtrl.text.trim();
      });
    }

    codeCtrl.dispose();
    sectionCtrl.dispose();
    unitsCtrl.dispose();
    daysCtrl.dispose();
    timeCtrl.dispose();
    campusCtrl.dispose();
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
    if (_submitting || _submittedPeriods?.contains(_selectedPeriodStart) != false) return;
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
                    style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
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
                      _field(colors, _facultyNumberCtrl, 'Faculty / Employee #'),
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
                              onPressed: _submitting ? null : _addEmptyCourse,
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

  Widget _courseCard(
    AppColors colors,
    _CourseBlockDraft course,
    int index,
  ) {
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
          Row(
            children: [
              Expanded(
                flex: 2,
                child: _field(colors, course.codeCtrl, 'Code'),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: _field(colors, course.titleCtrl, 'Course Title'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _field(
            colors,
            course.datesHeldCtrl,
            'Dates Held',
            hint: 'Dec 4, 2026',
          ),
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
    final summary = [
      if (row.code.isNotEmpty) row.code,
      if (row.section.isNotEmpty) row.section,
      if (row.units.isNotEmpty) '${row.units}u',
      if (row.days.isNotEmpty) row.days,
      if (row.time.isNotEmpty) row.time,
      if (row.campus.isNotEmpty) row.campus,
    ].join(' · ');

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.border.withValues(alpha: 0.7)),
      ),
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        title: Text(
          summary.isEmpty ? 'Tap to fill schedule row' : summary,
          style: TextStyle(color: colors.text, fontSize: 12),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.edit_outlined, size: 16, color: colors.accentActive),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: _submitting
                  ? null
                  : () => setState(() => course.rows.removeAt(rowIndex)),
              child: Icon(Icons.close_rounded, size: 17, color: colors.error),
            ),
          ],
        ),
        onTap: _submitting ? null : () => _editScheduleRow(course, rowIndex),
      ),
    );
  }

  Widget _bottomBar(AppColors colors, String periodLabel) {
    final alreadySubmitted = _submittedPeriods?.contains(_selectedPeriodStart) == true;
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
                        : _submitting || _submittedPeriods == null || alreadySubmitted ? null : _submit,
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
                          : _periodLookupFailed ? 'Retry period check'
                          : _submittedPeriods == null ? 'Checking period...'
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

  Widget _field(
    AppColors colors,
    TextEditingController controller,
    String label, {
    String? hint,
    TextInputType? keyboardType,
  }) {
    return TextField(
      controller: controller,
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
