class Program {
  final String id;
  final String userId;
  final String name;
  final List<String> sessionTypeIds;
  /// Max number of times the cycle can repeat.
  ///
  /// - `null` => infinite cycles
  /// - `> 0` => stop suggesting next sessions after `maxCycles * sessionsPerCycle` workouts
  final int? maxCycles;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  Program({
    required this.id,
    required this.userId,
    required this.name,
    required this.sessionTypeIds,
    this.maxCycles,
    this.isActive = true,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() {
    // `max_cycles` is intentionally optional to keep backward compatibility
    // with databases that haven't added the column yet.
    final json = <String, dynamic>{
      'id': id,
      'user_id': userId,
      'name': name,
      'session_type_ids': sessionTypeIds,
      'is_active': isActive,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
    if (maxCycles != null) json['max_cycles'] = maxCycles;
    return json;
  }

  factory Program.fromJson(Map<String, dynamic> json) => Program(
    id: json['id'] as String,
    userId: json['user_id'] as String,
    name: json['name'] as String,
    sessionTypeIds: (json['session_type_ids'] as List<dynamic>).map((e) => e as String).toList(),
    maxCycles: (json['max_cycles'] as int?),
    isActive: json['is_active'] as bool? ?? true,
    createdAt: DateTime.parse(json['created_at'] as String),
    updatedAt: DateTime.parse(json['updated_at'] as String),
  );

  Program copyWith({
    String? id,
    String? userId,
    String? name,
    List<String>? sessionTypeIds,
    int? maxCycles,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => Program(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    name: name ?? this.name,
    sessionTypeIds: sessionTypeIds ?? this.sessionTypeIds,
    maxCycles: maxCycles ?? this.maxCycles,
    isActive: isActive ?? this.isActive,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
