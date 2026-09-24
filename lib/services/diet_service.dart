import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:lift_cycle/models/diet.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/supabase/supabase_config.dart';

class DietService extends ChangeNotifier {
  DateTime week;
  DietService(DateTime selected)
      : week = DateTime(
            selected.year, selected.month, selected.day - selected.weekday + 1);
  bool busy = false;
  bool loaded = false;
  String? error;
  Map<String, dynamic> preferences = {};
  Map<String, dynamic> coaching = {};
  List<Map<String, dynamic>> messages = [];
  List<PlannedMeal> plans = [];
  Nutrients? currentGoal;
  DietProposal? proposal;
  bool stale = false;
  int revision = 0;
  String? _user;
  String? _retryId, _retryText;
  int? _retryRevision;
  bool _disposed = false;
  StreamSubscription<AuthState>? _auth;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  String get _owner {
    final user = SupabaseConfig.auth.currentUser?.id;
    if (user == null || user != _user) {
      throw StateError('La sesión ha cambiado. Vuelve a entrar.');
    }
    return user;
  }

  void _setData(Map<String, dynamic> data) {
    final thread = Map<String, dynamic>.from(data['thread']);
    final snapshot = Map<String, dynamic>.from(data['snapshot']);
    revision = thread['revision'] as int;
    preferences = Map<String, dynamic>.from(snapshot['preferences']);
    coaching = Map<String, dynamic>.from(snapshot['coaching'] ?? {});
    messages = (thread['messages'] as List)
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    plans = (snapshot['plans'] as List)
        .map((p) => PlannedMeal.fromJson(Map<String, dynamic>.from(p)))
        .toList();
    final date =
        nutritionDate(week.isAfter(DateTime.now()) ? week : DateTime.now());
    final goals = (snapshot['goals'] as List)
        .map((g) => Map<String, dynamic>.from(g))
        .where((g) => (g['date'] as String).compareTo(date) <= 0)
        .toList()
      ..sort((a, b) => (b['date'] as String).compareTo(a['date'] as String));
    currentGoal = goals.isEmpty ? null : Nutrients.fromJson(goals.first);
    proposal = thread['proposal'] == null
        ? null
        : DietProposal(Map<String, dynamic>.from(thread['proposal']),
            thread['proposal_id'] as String);
    stale =
        proposal != null && thread['base_fingerprint'] != data['fingerprint'];
    loaded = true;
  }

  Future<void> _run(Future<void> Function(String) action) async {
    if (busy || _disposed) return;
    busy = true;
    error = null;
    _changed();
    try {
      await action(_owner);
    } catch (e) {
      if (!_disposed) {
        if (e is StateError) {
          error = e.message.toString();
        } else if (e is FunctionException &&
            e.details is Map &&
            e.details['error'] is String) {
          error = e.details['error'] as String;
        } else if (e is PostgrestException) {
          error =
              'No se pudo guardar: el menú puede haber cambiado. Recarga y pide una nueva propuesta.';
        } else {
          error =
              'No se pudo completar la petición. Reintenta o recarga la conversación.';
        }
      }
    } finally {
      busy = false;
      _changed();
    }
  }

  bool _same(String user) =>
      !_disposed &&
      _user == user &&
      SupabaseConfig.auth.currentUser?.id == user;
  Future<void> _reload(String user) async {
    final data = await SupabaseConfig.client
        .rpc('diet_context', params: {'p_week': nutritionDate(week)});
    if (_same(user)) _setData(Map<String, dynamic>.from(data));
  }

  Future<void> load() async {
    _user ??= SupabaseConfig.auth.currentUser?.id;
    _auth ??= SupabaseConfig.auth.onAuthStateChange.listen((state) {
      if (state.session?.user.id != _user) {
        _user = null;
        preferences = {};
        coaching = {};
        messages = [];
        plans = [];
        proposal = null;
        currentGoal = null;
        loaded = false;
        error = 'La sesión ha cambiado. Vuelve a entrar.';
        _changed();
      }
    });
    await _run(_reload);
  }

  Future<void> savePreferences(Map<String, dynamic> values) async {
    await _run((user) async {
      await SupabaseConfig.client
          .from('nutrition_diet_profiles')
          .upsert({'user_id': user, 'preferences': values});
      if (_same(user)) await _reload(user);
    });
  }

  Future<void> send(String text) => _send(text, false);

  Future<void> adaptToProgress() => _send(
      'Adapta el menú de los próximos días a mi objetivo actual calculado por la app y a mi progresión. Conserva mis preferencias y recetas cuando sea posible; ajusta cantidades y explica el motivo.',
      true);

  Future<void> _send(String text, bool adaptation) async {
    text = text.trim();
    if (text.isEmpty || text.length > 3000) return;
    // Keep the request ID after network failure so a retry cannot duplicate a reply.
    if (_retryText != text || _retryRevision != revision) {
      _retryId = const Uuid().v4();
      _retryText = text;
      _retryRevision = revision;
    }
    await _run((user) async {
      final response = await SupabaseConfig.client.functions
          .invoke('nutrition-assistant', body: {
        'mode': 'diet_chat',
        'adapt_to_progress': adaptation,
        'week': nutritionDate(week),
        'today': nutritionDate(DateTime.now()),
        'message': text,
        'revision': revision,
        'request_id': _retryId
      }).timeout(const Duration(seconds: 145));
      final data = Map<String, dynamic>.from(response.data as Map);
      if (data['error'] != null) throw StateError(data['error'].toString());
      if (_same(user)) {
        _setData(data);
        _retryId = null;
        _retryText = null;
        _retryRevision = null;
      }
    });
  }

  Future<void> apply() async {
    final draft = proposal;
    if (draft == null || stale) return;
    await _run((user) async {
      await SupabaseConfig.client.rpc('apply_diet_proposal', params: {
        'p_week': nutritionDate(week),
        'p_proposal': draft.id,
        'p_today': nutritionDate(DateTime.now())
      });
      if (_same(user)) await _reload(user);
    });
  }

  Future<void> discard() async {
    final draft = proposal;
    if (draft == null) return;
    await _run((user) async {
      await SupabaseConfig.client.rpc('discard_diet_proposal',
          params: {'p_week': nutritionDate(week), 'p_proposal': draft.id});
      if (_same(user)) await _reload(user);
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _auth?.cancel();
    super.dispose();
  }
}
