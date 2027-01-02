import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/attendance_transaction.dart';
import '../models/history_record.dart';
import '../services/app_preferences.dart';
import '../services/auth_scope.dart';
import '../services/dtr_export_service.dart';
import '../services/dtr_service.dart';
import '../stores/report_stores.dart';
import '../theme/app_colors.dart';
import '../theme/theme_scope.dart';
import '../widgets/dtr_document_preview.dart';
import '../widgets/section_card.dart';

enum _DtrHalf { first, second }

class DtrSubmitScreen extends StatefulWidget {
  const DtrSubmitScreen({super.key});

  @override
  State<DtrSubmitScreen> createState() => _DtrSubmitScreenState();
}

class _DtrSubmitScreenState extends State<DtrSubmitScreen> {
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
  late _DtrHalf _half;
  List<String> _availableMonths = const [];
  List<AttendanceTransaction> _punches = const [];
  bool _loadingMonths = true;
  bool _loadingEntries = false;
  bool _checkingSubmission = true;
  bool _submissionCheckFailed = false;
  Map? _existingSubmission;
  int _loadVersion = 0;
  bool get _alreadySubmitted =>
      _existingSubmission != null && _existingSubmission!['result'] != 'Rejected';
  bool _submitting = false;
  bool _preparingPreview = false;
  bool _initialized = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedMonth = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    _half = now.day <= 15 ? _DtrHalf.first : _DtrHalf.second;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final initial = AppPreferencesScope.of(
        context,
      ).initialPeriodFor(DateTime.now());
      _selectedMonth = initial.monthKey;
      _half = initial.isFirstHalf ? _DtrHalf.first : _DtrHalf.second;
      _initMonths();
    }
  }

  Future<void> _initMonths() async {
    try {
      final months = await DtrService().fetchAvailableMonths();
      if (!mounted) return;
      final list = months.isNotEmpty ? months : [_selectedMonth];
      setState(() {
        _availableMonths = list;
        if (!list.contains(_selectedMonth)) {
          _selectedMonth = list.last;
        }
        _loadingMonths = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _availableMonths = [_selectedMonth];
        _loadingMonths = false;
      });
    }
    await _loadEntries();
  }

  ({DateTime start, DateTime end, String label}) _periodRange() {
    final parts = _selectedMonth.split('-').map(int.parse).toList();
    final year = parts[0];
    final month = parts[1];
    final startDay = _half == _DtrHalf.first ? 1 : 16;
    final endDay = _half == _DtrHalf.first
        ? 15
        : DateTime(year, month + 1, 0).day;
    final start = DateTime(year, month, startDay);
    final end = DateTime(year, month, endDay);
    final halfText = _half == _DtrHalf.first ? '1–15' : '16–end';
    final label = '${_months[month - 1]} $year ($halfText)';
    return (start: start, end: end, label: label);
  }

  String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Future<void> _loadEntries() async {
    final range = _periodRange();
    final version = ++_loadVersion;
    setState(() {
      _loadingEntries = true;
      _checkingSubmission = true;
      _submissionCheckFailed = false;
      _existingSubmission = null;
      _error = null;
      _punches = const [];
    });
    _checkSubmission(range.label, _dateKey(range.start), version);
    try {
      final punches = await DtrService().fetchTransactions(
        startDate: _dateKey(range.start),
        endDate: _dateKey(range.end),
      );
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _punches = punches;
        _loadingEntries = false;
      });
    } catch (e) {
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loadingEntries = false;
      });
    }
  }

  Future<void> _checkSubmission(String label, String startDate, int version) async {
    try {
      final existing = await ReportsStore().findDtrSubmission(label, startDate);
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _existingSubmission = existing;
        _checkingSubmission = false;
      });
    } catch (_) {
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _checkingSubmission = false;
        _submissionCheckFailed = true;
      });
    }
  }

  String _formatMonthLabel(String ym) {
    final parts = ym.split('-').map(int.tryParse).toList();
    if (parts.length != 2 || parts[0] == null || parts[1] == null) return ym;
    return '${_months[parts[1]! - 1]} ${parts[0]}';
  }

  Future<void> _submit() async {
    if (_checkingSubmission || _submissionCheckFailed || _alreadySubmitted || _submitting) return;
    final range = _periodRange();
    if (_punches.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No biometric transactions found for ${range.label}.'),
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    try {
      final existing = _existingSubmission;
      String? revisionId;
      if (existing != null) {
        final revise = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Resubmit returned DTR?'),
            content: Text(
              'Update the returned DTR for ${range.label} and send it for review again?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Resubmit'),
              ),
            ],
          ),
        );
        if (revise != true) return;
        revisionId = existing['id'] as String;
      }
      await ReportsStore().submitDtrPeriod(
        revisionId: revisionId,
        periodStart: range.start,
        periodEnd: range.end,
        periodLabel: range.label,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('${range.label} DTR submitted for review.')),
      );
      nav.pop(true);
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _openPreview() async {
    if (_punches.isEmpty) return;
    final range = _periodRange();
    setState(() => _preparingPreview = true);
    try {
      final preview = await ReportsStore().buildDtrPreview(
        periodStart: range.start,
        periodEnd: range.end,
        periodLabel: range.label,
      );
      if (!mounted) return;
      final record = HistoryRecord(
        id: 'DTR-PREVIEW',
        type: 'DTR',
        period: range.label,
        reference: 'DTR-PREVIEW',
        submitted: DateTime.now().toIso8601String(),
        status: 'Draft',
        stage: 'Checker',
        stages: const [],
        currentStageIndex: 0,
        isPastFlow: false,
        event: 'Draft preview',
        facultyName: preview.facultyName,
        facultyNumber: preview.facultyNumber,
        college: preview.college,
        tables: [
          HistoryTable(
            title:
                'DTR Log Summary — ${_dateKey(range.start)} – ${_dateKey(range.end)}',
            meta:
                '${preview.punches.length} punch record${preview.punches.length == 1 ? '' : 's'} logged',
            columns: const ['Date', 'Time In', 'Time Out', 'Hours'],
            rows: DtrExportService.punchRows(preview.punches),
          ),
        ],
        reviewer: 'Checker',
        reviewedAt: '—',
        remark: 'Draft preview',
        exportFileName: DtrExportService.fileName(
          preview.facultyName,
          range.label,
          includeTimestamp: AppPreferencesScope.of(
            context,
          ).includeTimestampInFilename,
        ),
        exportFileContent: base64Encode(preview.document.bytes),
      );
      final colors = ThemeScope.colorsOf(context);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            backgroundColor: colors.canvas,
            appBar: AppBar(
              backgroundColor: colors.canvas,
              elevation: 0,
              title: Text(
                'DTR Draft Preview',
                style: TextStyle(
                  color: colors.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            body: SafeArea(
              child: DtrDocumentPreview(record: record, fullScreen: true),
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _preparingPreview = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);
    final user = AuthScope.of(context).user;
    final range = _periodRange();

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.canvas,
        elevation: 0,
        title: Text(
          'Submit DTR',
          style: TextStyle(
            color: colors.text,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            onPressed: _loadingEntries || _preparingPreview
                ? null
                : _loadEntries,
            icon: Icon(Icons.refresh_rounded, color: colors.accentActive),
            tooltip: 'Reload attendance and submission status',
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Text(
                  'Review your biometric transactions for a semi-monthly period before submitting.',
                  style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
                ),
                const SizedBox(height: 14),
                SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _sectionTitle(colors, '01 · Period'),
                      const SizedBox(height: 10),
                      if (_loadingMonths)
                        const LinearProgressIndicator()
                      else
                        DropdownButtonFormField<String>(
                          initialValue: _selectedMonth,
                          isExpanded: true,
                          decoration: _inputDecoration(colors, 'Month'),
                          dropdownColor: colors.surface,
                          items: _availableMonths
                              .map(
                                (m) => DropdownMenuItem(
                                  value: m,
                                  child: Text(_formatMonthLabel(m)),
                                ),
                              )
                              .toList(),
                          onChanged: _submitting || _preparingPreview
                              ? null
                              : (val) {
                                  if (val == null) return;
                                  setState(() => _selectedMonth = val);
                                  _loadEntries();
                                },
                        ),
                      const SizedBox(height: 12),
                      _halfToggle(colors),
                      const SizedBox(height: 8),
                      Text(
                        'Range: ${_dateKey(range.start)} to ${_dateKey(range.end)}',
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
                      _infoRow(colors, 'Name', user?.name ?? '—'),
                      _infoRow(colors, 'Employee ID', user?.employeeId ?? '—'),
                      _infoRow(colors, 'Department', user?.department ?? '—'),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _sectionTitle(
                              colors,
                              '03 · Biometric Transactions (${_punches.length})',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (_loadingEntries)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 28),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_error != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            _error!,
                            style: TextStyle(
                              color: colors.error,
                              fontSize: 12.5,
                            ),
                          ),
                        )
                      else if (_punches.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: Text(
                              'No transactions found for ${range.label}.',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        )
                      else
                        Column(
                          children: _punches
                              .map((punch) => _punchRow(colors, punch))
                              .toList(),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _bottomBar(colors, range.label, _punches.length),
        ],
      ),
    );
  }

  Widget _halfToggle(AppColors colors) {
    return Row(
      children: [
        Expanded(
          child: _halfButton(
            colors,
            label: '1st Half (1–15)',
            selected: _half == _DtrHalf.first,
            onTap: () {
              if (_half == _DtrHalf.first || _submitting || _preparingPreview) {
                return;
              }
              setState(() => _half = _DtrHalf.first);
              _loadEntries();
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _halfButton(
            colors,
            label: '2nd Half (16–end)',
            selected: _half == _DtrHalf.second,
            onTap: () {
              if (_half == _DtrHalf.second ||
                  _submitting ||
                  _preparingPreview) {
                return;
              }
              setState(() => _half = _DtrHalf.second);
              _loadEntries();
            },
          ),
        ),
      ],
    );
  }

  Widget _halfButton(
    AppColors colors, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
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

  Widget _punchRow(AppColors colors, AttendanceTransaction punch) {
    final time = punch.punchTime;
    final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
    final timeLabel =
        '$hour:${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')} '
        '${time.hour < 12 ? 'AM' : 'PM'}';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: colors.border.withValues(alpha: 0.45)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _dateKey(time),
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                timeLabel,
                style: TextStyle(
                  color: colors.text,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Verify: ${punch.verifyTypeDisplay ?? '—'}'
            '  ·  State: ${punch.punchStateDisplay ?? '—'}',
            style: TextStyle(color: colors.textSecondary, fontSize: 11.5),
          ),
          const SizedBox(height: 2),
          Text(
            'Area: ${punch.areaAlias ?? '—'}'
            '  ·  Terminal: ${punch.terminalAlias ?? punch.terminalSn}',
            style: TextStyle(color: colors.textSecondary, fontSize: 11.5),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar(
    AppColors colors,
    String periodLabel,
    int transactionCount,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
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
              periodLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.text,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              '$transactionCount transaction${transactionCount == 1 ? '' : 's'}',
              style: TextStyle(color: colors.textSecondary, fontSize: 11.5),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed:
                      (_submitting ||
                          _preparingPreview ||
                          _loadingEntries ||
                          transactionCount == 0)
                      ? null
                      : _openPreview,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.accentActive,
                    side: BorderSide(color: colors.accentActive),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  icon: const Icon(Icons.visibility_outlined, size: 17),
                  label: Text(_preparingPreview ? 'Preparing...' : 'Preview'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed:
                        _submissionCheckFailed ? _loadEntries :
                        (_checkingSubmission || _alreadySubmitted || _submitting ||
                            _preparingPreview ||
                            _loadingEntries ||
                            transactionCount == 0)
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
                    label: Text(_submitting ? 'Submitting...' :
                        _checkingSubmission ? 'Checking period...' :
                        _submissionCheckFailed ? 'Retry period check' :
                        _alreadySubmitted ? 'Already submitted' :
                        _existingSubmission != null ? 'Resubmit DTR' : 'Submit DTR'),
                  ),
                ),
              ],
            ),
          ],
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

  Widget _infoRow(AppColors colors, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                color: colors.text,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(AppColors colors, String label) {
    return InputDecoration(
      labelText: label,
      isDense: true,
      filled: true,
      fillColor: colors.bgSecondary,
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
