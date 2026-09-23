import 'package:flutter/foundation.dart';
import 'package:lift_cycle/models/user.dart';
import 'package:lift_cycle/supabase/supabase_config.dart';

class UserService extends ChangeNotifier {
  User? _currentUser;
  bool _isLoading = false;

  User? get currentUser => _currentUser;
  bool get isLoading => _isLoading;

  void clear() {
    _currentUser = null;
    _isLoading = false;
    notifyListeners();
  }

  Future<void> loadUser(String userId) async {
    _isLoading = true;
    notifyListeners();

    try {
      final data = await SupabaseService.selectSingle(
        'users',
        filters: {'id': userId},
      );

      if (data != null) {
        _currentUser = User.fromJson(data);
      }
    } catch (e) {
      debugPrint('Failed to load user: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> createUser(User user) async {
    try {
      await SupabaseService.insert('users', user.toJson());
      _currentUser = user;
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to create user: $e');
      rethrow;
    }
  }

  Future<void> updateUser(User user) async {
    try {
      await SupabaseService.update(
        'users',
        user.toJson()..remove('use_kg'),
        filters: {'id': user.id},
      );
      _currentUser = user;
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to update user: $e');
      rethrow;
    }
  }

  Future<void> toggleUnits() async {
    if (_currentUser == null) return;
    
    final data = await SupabaseConfig.client.rpc('change_weight_units', params: {
      'p_use_kg': !_currentUser!.useKg,
    });
    _currentUser = User.fromJson(Map<String, dynamic>.from(data as Map));
    notifyListeners();
  }
}
