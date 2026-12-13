import 'package:flutter/material.dart';

import '../models/dtr_entry.dart';
import '../services/auth_scope.dart';
import '../services/dtr_service.dart';
import '../stores/report_stores.dart';
import '../theme/app_colors.dart';
import '../theme/theme_scope.dart';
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
  List<DtrEntry> _entries = const [];
  bool _loadingMonths = true;
  bool _loadingEntries = false;
  bool _submitting = false;
  bool _loggedOnly = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedMonth =
        '${now.year}-${now.month.toString().padLeft(2, '0')}';
    _half = now.day <= 15 ? _DtrHalf.first : _DtrHalf.second;
    _initMonths();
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
    setState(() {
      _loadingEntries = true;
      _error = null;
    });
    try {
      final entries = await DtrService().fetchEntries(
        startDate: _dateKey(range.start),
        endDate: _dateKey(range.end),
      );
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loadingEntries = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loadingEntries = false;
      });
    }
  }

  String _formatMonthLabel(String ym) {
    final parts = ym.split('-').map(int.tryParse).toList();
    if (parts.length != 2 || parts[0] == null || parts[1] == null) return ym;
    return '${_months[parts[1]! - 1]} ${parts[0]}';
  }

  String _formatEntryDate(DateTime d) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '${_months[d.month - 1].substring(0, 3)} ${d.day} · ${days[d.weekday - 1]}';
  }

  List<DtrEntry> get _loggedEntries => _entries
      .where((e) => e.timeIn != null || e.timeOut != null)
      .toList();

  Future<void> _submit() async {
    final range = _periodRange();
    if (_loggedEntries.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No biometric logs found for ${range.label}.'),
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    try {
      await ReportsStore().submitDtrPeriod(
        periodStart: range.start,
        periodEnd: range.end,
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

  @override
  Widget build(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);
    final user = AuthScope.of(context).user;
    final range = _periodRange();
    final logged = _loggedEntries;
    final displayed = _loggedOnly ? logged : _entries;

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
            onPressed: _loadingEntries ? null : _loadEntries,
            icon: Icon(Icons.refresh_rounded, color: colors.accentActive),
            tooltip: 'Reload biometric logs',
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
                          onChanged: _submitting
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
                      _infoRow(
                        colors,
                        'Employee ID',
                        user?.employeeId ?? '—',
                      ),
                      _infoRow(
                        colors,
                        'Department',
                        user?.department ?? '—',
                      ),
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
                              '03 · Biometric Logs (${logged.length})',
                            ),
                          ),
                          TextButton(
                            onPressed: () =>
                                setState(() => _loggedOnly = !_loggedOnly),
                            child: Text(
                              _loggedOnly ? 'Show All Days' : 'Logged Only',
                              style: TextStyle(
                                color: colors.accentActive,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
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
                            style: TextStyle(color: colors.error, fontSize: 12.5),
                          ),
                        )
                      else if (displayed.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: Text(
                              'No biometric records for ${range.label}.',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        )
                      else
                        Column(
                          children: displayed
                              .map((e) => _entryRow(colors, e))
                              .toList(),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _bottomBar(colors, range.label, logged.length),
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
              if (_half == _DtrHalf.first || _submitting) return;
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
              if (_half == _DtrHalf.second || _submitting) return;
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

  Widget _entryRow(AppColors colors, DtrEntry entry) {
    final statusColor = switch (entry.status) {
      DtrDayStatus.present => colors.success,
      DtrDayStatus.late => colors.warning,
      DtrDayStatus.missing => colors.error,
      DtrDayStatus.absent => colors.textSecondary,
    };
    final statusText = switch (entry.status) {
      DtrDayStatus.present => 'Present',
      DtrDayStatus.late => 'Late',
      DtrDayStatus.missing => 'Missing',
      DtrDayStatus.absent => 'No Log',
    };

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: colors.border.withValues(alpha: 0.45)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _formatEntryDate(entry.date),
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'In: ${entry.timeIn ?? '—'}  ·  Out: ${entry.timeOut ?? '—'}',
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              statusText,
              style: TextStyle(
                color: statusColor,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar(AppColors colors, String periodLabel, int loggedCount) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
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
                    '$loggedCount logged day${loggedCount == 1 ? '' : 's'}',
                    style: TextStyle(color: colors.textSecondary, fontSize: 11.5),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              onPressed:
                  (_submitting || _loadingEntries || loggedCount == 0)
                      ? null
                      : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: colors.accentActive,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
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
              label: Text(_submitting ? 'Submitting...' : 'Submit DTR'),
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
