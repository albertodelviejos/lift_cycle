class WorkoutLog {
  final String id;
  final String userId;
  final String sessionTypeId;
  final String programId;
  final DateTime startTime;
  final DateTime? endTime;
  final String? notes;
  final bool isCompleted;
  final DateTime createdAt;
  final DateTime updatedAt;

  WorkoutLog({
    required this.id,
    required this.userId,
    required this.sessionTypeId,
    required this.programId,
    required this.startTime,
    this.endTime,
    this.notes,
    this.isCompleted = false,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'id': id,
      'user_id': userId,
      'session_type_id': sessionTypeId,
      'program_id': programId,
      'start_time': startTime.toIso8601String(),
      'end_time': endTime?.toIso8601String(),
      'notes': notes,
      'is_completed': isCompleted,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };

    // On insert, let Postgres generate UUIDs (sending an empty string breaks).
    if ((map['id'] as String?)?.isEmpty ?? true) map.remove('id');
    return map;
  }

  factory WorkoutLog.fromJson(Map<String, dynamic> json) => WorkoutLog(
    id: json['id'] as String,
    userId: json['user_id'] as String,
    sessionTypeId: json['session_type_id'] as String,
    programId: json['program_id'] as String,
    startTime: DateTime.parse(json['start_time'] as String),
    endTime: json['end_time'] != null ? DateTime.parse(json['end_time'] as String) : null,
    notes: json['notes'] as String?,
    isCompleted: json['is_completed'] as bool? ?? false,
    createdAt: DateTime.parse(json['created_at'] as String),
    updatedAt: DateTime.parse(json['updated_at'] as String),
  );

  WorkoutLog copyWith({
    String? id,
    String? userId,
    String? sessionTypeId,
    String? programId,
    DateTime? startTime,
    DateTime? endTime,
    String? notes,
    bool? isCompleted,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => WorkoutLog(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    sessionTypeId: sessionTypeId ?? this.sessionTypeId,
    programId: programId ?? this.programId,
    startTime: startTime ?? this.startTime,
    endTime: endTime ?? this.endTime,
    notes: notes ?? this.notes,
    isCompleted: isCompleted ?? this.isCompleted,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Duration? get duration {
    if (endTime == null) return null;
    return endTime!.difference(startTime);
  }
}
