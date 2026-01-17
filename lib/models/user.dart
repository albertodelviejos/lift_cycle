class User {
  final String id;
  final String name;
  final String email;
  final bool useKg;
  /// Optional: "male", "female", "other", "unspecified" (free-form).
  final String? sex;
  /// Optional birth date (used to derive age).
  final DateTime? birthDate;
  /// Optional height in centimeters.
  final double? heightCm;
  final DateTime createdAt;
  final DateTime updatedAt;

  User({
    required this.id,
    required this.name,
    required this.email,
    this.useKg = true,
    this.sex,
    this.birthDate,
    this.heightCm,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'use_kg': useKg,
    'sex': sex,
    'birth_date': birthDate?.toIso8601String().split('T').first,
    'height_cm': heightCm,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'] as String,
    name: json['name'] as String,
    email: json['email'] as String,
    useKg: json['use_kg'] as bool? ?? true,
    sex: json['sex'] as String?,
    birthDate: json['birth_date'] != null ? DateTime.parse(json['birth_date'] as String) : null,
    heightCm: json['height_cm'] != null ? (json['height_cm'] as num).toDouble() : null,
    createdAt: DateTime.parse(json['created_at'] as String),
    updatedAt: DateTime.parse(json['updated_at'] as String),
  );

  User copyWith({
    String? id,
    String? name,
    String? email,
    bool? useKg,
    String? sex,
    DateTime? birthDate,
    double? heightCm,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => User(
    id: id ?? this.id,
    name: name ?? this.name,
    email: email ?? this.email,
    useKg: useKg ?? this.useKg,
    sex: sex ?? this.sex,
    birthDate: birthDate ?? this.birthDate,
    heightCm: heightCm ?? this.heightCm,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
