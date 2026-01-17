import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/foundation.dart';

/// Generic Supabase configuration template
/// Replace YOUR_ and YOUR_ with your actual values
class SupabaseConfig {
  static const String supabaseUrl = 'https://nfksfgmglsnvdjvllrdc.supabase.co';
  static const String anonKey = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im5ma3NmZ21nbHNudmRqdmxscmRjIiwicm9sZSI6ImFub24iLCJpYXQiOjE3Njg2NjM2NTgsImV4cCI6MjA4NDIzOTY1OH0.XzlddudwZjO7AF1-jrv7a7NXgzaVwE3tX4hCRZNtedY';

  static Future<void> initialize() async {
    await Supabase.initialize(
      url: supabaseUrl,
      anonKey: anonKey,
      debug: kDebugMode,
    );
  }

  static SupabaseClient get client => Supabase.instance.client;
  static GoTrueClient get auth => client.auth;
}

/// Generic database service for CRUD operations
class SupabaseService {
  static String? _extractMissingColumn(String message) {
    // Example: "Could not find the 'early_set_rpe' column of 'exercises' in the schema cache"
    final match = RegExp(r"Could not find the '([^']+)' column").firstMatch(message);
    return match?.group(1);
  }

  static Map<String, dynamic> _sanitizePayload(Map<String, dynamic> data) {
    // PostgREST will error if you send keys for columns that do not exist.
    // We also omit nulls to reduce payload and avoid unnecessary schema issues.
    final copy = Map<String, dynamic>.from(data);
    copy.removeWhere((k, v) => v == null);
    return copy;
  }

  static Future<List<Map<String, dynamic>>> _insertWithMissingColumnRetry(
    String table,
    Map<String, dynamic> data,
  ) async {
    var payload = _sanitizePayload(data);
    var removed = <String>[];
    while (true) {
      try {
        return await SupabaseConfig.client.from(table).insert(payload).select();
      } on PostgrestException catch (e) {
        final missing = _extractMissingColumn(e.message);
        if (missing == null || !payload.containsKey(missing)) rethrow;
        removed.add(missing);
        payload.remove(missing);
        debugPrint(
          'Supabase schema missing column "$missing" on "$table". Dropping field and retrying. Removed so far: $removed',
        );
        if (payload.isEmpty) rethrow;
      }
    }
  }

  static Future<List<Map<String, dynamic>>> _updateWithMissingColumnRetry(
    String table,
    Map<String, dynamic> data, {
    required Map<String, dynamic> filters,
  }) async {
    var payload = _sanitizePayload(data);
    var removed = <String>[];
    while (true) {
      try {
        dynamic query = SupabaseConfig.client.from(table).update(payload);
        for (final entry in filters.entries) {
          query = query.eq(entry.key, entry.value);
        }
        return await query.select();
      } on PostgrestException catch (e) {
        final missing = _extractMissingColumn(e.message);
        if (missing == null || !payload.containsKey(missing)) rethrow;
        removed.add(missing);
        payload.remove(missing);
        debugPrint(
          'Supabase schema missing column "$missing" on "$table". Dropping field and retrying. Removed so far: $removed',
        );
        if (payload.isEmpty) rethrow;
      }
    }
  }

  /// Select multiple records from a table
  static Future<List<Map<String, dynamic>>> select(
    String table, {
    String? select,
    Map<String, dynamic>? filters,
    String? orderBy,
    bool ascending = true,
    int? limit,
  }) async {
    try {
      dynamic query = SupabaseConfig.client.from(table).select(select ?? '*');

      // Apply filters
      if (filters != null) {
        for (final entry in filters.entries) {
          query = query.eq(entry.key, entry.value);
        }
      }

      // Apply ordering
      if (orderBy != null) {
        query = query.order(orderBy, ascending: ascending);
      }

      // Apply limit
      if (limit != null) {
        query = query.limit(limit);
      }

      return await query;
    } catch (e) {
      throw _handleDatabaseError('select', table, e);
    }
  }

  /// Select a single record from a table
  static Future<Map<String, dynamic>?> selectSingle(
    String table, {
    String? select,
    required Map<String, dynamic> filters,
  }) async {
    try {
      dynamic query = SupabaseConfig.client.from(table).select(select ?? '*');

      for (final entry in filters.entries) {
        query = query.eq(entry.key, entry.value);
      }

      return await query.maybeSingle();
    } catch (e) {
      throw _handleDatabaseError('selectSingle', table, e);
    }
  }

  /// Insert a record into a table
  static Future<List<Map<String, dynamic>>> insert(
    String table,
    Map<String, dynamic> data,
  ) async {
    try {
      return await _insertWithMissingColumnRetry(table, data);
    } catch (e) {
      throw _handleDatabaseError('insert', table, e);
    }
  }

  /// Insert multiple records into a table
  static Future<List<Map<String, dynamic>>> insertMultiple(
    String table,
    List<Map<String, dynamic>> data,
  ) async {
    try {
      return await SupabaseConfig.client.from(table).insert(data).select();
    } catch (e) {
      throw _handleDatabaseError('insertMultiple', table, e);
    }
  }

  /// Update records in a table
  static Future<List<Map<String, dynamic>>> update(
    String table,
    Map<String, dynamic> data, {
    required Map<String, dynamic> filters,
  }) async {
    try {
      return await _updateWithMissingColumnRetry(table, data, filters: filters);
    } catch (e) {
      throw _handleDatabaseError('update', table, e);
    }
  }

  /// Delete records from a table
  static Future<void> delete(
    String table, {
    required Map<String, dynamic> filters,
  }) async {
    try {
      dynamic query = SupabaseConfig.client.from(table).delete();

      for (final entry in filters.entries) {
        query = query.eq(entry.key, entry.value);
      }

      await query;
    } catch (e) {
      throw _handleDatabaseError('delete', table, e);
    }
  }

  /// Get direct table reference for complex queries
  static SupabaseQueryBuilder from(String table) =>
      SupabaseConfig.client.from(table);

  /// Handle database errors
  static String _handleDatabaseError(
    String operation,
    String table,
    dynamic error,
  ) {
    if (error is PostgrestException) {
      return 'Failed to $operation from $table: ${error.message}';
    } else {
      return 'Failed to $operation from $table: ${error.toString()}';
    }
  }
}
