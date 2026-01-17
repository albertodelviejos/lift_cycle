class Exercise {
  final String id;
  final String userId;
  final String name;
  final String muscleGroup;
  final String? equipment;
  final String? videoUrl;
  final String? lastSetIntensityTechnique;
  final int? warmupSets;
  final int? workingSets;
  final int? repsMin;
  final int? repsMax;
  final double? earlySetRpe;
  final double? lastSetRpe;
  final int? restSeconds;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  Exercise({
    required this.id,
    required this.userId,
    required this.name,
    required this.muscleGroup,
    this.equipment,
    this.videoUrl,
    this.lastSetIntensityTechnique,
    this.warmupSets,
    this.workingSets,
    this.repsMin,
    this.repsMax,
    this.earlySetRpe,
    this.lastSetRpe,
    this.restSeconds,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'name': name,
    'muscle_group': muscleGroup,
    'equipment': equipment,
    'video_url': videoUrl,
    'last_set_intensity_technique': lastSetIntensityTechnique,
    'warmup_sets': warmupSets,
    'working_sets': workingSets,
    'reps_min': repsMin,
    'reps_max': repsMax,
    'early_set_rpe': earlySetRpe,
    'last_set_rpe': lastSetRpe,
    'rest_seconds': restSeconds,
    'notes': notes,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory Exercise.fromJson(Map<String, dynamic> json) => Exercise(
    id: json['id'] as String,
    userId: json['user_id'] as String,
    name: json['name'] as String,
    muscleGroup: (json['muscle_group'] as String?) ?? 'General',
    equipment: json['equipment'] as String?,
    videoUrl: json['video_url'] as String?,
    lastSetIntensityTechnique: json['last_set_intensity_technique'] as String?,
    warmupSets: (json['warmup_sets'] as num?)?.toInt(),
    workingSets: (json['working_sets'] as num?)?.toInt(),
    repsMin: (json['reps_min'] as num?)?.toInt(),
    repsMax: (json['reps_max'] as num?)?.toInt(),
    earlySetRpe: (json['early_set_rpe'] as num?)?.toDouble(),
    lastSetRpe: (json['last_set_rpe'] as num?)?.toDouble(),
    restSeconds: (json['rest_seconds'] as num?)?.toInt(),
    notes: json['notes'] as String?,
    createdAt: DateTime.parse(json['created_at'] as String),
    updatedAt: DateTime.parse(json['updated_at'] as String),
  );

  Exercise copyWith({
    String? id,
    String? userId,
    String? name,
    String? muscleGroup,
    String? equipment,
    String? videoUrl,
    String? lastSetIntensityTechnique,
    int? warmupSets,
    int? workingSets,
    int? repsMin,
    int? repsMax,
    double? earlySetRpe,
    double? lastSetRpe,
    int? restSeconds,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => Exercise(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    name: name ?? this.name,
    muscleGroup: muscleGroup ?? this.muscleGroup,
    equipment: equipment ?? this.equipment,
    videoUrl: videoUrl ?? this.videoUrl,
    lastSetIntensityTechnique: lastSetIntensityTechnique ?? this.lastSetIntensityTechnique,
    warmupSets: warmupSets ?? this.warmupSets,
    workingSets: workingSets ?? this.workingSets,
    repsMin: repsMin ?? this.repsMin,
    repsMax: repsMax ?? this.repsMax,
    earlySetRpe: earlySetRpe ?? this.earlySetRpe,
    lastSetRpe: lastSetRpe ?? this.lastSetRpe,
    restSeconds: restSeconds ?? this.restSeconds,
    notes: notes ?? this.notes,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
