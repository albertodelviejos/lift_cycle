class BodyMetric {
  final String id;
  final String userId;
  final DateTime date;
  final double? weight;
  final double? bodyFat;
  /// Daily steps for the date (best effort). Stored as an integer in the DB.
  final int? steps;
  final String source;
  final DateTime createdAt;
  final DateTime updatedAt;

  BodyMetric({
    required this.id,
    required this.userId,
    required this.date,
    this.weight,
    this.bodyFat,
    this.steps,
    this.source = 'manual',
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
    // IMPORTANT: For inserts, Postgres/Supabase commonly uses `uuid` with a default
    // (`gen_random_uuid()` / `uuid_generate_v4()`). Sending an empty string will
    // crash with: invalid input syntax for type uuid: "".
    // We therefore omit `id` when it's empty.
    if (id.trim().isNotEmpty) 'id': id,
    'user_id': userId,
    'date': date.toIso8601String(),
    'weight': weight,
    'body_fat': bodyFat,
    'steps': steps,
    'source': source,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory BodyMetric.fromJson(Map<String, dynamic> json) => BodyMetric(
    id: json['id'] as String,
    userId: json['user_id'] as String,
    date: DateTime.parse(json['date'] as String),
    weight: json['weight'] != null ? (json['weight'] as num).toDouble() : null,
    bodyFat: json['body_fat'] != null ? (json['body_fat'] as num).toDouble() : null,
    steps: json['steps'] != null ? (json['steps'] as num).toInt() : null,
    source: json['source'] as String? ?? 'manual',
    createdAt: DateTime.parse(json['created_at'] as String),
    updatedAt: DateTime.parse(json['updated_at'] as String),
  );

  BodyMetric copyWith({
    String? id,
    String? userId,
    DateTime? date,
    double? weight,
    double? bodyFat,
    int? steps,
    String? source,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => BodyMetric(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    date: date ?? this.date,
    weight: weight ?? this.weight,
    bodyFat: bodyFat ?? this.bodyFat,
    steps: steps ?? this.steps,
    source: source ?? this.source,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
