class SessionType {
  final String id;
  final String userId;
  final String programId;
  final String name;
  final String label;
  final List<String> exerciseIds;
  final DateTime createdAt;
  final DateTime updatedAt;

  SessionType({
    required this.id,
    required this.userId,
    required this.programId,
    required this.name,
    required this.label,
    required this.exerciseIds,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'program_id': programId,
    'name': name,
    'label': label,
    'exercise_ids': exerciseIds,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory SessionType.fromJson(Map<String, dynamic> json) => SessionType(
    id: json['id'] as String,
    userId: json['user_id'] as String,
    programId: json['program_id'] as String,
    name: json['name'] as String,
    label: json['label'] as String,
    exerciseIds: (json['exercise_ids'] as List<dynamic>).map((e) => e as String).toList(),
    createdAt: DateTime.parse(json['created_at'] as String),
    updatedAt: DateTime.parse(json['updated_at'] as String),
  );

  SessionType copyWith({
    String? id,
    String? userId,
    String? programId,
    String? name,
    String? label,
    List<String>? exerciseIds,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => SessionType(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    programId: programId ?? this.programId,
    name: name ?? this.name,
    label: label ?? this.label,
    exerciseIds: exerciseIds ?? this.exerciseIds,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
