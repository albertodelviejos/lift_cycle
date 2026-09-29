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
    '${n.calories.round()} kcal · P ${n.protein.round()} · C ${n.carbs.round()} · F ${n.fat.round()} g';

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
                      'Couldn\'t review your target. Keeping the previous one.')));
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
      'objective': 'Goal (maintain, build muscle, lose fat…)',
      'allergies': 'Allergies and intolerances (or “none”)',
      'preferences': 'Foods you like and foods you avoid',
      'schedule': 'Meals per day and times',
      'budget': 'Budget and where you usually shop',
      'cooking': 'Cooking time and equipment',
      'needs': 'Anything else to take into account',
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
                title: const Text('My needs'),
                content: SizedBox(
                    width: 480,
                    child: SingleChildScrollView(
                        child: Form(
                            key: form,
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(
                                      'Saved for your future diets and sent to the assistant when you use the chat.'),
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
                                                return 'Fill in this field';
                                              }
                                              return null;
                                            })),
                                ])))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () {
                        if (form.currentState!.validate()) {
                          Navigator.pop(context, {
                            for (final e in controllers.entries)
                              e.key: e.value.text.trim()
                          });
                        }
                      },
                      child: const Text('Save needs'))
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
          content: Text('Menu, recipes and shopping list updated.')));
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
              Text('Diet proposal',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text(
                  'Check quantities, ingredients and restrictions. Nutrients are estimates. Applying replaces only the meals listed; your diary is kept.'),
              if (_service.stale)
                const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                        'Your menu, targets or needs have changed. Ask for a new proposal before applying.')),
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
                      title: Text('${change['date']} · ${mealLabel(change['meal'] as String)}'),
                      subtitle: Text(
                          '${previous.isEmpty ? 'No plan' : previous} → ${next?.name ?? 'Remove from menu'}${next == null ? '' : '\n${_macros(next.total)}'}'),
                      children: [
                        if (next != null) ...[
                          for (final i in next.ingredients)
                            ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(i.name),
                                subtitle: Text(
                                    '${_number(i.quantity)} ${unitLabel(i.unit)} · ${i.nutrients.calories.round()} kcal')),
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
                        'New target from ${nutritionDate(_service.week.isAfter(DateTime.now()) ? _service.week : DateTime.now())}:\n${_macros(draft.goal!)}')),
              if (dates.isNotEmpty)
                ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Daily totals for the resulting menu'),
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
                    label: const Text('Apply to menu')),
                TextButton(
                    onPressed: _service.busy ? null : _service.discard,
                    child: const Text('Discard'))
              ]),
            ])));
  }

  @override
  Widget build(BuildContext context) {
    final disabled =
        _service.busy || !_service.loaded || _service.preferences.isEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('Create and adjust diet'), actions: [
        IconButton(
            tooltip: 'Reload conversation',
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
              Text('Week of ${nutritionDate(_service.week)}',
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
                                    ? 'A diet that fits you'
                                    : (_service.preferences['objective'] ??
                                            'My needs')
                                        .toString(),
                                style: Theme.of(context).textTheme.titleMedium),
                            if (_service.preferences['allergies'] != null)
                              Text(
                                  'Allergies / intolerances: ${_service.preferences['allergies']}'),
                            if (_service.currentGoal != null)
                              Text(
                                  'Current target: ${_macros(_service.currentGoal!)}'),
                            if (_service.coaching['automatic'] == true) ...[
                              const SizedBox(height: 12),
                              Text('Adapting to your progress',
                                  style:
                                      Theme.of(context).textTheme.titleMedium),
                              Text(_service.coaching['calculation']
                                          ?['source'] ==
                                      'intake_trend'
                                  ? 'Target based on your weight trend and logged intake.'
                                  : 'Initial estimate from Apple Health or your profile. To learn from your progress it needs 21 full days of intake and 10 weigh-ins spread over at least 19 days.'),
                              if (_service.coaching['calculation']
                                  ?['observed_weekly_rate_kg'] is num)
                                Text(
                                    'Observed rate: ${(_service.coaching['calculation']['observed_weekly_rate_kg'] as num).toStringAsFixed(2)} kg/week'),
                              if (_service.coaching['calculated_on'] != null)
                                Text(
                                    'Last review: ${_service.coaching['calculated_on']}'),
                              const Text(
                                  'The target is reviewed at most once a week. Menu adjustments propose quantities for days after today, keep your restrictions and update the shopping list when applied.'),
                              OutlinedButton.icon(
                                  onPressed: disabled ||
                                          _service.currentGoal == null ||
                                          _service.proposal?.hasChanges == true
                                      ? null
                                      : _service.adaptToProgress,
                                  icon: const Icon(Icons.auto_graph),
                                  label:
                                      const Text('Adapt menu to my progress')),
                              if (_service.proposal?.hasChanges == true)
                                const Text(
                                    'Apply or discard the pending proposal before asking for another adjustment.'),
                            ],
                            TextButton.icon(
                                onPressed: _service.busy ? null : _target,
                                icon: const Icon(Icons.calculate_outlined),
                                label: const Text(
                                    'Calorie target calculated by the app')),
                            const SizedBox(height: 8),
                            const Text(
                                'Describe what you need or ask for changes to your menu. The assistant remembers this conversation and your saved preferences.'),
                            TextButton.icon(
                                onPressed: _service.busy || !_service.loaded
                                    ? null
                                    : _preferences,
                                icon: const Icon(Icons.tune),
                                label: Text(_service.preferences.isEmpty
                                    ? 'Set my needs'
                                    : 'Edit my needs')),
                          ]))),
              if (_service.messages.isEmpty)
                Wrap(spacing: 8, runSpacing: 8, children: [
                  ActionChip(
                      label: const Text('Create my weekly diet'),
                      onPressed: disabled
                          ? null
                          : () => _send(
                              'Create my diet for this week using my needs and targets. If anything essential is missing, ask me.')),
                  ActionChip(
                      label: const Text('Adjust current menu'),
                      onPressed: disabled
                          ? null
                          : () => _send(
                              'Review my current menu and tell me what changes you suggest for my needs and targets.')),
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
                                          ? 'You'
                                          : 'Assistant',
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
                        'Preparing a reply… This can take up to two minutes.')),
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
                              'Swap dinners for 15-minute options…',
                          labelText: 'Your request',
                          counterText: ''))),
              const SizedBox(width: 8),
              IconButton.filled(
                  tooltip: 'Send request',
                  onPressed: disabled ? null : () => _send(),
                  icon: const Icon(Icons.send))
            ])),
      ])),
    );
  }
}
