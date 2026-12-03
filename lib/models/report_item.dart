import 'status.dart';
import 'workflow_stage.dart';

/// A single AR/DTR submission for one payroll period — the list
/// screen shows the summary fields, the detail screen shows all of it.
class ReportItem {
  final String id;
  final String periodLabel;
  final PipelineStage stage;
  final int dtrStage;
  final String? dtrStatus;
  final DateTime updatedAt;

  /// Reason given when [stage] is [PipelineStage.rejected]. Rejections
  /// always carry remarks — null in every other stage.
  final String? rejectionRemarks;

  final String professorName;
  final String professorId;
  final String department;
  final String position;
  final DateTime shiftDate;
  final String reportNarrative;

  /// Total Tally of DTR time for the period, in hours.
  final double dtrTally;

  /// Total Tally of the ARs (accomplishments/tasks logged) for the period.
  final int arTaskTally;

  /// Only reaches [PayrollStatus.available] once [stage] is
  /// [PipelineStage.completed] (all admins verified).
  final PayrollStatus payrollStatus;
  final DateTime? payrollAvailableAt;
  final DateTime? payrollReceivedAt;
  final DateTime? periodStart;
  final DateTime? periodEnd;

  /// Dynamic workflow fields for AR
  final List<WorkflowStage> stages;
  final bool isPastFlow;
  final int currentStageIndex;
  final String? currentStageLabel;

  /// Dynamic workflow fields for DTR
  final List<WorkflowStage> dtrStages;
  final bool dtrIsPastFlow;
  final int dtrCurrentStageIndex;
  final String? dtrCurrentStageLabel;

  const ReportItem({
    required this.id,
    required this.periodLabel,
    required this.stage,
    this.dtrStage = 1,
    this.dtrStatus,
    required this.updatedAt,
    this.rejectionRemarks,
    required this.professorName,
    required this.professorId,
    required this.department,
    required this.position,
    required this.shiftDate,
    required this.reportNarrative,
    required this.dtrTally,
    required this.arTaskTally,
    required this.payrollStatus,
    this.payrollAvailableAt,
    this.payrollReceivedAt,
    this.periodStart,
    this.periodEnd,
    this.stages = const [],
    this.isPastFlow = false,
    this.currentStageIndex = 0,
    this.currentStageLabel,
    this.dtrStages = const [],
    this.dtrIsPastFlow = false,
    this.dtrCurrentStageIndex = 0,
    this.dtrCurrentStageLabel,
  });

  bool get isDisapproved =>
      stage == PipelineStage.rejected ||
      dtrStatus == 'disapproved' ||
      dtrStatus == 'rejected';

  int get totalStages => stages.isNotEmpty ? stages.length : 4;
  int get activeStageIndex => currentStageIndex.clamp(0, totalStages - 1);
  int get activeStageNumber => activeStageIndex + 1;
  String get activeStageName {
    if (currentStageLabel != null && currentStageLabel!.trim().isNotEmpty) {
      return currentStageLabel!;
    }
    if (stages.isNotEmpty && activeStageIndex < stages.length) {
      return stages[activeStageIndex].label;
    }
    return stage.label;
  }

  int get dtrTotalStages => dtrStages.isNotEmpty ? dtrStages.length : 4;
  int get dtrActiveStageIndex => dtrCurrentStageIndex.clamp(0, dtrTotalStages - 1);
  int get dtrActiveStageNumber => dtrActiveStageIndex + 1;
  String get dtrActiveStageName {
    if (dtrCurrentStageLabel != null && dtrCurrentStageLabel!.trim().isNotEmpty) {
      return dtrCurrentStageLabel!;
    }
    if (dtrStages.isNotEmpty && dtrActiveStageIndex < dtrStages.length) {
      return dtrStages[dtrActiveStageIndex].label;
    }
    return 'Stage $dtrStage';
  }

  bool get isDtrApproved =>
      dtrStatus != null &&
      !isDisapproved &&
      (dtrStatus == 'approved' ||
          (dtrStages.isNotEmpty
              ? dtrActiveStageNumber >= dtrTotalStages
              : dtrStage >= 4));
}
