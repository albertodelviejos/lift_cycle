import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/services/body_metrics_service.dart';
import 'package:lift_cycle/services/nutrition_target_service.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/screens/settings_screen.dart';

class NutritionTargetScreen extends StatefulWidget {
  const NutritionTargetScreen({super.key});
  @override
  State<NutritionTargetScreen> createState() => _NutritionTargetScreenState();
}

class _NutritionTargetScreenState extends State<NutritionTargetScreen> {
  final _target = TextEditingController();
  final _rate = TextEditingController(text: '0.25');
  final _form = GlobalKey<FormState>();
  double _activity = 1.4;
  bool _busy = true, _eligible = false;
  String? _error, _healthMessage;
  Map<String, dynamic>? _settings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _target.dispose();
    _rate.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    await _run(() async {
      final user = context.read<UserService>().currentUser!;
      final config = await NutritionTargetService.settings(user.id);
      if (!mounted) return;
      _settings = config;
      if (config != null) {
        _target.text = config['target_weight_kg'].toString();
        _rate.text = config['weekly_rate_kg'].toString();
        _activity = (config['activity_factor'] as num).toDouble();
        _eligible = config['eligible'] == true;
      }
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        _error = e is StateError
            ? e.message.toString()
            : 'Couldn\'t complete the operation. Check your connection and try again.';
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sync() => _run(() async {
        final user = context.read<UserService>().currentUser!;
        final metrics = context.read<BodyMetricsService>();
        await NutritionTargetService.sync(user, metrics);
        if (mounted) {
          _healthMessage =
              'Sync finished. The app will use Health data if it finds at least 7 recent days with enough coverage. Apple doesn\'t report which read permissions you denied.';
        }
      });

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (!_eligible) {
      setState(() =>
          _error = 'Confirm whether the automatic calculation is right for you.');
      return;
    }
    await _run(() async {
      final user = context.read<UserService>().currentUser!;
      final targetKg = nutritionNumber(_target.text)!;
      final rate = nutritionNumber(_rate.text)!;
      final result = await NutritionTargetService.calculate(
          user, context.read<BodyMetricsService>(),
          targetKg: targetKg, rate: rate, activity: _activity);
      await NutritionTargetService.save(user, result,
          targetKg: targetKg, rate: rate, activity: _activity);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Target calculated: ${result.nutrients.calories.round()} kcal/day')));
      Navigator.pop(context, true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<UserService>().currentUser;
    final calculation = _settings?['calculation'] as Map?;
    final source = calculation?['source'];
    return Scaffold(
      appBar: AppBar(title: const Text('Calorie target')),
      body: Form(
          key: _form,
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_busy) const LinearProgressIndicator(),
                    Text('The app calculates your calories',
                        style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 12),
                    const Text(
                        'Enter the weight you want to reach. We\'ll use your recent weight and your Apple Health energy expenditure; if there isn\'t enough data, we\'ll estimate expenditure from your profile and activity.'),
                    if (calculation?['calories'] != null)
                      Card(
                          child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                        '${(calculation!['calories'] as num).round()} kcal/day',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleLarge),
                                    Text(source == 'apple_health'
                                        ? 'Apple Health · ${calculation['health_days']} ${calculation['health_days'] == 1 ? 'day' : 'days'}'
                                        : source == 'intake_trend'
                                            ? 'Weight trend and logged intake'
                                            : 'Estimate from your profile and activity'),
                                    Text(
                                        'Estimated expenditure: ${(calculation['expenditure'] as num).round()} kcal/day'),
                                    Text(
                                        'Calculated on ${_settings?['calculated_on']}'),
                                  ]))),
                    const SizedBox(height: 16),
                    TextFormField(
                        controller: _target,
                        enabled: !_busy,
                        decoration: const InputDecoration(
                            labelText: 'Target weight (kg)',
                            helperText:
                                'To maintain, enter your current weight and a rate of 0.'),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        validator: (v) {
                          final n = nutritionNumber(v ?? '');
                          return n == null || n < 30 || n > 350
                              ? 'Enter a weight between 30 and 350 kg'
                              : null;
                        }),
                    const SizedBox(height: 16),
                    TextFormField(
                        controller: _rate,
                        enabled: !_busy,
                        decoration: const InputDecoration(
                            labelText: 'Target rate (kg/week)',
                            helperMaxLines: 3,
                            helperText:
                                '0 to maintain. The app caps the rate based on your weight.'),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        validator: (v) {
                          final n = nutritionNumber(v ?? '');
                          return n == null || n < 0 || n > 1
                              ? 'Enter a rate between 0 and 1'
                              : null;
                        }),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<double>(
                        key: ValueKey(_activity),
                        initialValue: _activity,
                        isExpanded: true,
                        decoration: const InputDecoration(
                            labelText: 'Activity level (if Health data is missing)'),
                        items: const [
                          DropdownMenuItem(
                              value: 1.2,
                              child: Text('Low · mostly sitting',
                                  overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(
                              value: 1.4,
                              child: Text('Light · some movement',
                                  overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(
                              value: 1.6,
                              child: Text('Moderate · frequently active',
                                  overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(
                              value: 1.8,
                              child: Text('High · very active every day',
                                  overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: _busy
                            ? null
                            : (v) => setState(() => _activity = v!)),
                    const SizedBox(height: 12),
                    Text(
                        'Profile: ${user?.heightCm?.round() ?? "no height"} cm · ${user?.birthDate == null ? "no date of birth" : "date of birth saved"}'),
                    TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () async {
                                await Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                        builder: (_) =>
                                            const SettingsScreen()));
                                if (mounted) setState(() {});
                              },
                        icon: const Icon(Icons.person),
                        label: const Text('Complete profile or log weight')),
                    if (context
                        .read<BodyMetricsService>()
                        .isAppleHealthSupported)
                      OutlinedButton.icon(
                          onPressed: _busy ? null : _sync,
                          icon: const Icon(Icons.favorite_outline),
                          label: const Text(
                              'Connect and sync Apple Health')),
                    if (_healthMessage != null) Text(_healthMessage!),
                    CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _eligible,
                        onChanged: _busy
                            ? null
                            : (v) => setState(() => _eligible = v!),
                        title: const Text('Use automatic calculation'),
                        subtitle: const Text(
                            'I\'m an adult, I\'m not pregnant or breastfeeding, and I don\'t need a clinical nutrition plan.')),
                    const Text(
                        'This is a starting estimate. The app reviews it weekly when you open Food, adjusting by up to 150 kcal. With 21 days of complete intake logs and enough weigh-ins, it can use your actual trend. Calories from steps or workouts are never counted twice.'),
                    const SizedBox(height: 16),
                    if (_error != null)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(_error!,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error))),
                    FilledButton(
                        onPressed: _busy ? null : _save,
                        child: const Text('Calculate and use my target')),
                  ]))),
    );
  }
}
