import 'package:flutter/material.dart';
import 'package:lift_cycle/screens/diet_screen.dart';
import 'package:lift_cycle/screens/nutrition_target_screen.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:provider/provider.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/models/nutrition_review.dart';
import 'package:lift_cycle/services/nutrition_service.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/supabase/supabase_config.dart';

class NutritionProgressScreen extends StatefulWidget {
  const NutritionProgressScreen({super.key});
  @override
  State<NutritionProgressScreen> createState() =>
      _NutritionProgressScreenState();
}

class _NutritionProgressScreenState extends State<NutritionProgressScreen> {
  final _target = TextEditingController();
  final _rate = TextEditingController(text: '0.25');
  final _form = GlobalKey<FormState>();
  bool _loading = true, _saving = false, _eligible = false, _automatic = false;
  String? _error;
  NutritionGoal? _goal;
  NutritionReview? _review;
  String? _lastReview;
  Map<String, double> _calories = {}, _weights = {};
  Set<String> _complete = {};
  DateTime _today = DateTime.now();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _target.dispose();
    _rate.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _rows(
      String table, String user, String start) async {
    final result = <Map<String, dynamic>>[];
    for (var offset = 0;; offset += 500) {
      final page = await SupabaseConfig.client
          .from(table)
          .select()
          .eq('user_id', user)
          .gte('date', start)
          .order('date')
          .order(table == 'nutrition_days' ? 'user_id' : 'id')
          .range(offset, offset + 499);
      result.addAll(page);
      if (page.length < 500) return result;
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _review = null;
    });
    try {
      final user = context.read<UserService>().currentUser!;
      _today = DateTime.now();
      final start =
          nutritionDate(DateTime(_today.year, _today.month, _today.day - 28));
      final client = SupabaseConfig.client;
      final results = await Future.wait([
        _rows('nutrition_entries', user.id, start),
        _rows('nutrition_days', user.id, start),
        _rows('body_metrics', user.id, start),
        client
            .from('nutrition_goals')
            .select()
            .eq('user_id', user.id)
            .lte('date', nutritionDate(_today))
            .order('date', ascending: false)
            .limit(1),
        client.from('nutrition_coaching').select().eq('user_id', user.id),
        client
            .from('nutrition_reviews')
            .select()
            .eq('user_id', user.id)
            .order('date', ascending: false)
            .limit(1),
      ]);
      if (!mounted) return;
      _calories = {};
      _weights = {};
      _complete = {};
      for (final row in results[0]) {
        final date = row['date'] as String;
        if (date.compareTo(nutritionDate(_today)) >= 0) continue;
        _calories[date] =
            (_calories[date] ?? 0) + (row['calories'] as num).toDouble();
      }
      _complete = results[1]
          .where((r) => r['is_complete'] == true)
          .map((r) => r['date'] as String)
          .toSet();
      // Latest actual measurement per local day, without forward-filling weights.
      final metrics = results[2]
        ..sort((a, b) =>
            (a['updated_at'] as String).compareTo(b['updated_at'] as String));
      for (final row in metrics) {
        if (row['weight'] == null) continue;
        final date =
            nutritionDate(DateTime.parse(row['date'] as String).toLocal());
        if (date.compareTo(nutritionDate(_today)) >= 0) continue;
        _weights[date] =
            (row['weight'] as num).toDouble() * (user.useKg ? 1 : 0.45359237);
      }
      _goal =
          results[3].isEmpty ? null : NutritionGoal.fromJson(results[3].first);
      if (results[4].isNotEmpty) {
        _target.text = results[4].first['target_weight_kg'].toString();
        _rate.text = results[4].first['weekly_rate_kg'].toString();
        _eligible = results[4].first['eligible'] == true;
        _automatic = results[4].first['automatic'] == true;
      }
      _lastReview =
          results[5].isEmpty ? null : results[5].first['date'] as String;
      _calculate();
    } catch (_) {
      if (mounted) _error = 'Couldn\'t load your progress. Try again.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _calculate() {
    _review = _goal == null || !_eligible
        ? null
        : calculateNutritionReview(
            today: _today,
            calories: _calories,
            completeDays: _complete,
            weightsKg: _weights,
            currentGoal: _goal!.nutrients,
            targetWeightKg: nutritionNumber(_target.text) ?? 0,
            weeklyRateKg: nutritionNumber(_rate.text) ?? 0);
  }

  Future<void> _save({bool accept = false}) async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final user = context.read<UserService>().currentUser!.id;
    final nutrition = context.read<NutritionService>();
    try {
      final client = SupabaseConfig.client;
      await client.from('nutrition_coaching').upsert({
        'user_id': user,
        'target_weight_kg': nutritionNumber(_target.text),
        'weekly_rate_kg': nutritionNumber(_rate.text),
        'eligible': _eligible
      });
      if (accept && _review != null) {
        await client.rpc('accept_nutrition_review', params: {
          'p_date': nutritionDate(_today),
          'p_nutrients': _review!.proposed.toJson(),
          'p_expenditure': _review!.expenditure
        });
        await nutrition.loadDay(user, DateTime.parse(nutrition.selectedDate));
      }
      if (mounted) await _load();
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Couldn\'t save. You may have already accepted a review in the last 7 days.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final available = _lastReview == null ||
        _today.difference(DateTime.parse(_lastReview!)).inDays >= 7;
    final days = _weights.keys.toList()..sort();
    return Scaffold(
        appBar: AppBar(title: const Text('Nutrition progress')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Form(
                key: _form,
                child: ListView(padding: const EdgeInsets.all(20), children: [
                  if (_error != null) ...[
                    Text(_error!),
                    TextButton(
                        onPressed: _load, child: const Text('Retry'))
                  ],
                  Text('Logged weight · kg',
                      style: Theme.of(context).textTheme.titleLarge),
                  if (days.length >= 2)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: SizedBox(
                            height: 180,
                            child: LineChart(LineChartData(
                                titlesData: const FlTitlesData(show: false),
                                borderData: FlBorderData(show: false),
                                lineBarsData: [
                                  LineChartBarData(
                                      spots: days
                                          .map((d) => FlSpot(
                                              DateTime.parse(d)
                                                  .difference(DateTime.parse(
                                                      days.first))
                                                  .inDays
                                                  .toDouble(),
                                              _weights[d]!))
                                          .toList(),
                                      color:
                                          Theme.of(context).colorScheme.primary,
                                      isCurved: false,
                                      dotData: const FlDotData(show: true))
                                ]))))
                  else
                    const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                            'Log your weight in Progress or import it from Apple Health.')),
                  const Text(
                      'Last 28 days. Days without logs aren\'t counted as zero intake.'),
                  const SizedBox(height: 20),
                  if (_automatic) ...[
                    Text(
                        'Automatic target: ${_goal?.nutrients.calories.round() ?? "—"} kcal/day'),
                    const Text(
                        'The app reviews your target when you open Food, at most once a week. Your logged weight and intake help refine the estimate.'),
                    OutlinedButton.icon(
                        onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                                builder: (_) =>
                                    DietScreen(week: DateTime.now()))),
                        icon: const Icon(Icons.restaurant_menu),
                        label: const Text('Adapt my diet')),
                    FilledButton(
                        onPressed: () async {
                          await Navigator.push(
                              context,
                              MaterialPageRoute<bool>(
                                  builder: (_) =>
                                      const NutritionTargetScreen()));
                          if (mounted) await _load();
                        },
                        child: const Text('Change target weight')),
                  ] else ...[
                    TextFormField(
                        controller: _target,
                        enabled: !_saving,
                        decoration: const InputDecoration(
                            labelText: 'Target weight (kg)'),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        onChanged: (_) => setState(_calculate),
                        validator: (v) {
                          final n = nutritionNumber(v ?? '');
                          return n == null || n < 30 || n > 350
                              ? 'Enter a weight between 30 and 350 kg'
                              : null;
                        }),
                    const SizedBox(height: 12),
                    TextFormField(
                        controller: _rate,
                        enabled: !_saving,
                        decoration: const InputDecoration(
                            labelText:
                                'Target rate (kg/week, 0 to maintain)'),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        onChanged: (_) => setState(_calculate),
                        validator: (v) {
                          final n = nutritionNumber(v ?? '');
                          return n == null || n > 1
                              ? 'Enter a rate between 0 and 1'
                              : null;
                        }),
                    CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _eligible,
                        onChanged: _saving
                            ? null
                            : (v) => setState(() {
                                  _eligible = v!;
                                  _calculate();
                                }),
                        title: const Text('Enable experimental suggestions'),
                        subtitle: const Text(
                            'For adults who aren\'t pregnant or breastfeeding. Keep manual targets if you need a clinical plan.')),
                    OutlinedButton(
                        onPressed: _saving ? null : () => _save(),
                        child: const Text('Save preferences')),
                    const SizedBox(height: 24),
                    Text('Weekly review',
                        style: Theme.of(context).textTheme.titleLarge),
                    if (_review == null)
                      const Text(
                          'To suggest an adjustment we need targets set up, 21 consecutive days of complete intake logs and at least 10 weigh-ins spanning 19 days. Sudden changes or insufficient data pause adjustments.')
                    else ...[
                      Text(
                          'Trend: ${_review!.trendKg.toStringAsFixed(1)} kg · ${_review!.weeklyChangeKg.toStringAsFixed(2)} kg/week'),
                      Text(
                          'Average intake: ${_review!.meanCalories.round()} kcal/day'),
                      Text(
                          'Estimated expenditure: ${_review!.expenditure.round()} kcal/day'),
                      const SizedBox(height: 12),
                      Text(
                          'Suggested: ${_goal!.nutrients.calories.round()} → ${_review!.proposed.calories.round()} kcal'),
                      Text(
                          'P ${_review!.proposed.protein.round()} · C ${_review!.proposed.carbs.round()} · F ${_review!.proposed.fat.round()} g'),
                      const Text(
                          'Up to 150 kcal per review. Protein and fat stay the same; carbs are adjusted. This is an experimental estimate; fluid shifts and changes in body composition can skew it.'),
                      FilledButton(
                          onPressed: _saving || !available
                              ? null
                              : () => _save(accept: true),
                          child:
                              const Text('Accept this week\'s targets')),
                      TextButton(
                          onPressed: _saving || !available
                              ? null
                              : () => Navigator.pop(context),
                          child: const Text('Keep my targets')),
                    ],
                    if (!available)
                      Text(
                          'Last accepted review: $_lastReview. The next one will be available after 7 days.'),
                  ],
                ])));
  }
}
