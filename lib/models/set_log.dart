class SetLog {
  final String id;
  final String workoutLogId;
  final String exerciseId;
  final int setNumber;
  final double weight;
  final int reps;
  final double? rpe;
  final int? restSeconds;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  SetLog({
    required this.id,
    required this.workoutLogId,
    required this.exerciseId,
    required this.setNumber,
    required this.weight,
    required this.reps,
    this.rpe,
    this.restSeconds,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'id': id,
      'workout_log_id': workoutLogId,
      'exercise_id': exerciseId,
      'set_number': setNumber,
      'weight': weight,
      'reps': reps,
      'rpe': rpe,
      'rest_seconds': restSeconds,
      'notes': notes,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };

    // On insert, let Postgres generate UUIDs (sending an empty string breaks).
    if ((map['id'] as String?)?.isEmpty ?? true) map.remove('id');
    return map;
  }

  factory SetLog.fromJson(Map<String, dynamic> json) => SetLog(
    id: json['id'] as String,
    workoutLogId: json['workout_log_id'] as String,
    exerciseId: json['exercise_id'] as String,
    setNumber: json['set_number'] as int,
    weight: (json['weight'] as num).toDouble(),
    reps: json['reps'] as int,
    rpe: json['rpe'] != null ? (json['rpe'] as num).toDouble() : null,
    restSeconds: json['rest_seconds'] as int?,
    notes: json['notes'] as String?,
    createdAt: DateTime.parse(json['created_at'] as String),
    updatedAt: DateTime.parse(json['updated_at'] as String),
  );

  SetLog copyWith({
    String? id,
    String? workoutLogId,
    String? exerciseId,
    int? setNumber,
    double? weight,
    int? reps,
    double? rpe,
    int? restSeconds,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => SetLog(
    id: id ?? this.id,
    workoutLogId: workoutLogId ?? this.workoutLogId,
    exerciseId: exerciseId ?? this.exerciseId,
    setNumber: setNumber ?? this.setNumber,
    weight: weight ?? this.weight,
    reps: reps ?? this.reps,
    rpe: rpe ?? this.rpe,
    restSeconds: restSeconds ?? this.restSeconds,
    notes: notes ?? this.notes,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  double get volume => weight * reps;

  double get estimatedOneRepMax {
    if (reps == 1) return weight;
    return weight * (1 + reps / 30);
  }
}
