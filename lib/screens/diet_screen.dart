import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/services/body_metrics_service.dart';
import 'package:lift_cycle/services/nutrition_target_service.dart';
import 'package:lift_cycle/screens/nutrition_target_screen.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/services/diet_service.dart';

String _number(double value) =>
    value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1);
String _macros(Nutrients n) =>
    '${n.calories.round()} kcal · P ${n.protein.round()} · C ${n.carbs.round()} · G ${n.fat.round()} g';

class DietScreen extends StatefulWidget {
  final DateTime week;
  final DietService? service;
  const DietScreen({super.key, required this.week, this.service});
  @override
  State<DietScreen> createState() => _DietScreenState();
}

class _DietScreenState extends State<DietScreen> {
  late final _service = widget.service ?? DietService(widget.week);
  final _message = TextEditingController();
  final _scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    _service.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (widget.service == null) {
        final user = context.read<UserService>().currentUser;
        if (user != null) {
          try {
            await NutritionTargetService.refresh(
                user, context.read<BodyMetricsService>());
          } catch (_) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text(
                      'No se pudo revisar el objetivo. Se conserva el anterior.')));
            }
          }
        }
      }
      if (!mounted) return;
      await _service.load();
      if (mounted &&
          _service.loaded &&
          _service.error == null &&
          _service.preferences.isEmpty) {
        await _preferences();
      }
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _service.removeListener(_changed);
    _service.dispose();
    _message.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send([String? suggestion]) async {
    final text = suggestion ?? _message.text;
    if (text.trim().isEmpty) return;
    if (_service.currentGoal == null) {
      await _target();
      if (!mounted || _service.currentGoal == null) return;
    }
    await _service.send(text);
    if (!mounted) return;
    if (_service.error == null) _message.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _preferences() async {
    const fields = {
      'objective': 'Objetivo (mantener, ganar músculo, perder grasa…)',
      'allergies': 'Alergias e intolerancias (o «ninguna»)',
      'preferences': 'Alimentos preferidos y alimentos que evitas',
      'schedule': 'Comidas al día y horarios',
      'budget': 'Presupuesto y lugar habitual de compra',
      'cooking': 'Tiempo para cocinar y equipamiento',
      'needs': 'Otras necesidades que quieres tener en cuenta',
    };
    final controllers = {
      for (final key in fields.keys)
        key: TextEditingController(
            text: (_service.preferences[key] ?? '').toString())
    };
    final form = GlobalKey<FormState>();
    final values = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Mis necesidades'),
                content: SizedBox(
                    width: 480,
                    child: SingleChildScrollView(
                        child: Form(
                            key: form,
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(
                                      'Se guardarán para tus siguientes dietas y se enviarán al asistente cuando uses el chat.'),
                                  const SizedBox(height: 12),
                                  for (final field in fields.entries)
                                    Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 12),
                                        child: TextFormField(
                                            controller: controllers[field.key],
                                            maxLength: 800,
                                            minLines: 1,
                                            maxLines: 3,
                                            keyboardType:
                                                TextInputType.multiline,
                                            decoration: InputDecoration(
                                                labelText: field.value,
                                                alignLabelWithHint: true),
                                            validator: (v) {
                                              if (['objective', 'allergies']
                                                      .contains(field.key) &&
                                                  (v ?? '').trim().isEmpty) {
                                                return 'Completa este dato';
                                              }
                                              return null;
                                            })),
                                ])))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () {
                        if (form.currentState!.validate()) {
                          Navigator.pop(context, {
                            for (final e in controllers.entries)
                              e.key: e.value.text.trim()
                          });
                        }
                      },
                      child: const Text('Guardar necesidades'))
                ]));
    for (final controller in controllers.values) {
      controller.dispose();
    }
    if (values != null && mounted) {
      await _service.savePreferences(values);
      if (mounted && _service.error == null && _service.currentGoal == null) {
        await _target();
      }
    }
  }

  Future<void> _target() async {
    await Navigator.push(context,
        MaterialPageRoute<bool>(builder: (_) => const NutritionTargetScreen()));
    if (mounted) await _service.load();
  }

  Future<void> _apply() async {
    await _service.apply();
    if (mounted && _service.error == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Menú, recetas y lista de compra actualizados.')));
    }
  }

  Widget _proposal() {
    final draft = _service.proposal!;
    final preview = draft.preview(_service.plans);
    final dates = preview.map((p) => p.date).toSet().toList()..sort();
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Propuesta de dieta',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text(
                  'Revisa cantidades, ingredientes y restricciones. Los nutrientes son estimaciones. Aplicar sustituye solo las comidas indicadas; tu diario se conserva.'),
              if (_service.stale)
                const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                        'El menú, tus objetivos o tus necesidades han cambiado. Pide una nueva propuesta antes de aplicar.')),
              for (final change in draft.changes)
                Builder(builder: (context) {
                  final next = draft.replacement(change);
                  final previous = _service.plans
                      .where((p) =>
                          p.date == change['date'] && p.meal == change['meal'])
                      .map((p) => p.name)
                      .join(', ');
                  final index = change['recipe'] as int;
                  return ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text('${change['date']} · ${change['meal']}'),
                      subtitle: Text(
                          '${previous.isEmpty ? 'Sin plan' : previous} → ${next?.name ?? 'Quitar del menú'}${next == null ? '' : '\n${_macros(next.total)}'}'),
                      children: [
                        if (next != null) ...[
                          for (final i in next.ingredients)
                            ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(i.name),
                                subtitle: Text(
                                    '${_number(i.quantity)} ${i.unit} · ${i.nutrients.calories.round()} kcal')),
                          Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child:
                                      Text(draft.recipes[index].instructions))),
                        ]
                      ]);
                }),
              if (draft.goal != null)
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                        'Nuevo objetivo desde ${nutritionDate(_service.week.isAfter(DateTime.now()) ? _service.week : DateTime.now())}:\n${_macros(draft.goal!)}')),
              if (dates.isNotEmpty)
                ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Totales diarios del menú resultante'),
                    children: [
                      for (final date in dates)
                        ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(date),
                            subtitle: Text(_macros(preview
                                .where((p) => p.date == date)
                                .fold(const Nutrients(),
                                    (sum, p) => sum + p.total)))),
                    ]),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(
                    onPressed: _service.busy || _service.stale ? null : _apply,
                    icon: const Icon(Icons.check),
                    label: const Text('Aplicar al menú')),
                TextButton(
                    onPressed: _service.busy ? null : _service.discard,
                    child: const Text('Descartar'))
              ]),
            ])));
  }

  @override
  Widget build(BuildContext context) {
    final disabled =
        _service.busy || !_service.loaded || _service.preferences.isEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('Crear y ajustar dieta'), actions: [
        IconButton(
            tooltip: 'Recargar conversación',
            onPressed: _service.busy ? null : _service.load,
            icon: const Icon(Icons.refresh)),
      ]),
      body: SafeArea(
          child: Column(children: [
        if (_service.busy) const LinearProgressIndicator(),
        Expanded(
            child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.all(16),
                children: [
              Text('Semana del ${nutritionDate(_service.week)}',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Card(
                  child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                _service.preferences.isEmpty
                                    ? 'Una dieta que encaje contigo'
                                    : (_service.preferences['objective'] ??
                                            'Mis necesidades')
                                        .toString(),
                                style: Theme.of(context).textTheme.titleMedium),
                            if (_service.preferences['allergies'] != null)
                              Text(
                                  'Alergias / intolerancias: ${_service.preferences['allergies']}'),
                            if (_service.currentGoal != null)
                              Text(
                                  'Objetivo actual: ${_macros(_service.currentGoal!)}'),
                            if (_service.coaching['automatic'] == true) ...[
                              const SizedBox(height: 12),
                              Text('Adaptación según tu evolución',
                                  style:
                                      Theme.of(context).textTheme.titleMedium),
                              Text(_service.coaching['calculation']
                                          ?['source'] ==
                                      'intake_trend'
                                  ? 'Objetivo basado en tu tendencia de peso e ingesta registrada.'
                                  : 'Estimación inicial con Apple Health o tu perfil. Para aprender de tu evolución: 21 días completos de ingesta y 10 pesajes repartidos en al menos 19 días.'),
                              if (_service.coaching['calculation']
                                  ?['observed_weekly_rate_kg'] is num)
                                Text(
                                    'Ritmo observado: ${(_service.coaching['calculation']['observed_weekly_rate_kg'] as num).toStringAsFixed(2)} kg/semana'),
                              if (_service.coaching['calculated_on'] != null)
                                Text(
                                    'Última revisión: ${_service.coaching['calculated_on']}'),
                              const Text(
                                  'Revisión del objetivo como máximo semanal. El ajuste del menú propone cantidades para días posteriores a hoy, conserva tus restricciones y actualiza la compra al aplicarlo.'),
                              OutlinedButton.icon(
                                  onPressed: disabled ||
                                          _service.currentGoal == null ||
                                          _service.proposal?.hasChanges == true
                                      ? null
                                      : _service.adaptToProgress,
                                  icon: const Icon(Icons.auto_graph),
                                  label:
                                      const Text('Adaptar menú a mi progreso')),
                              if (_service.proposal?.hasChanges == true)
                                const Text(
                                    'Aplica o descarta la propuesta pendiente antes de pedir otro ajuste.'),
                            ],
                            TextButton.icon(
                                onPressed: _service.busy ? null : _target,
                                icon: const Icon(Icons.calculate_outlined),
                                label: const Text(
                                    'Objetivo de calorías calculado por la app')),
                            const SizedBox(height: 8),
                            const Text(
                                'Describe qué necesitas o pide cambios sobre tu menú. El asistente recuerda esta conversación y tus preferencias guardadas.'),
                            TextButton.icon(
                                onPressed: _service.busy || !_service.loaded
                                    ? null
                                    : _preferences,
                                icon: const Icon(Icons.tune),
                                label: Text(_service.preferences.isEmpty
                                    ? 'Definir mis necesidades'
                                    : 'Editar mis necesidades')),
                          ]))),
              if (_service.messages.isEmpty)
                Wrap(spacing: 8, runSpacing: 8, children: [
                  ActionChip(
                      label: const Text('Crear mi dieta semanal'),
                      onPressed: disabled
                          ? null
                          : () => _send(
                              'Crea mi dieta de esta semana usando mis necesidades y objetivos. Si falta algo esencial, pregúntamelo.')),
                  ActionChip(
                      label: const Text('Ajustar el menú actual'),
                      onPressed: disabled
                          ? null
                          : () => _send(
                              'Revisa mi menú actual y dime qué ajustes propones para mis necesidades y objetivos.')),
                ]),
              for (final message in _service.messages)
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Align(
                        alignment: message['role'] == 'user'
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                            constraints: const BoxConstraints(maxWidth: 620),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                                color: message['role'] == 'user'
                                    ? Theme.of(context)
                                        .colorScheme
                                        .primaryContainer
                                    : Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(16)),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                      message['role'] == 'user'
                                          ? 'Tú'
                                          : 'Asistente',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelMedium),
                                  const SizedBox(height: 5),
                                  SelectableText(message['text'] as String)
                                ])))),
              if (_service.proposal?.hasChanges == true) _proposal(),
              if (_service.busy)
                const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text(
                        'Preparando la respuesta… Puede tardar hasta dos minutos.')),
            ])),
        if (_service.error != null)
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(_service.error!,
                  style:
                      TextStyle(color: Theme.of(context).colorScheme.error))),
        Padding(
            padding: const EdgeInsets.all(12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                  child: TextField(
                      controller: _message,
                      enabled: !disabled,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 3000,
                      decoration: const InputDecoration(
                          hintText:
                              'Cambia las cenas por opciones de 15 minutos…',
                          labelText: 'Tu petición',
                          counterText: ''))),
              const SizedBox(width: 8),
              IconButton.filled(
                  tooltip: 'Enviar petición',
                  onPressed: disabled ? null : () => _send(),
                  icon: const Icon(Icons.send))
            ])),
      ])),
    );
  }
}
