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
            : 'No se pudo completar la operación. Comprueba la conexión y reintenta.';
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
              'Lectura terminada. La app usará Health si encuentra al menos 7 días recientes con suficiente cobertura. Apple no informa de qué permisos de lectura has denegado.';
        }
      });

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (!_eligible) {
      setState(() =>
          _error = 'Confirma si el cálculo automático es adecuado para ti.');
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
              'Objetivo calculado: ${result.nutrients.calories.round()} kcal/día')));
      Navigator.pop(context, true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<UserService>().currentUser;
    final calculation = _settings?['calculation'] as Map?;
    final source = calculation?['source'];
    return Scaffold(
      appBar: AppBar(title: const Text('Objetivo de calorías')),
      body: Form(
          key: _form,
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_busy) const LinearProgressIndicator(),
                    Text('La app calcula tus calorías',
                        style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 12),
                    const Text(
                        'Indica el peso que quieres alcanzar. Usaremos tu peso reciente y el gasto de Apple Health; si no hay suficientes datos, estimaremos el gasto con tu perfil y actividad.'),
                    if (calculation?['calories'] != null)
                      Card(
                          child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                        '${(calculation!['calories'] as num).round()} kcal/día',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleLarge),
                                    Text(source == 'apple_health'
                                        ? 'Apple Health · ${calculation['health_days']} días'
                                        : source == 'intake_trend'
                                            ? 'Tendencia de peso e ingesta registrada'
                                            : 'Estimación con tu perfil y actividad'),
                                    Text(
                                        'Gasto estimado: ${(calculation['expenditure'] as num).round()} kcal/día'),
                                    Text(
                                        'Calculado el ${_settings?['calculated_on']}'),
                                  ]))),
                    const SizedBox(height: 16),
                    TextFormField(
                        controller: _target,
                        enabled: !_busy,
                        decoration: const InputDecoration(
                            labelText: 'Peso objetivo (kg)',
                            helperText:
                                'Para mantener, indica tu peso actual y ritmo 0.'),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        validator: (v) {
                          final n = nutritionNumber(v ?? '');
                          return n == null || n < 30 || n > 350
                              ? 'Introduce un peso entre 30 y 350 kg'
                              : null;
                        }),
                    const SizedBox(height: 16),
                    TextFormField(
                        controller: _rate,
                        enabled: !_busy,
                        decoration: const InputDecoration(
                            labelText: 'Ritmo deseado (kg/semana)',
                            helperMaxLines: 3,
                            helperText:
                                '0 para mantener. La app limita el cambio según tu peso.'),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        validator: (v) {
                          final n = nutritionNumber(v ?? '');
                          return n == null || n < 0 || n > 1
                              ? 'Introduce un ritmo entre 0 y 1'
                              : null;
                        }),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<double>(
                        key: ValueKey(_activity),
                        initialValue: _activity,
                        isExpanded: true,
                        decoration: const InputDecoration(
                            labelText: 'Actividad si faltan datos de Health'),
                        items: const [
                          DropdownMenuItem(
                              value: 1.2,
                              child: Text('Baja · principalmente sentado',
                                  overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(
                              value: 1.4,
                              child: Text('Ligera · algo de movimiento',
                                  overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(
                              value: 1.6,
                              child: Text('Moderada · actividad frecuente',
                                  overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(
                              value: 1.8,
                              child: Text('Alta · mucha actividad diaria',
                                  overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: _busy
                            ? null
                            : (v) => setState(() => _activity = v!)),
                    const SizedBox(height: 12),
                    Text(
                        'Perfil: ${user?.heightCm?.round() ?? "sin altura"} cm · ${user?.birthDate == null ? "sin fecha de nacimiento" : "fecha de nacimiento guardada"}'),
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
                        label: const Text('Completar perfil o registrar peso')),
                    if (context
                        .read<BodyMetricsService>()
                        .isAppleHealthSupported)
                      OutlinedButton.icon(
                          onPressed: _busy ? null : _sync,
                          icon: const Icon(Icons.favorite_outline),
                          label: const Text(
                              'Conectar y sincronizar Apple Health')),
                    if (_healthMessage != null) Text(_healthMessage!),
                    CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _eligible,
                        onChanged: _busy
                            ? null
                            : (v) => setState(() => _eligible = v!),
                        title: const Text('Usar el cálculo automático'),
                        subtitle: const Text(
                            'Soy adulto/a, no estoy en embarazo o lactancia y no necesito un plan nutricional clínico.')),
                    const Text(
                        'Es una estimación inicial. La app la revisará cada semana al abrir Alimentación, con cambios de hasta 150 kcal. Con 21 días de ingesta completa y suficientes pesajes podrá usar tu evolución. No suma las calorías de pasos o entrenamientos dos veces.'),
                    const SizedBox(height: 16),
                    if (_error != null)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(_error!,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error))),
                    FilledButton(
                        onPressed: _busy ? null : _save,
                        child: const Text('Calcular y usar mi objetivo')),
                  ]))),
    );
  }
}
