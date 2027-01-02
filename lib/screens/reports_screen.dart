import 'package:flutter/material.dart';

import '../models/history_record.dart';
import '../models/report_item.dart';
import '../models/status.dart';
import '../services/ar_service.dart';
import '../services/auth_scope.dart';
import '../services/history_service.dart';
import '../stores/report_stores.dart';
import '../theme/app_colors.dart';
import '../theme/theme_scope.dart';
import '../widgets/section_card.dart';
import '../widgets/status_badge.dart';
import 'history_detail_screen.dart';
import 'report_detail_screen.dart';

class ReportsScreen extends StatefulWidget {
  final String? focusedReportId;
  final int focusNonce;

  const ReportsScreen({super.key, this.focusedReportId, this.focusNonce = 0});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _store = ReportsStore();
  final _scroll = ScrollController();
  final _searchController = TextEditingController();
  String _query = '';
  int? _filterStage; // null = All, else backend stage 1-4
  int _viewIndex = 0; // 0 = Current, 1 = History

  // History records paired with aris-app (/audit?email=...)
  final _historySearchController = TextEditingController();
  String _historyQuery = '';
  String _historyFilter = 'All'; // All | AR | DTR | Approved | Pending | Rejected
  List<HistoryRecord> _historyRecords = const [];
  bool _historyLoading = false;
  bool _historyLoadedOnce = false;
  String? _historyError;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    if (_store.reports.isEmpty) _store.load();
    if (widget.focusedReportId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.focusedReportId != null) {
          _openFocusedHistory(widget.focusedReportId!);
        }
      });
    } else if (widget.focusNonce > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() => _viewIndex = 1);
          _loadHistory();
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant ReportsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusedReportId != null &&
        (widget.focusedReportId != oldWidget.focusedReportId ||
            widget.focusNonce != oldWidget.focusNonce)) {
      _openFocusedHistory(widget.focusedReportId!);
    } else if (widget.focusNonce != oldWidget.focusNonce &&
        widget.focusedReportId == null) {
      setState(() => _viewIndex = 1);
      _loadHistory();
    }
  }

  Future<void> _openFocusedHistory(String targetId) async {
    setState(() => _viewIndex = 1);
    await _loadHistory();
    if (!mounted) return;
    final clean = targetId.trim();
    HistoryRecord? match;
    for (final r in _historyRecords) {
      if (r.id == clean || r.id == 'dtr-$clean' || r.reference == clean) {
        match = r;
        break;
      }
    }
    if (match != null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => HistoryDetailScreen(record: match!),
        ),
      );
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _searchController.dispose();
    _historySearchController.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    if (_historyLoading) return;
    setState(() {
      _historyLoading = true;
      _historyError = null;
    });
    try {
      final auth = AuthScope.of(context);
      final items = await HistoryService.fetch(auth);
      if (!mounted) return;
      setState(() {
        _historyRecords = items;
        _historyLoadedOnce = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _historyError = e.toString().replaceFirst('Exception: ', '');
        _historyLoadedOnce = true;
      });
    } finally {
      if (mounted) {
        setState(() => _historyLoading = false);
      }
    }
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 300) _store.loadMore();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) => _content(context),
    );
  }

  Widget _content(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);

    return Container(
      color: colors.canvas,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Reports',
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 12),
                _segmentedToggle(colors),
              ],
            ),
          ),
          Expanded(
            child: _viewIndex == 0
                ? _currentView(colors)
                : _historyView(colors),
          ),
        ],
      ),
    );
  }

  Widget _segmentedToggle(AppColors colors) {
    const segments = ['Current', 'History'];

    return Container(
      height: 42,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: List.generate(segments.length, (i) {
          final selected = _viewIndex == i;
          return Expanded(
            child: Semantics(
              button: true,
              selected: selected,
              label: segments[i],
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  setState(() => _viewIndex = i);
                  if (i == 1 && !_historyLoadedOnce && !_historyLoading) {
                    _loadHistory();
                  }
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected ? colors.accentActive : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    segments[i],
                    style: TextStyle(
                      color: selected ? Colors.white : colors.textSecondary,
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _currentView(AppColors colors) {
    final allReports = _store.reports;

    final reports = allReports.where((r) {
      final matchesQuery =
          _query.isEmpty ||
          r.periodLabel.toLowerCase().contains(_query) ||
          r.professorName.toLowerCase().contains(_query) ||
          r.professorId.toLowerCase().contains(_query);
      final stage = _store.stageOf(r);
      final isCompleted = !r.isDisapproved &&
          (stage >= r.totalStages || r.payrollStatus == PayrollStatus.received);
      final isInReview = !r.isDisapproved && stage > 0 && !isCompleted;
      final matchesFilter = _filterStage == null
          ? true
          : _filterStage == -1
          ? r.isDisapproved
          : _filterStage == 0
          ? stage == 0 && !r.isDisapproved
          : _filterStage == 1
          ? isInReview
          : _filterStage == 2
          ? isCompleted
          : !r.isDisapproved && stage == _filterStage;
      return matchesQuery && matchesFilter;
    }).toList();

    return RefreshIndicator(
      onRefresh: _store.load,
      child: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (allReports.isNotEmpty) _summaryCard(colors, allReports),
                  _searchField(
                    colors,
                    controller: _searchController,
                    hint: 'Search by period or professor',
                    onChanged: (v) =>
                        setState(() => _query = v.trim().toLowerCase()),
                    onClear: () => setState(() => _query = ''),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                children: [
                  _filterChip(
                    colors,
                    label: 'All',
                    selected: _filterStage == null,
                    onTap: () => setState(() => _filterStage = null),
                  ),
                  const SizedBox(width: 8),
                  _filterChip(
                    colors,
                    label: 'In Review',
                    selected: _filterStage == 1,
                    onTap: () => setState(() => _filterStage = 1),
                  ),
                  const SizedBox(width: 8),
                  _filterChip(
                    colors,
                    label: 'Completed',
                    selected: _filterStage == 2,
                    onTap: () => setState(() => _filterStage = 2),
                  ),
                  const SizedBox(width: 8),
                  _filterChip(
                    colors,
                    label: 'Not submitted',
                    selected: _filterStage == 0,
                    onTap: () => setState(() => _filterStage = 0),
                  ),
                  const SizedBox(width: 8),
                  _filterChip(
                    colors,
                    label: 'Disapproved',
                    selected: _filterStage == -1,
                    onTap: () => setState(() => _filterStage = -1),
                  ),
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          if (reports.isEmpty)
            SliverToBoxAdapter(child: _emptyState(colors, allReports.isEmpty))
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, i) => _reportCard(context, colors, reports[i]),
                  childCount: reports.length,
                ),
              ),
            ),
          SliverToBoxAdapter(child: _footer(colors, allReports.isNotEmpty)),
        ],
      ),
    );
  }

  /// Spinner while a page loads, retry if a page failed.
  Widget _footer(AppColors colors, bool hasData) {
    if (_store.loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      );
    }
    if (hasData && _store.error != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          children: [
            Text(
              _store.error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.error, fontSize: 12.5),
            ),
            TextButton(
              onPressed: _store.loadMore,
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    }
    return const SizedBox(height: 28);
  }

  Widget _emptyState(AppColors colors, bool noData) {
    if (noData && _store.loading) {
      return const Padding(
        padding: EdgeInsets.all(48),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (noData && _store.error != null) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            Text(
              'Could not load reports.\n${_store.error}',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.error, fontSize: 13),
            ),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _store.load, child: const Text('Retry')),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Center(
        child: Text(
          noData
              ? 'No reports yet.'
              : 'No reports match your search or filter.',
          textAlign: TextAlign.center,
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
      ),
    );
  }

  /// Summary of all loaded reports by status.
  Widget _summaryCard(AppColors colors, List<ReportItem> all) {
    final total = all.length;
    var notSubmittedCount = 0;
    var inReviewCount = 0;
    var completedCount = 0;
    var disapprovedCount = 0;

    for (final r in all) {
      if (r.isDisapproved) {
        disapprovedCount++;
      } else {
        final stage = _store.stageOf(r);
        if (stage == 0) {
          notSubmittedCount++;
        } else if (r.payrollStatus == PayrollStatus.received ||
            stage >= r.totalStages) {
          completedCount++;
        } else {
          inReviewCount++;
        }
      }
    }
    String pct(int n) => total == 0 ? '0%' : '${(n * 100 / total).round()}%';

    final categories = [
      ('Not submitted', notSubmittedCount, colors.textSecondary),
      ('In Review', inReviewCount, colors.warning),
      ('Completed', completedCount, colors.success),
      ('Disapproved', disapprovedCount, colors.error),
    ];
    final segments = <(int, Color)>[
      for (final c in categories)
        if (c.$2 > 0) (c.$2, c.$3),
    ];

    return SectionCard(
      title: 'Report Summary',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '$total',
                style: TextStyle(
                  color: colors.text,
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                total == 1 ? 'report' : 'reports',
                style: TextStyle(color: colors.textSecondary, fontSize: 14),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final c in categories)
                Expanded(
                  child: _summaryStat(
                    colors,
                    c.$1,
                    c.$2,
                    pct(c.$2),
                    c.$3,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 8,
              child: Row(
                children: [
                  for (var i = 0; i < segments.length; i++) ...[
                    if (i > 0) const SizedBox(width: 2),
                    Expanded(
                      flex: segments[i].$1,
                      child: Container(color: segments[i].$2),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryStat(
    AppColors colors,
    String label,
    int count,
    String percent,
    Color dot,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              '$count',
              style: TextStyle(
                color: colors.text,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              percent,
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
          ],
        ),
      ],
    );
  }

  Widget _reportCard(
    BuildContext context,
    AppColors colors,
    ReportItem report,
  ) {
    final isFocused = report.id == widget.focusedReportId;
    final s = ArService().summarize(report);
    final totalStages = report.totalStages;
    final currentStageNum = report.activeStageNumber;
    final stageName = _store.stageNameOf(report);
    final notSubmitted = _store.stageOf(report) == 0;
    final isDone = !report.isDisapproved &&
        !notSubmitted &&
        (currentStageNum >= totalStages ||
            report.payrollStatus == PayrollStatus.received);

    final dtrProgress = report.dtrStatus == null
        ? 0
        : report.dtrStatus == 'approved'
        ? 100
        : ((report.dtrActiveStageNumber - 1) /
                (report.dtrTotalStages > 1 ? report.dtrTotalStages - 1 : 1) *
                100)
            .round()
            .clamp(0, 100);
    final combinedPercent = s.total == 0
        ? dtrProgress
        : ((s.percent + dtrProgress) / 2).round();
    final effectiveStage = s.total == 0
        ? currentStageNum
        : ((combinedPercent / 100) * totalStages).ceil().clamp(1, totalStages);

    return SectionCard(
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ReportDetailScreen(report: report),
              ),
            );
            if (mounted) setState(() {});
          },
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            foregroundDecoration: isFocused
                ? BoxDecoration(
                    border: Border.all(color: colors.accentActive, width: 1.5),
                    borderRadius: BorderRadius.circular(20),
                  )
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            report.periodLabel,
                            style: TextStyle(
                              color: colors.text,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Updated ${_relative(report.updatedAt)}',
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (report.isPastFlow) ...[
                      Container(
                        margin: const EdgeInsets.only(right: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.border.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Past Flow',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    Flexible(
                      child: StatusBadge(
                        label: report.isDisapproved
                            ? 'Disapproved'
                            : notSubmitted
                            ? 'Not submitted'
                            : isDone
                            ? 'Completed'
                            : stageName,
                        kind: report.isDisapproved
                            ? StatusColorKind.error
                            : notSubmitted
                            ? StatusColorKind.neutral
                            : isDone
                            ? StatusColorKind.success
                            : StatusColorKind.info,
                      ),
                    ),
                  ],
                ),
                if (report.isDisapproved) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.error.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: colors.error.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.error_outline,
                          size: 16,
                          color: colors.error,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            report.rejectionRemarks != null &&
                                    report.rejectionRemarks!.isNotEmpty
                                ? report.rejectionRemarks!
                                : 'Disapproved and returned for correction.',
                            style: TextStyle(
                              color: colors.error,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _stat(
                        colors,
                        'DTR hours',
                        _hours(report.dtrTally),
                      ),
                    ),
                    Expanded(child: _stat(colors, 'ARs', '${s.total}')),
                    Icon(Icons.chevron_right, color: colors.textSecondary),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Text(
                      'Progress',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      report.isDisapproved
                          ? 'Action Required · Disapproved'
                          : s.total == 0
                          ? notSubmitted
                                ? 'Not submitted'
                                : isDone
                                ? 'All $totalStages stages verified'
                                : 'Stage $currentStageNum of $totalStages · $stageName'
                          : isDone
                          ? 'All $totalStages stages verified'
                          : '$combinedPercent% average · ${s.total} ARs + DTR',
                      style: TextStyle(
                        color: report.isDisapproved
                            ? colors.error
                            : colors.text,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (var n = 1; n <= totalStages; n++) ...[
                      if (n > 1) const SizedBox(width: 4),
                      Expanded(
                        child: Container(
                          height: 6,
                          decoration: BoxDecoration(
                            color: report.isDisapproved
                                ? (n == 1
                                      ? colors.error
                                      : colors.border.withValues(alpha: 0.5))
                                : notSubmitted
                                ? colors.border.withValues(alpha: 0.5)
                                : n <= effectiveStage
                                ? (isDone
                                      ? colors.success
                                      : colors.accentActive)
                                : colors.border.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _stat(AppColors colors, String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: colors.text,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  String _hours(double h) =>
      h == h.roundToDouble() ? h.toInt().toString() : h.toStringAsFixed(1);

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

  Widget _filterChip(
    AppColors colors, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: selected
                  ? colors.accent.withValues(alpha: 0.14)
                  : colors.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: selected
                    ? colors.accentActive.withValues(alpha: 0.5)
                    : colors.border.withValues(alpha: 0.6),
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: selected ? colors.accentActive : colors.textSecondary,
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _relative(DateTime date) {
    final diff = DateTime.now().difference(date).inDays;
    if (diff <= 0) return 'today';
    if (diff == 1) return 'yesterday';
    return '$diff days ago';
  }

  Widget _historyView(AppColors colors) {
    const filters = ['All', 'AR', 'DTR', 'Approved', 'Pending', 'Rejected'];
    final q = _historyQuery.trim().toLowerCase();

    final filtered = _historyRecords.where((r) {
      if (_historyFilter == 'AR' && r.type != 'AR') return false;
      if (_historyFilter == 'DTR' && r.type != 'DTR') return false;
      if (_historyFilter == 'Approved' && !r.isApproved) return false;
      if (_historyFilter == 'Pending' &&
          (r.isApproved || r.isRejected)) {
        return false;
      }
      if (_historyFilter == 'Rejected' && !r.isRejected) return false;

      if (q.isNotEmpty) {
        return r.period.toLowerCase().contains(q) ||
            r.reference.toLowerCase().contains(q) ||
            r.stage.toLowerCase().contains(q) ||
            r.facultyName.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    return RefreshIndicator(
      onRefresh: _loadHistory,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _searchField(
                    colors,
                    controller: _historySearchController,
                    hint: 'Search by period, reference, or stage',
                    onChanged: (v) => setState(() => _historyQuery = v),
                    onClear: () => setState(() => _historyQuery = ''),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 38,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: filters.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final f = filters[idx];
                  return _filterChip(
                    colors,
                    label: f,
                    selected: _historyFilter == f,
                    onTap: () => setState(() => _historyFilter = f),
                  );
                },
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          if (_historyLoading && _historyRecords.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: CircularProgressIndicator(color: colors.accentActive),
              ),
            )
          else if (_historyError != null && _historyRecords.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              sliver: SliverToBoxAdapter(
                child: SectionCard(
                  child: Column(
                    children: [
                      Text(
                        _historyError!,
                        style: TextStyle(color: colors.error, fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: _loadHistory,
                        child: Text(
                          'Retry',
                          style: TextStyle(color: colors.accentActive),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else if (filtered.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              sliver: SliverToBoxAdapter(
                child: SectionCard(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Text(
                        _historyRecords.isEmpty
                            ? 'No submission history records yet.'
                            : 'No history records match your filters.',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, i) => _historyCard(
                    context,
                    colors,
                    filtered[i],
                  ),
                  childCount: filtered.length,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _historyCard(
    BuildContext context,
    AppColors colors,
    HistoryRecord item,
  ) {
    final StatusColorKind kind = item.isApproved
        ? StatusColorKind.success
        : item.isRejected
        ? StatusColorKind.error
        : StatusColorKind.warning;

    final isDtr = item.type == 'DTR';
    final pillColor = isDtr ? colors.accentActive : colors.info;
    final metaParts = [
      if (item.stage.trim().isNotEmpty) item.stage.trim(),
      if (item.submitted.trim().isNotEmpty) item.submitted.trim(),
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GestureDetector(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => HistoryDetailScreen(record: item),
            ),
          );
        },
        child: SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: pillColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      item.type,
                      style: TextStyle(
                        color: pillColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item.period,
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusBadge(label: item.status, kind: kind),
                ],
              ),
              if (metaParts.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        metaParts.join(' · '),
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              _historyLineFlow(colors, item),
              if (item.isRejected &&
                  item.remark.isNotEmpty &&
                  item.remark != '—') ...[
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 14,
                      color: colors.error,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        item.remark,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.error,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _historyLineFlow(AppColors colors, HistoryRecord item) {
    // state: 0 = pending, 1 = current, 2 = done, 3 = rejected
    final steps = <({String label, int state})>[
      (label: 'Device', state: 2),
    ];

    if (item.stages.isNotEmpty) {
      var curIdx = item.currentStageIndex;
      if (curIdx < 0 || curIdx >= item.stages.length) {
        final stageLower = item.stage.toLowerCase();
        final matched = item.stages.indexWhere(
          (s) =>
              s.stageKey?.toLowerCase() == stageLower ||
              s.label.toLowerCase() == stageLower ||
              s.roleName?.toLowerCase() == stageLower,
        );
        curIdx = matched >= 0 ? matched : 0;
      }

      for (var i = 0; i < item.stages.length; i++) {
        final stg = item.stages[i];
        final int state;
        if (item.isApproved || i < curIdx) {
          state = 2;
        } else if (i == curIdx) {
          state = item.isRejected ? 3 : 1;
        } else {
          state = 0;
        }
        steps.add((label: stg.label, state: state));
      }
    } else {
      final stage = item.stage.toLowerCase();
      final rank = item.isApproved
          ? 5
          : (stage.contains('account') || stage.contains('payroll'))
          ? 4
          : (stage.contains('hr') || stage.contains('human'))
          ? 3
          : (stage.contains('sec') ||
                stage.contains('dept') ||
                stage.contains('department'))
          ? 2
          : 1;

      int stateFor(int r) {
        if (r < rank) return 2;
        if (r == rank) {
          return item.isApproved
              ? 2
              : item.isRejected
              ? 3
              : 1;
        }
        return 0;
      }

      steps.addAll([
        (label: 'Checker', state: stateFor(1)),
        (label: 'Secretary', state: stateFor(2)),
        (label: 'HR', state: stateFor(3)),
        (label: 'Accounting', state: stateFor(4)),
      ]);
    }

    Color lineColor(int nextState) {
      if (nextState == 2 || nextState == 1) return colors.success;
      if (nextState == 3) return colors.error;
      return colors.border.withValues(alpha: 0.55);
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: List.generate(steps.length, (i) {
        final step = steps[i];
        final isFirst = i == 0;
        final isLast = i == steps.length - 1;

        final Color dotColor;
        final IconData? icon;
        switch (step.state) {
          case 2:
            dotColor = colors.success;
            icon = Icons.check_rounded;
          case 3:
            dotColor = colors.error;
            icon = Icons.close_rounded;
          case 1:
            dotColor = colors.warning;
            icon = null;
          default:
            dotColor = colors.border;
            icon = null;
        }

        final labelColor = step.state == 0
            ? colors.textSecondary
            : step.state == 3
            ? colors.error
            : colors.text;

        return Expanded(
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 2,
                      color: isFirst
                          ? Colors.transparent
                          : lineColor(step.state),
                    ),
                  ),
                  Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: step.state == 0
                          ? colors.canvas
                          : step.state == 1
                          ? dotColor.withValues(alpha: 0.18)
                          : dotColor,
                      border: Border.all(
                        color: step.state == 0
                            ? colors.border
                            : dotColor,
                        width: step.state == 1 ? 2 : 1.5,
                      ),
                    ),
                    child: icon != null
                        ? Icon(icon, size: 10, color: Colors.white)
                        : step.state == 1
                        ? Center(
                            child: Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: dotColor,
                              ),
                            ),
                          )
                        : null,
                  ),
                  Expanded(
                    child: Container(
                      height: 2,
                      color: isLast
                          ? Colors.transparent
                          : lineColor(steps[i + 1].state),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(
                  step.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: labelColor,
                    fontSize: 10,
                    fontWeight: step.state == 1 || step.state == 3
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}
