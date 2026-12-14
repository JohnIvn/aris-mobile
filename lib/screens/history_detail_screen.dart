import 'package:flutter/material.dart';

import '../models/history_record.dart';
import '../models/status.dart';
import '../theme/app_colors.dart';
import '../theme/theme_scope.dart';
import '../widgets/ar_document_preview.dart';
import '../widgets/dtr_document_preview.dart';
import '../widgets/section_card.dart';
import '../widgets/status_badge.dart';

class HistoryDetailScreen extends StatelessWidget {
  final HistoryRecord record;

  const HistoryDetailScreen({super.key, required this.record});

  StatusColorKind _statusKind() {
    if (record.isApproved) return StatusColorKind.success;
    if (record.isRejected) return StatusColorKind.error;
    return StatusColorKind.warning;
  }

  String _formatHeldDates(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    return raw
        .split(',')
        .map((s) {
          final trimmed = s.trim();
          final parts = trimmed.split('-');
          if (parts.length == 3 && parts[0].length == 4) {
            return '${parts[1]}/${parts[2]}/${parts[0]}';
          }
          return trimmed;
        })
        .join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);
    final stages = record.stages.isNotEmpty
        ? record.stages
        : const [
            HistoryStage(label: 'Checker'),
            HistoryStage(label: 'Secretary'),
            HistoryStage(label: 'HR'),
            HistoryStage(label: 'Accounting'),
          ];

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.canvas,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          '${record.type} Submission Detail',
          style: TextStyle(
            color: colors.text,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: StatusBadge(label: record.status, kind: _statusKind()),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          // Approval Flow Timeline
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'APPROVAL PROCESS FLOW',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                    StatusBadge(
                      label: record.isPastFlow
                          ? 'Past Flow'
                          : 'Active Pipeline',
                      kind: record.isPastFlow
                          ? StatusColorKind.warning
                          : StatusColorKind.success,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: List.generate(stages.length, (idx) {
                    final stg = stages[idx];
                    final isDone =
                        record.isApproved || idx < record.currentStageIndex;
                    final isStageRejected =
                        record.isRejected && idx == record.currentStageIndex;
                    final isCurrent =
                        !isDone &&
                        !isStageRejected &&
                        idx == record.currentStageIndex;

                    final Color bg;
                    final Color fg;
                    if (isStageRejected) {
                      bg = colors.error.withValues(alpha: 0.12);
                      fg = colors.error;
                    } else if (isDone) {
                      bg = colors.success.withValues(alpha: 0.12);
                      fg = colors.success;
                    } else if (isCurrent) {
                      bg = colors.warning.withValues(alpha: 0.14);
                      fg = colors.warning;
                    } else {
                      bg = colors.surface;
                      fg = colors.textSecondary;
                    }

                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(8),
                        border: isCurrent
                            ? Border.all(
                                color: colors.warning.withValues(alpha: 0.5),
                              )
                            : null,
                      ),
                      child: Text(
                        stg.label,
                        style: TextStyle(
                          color: fg,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 01 · Record Information
          _section(
            colors,
            title: '01 · Record Information',
            children: [
              _kv(
                colors,
                'Record Type',
                record.type == 'AR'
                    ? 'Accomplishment Report (AR)'
                    : 'Daily Time Record (DTR)',
              ),
              _kv(colors, 'Period', record.period),
              _kv(colors, 'Reference', record.reference),
              _kv(colors, 'Logged Time', record.submitted),
            ],
          ),
          const SizedBox(height: 12),

          // 02 · Faculty Information
          _section(
            colors,
            title: '02 · Faculty Information',
            children: [
              _kv(colors, 'Name', record.facultyName),
              _kv(colors, 'Faculty #', record.facultyNumber),
              _kv(colors, 'College', record.college),
            ],
          ),
          const SizedBox(height: 12),

          // 03+ · Course / DTR Tables
          ...List.generate(record.tables.length, (i) {
            final tbl = record.tables[i];
            final numStr = (3 + i).toString().padLeft(2, '0');
            final held = _formatHeldDates(tbl.datesHeld ?? tbl.meta);

            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$numStr · ${tbl.title}',
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (held.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        record.type == 'AR' ? 'Classes held: $held' : held,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    if (tbl.rows.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          headingRowHeight: 34,
                          dataRowMinHeight: 36,
                          dataRowMaxHeight: 48,
                          columnSpacing: 16,
                          horizontalMargin: 8,
                          columns: tbl.columns
                              .map(
                                (c) => DataColumn(
                                  label: Text(
                                    c,
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                          rows: tbl.rows
                              .map(
                                (r) => DataRow(
                                  cells: List.generate(
                                    tbl.columns.length,
                                    (ci) => DataCell(
                                      Text(
                                        ci < r.length ? r[ci] : '—',
                                        style: TextStyle(
                                          color: colors.text,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ],
                    if (tbl.topics != null && tbl.topics!.trim().isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _kv(colors, 'Topics Discussed', tbl.topics!),
                    ],
                    if (tbl.tasks != null && tbl.tasks!.trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      _kv(colors, 'Task / Activity Description', tbl.tasks!),
                    ],
                  ],
                ),
              ),
            );
          }),

          // Content summary
          if ((record.topics != null && record.topics!.isNotEmpty) ||
              (record.tasks != null && record.tasks!.isNotEmpty) ||
              (record.notes != null && record.notes!.isNotEmpty) ||
              (record.attachment != null && record.attachment!.isNotEmpty)) ...[
            _section(
              colors,
              title:
                  '${(3 + record.tables.length).toString().padLeft(2, '0')} · Content',
              children: [
                if (record.topics != null && record.topics!.isNotEmpty)
                  _kv(colors, 'Topics Covered', record.topics!),
                if (record.tasks != null && record.tasks!.isNotEmpty)
                  _kv(colors, 'Tasks & Activities', record.tasks!),
                if (record.notes != null && record.notes!.isNotEmpty)
                  _kv(colors, 'Notes', record.notes!),
                if (record.attachment != null && record.attachment!.isNotEmpty)
                  _kv(colors, 'Attachment', record.attachment!),
              ],
            ),
            const SizedBox(height: 12),
          ],

          // Status & Review
          _section(
            colors,
            title: 'Status & Review',
            children: [
              _kv(colors, 'Current Stage', record.stage),
              _kv(colors, 'Reviewed By', record.reviewer),
              _kv(colors, 'Reviewed At', record.reviewedAt),
              _kv(colors, 'Remark', record.remark),
            ],
          ),

          if (record.type == 'AR' || record.type == 'DTR') ...[
            const SizedBox(height: 12),
            if (record.type == 'DTR')
              DtrDocumentPreview(record: record)
            else
              ArDocumentPreview(record: record),
          ],
        ],
      ),
    );
  }

  Widget _section(
    AppColors colors, {
    required String title,
    required List<Widget> children,
  }) {
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: colors.text,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _kv(AppColors colors, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value.isNotEmpty ? value : '—',
            style: TextStyle(
              color: colors.text,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
