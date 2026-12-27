import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/auth_scope.dart';
import '../services/faculty_load_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_scope.dart';
import '../widgets/section_card.dart';

class FacultyLoadScreen extends StatefulWidget {
  const FacultyLoadScreen({super.key});

  @override
  State<FacultyLoadScreen> createState() => _FacultyLoadScreenState();
}

class _FacultyLoadScreenState extends State<FacultyLoadScreen> {
  static const _semesters = ['1st', '2nd', 'Summer'];

  FacultyLoadService? _service;
  String _academicYear = '';
  String _semester = '1st';
  List<LoadRow>? _current;
  bool _loading = false;
  String? _error;
  String? _bannerText;
  bool _bannerError = false;

  List<String> get _academicYearOptions {
    final nowYear = DateTime.now().year;
    final baseStart = DateTime.now().month >= 6 ? nowYear : nowYear - 1;
    final list = [
      for (var y = baseStart - 2; y <= baseStart + 2; y++) '$y-${y + 1}',
    ];
    if (_academicYear.isNotEmpty && !list.contains(_academicYear)) {
      list.insert(0, _academicYear);
    }
    return list;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_service == null) {
      _service = FacultyLoadService(auth: AuthScope.of(context));
      _initTermAndLoad();
    }
  }

  Future<void> _initTermAndLoad() async {
    final svc = _service;
    if (svc == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final term = await svc.getCurrentTerm();
      if (!mounted) return;
      setState(() {
        _academicYear = term.academicYear;
        _semester = term.semester;
      });
      await _loadAllocations(term.academicYear, term.semester);
    } catch (_) {
      if (mounted) await _loadAllocations();
    }
  }

  Future<void> _loadAllocations([String? year, String? sem]) async {
    final svc = _service;
    if (svc == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await svc.getMyAllocations(
        academicYear: year ?? _academicYear,
        semester: sem ?? _semester,
      );
      if (!mounted) return;
      setState(() {
        _current = res.rows;
        if (_academicYear.isEmpty) _academicYear = res.academicYear;
        if (sem == null) _semester = res.semester;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _deleteAllocation(LoadRow row) async {
    final id = row.id;
    final svc = _service;
    if (id == null || svc == null || _loading) return;
    setState(() {
      _loading = true;
      _bannerText = null;
    });
    try {
      await svc.deleteAllocation(id);
      if (!mounted) return;
      setState(() {
        _bannerText = 'Removed ${row.subjectCode} (${row.yearSection}).';
        _bannerError = false;
      });
      await _loadAllocations();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _bannerText = e.toString().replaceFirst('Exception: ', '');
        _bannerError = true;
        _loading = false;
      });
    }
  }

  Future<void> _openImportModal() async {
    final svc = _service;
    if (svc == null) return;
    final savedMsg = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        fullscreenDialog: true,
        builder: (_) => _ImportDocxModal(
          service: svc,
          current: _current ?? const [],
          academicYear: _academicYear.isEmpty
              ? _academicYearOptions.first
              : _academicYear,
          semester: _semester,
        ),
      ),
    );
    if (savedMsg != null && mounted) {
      setState(() {
        _bannerText = savedMsg;
        _bannerError = false;
      });
      await _loadAllocations();
    }
  }

  int _sumUnits(List<LoadRow> rows) =>
      rows.fold(0, (sum, r) => sum + (int.tryParse(r.units.trim()) ?? 0));

  @override
  Widget build(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);
    final rows = _current;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.canvas,
        foregroundColor: colors.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: const Text(
          'Faculty Load & Allocations',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : () => _loadAllocations(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openImportModal,
        backgroundColor: colors.accentActive,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.upload_file_rounded),
        label: const Text(
          'Import DOCX',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadAllocations(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
          children: [
            SectionCard(
              title: 'Academic Term',
              child: Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _academicYear.isNotEmpty
                          ? _academicYear
                          : _academicYearOptions.first,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Academic Year',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      items: _academicYearOptions
                          .map(
                            (ay) => DropdownMenuItem(value: ay, child: Text(ay)),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => _academicYear = v);
                        _loadAllocations(v, _semester);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _semesters.contains(_semester)
                          ? _semester
                          : '1st',
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Semester',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      items: _semesters
                          .map(
                            (s) => DropdownMenuItem(value: s, child: Text(s)),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => _semester = v);
                        _loadAllocations(_academicYear, v);
                      },
                    ),
                  ),
                ],
              ),
            ),
            if (_bannerText != null) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: (_bannerError ? colors.error : colors.success)
                      .withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: (_bannerError ? colors.error : colors.success)
                        .withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  _bannerText!,
                  style: TextStyle(
                    color: _bannerError ? colors.error : colors.success,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            SectionCard(
              title: 'Current Allocations',
              action: rows == null
                  ? null
                  : Text(
                      '${rows.length} sec · ${_sumUnits(rows)} units',
                      style: TextStyle(
                        color: colors.accentActive,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
              child: _loading && rows == null
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : _error != null
                      ? Column(
                          children: [
                            Text(
                              _error!,
                              style: TextStyle(
                                color: colors.error,
                                fontSize: 13.5,
                              ),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton(
                              onPressed: () => _loadAllocations(),
                              child: const Text('Try again'),
                            ),
                          ],
                        )
                      : rows == null || rows.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Column(
                                children: [
                                  Text(
                                    'No allocations for this term yet. Tap Import DOCX to upload your schedule.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  FilledButton.icon(
                                    onPressed: _openImportModal,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: colors.accentActive,
                                    ),
                                    icon: const Icon(Icons.upload_file_rounded),
                                    label: const Text('Import DOCX Schedule'),
                                  ),
                                ],
                              ),
                            )
                          : Column(
                              children: [
                                for (var i = 0; i < rows.length; i++) ...[
                                  if (i > 0)
                                    Divider(
                                      height: 20,
                                      color: colors.border.withValues(alpha: 0.5),
                                    ),
                                  _AllocationTile(
                                    row: rows[i],
                                    colors: colors,
                                    onDelete: () => _deleteAllocation(rows[i]),
                                  ),
                                ],
                              ],
                            ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AllocationTile extends StatelessWidget {
  const _AllocationTile({
    required this.row,
    required this.colors,
    required this.onDelete,
  });

  final LoadRow row;
  final AppColors colors;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final modeColor = row.mode == 'Online'
        ? colors.info
        : row.mode == 'Hybrid'
            ? colors.warning
            : colors.success;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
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
                      row.subjectCode,
                      style: TextStyle(
                        color: colors.accentActive,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${row.program} ${row.yearSection}',
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (row.mode.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: modeColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        row.mode,
                        style: TextStyle(
                          color: modeColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                row.description,
                style: TextStyle(
                  color: colors.text,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                [
                  '${row.units} units',
                  if (row.days.isNotEmpty) row.days,
                  if (row.times.isNotEmpty) row.times,
                  if (row.room.isNotEmpty) 'Room ${row.room}',
                ].join(' · '),
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Delete ${row.subjectCode}',
          onPressed: onDelete,
          icon: Icon(
            Icons.delete_outline_rounded,
            color: colors.textSecondary,
            size: 20,
          ),
        ),
      ],
    );
  }
}

class _ImportDocxModal extends StatefulWidget {
  const _ImportDocxModal({
    required this.service,
    required this.current,
    required this.academicYear,
    required this.semester,
  });

  final FacultyLoadService service;
  final List<LoadRow> current;
  final String academicYear;
  final String semester;

  @override
  State<_ImportDocxModal> createState() => _ImportDocxModalState();
}

class _ImportDocxModalState extends State<_ImportDocxModal> {
  final List<LoadRow> _rows = [];
  String _fileName = '';
  bool _busy = false;
  String? _error;

  Future<void> _pickDocx() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['docx'],
      );
      if (files.isEmpty) return;
      final file = files.first;
      final path = file.path;
      if (path == null) {
        throw Exception('Could not read the selected file.');
      }
      final bytes = await File(path).readAsBytes();
      final parsed = FacultyLoadService.parseDocxBytes(bytes);
      if (!mounted) return;
      setState(() {
        _rows
          ..clear()
          ..addAll(parsed);
        _fileName = file.name;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('FormatException: ', '').replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final issues = FacultyLoadService.validateRowsLive(_rows, widget.current);
    if (issues.isNotEmpty) {
      setState(() {
        _error = 'Fix ${issues.length} highlighted row(s) before saving.';
      });
      return;
    }
    if (!RegExp(r'^\d{4}-\d{4}$').hasMatch(widget.academicYear)) {
      setState(() {
        _error = 'Enter Academic Year in YYYY-YYYY format (e.g. 2026-2027).';
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await widget.service.saveAllocations(
        _rows,
        widget.academicYear,
        widget.semester,
      );
      if (!mounted) return;
      Navigator.of(context).pop(
        'Allocations saved (${res.inserted} added, ${res.updated} updated).',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);
    final liveIssues = FacultyLoadService.validateRowsLive(_rows, widget.current);
    final comparison = widget.current.isNotEmpty && _rows.isNotEmpty
        ? FacultyLoadService.compareLoads(widget.current, _rows)
        : const <String, RowComparison>{};
    final issueCount = liveIssues.length;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.canvas,
        foregroundColor: colors.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Import DOCX Schedule',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        actions: [
          TextButton.icon(
            onPressed: _busy
                ? null
                : () {
                    setState(() {
                      _rows.add(LoadRow(key: FacultyLoadService.nextKey()));
                    });
                  },
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add row'),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border(
              top: BorderSide(color: colors.border.withValues(alpha: 0.6)),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _rows.isEmpty
                      ? 'Pick a .docx file or add a row'
                      : issueCount > 0
                          ? '$issueCount row${issueCount == 1 ? '' : 's'} need attention'
                          : 'All ${_rows.length} rows ready',
                  style: TextStyle(
                    color: issueCount > 0 ? colors.error : colors.accentActive,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              FilledButton(
                onPressed:
                    _busy || _rows.isEmpty || issueCount > 0 ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accentActive,
                ),
                child: Text(_busy ? 'Saving…' : 'Save to Allocations'),
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: _busy ? null : _pickDocx,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: colors.accent.withValues(alpha: 0.5),
                  width: 1.5,
                ),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.upload_file_rounded,
                    size: 32,
                    color: colors.accentActive,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _busy
                        ? 'Working…'
                        : (_fileName.isEmpty
                            ? 'Tap to choose a DOCX faculty load'
                            : _fileName),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Saving to ${widget.academicYear} · ${widget.semester} Semester',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.error.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.error.withValues(alpha: 0.35)),
              ),
              child: Text(
                _error!,
                style: TextStyle(
                  color: colors.error,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          if (issueCount > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.error.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.error.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Live check ($issueCount row${issueCount == 1 ? '' : 's'}):',
                    style: TextStyle(
                      color: colors.error,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (var i = 0; i < _rows.length; i++)
                    if (liveIssues[_rows[i].key] != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          'Row ${i + 1}: ${liveIssues[_rows[i].key]!.messages.join(' ')}',
                          style: TextStyle(color: colors.error, fontSize: 12),
                        ),
                      ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          for (var i = 0; i < _rows.length; i++)
            _StagedRowCard(
              index: i,
              row: _rows[i],
              issue: liveIssues[_rows[i].key],
              comparison: comparison[_rows[i].key],
              colors: colors,
              onChanged: () => setState(() {}),
              onRemove: () => setState(() => _rows.removeAt(i)),
            ),
        ],
      ),
    );
  }
}

class _StagedRowCard extends StatelessWidget {
  const _StagedRowCard({
    required this.index,
    required this.row,
    required this.issue,
    required this.comparison,
    required this.colors,
    required this.onChanged,
    required this.onRemove,
  });

  final int index;
  final LoadRow row;
  final RowIssue? issue;
  final RowComparison? comparison;
  final AppColors colors;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final badgeLabel = issue != null
        ? 'Issue'
        : comparison == null
            ? 'Ready'
            : comparison!.previous == null
                ? 'New'
                : comparison!.changed.isNotEmpty
                    ? 'Changed'
                    : 'Same';
    final badgeColor = issue != null
        ? colors.error
        : badgeLabel == 'Changed'
            ? colors.warning
            : colors.success;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: issue != null
              ? colors.error.withValues(alpha: 0.6)
              : colors.border.withValues(alpha: 0.7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Row ${index + 1}',
                style: TextStyle(
                  color: colors.text,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  badgeLabel,
                  style: TextStyle(
                    color: badgeColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Remove row ${index + 1}',
                onPressed: onRemove,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  color: colors.textSecondary,
                  size: 20,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: _field(
                  'Subject code',
                  row.subjectCode,
                  hasError: issue?.fields.contains('subjectCode') ?? false,
                  onUpdate: (v) {
                    row.subjectCode = v;
                    onChanged();
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _field(
                  'Units',
                  row.units,
                  keyboardType: TextInputType.number,
                  hasError: issue?.fields.contains('units') ?? false,
                  onUpdate: (v) {
                    row.units = v;
                    onChanged();
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _field(
            'Description',
            row.description,
            hasError: issue?.fields.contains('description') ?? false,
            onUpdate: (v) {
              row.description = v;
              onChanged();
            },
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _field(
                  'Program',
                  row.program,
                  hasError: issue?.fields.contains('program') ?? false,
                  onUpdate: (v) {
                    row.program = v;
                    onChanged();
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _field(
                  'Yr / section',
                  row.yearSection,
                  hasError: issue?.fields.contains('yearSection') ?? false,
                  onUpdate: (v) {
                    row.yearSection = v;
                    onChanged();
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _field(
                  'Days',
                  row.days,
                  hasError: issue?.fields.contains('days') ?? false,
                  onUpdate: (v) {
                    row.days = v;
                    onChanged();
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: _field(
                  'Time',
                  row.times,
                  hasError: issue?.fields.contains('times') ?? false,
                  onUpdate: (v) {
                    row.times = v;
                    onChanged();
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _field(
                  'Room',
                  row.room,
                  hasError: issue?.fields.contains('room') ?? false,
                  onUpdate: (v) {
                    row.room = v;
                    onChanged();
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: const ['F2F', 'Hybrid', 'Online'].contains(row.mode)
                      ? row.mode
                      : '',
                  decoration: InputDecoration(
                    labelText: 'Mode',
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(
                        color: (issue?.fields.contains('mode') ?? false)
                            ? colors.error
                            : colors.border,
                      ),
                    ),
                  ),
                  items: const [
                    DropdownMenuItem(value: '', child: Text('Select')),
                    DropdownMenuItem(value: 'F2F', child: Text('F2F')),
                    DropdownMenuItem(value: 'Hybrid', child: Text('Hybrid')),
                    DropdownMenuItem(value: 'Online', child: Text('Online')),
                  ],
                  onChanged: (v) {
                    row.mode = v ?? '';
                    onChanged();
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _field(
    String label,
    String initialValue, {
    required bool hasError,
    required ValueChanged<String> onUpdate,
    TextInputType? keyboardType,
  }) {
    return TextFormField(
      key: ValueKey('${row.key}_$label'),
      initialValue: initialValue,
      keyboardType: keyboardType,
      style: TextStyle(color: colors.text, fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: hasError ? colors.error : colors.border,
          ),
        ),
      ),
      onChanged: onUpdate,
    );
  }
}
