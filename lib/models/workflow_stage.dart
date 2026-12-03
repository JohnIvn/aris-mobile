class WorkflowStage {
  final String? id;
  final String stageKey;
  final String label;
  final String roleName;
  final int stageOrder;
  final String? color;
  final String? description;
  final bool isFinal;
  final bool isActive;

  const WorkflowStage({
    this.id,
    required this.stageKey,
    required this.label,
    required this.roleName,
    required this.stageOrder,
    this.color,
    this.description,
    this.isFinal = false,
    this.isActive = true,
  });

  factory WorkflowStage.fromJson(Map<String, dynamic> json) {
    return WorkflowStage(
      id: json['id']?.toString(),
      stageKey: json['stage_key']?.toString() ??
          json['stageKey']?.toString() ??
          '',
      label: json['label']?.toString() ??
          json['stage_key']?.toString() ??
          '',
      roleName: json['role_name']?.toString() ??
          json['roleName']?.toString() ??
          json['label']?.toString() ??
          '',
      stageOrder: json['stage_order'] is num
          ? (json['stage_order'] as num).toInt()
          : int.tryParse('${json['stage_order'] ?? json['stageOrder'] ?? ''}') ??
              1,
      color: json['color']?.toString(),
      description: json['description']?.toString(),
      isFinal: json['is_final'] == true ||
          json['isFinal'] == true ||
          '${json['is_final']}'.toLowerCase() == 'true',
      isActive: json['is_active'] != false &&
          json['isActive'] != false &&
          '${json['is_active']}'.toLowerCase() != 'false',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'stage_key': stageKey,
        'label': label,
        'role_name': roleName,
        'stage_order': stageOrder,
        'color': color,
        'description': description,
        'is_final': isFinal,
        'is_active': isActive,
      };
}
