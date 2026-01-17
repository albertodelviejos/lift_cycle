import 'package:flutter/foundation.dart';
import 'package:lift_cycle/models/program.dart';
import 'package:lift_cycle/models/session_type.dart';
import 'package:lift_cycle/supabase/supabase_config.dart';
import 'package:uuid/uuid.dart';

class ProgramService extends ChangeNotifier {
  List<Program> _programs = [];
  List<SessionType> _sessionTypes = [];
  bool _isLoading = false;

  List<Program> get programs => _programs;
  List<SessionType> get sessionTypes => _sessionTypes;
  bool get isLoading => _isLoading;

  void clear() {
    _programs = [];
    _sessionTypes = [];
    _isLoading = false;
    notifyListeners();
  }

  Program? get activeProgram => _programs.where((p) => p.isActive).firstOrNull;

  Future<Program> createProgram({required String userId, required String name, int? maxCycles, bool makeActive = true}) async {
    final now = DateTime.now();
    final program = Program(
      id: const Uuid().v4(),
      userId: userId,
      name: name,
      sessionTypeIds: const [],
      maxCycles: maxCycles,
      isActive: makeActive,
      createdAt: now,
      updatedAt: now,
    );

    try {
      // If this program should be active, deactivate all other programs first.
      if (makeActive) {
        for (final p in _programs) {
          if (!p.isActive) continue;
          final updated = p.copyWith(isActive: false, updatedAt: DateTime.now());
          await SupabaseService.update('programs', updated.toJson(), filters: {'id': p.id});
        }
        _programs = _programs.map((p) => p.copyWith(isActive: false, updatedAt: DateTime.now())).toList();
      }

      await SupabaseService.insert('programs', program.toJson());

      _programs.insert(0, program);
      notifyListeners();
      return program;
    } catch (e) {
      debugPrint('Failed to create program: $e');
      rethrow;
    }
  }

  Future<void> loadPrograms(String userId) async {
    _isLoading = true;
    notifyListeners();

    try {
      final programsData = await SupabaseService.select(
        'programs',
        filters: {'user_id': userId},
        orderBy: 'created_at',
        ascending: false,
      );

      final sessionsData = await SupabaseService.select(
        'session_types',
        filters: {'user_id': userId},
        orderBy: 'created_at',
        ascending: false,
      );

      _programs = programsData.map((json) => Program.fromJson(json)).toList();
      _sessionTypes = sessionsData.map((json) => SessionType.fromJson(json)).toList();
    } catch (e) {
      debugPrint('Failed to load programs: $e');
      _programs = [];
      _sessionTypes = [];
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> addProgram(Program program, List<SessionType> sessions) async {
    try {
      // Ensure only one active program.
      if (program.isActive) {
        for (final p in _programs) {
          if (!p.isActive) continue;
          final updated = p.copyWith(isActive: false, updatedAt: DateTime.now());
          await SupabaseService.update('programs', updated.toJson(), filters: {'id': p.id});
        }
        _programs = _programs.map((p) => p.copyWith(isActive: false, updatedAt: DateTime.now())).toList();
      }
      await SupabaseService.insert('programs', program.toJson());
      await SupabaseService.insertMultiple(
        'session_types',
        sessions.map((s) => s.toJson()).toList(),
      );
      
      _programs.add(program);
      _sessionTypes.addAll(sessions);
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to add program: $e');
      rethrow;
    }
  }

  Future<void> updateProgram(Program program) async {
    try {
      await SupabaseService.update(
        'programs',
        program.toJson(),
        filters: {'id': program.id},
      );
      
      final index = _programs.indexWhere((p) => p.id == program.id);
      if (index != -1) {
        _programs[index] = program;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Failed to update program: $e');
      rethrow;
    }
  }

  Future<void> setActiveProgram(String programId) async {
    try {
      for (final program in _programs) {
        final updated = program.copyWith(
          isActive: program.id == programId,
          updatedAt: DateTime.now(),
        );
        await SupabaseService.update(
          'programs',
          updated.toJson(),
          filters: {'id': program.id},
        );
      }
      
      _programs = _programs.map((p) => 
        p.copyWith(isActive: p.id == programId, updatedAt: DateTime.now())
      ).toList();
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to set active program: $e');
      rethrow;
    }
  }

  /// Returns the session templates for a program in **cycle order**.
  ///
  /// Order is determined by the program's `session_type_ids` array when possible.
  /// If the program is not cached yet, falls back to `createdAt`.
  List<SessionType> getSessionsForProgram(String programId) {
    final sessions = _sessionTypes.where((s) => s.programId == programId).toList();
    final program = _programs.where((p) => p.id == programId).firstOrNull;
    if (program == null) {
      sessions.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return sessions;
    }

    final orderIndex = <String, int>{
      for (int i = 0; i < program.sessionTypeIds.length; i++) program.sessionTypeIds[i]: i,
    };

    sessions.sort((a, b) {
      final ai = orderIndex[a.id];
      final bi = orderIndex[b.id];
      if (ai == null && bi == null) return a.createdAt.compareTo(b.createdAt);
      if (ai == null) return 1;
      if (bi == null) return -1;
      return ai.compareTo(bi);
    });
    return sessions;
  }

  SessionType? getSessionTypeById(String id) => 
    _sessionTypes.where((s) => s.id == id).firstOrNull;

  Future<void> updateSessionType(SessionType session) async {
    try {
      await SupabaseService.update(
        'session_types',
        session.toJson(),
        filters: {'id': session.id},
      );
      
      final index = _sessionTypes.indexWhere((s) => s.id == session.id);
      if (index != -1) {
        _sessionTypes[index] = session;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Failed to update session type: $e');
      rethrow;
    }
  }

  Future<void> addSessionTypeToProgram({
    required Program program,
    required SessionType session,
  }) async {
    try {
      await SupabaseService.insert('session_types', session.toJson());

      final updatedProgram = program.copyWith(
        sessionTypeIds: [...program.sessionTypeIds, session.id],
        updatedAt: DateTime.now(),
      );

      await SupabaseService.update(
        'programs',
        updatedProgram.toJson(),
        filters: {'id': program.id},
      );

      final programIndex = _programs.indexWhere((p) => p.id == program.id);
      if (programIndex != -1) _programs[programIndex] = updatedProgram;

      _sessionTypes.add(session);
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to add session type: $e');
      rethrow;
    }
  }

  /// Inserts multiple session templates for a program and updates the program's
  /// `session_type_ids`.
  Future<void> addSessionTypesToProgram({
    required Program program,
    required List<SessionType> sessions,
  }) async {
    if (sessions.isEmpty) return;

    try {
      final toInsert = <SessionType>[];
      for (final s in sessions) {
        if (s.programId != program.id) {
          throw StateError('Session programId mismatch for label ${s.label}');
        }
        toInsert.add(s);
      }

      if (toInsert.isEmpty) {
        throw StateError('All provided sessions already exist for this program.');
      }

      await SupabaseService.insertMultiple(
        'session_types',
        toInsert.map((s) => s.toJson()).toList(),
      );

      final existingIds = program.sessionTypeIds.toSet();
      final appendedIds = <String>[
        ...program.sessionTypeIds,
        ...toInsert.map((s) => s.id).where((id) => !existingIds.contains(id)),
      ];

      final updatedProgram = program.copyWith(sessionTypeIds: appendedIds, updatedAt: DateTime.now());

      await SupabaseService.update(
        'programs',
        updatedProgram.toJson(),
        filters: {'id': program.id},
      );

      final programIndex = _programs.indexWhere((p) => p.id == program.id);
      if (programIndex != -1) _programs[programIndex] = updatedProgram;

      _sessionTypes.addAll(toInsert);
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to add session types to program: $e');
      rethrow;
    }
  }

  Future<void> deleteSessionTypeFromProgram({required Program program, required String sessionTypeId}) async {
    try {
      // Remove session template.
      await SupabaseService.delete('session_types', filters: {'id': sessionTypeId});

      // Update ordering in program.
      final updatedProgram = program.copyWith(
        sessionTypeIds: program.sessionTypeIds.where((id) => id != sessionTypeId).toList(),
        updatedAt: DateTime.now(),
      );

      await SupabaseService.update('programs', updatedProgram.toJson(), filters: {'id': program.id});

      final programIndex = _programs.indexWhere((p) => p.id == program.id);
      if (programIndex != -1) _programs[programIndex] = updatedProgram;

      _sessionTypes.removeWhere((s) => s.id == sessionTypeId);
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to delete session type: $e');
      rethrow;
    }
  }

  /// Deletes a program and its session templates.
  ///
  /// If the deleted program was active, another program (if available) will be
  /// set active.
  Future<void> deleteProgram(String programId) async {
    final program = _programs.where((p) => p.id == programId).firstOrNull;
    if (program == null) return;

    try {
      // Delete child session templates first to avoid orphan rows.
      await SupabaseService.delete('session_types', filters: {'program_id': programId});
      await SupabaseService.delete('programs', filters: {'id': programId});

      final wasActive = program.isActive;
      _sessionTypes.removeWhere((s) => s.programId == programId);
      _programs.removeWhere((p) => p.id == programId);

      if (wasActive && _programs.isNotEmpty) {
        // Ensure there is still an active program after deletion.
        await setActiveProgram(_programs.first.id);
        return;
      }

      notifyListeners();
    } catch (e) {
      debugPrint('Failed to delete program: $e');
      rethrow;
    }
  }
}
