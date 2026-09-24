import 'package:lift_cycle/screens/diet_screen.dart';
import 'package:lift_cycle/screens/planned_meal_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/services/meal_plan_service.dart';
import 'package:lift_cycle/services/nutrition_service.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/screens/nutrition_screen.dart';

String _fmt(double value) =>
    value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1);

class MealPlanScreen extends StatefulWidget {
  final MealPlanService? service;
  const MealPlanScreen({super.key, this.service});
  @override
  State<MealPlanScreen> createState() => _MealPlanScreenState();
}

class _MealPlanScreenState extends State<MealPlanScreen> {
  late final _service = widget.service ?? MealPlanService();
  bool _busy = false;
  DateTime _week = DateTime.now();
  @override
  void initState() {
    super.initState();
    _service.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _service.removeListener(_changed);
    _service.clear();
    _service.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final user = context.read<UserService>().currentUser;
    if (user != null) await _service.load(user.id, _week);
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No se pudo guardar. Reintenta.')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recipe([NutritionRecipe? recipe]) async {
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) => RecipeEditor(
                service: _service,
                foods: context.read<NutritionService>().foods,
                recipe: recipe)));
  }

  Future<void> _plan([PlannedMeal? existing]) async {
    if (_service.recipes.isEmpty && existing == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Crea una receta para añadirla al menú.')));
      return;
    }
    final id = existing?.id ?? const Uuid().v4();
    final availableRecipes = [
      if (existing != null)
        NutritionRecipe(
            id: 'snapshot',
            name: existing.name,
            instructions: existing.instructions,
            servings: existing.servings,
            ingredients: existing.ingredients),
      ..._service.recipes
    ];
    var recipe = availableRecipes.first;
    var meal = existing?.meal ?? nutritionMeals.first;
    var date = existing == null ? _service.week : DateTime.parse(existing.date);
    final quantity =
        TextEditingController(text: existing?.servings.toString() ?? '1');
    final key = GlobalKey<FormState>();
    bool saving = false;
    String? error;
    await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (context, update) => PopScope(
                canPop: !saving,
                child: AlertDialog(
                    title: const Text('Planificar comida'),
                    content: SingleChildScrollView(
                        child: Form(
                            key: key,
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  DropdownButtonFormField<String>(
                                      initialValue: recipe.id,
                                      isExpanded: true,
                                      items: availableRecipes
                                          .map((r) => DropdownMenuItem(
                                              value: r.id,
                                              child: Text(r.name,
                                                  overflow:
                                                      TextOverflow.ellipsis)))
                                          .toList(),
                                      onChanged: saving
                                          ? null
                                          : (value) => update(() => recipe =
                                              availableRecipes.firstWhere(
                                                  (r) => r.id == value))),
                                  DropdownButtonFormField<String>(
                                      initialValue: meal,
                                      isExpanded: true,
                                      items: nutritionMeals
                                          .map((m) => DropdownMenuItem(
                                              value: m, child: Text(m)))
                                          .toList(),
                                      onChanged: saving
                                          ? null
                                          : (v) => update(() => meal = v!)),
                                  TextButton(
                                      onPressed: saving
                                          ? null
                                          : () async {
                                              final selected =
                                                  await showDatePicker(
                                                      context: context,
                                                      initialDate: date,
                                                      firstDate: _service.week,
                                                      lastDate: DateTime(
                                                          _service.week.year,
                                                          _service.week.month,
                                                          _service.week.day +
                                                              6));
                                              if (selected != null &&
                                                  context.mounted) {
                                                update(() => date = selected);
                                              }
                                            },
                                      child: Text(nutritionDate(date))),
                                  TextFormField(
                                      controller: quantity,
                                      enabled: !saving,
                                      decoration: const InputDecoration(
                                          labelText: 'Raciones totales'),
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                              decimal: true),
                                      validator: (v) =>
                                          (nutritionNumber(v ?? '') ?? 0) <=
                                                      0 ||
                                                  (nutritionNumber(v ?? '') ??
                                                          0) >
                                                      10000
                                              ? 'Indica raciones válidas'
                                              : null),
                                  if (error != null) Text(error!),
                                ]))),
                    actions: [
                      TextButton(
                          onPressed:
                              saving ? null : () => Navigator.pop(context),
                          child: const Text('Cancelar')),
                      FilledButton(
                          onPressed: saving
                              ? null
                              : () async {
                                  if (!key.currentState!.validate()) return;
                                  update(() {
                                    saving = true;
                                    error = null;
                                  });
                                  try {
                                    final count =
                                        nutritionNumber(quantity.text)!;
                                    await _service.savePlan(PlannedMeal(
                                        id: id,
                                        date: nutritionDate(date),
                                        meal: meal,
                                        name: recipe.name,
                                        instructions: recipe.instructions,
                                        servings: count,
                                        ingredients: recipe.ingredients
                                            .map((i) => i
                                                .scale(count / recipe.servings))
                                            .toList()));
                                    if (context.mounted) Navigator.pop(context);
                                  } catch (_) {
                                    if (context.mounted) {
                                      update(() {
                                        saving = false;
                                        error =
                                            'No se pudo guardar. Reintenta.';
                                      });
                                    }
                                  }
                                },
                          child: Text(saving ? 'Guardando…' : 'Añadir'))
                    ]))));
    quantity.dispose();
  }

  Future<void> _copyWeek() async {
    final selected = await showDatePicker(
        context: context,
        initialDate: _service.week.add(const Duration(days: 7)),
        firstDate: DateTime(2000),
        lastDate: DateTime(2100));
    if (selected == null || !mounted) return;
    final target = DateTime(
        selected.year, selected.month, selected.day - selected.weekday + 1);
    if (nutritionDate(target) == nutritionDate(_service.week)) return;
    await _run(() async {
      await _service.copyWeek(target);
      _week = target;
      await _load();
    });
  }

  Future<void> _consume(PlannedMeal plan) async {
    final nutrition = context.read<NutritionService>();
    final user = context.read<UserService>().currentUser!.id;
    // Keep the diary's selected date, but initialize ownership if needed.
    if (nutrition.error != null) {
      await nutrition.loadDay(user, DateTime.parse(plan.date));
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => NutritionEditor(
            service: nutrition, date: plan.date, entry: plan.entry));
    if (mounted) await _load();
  }

  Future<void> _manual() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Añadir a la compra'),
                content: TextField(
                    controller: controller,
                    maxLength: 200,
                    decoration: const InputDecoration(
                        labelText: 'Artículo y cantidad')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () {
                        if (controller.text.trim().isNotEmpty) {
                          Navigator.pop(context, controller.text.trim());
                        }
                      },
                      child: const Text('Añadir'))
                ]));
    controller.dispose();
    if (value != null && mounted) {
      await _run(() => _service.checkItem('manual:${const Uuid().v4()}', false,
          manualName: value));
    }
  }

  Future<void> _delete(String name, Future<void> Function() action) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: Text('¿Eliminar $name?'),
                content: const Text(
                    'El diario y los registros anteriores se conservan.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Eliminar'))
                ]));
    if (yes == true && mounted) await _run(action);
  }

  @override
  Widget build(BuildContext context) {
    final disabled = _busy || _service.loading || _service.error != null;
    final start = _service.week;
    return DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
              title: const Text('Organizar comidas'),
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
                                    builder: (_) =>
                                        DietScreen(week: _service.week)));
                            if (mounted) await _load();
                          })
              ],
              bottom: const TabBar(isScrollable: true, tabs: [
                Tab(text: 'Menú semanal'),
                Tab(text: 'Recetas'),
                Tab(text: 'Compra')
              ])),
          body: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(
                  tooltip: 'Semana anterior',
                  onPressed: _busy
                      ? null
                      : () {
                          _week = _week.subtract(const Duration(days: 7));
                          _load();
                        },
                  icon: const Icon(Icons.chevron_left)),
              Flexible(child: Text('Semana del ${nutritionDate(start)}')),
              IconButton(
                  tooltip: 'Semana siguiente',
                  onPressed: _busy
                      ? null
                      : () {
                          _week = _week.add(const Duration(days: 7));
                          _load();
                        },
                  icon: const Icon(Icons.chevron_right)),
            ]),
            if (_service.loading || _busy) const LinearProgressIndicator(),
            if (_service.error != null)
              Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(children: [
                    Text(_service.error!),
                    TextButton(
                        onPressed: _load, child: const Text('Reintentar'))
                  ])),
            Expanded(
                child: TabBarView(children: [
              ListView(padding: const EdgeInsets.all(20), children: [
                FilledButton.icon(
                    onPressed: disabled ? null : _plan,
                    icon: const Icon(Icons.add),
                    label: const Text('Planificar comida')),
                TextButton.icon(
                    onPressed:
                        disabled || _service.plans.isEmpty ? null : _copyWeek,
                    icon: const Icon(Icons.copy),
                    label: const Text('Copiar menú a otra semana')),
                const SizedBox(height: 12),
                const Text(
                    'Las comidas planificadas no cuentan como consumidas. Confirma tu ración cuando comas.'),
                for (var offset = 0; offset < 7; offset++) ...[
                  Padding(
                      padding: const EdgeInsets.only(top: 20),
                      child: Text(
                          nutritionDate(DateTime(
                              start.year, start.month, start.day + offset)),
                          style: Theme.of(context).textTheme.titleMedium)),
                  ..._service.plans
                      .where((p) =>
                          p.date ==
                          nutritionDate(DateTime(
                              start.year, start.month, start.day + offset)))
                      .map((plan) => Card(
                          child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                      builder: (_) =>
                                          PlannedMealDetailScreen(plan: plan))),
                              child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text('${plan.meal} · ${plan.name}',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium),
                                        const Text(
                                            'Ver ingredientes y preparación'),
                                        Text(
                                            '${_fmt(plan.servings)} raciones · ${_fmt(plan.total.calories)} kcal previstas'),
                                        Wrap(spacing: 8, children: [
                                          TextButton.icon(
                                              onPressed: disabled ||
                                                      _service.consumed
                                                          .contains(plan.id)
                                                  ? null
                                                  : () => _consume(plan),
                                              icon: Icon(_service.consumed
                                                      .contains(plan.id)
                                                  ? Icons.check
                                                  : Icons.restaurant),
                                              label: Text(_service.consumed
                                                      .contains(plan.id)
                                                  ? 'Registrado'
                                                  : 'Registrar lo comido')),
                                          IconButton(
                                              tooltip: 'Editar planificación',
                                              onPressed: disabled
                                                  ? null
                                                  : () => _plan(plan),
                                              icon: const Icon(
                                                  Icons.edit_outlined)),
                                          IconButton(
                                              tooltip: 'Eliminar del menú',
                                              onPressed: disabled
                                                  ? null
                                                  : () => _delete(
                                                      plan.name,
                                                      () => _service
                                                          .deletePlan(plan.id)),
                                              icon: const Icon(
                                                  Icons.delete_outline))
                                        ]),
                                      ]))))),
                ],
              ]),
              ListView(padding: const EdgeInsets.all(20), children: [
                FilledButton.icon(
                    onPressed: disabled ? null : () => _recipe(),
                    icon: const Icon(Icons.add),
                    label: const Text('Crear receta')),
                if (_service.recipes.isEmpty)
                  const Padding(
                      padding: EdgeInsets.only(top: 20),
                      child: Text(
                          'Crea primero tus alimentos con sus nutrientes y combínalos aquí en recetas.')),
                ..._service.recipes.map((r) => Card(
                    child: ListTile(
                        title: Text(r.name),
                        subtitle: Text(
                            '${_fmt(r.servings)} raciones · ${_fmt(r.total.calories / r.servings)} kcal/ración'),
                        onTap: disabled ? null : () => _recipe(r),
                        trailing: PopupMenuButton<String>(
                            enabled: !disabled,
                            onSelected: (value) async {
                              if (value == 'delete') {
                                _delete(
                                    r.name, () => _service.deleteRecipe(r.id));
                              }
                              if (value == 'log' || value == 'grams') {
                                await showModalBottomSheet<void>(
                                    context: context,
                                    useSafeArea: true,
                                    isScrollControlled: true,
                                    builder: (_) => NutritionEditor(
                                        service:
                                            context.read<NutritionService>(),
                                        date: nutritionDate(DateTime.now()),
                                        food: value == 'grams'
                                            ? r.asGrams
                                            : r.asFood));
                              }
                            },
                            itemBuilder: (_) => [
                                  const PopupMenuItem(
                                      value: 'log',
                                      child: Text('Registrar por raciones')),
                                  if (r.cookedWeight != null)
                                    const PopupMenuItem(
                                        value: 'grams',
                                        child: Text('Registrar por gramos')),
                                  const PopupMenuItem(
                                      value: 'delete',
                                      child: Text('Eliminar receta'))
                                ])))),
              ]),
              ListView(padding: const EdgeInsets.all(20), children: [
                const Text(
                    'Ingredientes para las raciones planificadas esta semana. Marca lo comprado o lo que ya tienes.'),
                const SizedBox(height: 12),
                ...shoppingIngredients(_service.plans).map((item) =>
                    CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(item.name),
                        subtitle: Text('${_fmt(item.quantity)} ${item.unit}'),
                        value: _service.checked.contains(shoppingKey(item)),
                        onChanged: disabled
                            ? null
                            : (v) => _run(() =>
                                _service.checkItem(shoppingKey(item), v!)))),
                ..._service.manualItems.map((item) => CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(item['manual_name'] as String),
                    value: item['checked'] as bool,
                    secondary: IconButton(
                        tooltip: 'Eliminar artículo',
                        onPressed: disabled
                            ? null
                            : () => _run(() => _service
                                .deleteManualItem(item['item_key'] as String)),
                        icon: const Icon(Icons.delete_outline)),
                    onChanged: disabled
                        ? null
                        : (v) => _run(() => _service.checkItem(
                            item['item_key'] as String, v!,
                            manualName: item['manual_name'] as String)))),
                TextButton.icon(
                    onPressed: disabled ? null : _manual,
                    icon: const Icon(Icons.add),
                    label: const Text('Añadir artículo')),
              ]),
            ])),
          ]),
        ));
  }
}

class RecipeEditor extends StatefulWidget {
  final MealPlanService service;
  final List<NutritionFood> foods;
  final NutritionRecipe? recipe;
  const RecipeEditor(
      {super.key, required this.service, required this.foods, this.recipe});
  @override
  State<RecipeEditor> createState() => _RecipeEditorState();
}

class _RecipeEditorState extends State<RecipeEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name, _servings, _instructions, _weight;
  late final String _id;
  late List<RecipeIngredient> _ingredients;
  bool _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    final r = widget.recipe;
    _id = r?.id ?? const Uuid().v4();
    _name = TextEditingController(text: r?.name ?? '');
    _servings = TextEditingController(text: r?.servings.toString() ?? '1');
    _instructions = TextEditingController(text: r?.instructions ?? '');
    _weight = TextEditingController(text: r?.cookedWeight?.toString() ?? '');
    _ingredients = [...?r?.ingredients];
  }

  @override
  void dispose() {
    for (final c in [_name, _servings, _instructions, _weight]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _add() async {
    if (widget.foods.isEmpty) {
      setState(() => _error =
          'Crea tus alimentos en Alimentación → Mis alimentos antes de añadir ingredientes.');
      return;
    }
    var food = widget.foods.first;
    final quantity = TextEditingController(text: food.baseQuantity.toString());
    final form = GlobalKey<FormState>();
    final result = await showDialog<RecipeIngredient>(
        context: context,
        builder: (context) => StatefulBuilder(
            builder: (context, update) => AlertDialog(
                    title: const Text('Ingrediente'),
                    content: Form(
                        key: form,
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          DropdownButtonFormField<String>(
                              initialValue: food.id,
                              isExpanded: true,
                              items: widget.foods
                                  .map((f) => DropdownMenuItem(
                                      value: f.id,
                                      child: Text(f.name,
                                          overflow: TextOverflow.ellipsis)))
                                  .toList(),
                              onChanged: (v) => update(() {
                                    food = widget.foods
                                        .firstWhere((f) => f.id == v);
                                    quantity.text =
                                        food.baseQuantity.toString();
                                  })),
                          TextFormField(
                              controller: quantity,
                              decoration: InputDecoration(
                                  labelText: 'Cantidad (${food.unit})'),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              validator: (v) =>
                                  (nutritionNumber(v ?? '') ?? 0) <= 0 ||
                                          (nutritionNumber(v ?? '') ?? 0) >
                                              1000000
                                      ? 'Cantidad inválida'
                                      : null),
                        ])),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Cancelar')),
                      FilledButton(
                          onPressed: () {
                            if (!form.currentState!.validate()) return;
                            final q = nutritionNumber(quantity.text)!;
                            Navigator.pop(
                                context,
                                RecipeIngredient(
                                    name: food.name,
                                    unit: food.unit,
                                    quantity: q,
                                    nutrients: food.forQuantity(q)));
                          },
                          child: const Text('Añadir'))
                    ])));
    quantity.dispose();
    if (result != null && mounted) {
      setState(() {
        _ingredients.add(result);
        _error = null;
      });
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_ingredients.isEmpty || _ingredients.length > 100) {
      setState(() => _error = 'Añade entre 1 y 100 ingredientes.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.saveRecipe(NutritionRecipe(
          id: _id,
          name: _name.text.trim(),
          servings: nutritionNumber(_servings.text)!,
          ingredients: _ingredients,
          instructions: _instructions.text.trim(),
          cookedWeight: _weight.text.trim().isEmpty
              ? null
              : nutritionNumber(_weight.text)));
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() =>
            _error = 'No se pudo guardar. Comprueba los datos y reintenta.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_saving,
      child: Scaffold(
          appBar: AppBar(title: const Text('Receta')),
          body: Form(
              key: _form,
              child: ListView(padding: const EdgeInsets.all(20), children: [
                TextFormField(
                    controller: _name,
                    enabled: !_saving,
                    maxLength: 200,
                    decoration: const InputDecoration(labelText: 'Nombre'),
                    validator: (v) =>
                        v!.trim().isEmpty ? 'Introduce un nombre' : null),
                TextFormField(
                    controller: _servings,
                    enabled: !_saving,
                    decoration: const InputDecoration(
                        labelText: 'Raciones de la receta completa'),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    validator: (v) => (nutritionNumber(v ?? '') ?? 0) <= 0 ||
                            (nutritionNumber(v ?? '') ?? 0) > 10000
                        ? 'Raciones inválidas'
                        : null),
                const SizedBox(height: 12),
                TextFormField(
                    controller: _weight,
                    enabled: !_saving,
                    decoration: const InputDecoration(
                        labelText: 'Peso final cocinado (g, opcional)'),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    validator: (v) => v!.trim().isNotEmpty &&
                            ((nutritionNumber(v) ?? 0) <= 0 ||
                                (nutritionNumber(v) ?? 0) > 1000000)
                        ? 'Peso inválido'
                        : null),
                const SizedBox(height: 16),
                ..._ingredients.asMap().entries.map((e) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(e.value.name),
                    subtitle: Text(
                        '${_fmt(e.value.quantity)} ${e.value.unit} · ${_fmt(e.value.nutrients.calories)} kcal'),
                    trailing: IconButton(
                        tooltip: 'Quitar ingrediente',
                        onPressed: _saving
                            ? null
                            : () =>
                                setState(() => _ingredients.removeAt(e.key)),
                        icon: const Icon(Icons.close)))),
                TextButton.icon(
                    onPressed: _saving ? null : _add,
                    icon: const Icon(Icons.add),
                    label: const Text('Añadir ingrediente')),
                TextFormField(
                    controller: _instructions,
                    enabled: !_saving,
                    maxLines: 5,
                    maxLength: 10000,
                    decoration:
                        const InputDecoration(labelText: 'Preparación')),
                if (_error != null) Text(_error!),
                FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? 'Guardando…' : 'Guardar receta')),
              ]))));
}
