import 'package:flutter/material.dart';

import '../models/ar_item.dart';
import '../models/report_item.dart';
import '../models/status.dart';
import '../services/ar_service.dart';
import '../stores/report_stores.dart';
import '../theme/app_colors.dart';
import '../theme/theme_scope.dart';
import '../widgets/section_card.dart';
import '../widgets/status_badge.dart';
import 'ar_list_screen.dart';

class ReportDetailScreen extends StatefulWidget {
  final ReportItem report;

  const ReportDetailScreen({super.key, required this.report});

  @override
  State<ReportDetailScreen> createState() => _ReportDetailScreenState();
}

class _ReportDetailScreenState extends State<ReportDetailScreen> {
  bool _submitting = false;

  /// Latest version from the store (falls back to the one passed in).
  ReportItem get report =>
      ReportsStore().byId(widget.report.id) ?? widget.report;

  Future<void> _openArs() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => ArListScreen(report: report)));
    if (mounted) setState(() {}); // AR states may have changed
  }

  Future<void> _confirmReceived() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm payroll received'),
        content: const Text(
          'This marks the report as fully completed and can\'t be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _submitting = true);
    try {
      await ReportsStore().markPayrollReceived(report.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ReportsStore(),
      builder: (context, _) => _content(context),
    );
  }

  Widget _content(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);
    final r = report;
    final arCount = ArService().forReport(r).length;
    final stage = ReportsStore().stageOf(r);

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.canvas,
        foregroundColor: colors.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        title: Text(
          r.periodLabel,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          if (r.isDisapproved) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.error.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.error.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.cancel, color: colors.error, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        'Submission Disapproved',
                        style: TextStyle(
                          color: colors.error,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    r.rejectionRemarks != null && r.rejectionRemarks!.isNotEmpty
                        ? r.rejectionRemarks!
                        : 'This submission has been disapproved and returned to you for correction.',
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
          _progressCard(colors, r, stage),
          if (ArService().forReport(r).isNotEmpty)
            _arProgressCard(colors, ArService().forReport(r), r),
          _dtrProgressCard(colors, r),
          SectionCard(
            title: 'Tally',
            child: Row(
              children: [
                Expanded(
                  child: _tallyStat(
                    colors,
                    label: 'DTR Time (Biometrics)',
                    value: '${r.dtrTally.toStringAsFixed(1)} hrs',
                  ),
                ),
                Container(
                  width: 1,
                  height: 40,
                  color: colors.border.withValues(alpha: 0.6),
                ),
                const SizedBox(width: 20),
                Expanded(child: _arsButton(colors, arCount)),
              ],
            ),
          ),
          SectionCard(
            title: 'Payroll',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _divided(colors, [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Status',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13.5,
                        ),
                      ),
                      Flexible(
                        child: StatusBadge(
                          label: r.payrollStatus.label,
                          kind: r.payrollStatus.colorKind,
                        ),
                      ),
                    ],
                  ),
                  if (r.payrollAvailableAt != null)
                    _detailRow(
                      colors,
                      'Available Since',
                      _formatDate(r.payrollAvailableAt!),
                    ),
                  if (r.payrollReceivedAt != null)
                    _detailRow(
                      colors,
                      'Received On',
                      _formatDate(r.payrollReceivedAt!),
                    ),
                ]),
                if (r.isDisapproved ||
                    r.payrollStatus == PayrollStatus.disapproved) ...[
                  const SizedBox(height: 14),
                  Text(
                    'Payroll is blocked because this period\'s submission was disapproved. '
                    'Please correct any issues and resubmit your report.',
                    style: TextStyle(
                      color: colors.error,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      height: 1.4,
                    ),
                  ),
                ] else if (r.payrollStatus == PayrollStatus.notAvailable) ...[
                  const SizedBox(height: 14),
                  Text(
                    'Payroll unlocks once Department, HR, and Accounting '
                    'have all verified this period\'s AR & DTR.',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                ],
                if (r.payrollStatus == PayrollStatus.available) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _submitting ? null : _confirmReceived,
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.accentActive,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: _submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.check_circle_outline, size: 20),
                      label: Text(
                        _submitting ? 'Updating…' : 'Mark Payroll as Received',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          SectionCard(
            title: 'Report Details',
            child: _divided(colors, [
              _detailRow(colors, 'Professor Name', r.professorName),
              _detailRow(colors, 'Professor ID', r.professorId),
              _detailRow(colors, 'Department', r.department),
              _detailRow(colors, 'Position', r.position),
              _detailRow(colors, 'Date of Shift', _formatDate(r.shiftDate)),
            ]),
          ),
        ],
      ),
    );
  }

  Color _parseStageColor(String? hexString, Color fallback) {
    if (hexString == null || hexString.isEmpty) return fallback;
    try {
      final hex = hexString.replaceAll('#', '');
      if (hex.length == 6) {
        return Color(int.parse('0xFF$hex'));
      } else if (hex.length == 8) {
        return Color(int.parse('0x$hex'));
      }
      return fallback;
    } catch (_) {
      return fallback;
    }
  }

  Widget _dtrProgressCard(AppColors colors, ReportItem report) {
    final totalStages = report.dtrTotalStages;
    final dtrStages = report.dtrStages;
    final isSubmitted = report.dtrStatus != null;
    final isDisapproved =
        report.dtrStatus == 'disapproved' || report.dtrStatus == 'rejected';
    final currentIdx = report.dtrActiveStageIndex;
    final isApproved = isSubmitted && !isDisapproved && report.isDtrApproved;
    final currentLabel = report.dtrActiveStageName;

    final active = isDisapproved
        ? colors.error
        : isApproved
        ? colors.success
        : colors.accentActive;

    return SectionCard(
      title: 'DTR Review Progress',
      action: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (report.dtrIsPastFlow) ...[
            Container(
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
          StatusBadge(
            label: isDisapproved
                ? 'Disapproved'
                : !isSubmitted
                ? 'Not submitted'
                : isApproved
                ? 'Approved'
                : currentLabel,
            kind: isDisapproved
                ? StatusColorKind.error
                : !isSubmitted
                ? StatusColorKind.neutral
                : isApproved
                ? StatusColorKind.success
                : StatusColorKind.info,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (var i = 0; i < totalStages; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                Expanded(
                  child: Container(
                    height: 8,
                    decoration: BoxDecoration(
                      color: !isSubmitted
                          ? colors.border.withValues(alpha: 0.5)
                          : isDisapproved && i == currentIdx
                          ? colors.error
                          : i <= currentIdx
                          ? (dtrStages.isNotEmpty && dtrStages[i].color != null
                              ? _parseStageColor(dtrStages[i].color, active)
                              : active)
                          : colors.border.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isDisapproved
                ? 'DTR was disapproved and returned for correction'
                : !isSubmitted
                ? 'DTR has not been submitted for review'
                : isApproved
                ? 'All $totalStages stages verified · Approved'
                : 'Stage ${report.dtrActiveStageNumber} of $totalStages · $currentLabel',
            style: TextStyle(
              color: isDisapproved ? colors.error : colors.text,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  /// Report progress through the workflow stages (dynamic pipeline).
  Widget _progressCard(AppColors colors, ReportItem r, int stage) {
    final totalStages = r.totalStages;
    final stages = r.stages;
    final isSubmitted = stage > 0;
    final currentIdx = r.activeStageIndex;
    final isDone = !r.isDisapproved &&
        isSubmitted &&
        (currentIdx >= totalStages - 1) &&
        r.payrollStatus == PayrollStatus.received;
    final currentLabel = r.activeStageName;

    final activeColor = r.isDisapproved
        ? colors.error
        : isDone
        ? colors.success
        : colors.accentActive;

    return SectionCard(
      title: 'AR Approval Process Flow',
      action: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (r.isPastFlow) ...[
            Container(
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
          StatusBadge(
            label: r.isDisapproved
                ? 'Disapproved'
                : !isSubmitted
                ? 'Not submitted'
                : isDone
                ? 'Completed'
                : currentLabel,
            kind: r.isDisapproved
                ? StatusColorKind.error
                : !isSubmitted
                ? StatusColorKind.neutral
                : isDone
                ? StatusColorKind.success
                : StatusColorKind.info,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < totalStages; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 8,
                        decoration: BoxDecoration(
                          color: !isSubmitted
                              ? colors.border.withValues(alpha: 0.5)
                              : r.isDisapproved && i == currentIdx
                              ? colors.error
                              : i <= currentIdx
                              ? (stages.isNotEmpty && stages[i].color != null
                                  ? _parseStageColor(stages[i].color, activeColor)
                                  : activeColor)
                              : colors.border.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        stages.isNotEmpty && i < stages.length
                            ? stages[i].label
                            : (i < ReportsStore.stageLabels.length
                                ? ReportsStore.stageLabels[i]
                                : 'Stage ${i + 1}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: i == currentIdx && isSubmitted
                              ? colors.text
                              : colors.textSecondary,
                          fontSize: 11.5,
                          fontWeight: i == currentIdx && isSubmitted
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Text(
            r.isDisapproved
                ? 'Submission disapproved at $currentLabel'
                : !isSubmitted
                ? 'AR has not been submitted for review'
                : isDone
                ? 'All $totalStages verification stages completed'
                : 'Stage ${r.activeStageNumber} of $totalStages · $currentLabel',
            style: TextStyle(
              color: r.isDisapproved ? colors.error : colors.text,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Updated ${_formatDate(r.updatedAt)}',
            style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  Widget _arProgressCard(AppColors colors, List<ArItem> ars, ReportItem r) {
    final now = DateTime.now();
    return SectionCard(
      title: 'AR Progress',
      action: r.isDisapproved
          ? StatusBadge(label: 'Disapproved', kind: StatusColorKind.error)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < ars.length; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      height: 10,
                      color: colors.border.withValues(alpha: 0.5),
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: ars[i].progress.clamp(0, 1),
                        child: Container(
                          color: _arProgressColor(colors, ars[i], now),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < ars.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${i + 1}. ${ars[i].course}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  _arStatusLabel(ars[i], now),
                  style: TextStyle(
                    color: _arProgressColor(colors, ars[i], now),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Color _arProgressColor(AppColors colors, ArItem ar, DateTime now) {
    switch (ar.statusAt(now)) {
      case ArStatus.approved:
        return colors.success;
      case ArStatus.forResubmission:
      case ArStatus.invalid:
        return colors.error;
      case ArStatus.forwarded:
        return colors.textSecondary;
      case ArStatus.inReview:
        return colors.accentActive;
    }
  }

  String _arStatusLabel(ArItem ar, DateTime now) {
    switch (ar.statusAt(now)) {
      case ArStatus.approved:
        return 'Approved';
      case ArStatus.forResubmission:
        return 'For resubmission';
      case ArStatus.invalid:
        return 'Invalid';
      case ArStatus.forwarded:
        return 'Forwarded';
      case ArStatus.inReview:
        final stage = ar.currentApproval?.stage.label ?? 'Checker';
        return '$stage · ${(ar.progress * 100).round()}%';
    }
  }

  /// Clickable AR count that opens the AR list.
  Widget _arsButton(AppColors colors, int total) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _openArs,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'ARs Logged',
              style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Flexible(
                  child: Text(
                    '$total ${total == 1 ? 'AR' : 'ARs'}',
                    style: TextStyle(
                      color: colors.accentActive,
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right, color: colors.accentActive),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _tallyStat(
    AppColors colors, {
    required String label,
    required String value,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            color: colors.text,
            fontSize: 24,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
        ),
      ],
    );
  }

  /// Stacks [rows] with a hairline divider between each.
  Widget _divided(AppColors colors, List<Widget> rows) {
    final children = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      if (i > 0) {
        children.add(
          Divider(
            height: 24,
            thickness: 1,
            color: colors.border.withValues(alpha: 0.5),
          ),
        );
      }
      children.add(rows[i]);
    }
    return Column(children: children);
  }

  Widget _detailRow(AppColors colors, String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(color: colors.textSecondary, fontSize: 13.5),
        ),
        const SizedBox(width: 16),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: colors.text,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  String _formatDate(DateTime d) {
    const months = [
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
    return '${months[d.month - 1]} ${d.day}, ${d.year}';
  }
}
