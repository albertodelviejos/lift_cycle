import 'package:lift_cycle/screens/diet_screen.dart';
import 'package:lift_cycle/screens/planned_meal_detail_screen.dart';
import 'package:lift_cycle/supabase/supabase_config.dart';
import 'package:flutter/material.dart';
import 'package:lift_cycle/screens/nutrition_target_screen.dart';
import 'package:lift_cycle/services/nutrition_target_service.dart';
import 'package:lift_cycle/services/body_metrics_service.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import 'package:lift_cycle/screens/meal_plan_screen.dart';
import 'package:lift_cycle/screens/nutrition_capture_screen.dart';
import 'package:lift_cycle/screens/meal_chat_screen.dart';
import 'package:lift_cycle/screens/nutrition_progress_screen.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/services/nutrition_service.dart';
import 'package:lift_cycle/services/user_service.dart';

String _number(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1);

class NutritionScreen extends StatefulWidget {
  const NutritionScreen({super.key});
  @override
  State<NutritionScreen> createState() => _NutritionScreenState();
}

class _NutritionScreenState extends State<NutritionScreen> {
  DateTime _date = DateTime.now();
  bool _busy = false;
  String _search = '';
  List<PlannedMeal> _plannedMeals = [];
  bool _loadingPlan = true;
  String? _planError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    final requestedDate = nutritionDate(_date);
    if (mounted) {
      setState(() {
        _loadingPlan = true;
        _planError = null;
        _plannedMeals = [];
      });
    }
    final user = context.read<UserService>().currentUser;
    if (user == null) {
      if (mounted) setState(() => _loadingPlan = false);
      return;
    }
    final nutrition = context.read<NutritionService>();
    try {
      await NutritionTargetService.refresh(
          user, context.read<BodyMetricsService>());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e is StateError
                ? e.message.toString()
                : 'No se pudo revisar tu objetivo. Se conserva el anterior.')));
      }
    }
    try {
      final rows = await SupabaseConfig.client
          .from('nutrition_plans')
          .select()
          .eq('user_id', user.id)
          .eq('date', requestedDate);
      if (mounted && requestedDate == nutritionDate(_date)) {
        setState(() {
          _plannedMeals = rows.map(PlannedMeal.fromJson).toList()
            ..sort((a, b) => nutritionMeals
                .indexOf(a.meal)
                .compareTo(nutritionMeals.indexOf(b.meal)));
          _planError = null;
          _loadingPlan = false;
        });
      }
    } catch (_) {
      if (mounted && requestedDate == nutritionDate(_date)) {
        setState(() {
          _planError = 'No se pudo cargar el menú del día.';
          _loadingPlan = false;
        });
      }
    }
    await nutrition.loadDay(user.id, _date);
  }

  Future<void> _openMenu() async {
    await Navigator.push(context,
        MaterialPageRoute<void>(builder: (_) => const MealPlanScreen()));
    if (mounted) await _load();
  }

  Widget _dayPlan() {
    final total =
        _plannedMeals.fold(const Nutrients(), (sum, plan) => sum + plan.total);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 8),
          child: Text(
              nutritionDate(_date) == nutritionDate(DateTime.now())
                  ? 'Menú de hoy'
                  : 'Menú planificado para este día',
              style: Theme.of(context).textTheme.titleLarge)),
      if (_loadingPlan)
        const LinearProgressIndicator()
      else if (_planError != null)
        Text(_planError!)
      else if (_plannedMeals.isEmpty)
        Card(
            child: ListTile(
                title: const Text('No hay comidas planificadas'),
                subtitle: const Text('Organiza el menú semanal para este día.'),
                trailing: IconButton(
                    tooltip: 'Abrir menú semanal',
                    onPressed: _busy ? null : _openMenu,
                    icon: const Icon(Icons.calendar_month))))
      else ...[
        Card(
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${_number(total.calories)} kcal planificadas',
                          style: Theme.of(context).textTheme.titleMedium),
                      Text(
                          'P ${_number(total.protein)} · C ${_number(total.carbs)} · G ${_number(total.fat)} g'),
                    ]))),
        for (final plan in _plannedMeals)
          Card(
              child: ListTile(
                  title: Text('${plan.meal} · ${plan.name}'),
                  subtitle: Text(
                      '${_number(plan.total.calories)} kcal · P ${_number(plan.total.protein)} · C ${_number(plan.total.carbs)} · G ${_number(plan.total.fat)} g'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                          builder: (_) =>
                              PlannedMealDetailScreen(plan: plan))))),
      ],
    ]);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('No se pudo guardar. Inténtalo de nuevo.')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _repeatYesterday(NutritionService service) async {
    final yesterday = nutritionDate(_date.subtract(const Duration(days: 1)));
    List<NutritionEntry> previous;
    try {
      previous = await service.entriesOn(yesterday);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('No se pudo cargar el día anterior.')));
      }
      return;
    }
    if (!mounted) return;
    if (previous.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('El día anterior no tiene comidas registradas.')));
      return;
    }
    double kcal(Iterable<NutritionEntry> list) =>
        list.fold(0.0, (sum, e) => sum + e.nutrients.calories);
    final choice = await showModalBottomSheet<List<NutritionEntry>>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
                child: ListView(shrinkWrap: true, children: [
              const Padding(
                  padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text('Repetir del día anterior')),
              for (final meal in nutritionMeals)
                if (previous.any((e) => e.meal == meal))
                  ListTile(
                      leading: const Icon(Icons.replay),
                      title: Text(meal),
                      subtitle: Text(
                          '${previous.where((e) => e.meal == meal).map((e) => e.name).join(', ')} · ${_number(kcal(previous.where((e) => e.meal == meal)))} kcal',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis),
                      onTap: () => Navigator.pop(sheet,
                          previous.where((e) => e.meal == meal).toList())),
              ListTile(
                  leading: const Icon(Icons.done_all),
                  title: const Text('Todo el día'),
                  subtitle: Text(
                      '${previous.length} alimentos · ${_number(kcal(previous))} kcal'),
                  onTap: () => Navigator.pop(sheet, previous)),
            ])));
    if (choice == null || !mounted) return;
    await _run(() => service.repeatEntries(choice));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Añadidos ${choice.length} alimentos. Puedes editarlos si cambió algo.')));
    }
  }

  Future<void> _chooseDate() async {
    final date = await showDatePicker(
        context: context,
        initialDate: _date,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100));
    if (date != null && mounted) {
      setState(() => _date = date);
      await _load();
    }
  }

  Future<void> _editor(
      {NutritionFood? food,
      NutritionEntry? entry,
      bool catalog = false,
      bool goal = false,
      bool copy = false}) async {
    final service = context.read<NutritionService>();
    await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => NutritionEditor(
            service: service,
            date: nutritionDate(_date),
            food: food,
            entry: entry,
            catalog: catalog,
            goal: goal,
            copy: copy));
  }

  Future<void> _delete(String name, Future<void> Function() action) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: Text('¿Eliminar $name?'),
                content: const Text(
                    'Los registros anteriores de otros días se conservan.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Eliminar'))
                ]));
    if (confirmed == true && mounted) await _run(action);
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<NutritionService>();
    final disabled = _busy || service.isLoading || service.error != null;
    return DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
              title: const Text('Alimentación'),
              actions: [
                IconButton(
                    tooltip: 'Crear y ajustar dieta',
                    icon: const Icon(Icons.auto_awesome),
                    onPressed: disabled
                        ? null
                        : () async {
                            await Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                    builder: (_) => DietScreen(week: _date)));
                            if (mounted) await _load();
                          }),
                IconButton(
                    tooltip: 'Menú, recetas y compra',
                    onPressed: disabled ? null : _openMenu,
                    icon: const Icon(Icons.calendar_month))
              ],
              bottom: const TabBar(
                  tabs: [Tab(text: 'Diario'), Tab(text: 'Mis alimentos')])),
          body: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(
                  tooltip: 'Día anterior',
                  onPressed: _busy
                      ? null
                      : () {
                          setState(() => _date =
                              DateTime(_date.year, _date.month, _date.day - 1));
                          _load();
                        },
                  icon: const Icon(Icons.chevron_left)),
              Flexible(
                  child: TextButton(
                      onPressed: _busy ? null : _chooseDate,
                      child: Text(DateFormat('dd / MM / yyyy').format(_date)))),
              IconButton(
                  tooltip: 'Día siguiente',
                  onPressed: _busy
                      ? null
                      : () {
                          setState(() => _date =
                              DateTime(_date.year, _date.month, _date.day + 1));
                          _load();
                        },
                  icon: const Icon(Icons.chevron_right)),
            ]),
            if (service.isLoading || _busy) const LinearProgressIndicator(),
            if (service.error != null)
              Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(children: [
                    Text(service.error!),
                    TextButton(
                        onPressed: _load, child: const Text('Reintentar'))
                  ])),
            Expanded(
                child: TabBarView(children: [
              RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                      children: [
                        _dayPlan(),
                        const SizedBox(height: 12),
                        _Summary(
                            total: service.total,
                            goal: service.goal?.nutrients),
                        Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                                onPressed: disabled
                                    ? null
                                    : () async {
                                        await Navigator.push(
                                            context,
                                            MaterialPageRoute<bool>(
                                                builder: (_) =>
                                                    const NutritionTargetScreen()));
                                        if (mounted) await _load();
                                      },
                                icon: const Icon(Icons.tune),
                                label: Text(service.goal == null
                                    ? 'Calcular mi objetivo'
                                    : 'Objetivo de calorías'))),
                        FilledButton.icon(
                            onPressed: disabled ? null : () => _editor(),
                            icon: const Icon(Icons.add),
                            label: const Text('Registrar comida')),
                        TextButton.icon(
                            onPressed: disabled
                                ? null
                                : () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                        builder: (_) =>
                                            const NutritionProgressScreen())),
                            icon: const Icon(Icons.insights),
                            label: const Text('Evolución y revisión semanal')),
                        TextButton.icon(
                            onPressed: disabled
                                ? null
                                : () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                        builder: (_) => NutritionCaptureScreen(
                                            date: nutritionDate(_date)))),
                            icon: const Icon(Icons.camera_alt_outlined),
                            label: const Text('Buscar o escanear')),
                        TextButton.icon(
                            onPressed: disabled
                                ? null
                                : () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                        builder: (_) => MealChatScreen(
                                            date: nutritionDate(_date)))),
                            icon: const Icon(Icons.chat_bubble_outline),
                            label: const Text('Contar lo que he comido')),
                        TextButton.icon(
                            onPressed: disabled
                                ? null
                                : () => _repeatYesterday(service),
                            icon: const Icon(Icons.replay),
                            label: const Text('Repetir del día anterior')),
                        if (service.entries.isEmpty &&
                            !service.isLoading &&
                            service.error == null)
                          const Padding(
                              padding: EdgeInsets.symmetric(vertical: 24),
                              child: Text(
                                  'Todavía no hay comidas registradas. Añade una comida o elige uno de tus alimentos.')),
                        for (final meal in nutritionMeals) ...[
                          if (service.entries.any((e) => e.meal == meal))
                            Padding(
                                padding:
                                    const EdgeInsets.only(top: 24, bottom: 8),
                                child: Text(meal,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge)),
                          ...service.entries.where((e) => e.meal == meal).map(
                              (entry) => Card(
                                  child: ListTile(
                                      isThreeLine: true,
                                      title: Text(entry.name),
                                      subtitle: Text(
                                          '${_number(entry.quantity)} ${entry.unit} · ${_number(entry.nutrients.calories)} kcal\n'
                                          '${entry.source == 'photo_ai' ? 'Estimación IA · ' : entry.source == 'label_ai' ? 'Etiqueta IA · ' : entry.source == 'chat_ai' ? 'Chat IA · ' : ''}P ${_number(entry.nutrients.protein)} · C ${_number(entry.nutrients.carbs)} · G ${_number(entry.nutrients.fat)} g'),
                                      onTap: disabled
                                          ? null
                                          : () => _editor(entry: entry),
                                      trailing: PopupMenuButton<String>(
                                          enabled: !disabled,
                                          onSelected: (action) {
                                            if (action == 'edit') {
                                              _editor(entry: entry);
                                            }
                                            if (action == 'copy') {
                                              _editor(entry: entry, copy: true);
                                            }
                                            if (action == 'save_food') {
                                              _run(() => service.saveFood(
                                                  NutritionFood(
                                                      id: entry.id,
                                                      name: entry.name,
                                                      unit: entry.unit,
                                                      baseQuantity:
                                                          entry.quantity,
                                                      nutrients:
                                                          entry.nutrients)));
                                            }
                                            if (action == 'delete') {
                                              _delete(
                                                  entry.name,
                                                  () => service
                                                      .deleteEntry(entry));
                                            }
                                          },
                                          itemBuilder: (_) => const [
                                                PopupMenuItem(
                                                    value: 'edit',
                                                    child: Text('Editar')),
                                                PopupMenuItem(
                                                    value: 'copy',
                                                    child: Text(
                                                        'Copiar a otra fecha')),
                                                PopupMenuItem(
                                                    value: 'save_food',
                                                    child: Text(
                                                        'Guardar como alimento')),
                                                PopupMenuItem(
                                                    value: 'delete',
                                                    child: Text('Eliminar')),
                                              ])))),
                        ],
                        const SizedBox(height: 24),
                        SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Día completo'),
                            subtitle: const Text(
                                'Confirma cuando hayas registrado todo. Un día incompleto no equivale a cero calorías.'),
                            value: service.isComplete,
                            onChanged: disabled || _date.isAfter(DateTime.now())
                                ? null
                                : (value) =>
                                    _run(() => service.setComplete(value))),
                      ])),
              ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  children: [
                    FilledButton.icon(
                        onPressed:
                            disabled ? null : () => _editor(catalog: true),
                        icon: const Icon(Icons.add),
                        label: const Text('Crear alimento')),
                    OutlinedButton.icon(
                        onPressed: disabled
                            ? null
                            : () => Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                    builder: (_) => NutritionCaptureScreen(
                                        date: nutritionDate(_date)))),
                        icon: const Icon(Icons.document_scanner),
                        label: const Text('Buscar, escanear o fotografiar')),
                    const SizedBox(height: 16),
                    TextField(
                        decoration: const InputDecoration(
                            labelText: 'Buscar en mis alimentos',
                            prefixIcon: Icon(Icons.search)),
                        onChanged: (value) => setState(() => _search = value)),
                    const SizedBox(height: 12),
                    if (service.foods.isEmpty && !service.isLoading)
                      const Text(
                          'Guarda los valores de la etiqueta por 100 g, 100 ml o porción para reutilizarlos.'),
                    ...service.foods
                        .where((food) => food.name
                            .toLowerCase()
                            .contains(_search.toLowerCase()))
                        .map((food) => Card(
                            child: ListTile(
                                title: Text(food.name),
                                subtitle: Text(
                                    '${_number(food.nutrients.calories)} kcal / ${_number(food.baseQuantity)} ${food.unit}'),
                                onTap:
                                    disabled ? null : () => _editor(food: food),
                                trailing: PopupMenuButton<String>(
                                    enabled: !disabled,
                                    onSelected: (action) {
                                      if (action == 'add') _editor(food: food);
                                      if (action == 'edit') {
                                        _editor(food: food, catalog: true);
                                      }
                                      if (action == 'delete') {
                                        _delete(food.name,
                                            () => service.deleteFood(food));
                                      }
                                    },
                                    itemBuilder: (_) => const [
                                          PopupMenuItem(
                                              value: 'add',
                                              child: Text('Registrar')),
                                          PopupMenuItem(
                                              value: 'edit',
                                              child: Text('Editar alimento')),
                                          PopupMenuItem(
                                              value: 'delete',
                                              child: Text('Eliminar')),
                                        ])))),
                  ]),
            ])),
          ]),
        ));
  }
}

class _Summary extends StatelessWidget {
  final Nutrients total;
  final Nutrients? goal;
  const _Summary({required this.total, this.goal});
  @override
  Widget build(BuildContext context) {
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(20),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${_number(total.calories)} kcal',
                  style: Theme.of(context).textTheme.headlineMedium),
              if (goal != null) ...[
                Text('Objetivo: ${_number(goal!.calories)} kcal'),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                    value: goal!.calories > 0
                        ? (total.calories / goal!.calories).clamp(0, 1)
                        : 0),
                const SizedBox(height: 8),
                Text(total.calories <= goal!.calories
                    ? '${_number(goal!.calories - total.calories)} kcal restantes'
                    : '${_number(total.calories - goal!.calories)} kcal sobre el objetivo'),
              ] else
                const Text('Sin objetivo configurado'),
              const SizedBox(height: 16),
              Wrap(spacing: 20, runSpacing: 12, children: [
                _macro('Proteína', total.protein, goal?.protein),
                _macro('Carbohidratos', total.carbs, goal?.carbs),
                _macro('Grasa', total.fat, goal?.fat),
              ]),
            ])));
  }

  Widget _macro(String label, double value, double? target) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            Text(
                '${_number(value)}${target == null ? '' : ' / ${_number(target)}'} g')
          ]);
}

/// Shared editor: food label values, consumed snapshots and dated targets.
class NutritionEditor extends StatefulWidget {
  final NutritionService service;
  final String date;
  final NutritionFood? food;
  final NutritionEntry? entry;
  final bool catalog, goal, copy;
  final Future<void> Function(NutritionEntry)? onConfirm;
  const NutritionEditor(
      {super.key,
      required this.service,
      required this.date,
      this.food,
      this.entry,
      this.catalog = false,
      this.goal = false,
      this.copy = false,
      this.onConfirm});
  @override
  State<NutritionEditor> createState() => _NutritionEditorState();
}

class _NutritionEditorState extends State<NutritionEditor> {
  final _form = GlobalKey<FormState>();
  late final String _id;
  late final TextEditingController _name, _quantity;
  late final List<TextEditingController> _macros;
  late String _date, _unit, _meal;
  bool _saving = false;
  String? _error;
  bool get _fromFood => widget.food != null && !widget.catalog;
  bool get _scaled => _fromFood;
  double _lastQuantity = 1;

  @override
  void initState() {
    super.initState();
    _id = widget.copy
        ? const Uuid().v4()
        : widget.entry?.id ??
            (widget.catalog ? widget.food?.id : null) ??
            const Uuid().v4();
    _date = widget.date;
    _unit = widget.entry?.unit ??
        widget.food?.unit ??
        (widget.catalog ? 'g' : 'porción');
    _meal = widget.entry?.meal ?? nutritionMeals.first;
    _name = TextEditingController(
        text: widget.entry?.name ?? widget.food?.name ?? '');
    _quantity = TextEditingController(
        text: (widget.entry?.quantity ??
                widget.food?.baseQuantity ??
                (widget.catalog ? 100 : 1))
            .toString());
    _lastQuantity = nutritionNumber(_quantity.text)!;
    final nutrients = widget.goal
        ? widget.service.goal?.nutrients
        : widget.entry?.nutrients ?? widget.food?.nutrients;
    _macros = [
      nutrients?.calories,
      nutrients?.protein,
      nutrients?.carbs,
      nutrients?.fat
    ]
        .map((value) => TextEditingController(text: value?.toString() ?? ''))
        .toList();
  }

  @override
  void dispose() {
    _name.dispose();
    _quantity.dispose();
    for (final c in _macros) {
      c.dispose();
    }
    super.dispose();
  }

  Nutrients get _nutrients {
    if (_fromFood) {
      return widget.food!.forQuantity(nutritionNumber(_quantity.text)!);
    }
    return Nutrients(
        calories: nutritionNumber(_macros[0].text)!,
        protein: nutritionNumber(_macros[1].text)!,
        carbs: nutritionNumber(_macros[2].text)!,
        fat: nutritionNumber(_macros[3].text)!);
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final nutrients = _nutrients;
      if (!nutrients.isValid) throw ArgumentError('Quantity too large');
      if (widget.goal) {
        await widget.service
            .saveGoal(NutritionGoal(date: _date, nutrients: nutrients));
      } else if (widget.catalog) {
        await widget.service.saveFood(NutritionFood(
            id: _id,
            name: _name.text.trim(),
            unit: _unit,
            baseQuantity: nutritionNumber(_quantity.text)!,
            nutrients: nutrients));
      } else {
        await (widget.onConfirm ?? widget.service.saveEntry)(NutritionEntry(
            id: _id,
            date: _date,
            meal: _meal,
            name: _name.text.trim(),
            source: widget.entry?.source ?? 'manual',
            unit: _unit,
            quantity: nutritionNumber(_quantity.text)!,
            nutrients: nutrients));
      }
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'No se pudo guardar. Comprueba los datos y la conexión. Puedes reintentar sin duplicar el registro.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _numeric(TextEditingController controller, String label,
          {bool positive = false}) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextFormField(
              controller: controller,
              enabled: !_saving,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: label),
              onChanged: (_) => setState(() {
                    if (controller == _quantity && widget.entry != null) {
                      final quantity = nutritionNumber(_quantity.text);
                      if (quantity != null && quantity > 0) {
                        for (final macro in _macros) {
                          final value = nutritionNumber(macro.text);
                          if (value != null) {
                            macro.text =
                                (value * quantity / _lastQuantity).toString();
                          }
                        }
                        _lastQuantity = quantity;
                      }
                    }
                  }),
              validator: (value) {
                final n = nutritionNumber(value ?? '');
                return n == null || n > 1000000 || (positive && n <= 0)
                    ? 'Introduce un número ${positive ? 'mayor que cero' : 'no negativo'} válido'
                    : null;
              }));

  @override
  Widget build(BuildContext context) {
    Nutrients? preview;
    if (_scaled && (nutritionNumber(_quantity.text) ?? 0) > 0) {
      preview = _nutrients;
    }
    return PopScope(
        canPop: !_saving,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
          child: Form(
              key: _form,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                        widget.goal
                            ? 'Objetivos diarios'
                            : widget.catalog
                                ? 'Alimento reutilizable'
                                : widget.copy
                                    ? 'Copiar comida'
                                    : widget.entry != null
                                        ? 'Editar comida'
                                        : 'Registrar comida',
                        style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 16),
                    if (widget.goal)
                      Text(
                          'Se aplican desde $_date hasta el siguiente cambio de objetivo.'),
                    if (!widget.goal) ...[
                      TextFormField(
                          controller: _name,
                          enabled: !_saving,
                          maxLength: 200,
                          decoration:
                              const InputDecoration(labelText: 'Nombre'),
                          validator: (v) => v == null || v.trim().isEmpty
                              ? 'Introduce un nombre'
                              : null),
                      const SizedBox(height: 12),
                      if (!widget.catalog) ...[
                        DropdownButtonFormField<String>(
                            initialValue: _meal,
                            isExpanded: true,
                            decoration:
                                const InputDecoration(labelText: 'Comida'),
                            items: nutritionMeals
                                .map((m) =>
                                    DropdownMenuItem(value: m, child: Text(m)))
                                .toList(),
                            onChanged: _saving
                                ? null
                                : (v) => setState(() => _meal = v!)),
                        const SizedBox(height: 12),
                      ],
                      if (widget.copy)
                        TextButton.icon(
                            icon: const Icon(Icons.calendar_month),
                            label: Text('Fecha: $_date'),
                            onPressed: _saving
                                ? null
                                : () async {
                                    final value = await showDatePicker(
                                        context: context,
                                        initialDate: DateTime.parse(_date),
                                        firstDate: DateTime(2000),
                                        lastDate: DateTime(2100));
                                    if (value != null && mounted) {
                                      setState(
                                          () => _date = nutritionDate(value));
                                    }
                                  }),
                      _numeric(
                          _quantity,
                          widget.catalog
                              ? 'Cantidad de referencia'
                              : 'Cantidad consumida',
                          positive: true),
                      DropdownButtonFormField<String>(
                          initialValue: _unit,
                          isExpanded: true,
                          decoration:
                              const InputDecoration(labelText: 'Unidad'),
                          items: nutritionUnits
                              .map((u) =>
                                  DropdownMenuItem(value: u, child: Text(u)))
                              .toList(),
                          onChanged: _saving || _scaled
                              ? null
                              : (v) => setState(() => _unit = v!)),
                      const SizedBox(height: 16),
                    ],
                    if (_scaled) ...[
                      const Text(
                          'Los nutrientes se ajustan proporcionalmente a la cantidad.'),
                      if (preview != null)
                        Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                                '${_number(preview.calories)} kcal · P ${_number(preview.protein)} · C ${_number(preview.carbs)} · G ${_number(preview.fat)} g')),
                    ] else ...[
                      if (!widget.goal)
                        Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text(widget.catalog
                                ? 'Valores para la cantidad de referencia indicada.'
                                : 'Valores totales de la cantidad consumida indicada.')),
                      _numeric(_macros[0], 'Calorías (kcal)',
                          positive: widget.goal),
                      _numeric(_macros[1], 'Proteína (g)'),
                      _numeric(_macros[2], 'Carbohidratos (g)'),
                      _numeric(_macros[3], 'Grasa (g)'),
                    ],
                    if (_error != null)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(_error!,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error))),
                    FilledButton(
                        onPressed: _saving ? null : _save,
                        child: Text(_saving ? 'Guardando…' : 'Guardar')),
                  ])),
        ));
  }
}
