import 'package:flutter/material.dart';

import '../models/attendance_transaction.dart';
import '../services/dtr_service.dart';
import '../services/meet_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_scope.dart';
import '../widgets/section_card.dart';
import 'meet_list_screen.dart';

class RecordsScreen extends StatefulWidget {
  final bool embedded;

  const RecordsScreen({super.key, this.embedded = false});

  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  final _dtrService = DtrService();
  final _searchController = TextEditingController();

  String _query = '';

  List<String> _availableMonths = [];
  String _selectedMonth = '';
  List<AttendanceTransaction> _transactions = [];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _currentMonth() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';
  }

  String _currentPeriod() {
    final now = DateTime.now();
    final half = now.day <= 15 ? 'I' : 'II';
    return '${_currentMonth()}-$half';
  }

  /// Discovers available months from /biometrics/transactions, exactly like aris-app.
  Future<void> _initData() async {
    final current = _currentMonth();
    final currentPeriod = _currentPeriod();
    setState(() {
      _selectedMonth = currentPeriod;
      _loading = true;
      _error = null;
    });

    try {
      final months = await _dtrService.fetchAvailableMonths();
      final monthSet = Set<String>.from(months);
      monthSet.add(current);

      // Also gather any months represented by Google Meet records
      final meetSvc = MeetService();
      if (meetSvc.items.isEmpty && !meetSvc.loading) {
        try {
          await meetSvc.load();
        } catch (_) {}
      }
      for (final m in meetSvc.items) {
        final ym = _extractYmFromDate(m.date);
        if (ym != null) monthSet.add(ym);
      }

      final periodSet = <String>{'$current-I', '$current-II'};
      for (final ym in monthSet) {
        periodSet.add('$ym-I');
        periodSet.add('$ym-II');
      }

      final sortedPeriods = periodSet.toList()..sort((a, b) => b.compareTo(a));

      final activePeriod = sortedPeriods.contains(currentPeriod)
          ? currentPeriod
          : sortedPeriods.first;

      if (!mounted) return;
      setState(() {
        _availableMonths = sortedPeriods;
        _selectedMonth = activePeriod;
      });

      await _fetchTransactionsForMonth(activePeriod);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _availableMonths = ['$current-I', '$current-II'];
        _selectedMonth = currentPeriod;
      });
      await _fetchTransactionsForMonth(currentPeriod);
    }
  }

  String? _extractYmFromDate(String dateStr) {
    if (dateStr.isEmpty) return null;
    final dt = DateTime.tryParse(dateStr);
    if (dt != null) {
      return '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}';
    }
    const monthNames = [
      'january',
      'february',
      'march',
      'april',
      'may',
      'june',
      'july',
      'august',
      'september',
      'october',
      'november',
      'december',
    ];
    final lower = dateStr.toLowerCase();
    for (var i = 0; i < monthNames.length; i++) {
      if (lower.contains(monthNames[i])) {
        final match = RegExp(r'\b(20\d\d)\b').firstMatch(dateStr);
        final year = match?.group(1) ?? '${DateTime.now().year}';
        final month = (i + 1).toString().padLeft(2, '0');
        return '$year-$month';
      }
    }
    return null;
  }

  /// Fetches raw transactions for the selected half-month period.
  Future<void> _fetchTransactionsForMonth(String monthStr) async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final parts = monthStr.split('-');
      final year = int.parse(parts[0]);
      final month = int.parse(parts[1]);
      final half = parts.length > 2 ? parts[2] : 'I';
      final lastDay = half == 'I' ? 15 : DateTime(year, month + 1, 0).day;

      final startDate =
          '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${half == 'I' ? '01' : '16'}';
      final endDate =
          '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${lastDay.toString().padLeft(2, '0')}';

      final result = await _dtrService.fetchTransactions(
        startDate: startDate,
        endDate: endDate,
      );

      if (!mounted) return;
      setState(() {
        _transactions = result;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);

    return DefaultTabController(
      length: 2,
      child: Container(
        color: colors.canvas,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!widget.embedded)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Records',
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                    if (_availableMonths.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      _periodSelector(colors),
                    ],
                  ],
                ),
              )
            else if (_availableMonths.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                child: Row(
                  children: [
                    Text(
                      'Period:',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _periodSelector(colors),
                  ],
                ),
              ),
            TabBar(
              labelColor: colors.accentActive,
              unselectedLabelColor: colors.textSecondary,
              indicatorColor: colors.accentActive,
              tabs: const [
                Tab(text: 'DTR'),
                Tab(text: 'Meet'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _dtrTab(context),
                  MeetRecordsView(selectedMonth: _selectedMonth),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _periodSelector(AppColors colors) {
    return DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: _selectedMonth.isNotEmpty ? _selectedMonth : null,
        isDense: true,
        icon: Icon(Icons.keyboard_arrow_down, color: colors.accentActive),
        style: TextStyle(
          color: colors.accentActive,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        dropdownColor: colors.surface,
        items: [
          for (final m in _availableMonths)
            DropdownMenuItem<String>(value: m, child: Text(_monthLabel(m))),
        ],
        onChanged: (val) {
          if (val == null || val == _selectedMonth) return;
          setState(() {
            _selectedMonth = val;
            _query = '';
            _searchController.clear();
          });
          _fetchTransactionsForMonth(val);
        },
      ),
    );
  }

  Widget _dtrTab(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);

    if (_loading && _transactions.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(48),
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_error != null && _transactions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
        child: Column(
          children: [
            Text(
              'Could not load biometric transaction logs.\n$_error',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.error, fontSize: 13),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => _fetchTransactionsForMonth(_selectedMonth),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    final dailyRecords = _groupTransactionsByDay();
    final filtered = dailyRecords.where((record) {
      return _query.isEmpty ||
          _shortDate(record.date).toLowerCase().contains(_query);
    }).toList();

    return RefreshIndicator(
      onRefresh: () => _fetchTransactionsForMonth(_selectedMonth),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        children: [
          _searchField(
            colors,
            controller: _searchController,
            hint: 'Search by date (e.g. Nov 2)',
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            onClear: () => setState(() => _query = ''),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Biometrics Transaction Logs',
            child: filtered.isEmpty
                ? Text(
                    _transactions.isEmpty
                        ? 'No biometric transactions for this period yet.'
                        : 'No transactions match your search.',
                    style: TextStyle(color: colors.textSecondary, fontSize: 13),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < filtered.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        _dailyRecordRow(context, colors, filtered[i]),
                      ],
                    ],
                  ),
          ),
          Text(
            'Logs are sourced from your linked biometric device and cannot '
            'be edited directly.',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  List<_DailyRecord> _groupTransactionsByDay() {
    final recordsByDate = <String, _DailyRecord>{};

    for (final transaction in _transactions) {
      final date = transaction.punchTime;
      final key =
          '${date.year.toString().padLeft(4, '0')}-'
          '${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')}';
      final record = recordsByDate.putIfAbsent(
        key,
        () => _DailyRecord(DateTime(date.year, date.month, date.day)),
      );
      final state = _normalizePunchState(
        transaction.punchStateDisplay?.trim().isNotEmpty == true
            ? transaction.punchStateDisplay!
            : transaction.punchState,
      );

      if (_checkInStates.contains(state)) {
        if (record.checkIn == null || date.isBefore(record.checkIn!)) {
          record.checkIn = date;
        }
      } else if (_checkOutStates.contains(state)) {
        if (record.checkOut == null || date.isAfter(record.checkOut!)) {
          record.checkOut = date;
        }
      }
    }

    final records = recordsByDate.values.toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return records;
  }

  static const _checkInStates = {
    'checkin',
    'timein',
    'in',
    'breakin',
    'overtimein',
  };
  static const _checkOutStates = {
    'checkout',
    'timeout',
    'out',
    'breakout',
    'overtimeout',
  };

  String _normalizePunchState(String state) =>
      state.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  Widget _dailyRecordRow(
    BuildContext context,
    AppColors colors,
    _DailyRecord record,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: colors.canvas,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Text(
                  _month(record.date).toUpperCase(),
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                  ),
                ),
                Text(
                  '${record.date.day}',
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: _punchTime(
                    context,
                    colors,
                    'Check in',
                    record.checkIn,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _punchTime(
                    context,
                    colors,
                    'Check out',
                    record.checkOut,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _punchTime(
    BuildContext context,
    AppColors colors,
    String label,
    DateTime? time,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(color: colors.textSecondary, fontSize: 11.5),
        ),
        const SizedBox(height: 3),
        Text(
          time == null ? '-' : TimeOfDay.fromDateTime(time).format(context),
          style: TextStyle(
            color: time == null ? colors.textSecondary : colors.text,
            fontSize: 14,
            fontWeight: time == null ? FontWeight.w400 : FontWeight.w600,
          ),
        ),
      ],
    );
  }

  // ---- Search + filters -------------------------------------------------

  Widget _searchField(
    AppColors colors, {
    required TextEditingController controller,
    required String hint,
    required ValueChanged<String> onChanged,
    required VoidCallback onClear,
  }) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: color),
    );
    final hairline = colors.border.withValues(alpha: 0.6);

    return TextField(
      controller: controller,
      onChanged: onChanged,
      style: TextStyle(color: colors.text, fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: colors.textSecondary, fontSize: 13.5),
        prefixIcon: Icon(Icons.search, color: colors.textSecondary, size: 20),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                icon: Icon(Icons.close, color: colors.textSecondary, size: 18),
                onPressed: () {
                  controller.clear();
                  onClear();
                },
              ),
        filled: true,
        fillColor: colors.surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          vertical: 13,
          horizontal: 14,
        ),
        border: border(hairline),
        enabledBorder: border(hairline),
        focusedBorder: border(colors.accentActive),
      ),
    );
  }

  // ---- Helpers ----------------------------------------------------------

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  String _month(DateTime d) => _months[d.month - 1];

  String _shortDate(DateTime d) => '${_month(d)} ${d.day}';

  String _monthLabel(String ym) {
    final parts = ym.split('-');
    if (parts.length < 2) return ym;
    final year = int.tryParse(parts[0]) ?? DateTime.now().year;
    final month = int.tryParse(parts[1]) ?? DateTime.now().month;
    const fullMonths = [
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
    final half = parts.length > 2 ? ' ${parts[2]}' : '';
    return '${fullMonths[month - 1]} $year$half';
  }
}

class _DailyRecord {
  final DateTime date;
  DateTime? checkIn;
  DateTime? checkOut;

  _DailyRecord(this.date);
}
