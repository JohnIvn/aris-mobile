import 'package:flutter/material.dart';

import '../models/history_record.dart';
import '../theme/app_colors.dart';
import '../theme/theme_scope.dart';

enum FlowNodeState { done, current, rejected, pending }

class _FlowNode {
  final String label;
  final String owner;
  final String note;
  final String? when;
  final FlowNodeState state;
  final IconData icon;

  const _FlowNode({
    required this.label,
    required this.owner,
    required this.note,
    this.when,
    required this.state,
    required this.icon,
  });
}

/// Mobile-adapted stage-card approval flow graph matching aris-app's
/// SubmissionFlowGraph format.
class SubmissionFlowGraph extends StatelessWidget {
  final HistoryRecord record;

  const SubmissionFlowGraph({super.key, required this.record});

  List<_FlowNode> _buildNodes() {
    final isApproved = record.isApproved;
    final isRejected = record.isRejected;

    final deviceNode = _FlowNode(
      label: 'Device',
      owner: 'Your device',
      note: 'Filed successfully',
      when: record.submitted.isNotEmpty ? record.submitted : null,
      state: FlowNodeState.done,
      icon: Icons.smartphone_rounded,
    );

    if (record.stages.isNotEmpty) {
      var curIdx = record.currentStageIndex;
      if (curIdx < 0 || curIdx >= record.stages.length) {
        final stageLower = record.stage.toLowerCase();
        final matched = record.stages.indexWhere(
          (s) =>
              s.stageKey?.toLowerCase() == stageLower ||
              s.label.toLowerCase() == stageLower ||
              s.roleName?.toLowerCase() == stageLower,
        );
        curIdx = matched >= 0 ? matched : 0;
      }

      final dynamicNodes = List.generate(record.stages.length, (i) {
        final stg = record.stages[i];
        final isLast = stg.isFinal || i == record.stages.length - 1;
        final FlowNodeState state;
        if (isApproved || i < curIdx) {
          state = FlowNodeState.done;
        } else if (i == curIdx) {
          state = isRejected ? FlowNodeState.rejected : FlowNodeState.current;
        } else {
          state = FlowNodeState.pending;
        }

        final String note;
        switch (state) {
          case FlowNodeState.done:
            note = isLast ? 'Cleared for payroll' : 'Verified';
          case FlowNodeState.current:
            note = isLast ? 'Payroll computation' : 'Reviewing entries';
          case FlowNodeState.rejected:
            note = 'Disapproved';
          case FlowNodeState.pending:
            note = 'Awaiting review';
        }

        final role = (stg.roleName ?? stg.label).toLowerCase();
        final IconData icon;
        if (role.contains('sec') || role.contains('dept')) {
          icon = Icons.folder_outlined;
        } else if (role.contains('hr') || role.contains('human')) {
          icon = Icons.groups_outlined;
        } else if (role.contains('account') ||
            role.contains('payroll') ||
            isLast) {
          icon = Icons.calculate_outlined;
        } else if (role.contains('reg') ||
            role.contains('dean') ||
            role.contains('chair')) {
          icon = Icons.layers_outlined;
        } else {
          icon = Icons.fact_check_outlined;
        }

        final hasTime =
            state != FlowNodeState.pending && record.submitted.isNotEmpty;

        return _FlowNode(
          label: stg.label,
          owner: stg.roleName?.isNotEmpty == true ? stg.roleName! : stg.label,
          note: note,
          when: hasTime ? record.submitted : null,
          state: state,
          icon: icon,
        );
      });

      return [deviceNode, ...dynamicNodes];
    }

    // Legacy 4-stage fallback
    final stage = record.stage.toLowerCase();
    final rank = isApproved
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

    FlowNodeState stateFor(int r) {
      if (r < rank) return FlowNodeState.done;
      if (r == rank) {
        return isApproved
            ? FlowNodeState.done
            : isRejected
            ? FlowNodeState.rejected
            : FlowNodeState.current;
      }
      return FlowNodeState.pending;
    }

    final cState = stateFor(1);
    final sState = stateFor(2);
    final hState = stateFor(3);
    final aState = stateFor(4);
    final timeStr = record.submitted.isNotEmpty ? record.submitted : null;

    return [
      deviceNode,
      _FlowNode(
        label: 'Checker',
        owner: 'Faculty Checker',
        note: cState == FlowNodeState.done
            ? 'Verified'
            : cState == FlowNodeState.current
            ? 'Reviewing entries'
            : cState == FlowNodeState.rejected
            ? 'Disapproved'
            : 'Awaiting review',
        when: cState != FlowNodeState.pending ? timeStr : null,
        state: cState,
        icon: Icons.fact_check_outlined,
      ),
      _FlowNode(
        label: 'Secretary',
        owner: 'College Secretary',
        note: sState == FlowNodeState.done
            ? 'Endorsed'
            : sState == FlowNodeState.current
            ? 'Routing to HR'
            : sState == FlowNodeState.rejected
            ? 'Disapproved'
            : 'Awaiting checker',
        when:
            (sState == FlowNodeState.current ||
                (sState == FlowNodeState.done && rank > 2))
            ? timeStr
            : null,
        state: sState,
        icon: Icons.folder_outlined,
      ),
      _FlowNode(
        label: 'HR',
        owner: 'Human Resources',
        note: hState == FlowNodeState.done
            ? 'Verified & Endorsed'
            : hState == FlowNodeState.current
            ? 'Auditing records'
            : hState == FlowNodeState.rejected
            ? 'Disapproved'
            : 'Awaiting endorsement',
        when:
            (hState == FlowNodeState.current ||
                (hState == FlowNodeState.done && rank > 3))
            ? timeStr
            : null,
        state: hState,
        icon: Icons.groups_outlined,
      ),
      _FlowNode(
        label: 'Accounting',
        owner: 'Payroll Office',
        note: isApproved
            ? 'Cleared for payroll'
            : aState == FlowNodeState.current
            ? 'Payroll computation'
            : aState == FlowNodeState.rejected
            ? 'Disapproved'
            : 'Awaiting HR approval',
        when: (isApproved || aState == FlowNodeState.current) ? timeStr : null,
        state: aState,
        icon: Icons.calculate_outlined,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);
    final nodes = _buildNodes();
    final doneCount =
        nodes.where((n) => n.state == FlowNodeState.done).length;
    final rejectedNode = nodes
        .cast<_FlowNode?>()
        .firstWhere((n) => n?.state == FlowNodeState.rejected, orElse: () => null);
    final currentNode = nodes
        .cast<_FlowNode?>()
        .firstWhere((n) => n?.state == FlowNodeState.current, orElse: () => null);
    final progressRatio =
        nodes.isEmpty ? 0.0 : (doneCount / nodes.length).clamp(0.0, 1.0);
    final progressPct = (progressRatio * 100).round();

    final Color summaryBg;
    final Color summaryFg;
    final String summaryText;
    if (rejectedNode != null) {
      summaryBg = colors.error.withValues(alpha: 0.12);
      summaryFg = colors.error;
      summaryText = 'Stopped at ${rejectedNode.label}';
    } else if (doneCount == nodes.length) {
      summaryBg = colors.success.withValues(alpha: 0.12);
      summaryFg = colors.success;
      summaryText = 'All ${nodes.length} stages complete';
    } else {
      summaryBg = colors.warning.withValues(alpha: 0.14);
      summaryFg = colors.warning;
      summaryText = '$doneCount of ${nodes.length} complete';
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.canvas.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: title + count pill + progress bar
          Row(
            children: [
              Text(
                'APPROVAL FLOW',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: summaryBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    summaryText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: summaryFg,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 48,
                height: 5,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: progressRatio,
                    backgroundColor: colors.border.withValues(alpha: 0.45),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      rejectedNode != null ? colors.error : colors.success,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$progressPct%',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Vertical stage timeline so all stages fit without horizontal scroll
          Column(
            children: [
              for (var i = 0; i < nodes.length; i++)
                _stageRow(
                  colors,
                  nodes[i],
                  isLast: i == nodes.length - 1,
                  nextState: i < nodes.length - 1 ? nodes[i + 1].state : null,
                ),
            ],
          ),
          if (currentNode != null && rejectedNode == null) ...[
            const SizedBox(height: 8),
            Text.rich(
              TextSpan(
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 11,
                ),
                children: [
                  const TextSpan(text: 'Active node: '),
                  TextSpan(
                    text: currentNode.label,
                    style: TextStyle(
                      color: colors.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextSpan(text: ' · ${currentNode.note}'),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }

  Widget _stageRow(
    AppColors colors,
    _FlowNode node, {
    required bool isLast,
    required FlowNodeState? nextState,
  }) {
    final Color accent;
    final Color badgeBg;
    final Color badgeFg;
    final String stateLabel;

    switch (node.state) {
      case FlowNodeState.done:
        accent = colors.success;
        badgeBg = colors.success.withValues(alpha: 0.12);
        badgeFg = colors.success;
        stateLabel = 'Done';
      case FlowNodeState.current:
        accent = colors.warning;
        badgeBg = colors.warning.withValues(alpha: 0.14);
        badgeFg = colors.warning;
        stateLabel = 'Active';
      case FlowNodeState.rejected:
        accent = colors.error;
        badgeBg = colors.error.withValues(alpha: 0.12);
        badgeFg = colors.error;
        stateLabel = 'Returned';
      case FlowNodeState.pending:
        accent = colors.border;
        badgeBg = colors.border.withValues(alpha: 0.25);
        badgeFg = colors.textSecondary;
        stateLabel = 'Queued';
    }

    final isFilledCircle = node.state == FlowNodeState.done ||
        node.state == FlowNodeState.rejected;

    final Color connectorColor;
    if (nextState == FlowNodeState.rejected) {
      connectorColor = colors.error;
    } else if (node.state == FlowNodeState.done &&
        nextState != FlowNodeState.pending) {
      connectorColor = colors.success;
    } else {
      connectorColor = colors.border.withValues(alpha: 0.55);
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: isFilledCircle ? accent : colors.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: accent, width: 1.8),
                    boxShadow: node.state == FlowNodeState.current
                        ? [
                            BoxShadow(
                              color: colors.warning.withValues(alpha: 0.22),
                              blurRadius: 0,
                              spreadRadius: 2.5,
                            ),
                          ]
                        : node.state == FlowNodeState.rejected
                            ? [
                                BoxShadow(
                                  color: colors.error.withValues(alpha: 0.22),
                                  blurRadius: 0,
                                  spreadRadius: 2.5,
                                ),
                              ]
                            : null,
                  ),
                  child: Icon(
                    node.state == FlowNodeState.done
                        ? Icons.check_rounded
                        : node.state == FlowNodeState.rejected
                            ? Icons.close_rounded
                            : node.icon,
                    size: 12,
                    color: isFilledCircle ? Colors.white : accent,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      color: connectorColor,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: node.label,
                                style: TextStyle(
                                  color: node.state == FlowNodeState.pending
                                      ? colors.textSecondary
                                      : colors.text,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (node.owner.isNotEmpty &&
                                  node.owner != node.label)
                                TextSpan(
                                  text: ' · ${node.owner}',
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          node.when != null
                              ? '${node.note} · ${node.when}'
                              : node.note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: node.state == FlowNodeState.rejected
                                ? colors.error
                                : colors.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      stateLabel,
                      style: TextStyle(
                        color: badgeFg,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
