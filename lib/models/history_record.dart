class HistoryTable {
  final String title;
  final String? meta;
  final String? datesHeld;
  final String? topics;
  final String? tasks;
  final List<String> columns;
  final List<List<String>> rows;

  const HistoryTable({
    required this.title,
    this.meta,
    this.datesHeld,
    this.topics,
    this.tasks,
    required this.columns,
    required this.rows,
  });

  factory HistoryTable.fromJson(Map<String, dynamic> json) {
    final rawCols = (json['columns'] as List?) ?? const [];
    final rawRows = (json['rows'] as List?) ?? const [];
    return HistoryTable(
      title: (json['title'] ?? 'Table').toString(),
      meta: json['meta']?.toString(),
      datesHeld: json['datesHeld']?.toString(),
      topics: json['topics']?.toString(),
      tasks: json['tasks']?.toString(),
      columns: rawCols.map((c) => c.toString()).toList(),
      rows: rawRows
          .whereType<List>()
          .map((r) => r.map((cell) => cell?.toString() ?? '—').toList())
          .toList(),
    );
  }
}

class HistoryStage {
  final String? stageKey;
  final String label;
  final String? roleName;
  final bool isFinal;

  const HistoryStage({
    this.stageKey,
    required this.label,
    this.roleName,
    this.isFinal = false,
  });

  factory HistoryStage.fromJson(Map<String, dynamic> json) {
    return HistoryStage(
      stageKey: json['stage_key']?.toString(),
      label: (json['label'] ?? json['role_name'] ?? 'Stage').toString(),
      roleName: json['role_name']?.toString(),
      isFinal: json['is_final'] == true || json['isFinal'] == true,
    );
  }
}

class HistoryRecord {
  final String id;
  final String type; // 'AR' | 'DTR'
  final String period;
  final String reference;
  final String submitted;
  final String status; // 'Approved' | 'Pending' | 'Rejected' | 'Disapproved' | ...
  final String stage;
  final List<HistoryStage> stages;
  final int currentStageIndex;
  final bool isPastFlow;
  final String event;
  final String facultyName;
  final String facultyNumber;
  final String college;
  final List<HistoryTable> tables;
  final String? topics;
  final String? tasks;
  final String? notes;
  final String? attachment;
  final String reviewer;
  final String reviewedAt;
  final String remark;
  final String? exportFileName;
  final String? exportFileContent;

  const HistoryRecord({
    required this.id,
    required this.type,
    required this.period,
    required this.reference,
    required this.submitted,
    required this.status,
    required this.stage,
    required this.stages,
    required this.currentStageIndex,
    required this.isPastFlow,
    required this.event,
    required this.facultyName,
    required this.facultyNumber,
    required this.college,
    required this.tables,
    this.topics,
    this.tasks,
    this.notes,
    this.attachment,
    required this.reviewer,
    required this.reviewedAt,
    required this.remark,
    this.exportFileName,
    this.exportFileContent,
  });

  bool get isRejected {
    final lower = status.toLowerCase();
    return lower == 'rejected' || lower == 'disapproved';
  }

  bool get isApproved => status.toLowerCase() == 'approved';

  factory HistoryRecord.fromAuditJson(Map<String, dynamic> log) {
    final rec = (log['record'] is Map)
        ? Map<String, dynamic>.from(log['record'] as Map)
        : <String, dynamic>{};

    final rawStages = (log['stages'] as List?) ?? const [];
    final stages = rawStages
        .whereType<Map>()
        .map((s) => HistoryStage.fromJson(Map<String, dynamic>.from(s)))
        .toList();

    final rawTables = (rec['tables'] as List?) ?? const [];
    final tables = rawTables
        .whereType<Map>()
        .map((t) => HistoryTable.fromJson(Map<String, dynamic>.from(t)))
        .toList();

    final action = (log['action'] ?? '').toString();
    final target = (log['target'] ?? '').toString();
    final eventStr = [action, target].where((s) => s.isNotEmpty).join(' · ');

    final exportFile = (rec['exportFile'] is Map)
        ? Map<String, dynamic>.from(rec['exportFile'] as Map)
        : null;

    return HistoryRecord(
      id: (log['id'] ?? rec['reference'] ?? '').toString(),
      type: (log['type'] ?? 'AR').toString(),
      period: (rec['period'] ?? 'Current Cycle').toString(),
      reference: (rec['reference'] ?? log['id'] ?? '—').toString(),
      submitted: (log['time'] ?? '').toString(),
      status: (log['result'] ?? 'Pending').toString(),
      stage: (log['stage'] ?? log['stage_label'] ?? 'Checker').toString(),
      stages: stages,
      currentStageIndex: (log['currentStageIndex'] is num)
          ? (log['currentStageIndex'] as num).toInt()
          : 0,
      isPastFlow: log['isPastFlow'] == true,
      event: eventStr.isNotEmpty ? eventStr : 'Submission',
      facultyName: (rec['facultyName'] ?? log['actor'] ?? 'Faculty').toString(),
      facultyNumber: (rec['facultyNumber'] ?? '—').toString(),
      college: (rec['college'] ?? '—').toString(),
      tables: tables,
      topics: rec['topics']?.toString(),
      tasks: rec['tasks']?.toString(),
      notes: rec['notes']?.toString(),
      attachment: rec['attachment']?.toString(),
      reviewer: (rec['reviewer'] ?? 'Reviewer').toString(),
      reviewedAt: (rec['reviewedAt'] ?? log['time'] ?? '—').toString(),
      remark: (rec['remark'] ?? '—').toString(),
      exportFileName: exportFile?['name']?.toString(),
      exportFileContent: exportFile?['content']?.toString(),
    );
  }
}
