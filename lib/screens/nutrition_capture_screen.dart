import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/services/nutrition_capture_service.dart';
import 'package:lift_cycle/services/nutrition_service.dart';
import 'package:lift_cycle/screens/nutrition_screen.dart';
import 'package:lift_cycle/screens/meal_chat_screen.dart';

class NutritionCaptureScreen extends StatefulWidget {
  final String date;
  const NutritionCaptureScreen({super.key, required this.date});
  @override
  State<NutritionCaptureScreen> createState() => _NutritionCaptureScreenState();
}

class _NutritionCaptureScreenState extends State<NutritionCaptureScreen> {
  final _query = TextEditingController();
  final _capture = NutritionCaptureService();
  List<NutritionFood> _results = [];
  bool _busy = false;
  String? _error;
  bool _searched = false;
  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search({String? barcode}) async {
    if (_busy || (barcode == null && _query.text.trim().isEmpty)) return;
    setState(() {
      _busy = true;
      _error = null;
      _results = [];
      _searched = true;
    });
    try {
      final results = await _capture.search(barcode ?? _query.text.trim(),
          barcode: barcode != null);
      if (mounted) setState(() => _results = results);
    } catch (e) {
      if (mounted) {
        setState(
            () => _error = e is StateError ? e.message : 'No se pudo buscar.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() async {
    final code = await Navigator.push<String>(
        context, MaterialPageRoute(builder: (_) => const _BarcodeScreen()));
    if (code != null && mounted) await _search(barcode: code);
  }

  Future<void> _photo(bool label, ImageSource source) async {
    try {
      final photo = await ImagePicker().pickImage(
          source: source, maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
      if (photo == null || !mounted) return;
      setState(() {
        _busy = true;
        _error = null;
      });
      final result = await _capture.analyze(photo, label: label);
      if (!mounted) return;
      await Navigator.push(
          context,
          MaterialPageRoute<void>(
              builder: (_) => NutritionAiReview(
                  date: widget.date,
                  result: result,
                  source: label ? 'label_ai' : 'photo_ai')));
    } catch (e) {
      if (mounted) {
        setState(() => _error = e is StateError
            ? e.message
            : 'No se pudo abrir o analizar la foto.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _catalog(NutritionFood food) async {
    // Catalog units and values are editable before becoming a reusable food.
    await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => NutritionEditor(
            service: context.read<NutritionService>(),
            date: widget.date,
            food: food,
            catalog: true));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Buscar o escanear')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        TextField(
            controller: _query,
            enabled: !_busy,
            decoration: const InputDecoration(
                labelText: 'Alimento o marca', prefixIcon: Icon(Icons.search)),
            onSubmitted: (_) => _search()),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton(
              onPressed: _busy ? null : () => _search(),
              child: const Text('Buscar')),
          OutlinedButton.icon(
              onPressed: _busy ? null : _scan,
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Código de barras')),
        ]),
        const SizedBox(height: 20),
        Card(
            child: ListTile(
                leading: const Icon(Icons.chat_bubble_outline),
                title: const Text('Contar lo que he comido'),
                subtitle: const Text(
                    'Escríbelo como se lo dirías a alguien y la IA lo anota.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _busy
                    ? null
                    : () async {
                        final saved = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                                builder: (_) =>
                                    MealChatScreen(date: widget.date)));
                        if (saved == true && context.mounted) {
                          Navigator.pop(context);
                        }
                      })),
        const SizedBox(height: 20),
        Text('Registrar con una foto',
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        const Text(
            'La foto se envía a OpenAI para analizarla. Revisa ingredientes y cantidades: el plato es una estimación, la etiqueta se transcribe. No guardamos la foto en tu diario.'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          PopupMenuButton<ImageSource>(
              enabled: !_busy,
              onSelected: (s) => _photo(false, s),
              itemBuilder: (_) => const [
                    PopupMenuItem(
                        value: ImageSource.camera, child: Text('Hacer foto')),
                    PopupMenuItem(
                        value: ImageSource.gallery,
                        child: Text('Elegir de la galería'))
                  ],
              child: const Padding(
                  padding: EdgeInsets.all(12), child: Text('📷 Plato con IA'))),
          PopupMenuButton<ImageSource>(
              enabled: !_busy,
              onSelected: (s) => _photo(true, s),
              itemBuilder: (_) => const [
                    PopupMenuItem(
                        value: ImageSource.camera, child: Text('Hacer foto')),
                    PopupMenuItem(
                        value: ImageSource.gallery,
                        child: Text('Elegir de la galería'))
                  ],
              child: const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Etiqueta nutricional'))),
        ]),
        if (_busy)
          const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator())),
        if (_error != null)
          Text(_error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        const Divider(),
        const Text(
            'Datos de Open Food Facts · ODbL. Revisa la etiqueta y confirma si los valores son por 100 g o 100 ml.'),
        if (_searched && !_busy && _error == null && _results.isEmpty)
          const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Text(
                  'No encontramos productos con todos los macros. Prueba otra búsqueda, una foto de la etiqueta o el registro manual.')),
        ..._results.map((food) => Card(
            child: ListTile(
                title: Text(food.name),
                subtitle: Text(
                    '${food.nutrients.calories.toStringAsFixed(0)} kcal / 100 ${food.unit}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _busy ? null : () => _catalog(food)))),
      ]));
}

class _BarcodeScreen extends StatefulWidget {
  const _BarcodeScreen();
  @override
  State<_BarcodeScreen> createState() => _BarcodeScreenState();
}

class _BarcodeScreenState extends State<_BarcodeScreen> {
  bool _found = false;
  final _code = TextEditingController();
  final _controller = MobileScannerController(formats: [
    BarcodeFormat.ean8,
    BarcodeFormat.ean13,
    BarcodeFormat.upcA,
    BarcodeFormat.upcE
  ]);
  @override
  void dispose() {
    _controller.dispose();
    _code.dispose();
    super.dispose();
  }

  void _finish(String? code) {
    if (_found || code == null || !RegExp(r'^\d{8,14}$').hasMatch(code)) return;
    _found = true;
    Navigator.pop(context, code);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Código de barras')),
      body: Column(children: [
        Expanded(
            child: MobileScanner(
                controller: _controller,
                onDetect: (capture) {
                  for (final barcode in capture.barcodes) {
                    _finish(barcode.rawValue);
                    if (_found) break;
                  }
                },
                errorBuilder: (context, error) => const Center(
                    child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                            'No se puede usar la cámara. Revisa el permiso o introduce el código abajo.'))))),
        Padding(
            padding: const EdgeInsets.all(20),
            child: Column(children: [
              TextField(
                  controller: _code,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'Introducir código manualmente')),
              TextButton(
                  onPressed: () => _finish(_code.text.trim()),
                  child: const Text('Buscar código'))
            ]))
      ]));
}

/// Shared review step for AI estimates (photo, label and chat).
class NutritionAiReview extends StatefulWidget {
  final String date, source;
  final Map<String, dynamic> result;
  const NutritionAiReview(
      {super.key,
      required this.date,
      required this.result,
      required this.source});
  @override
  State<NutritionAiReview> createState() => _NutritionAiReviewState();
}

class _NutritionAiReviewState extends State<NutritionAiReview> {
  late List<NutritionEntry> _items;
  String _meal = nutritionMeals.first;
  bool _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    final meal = widget.result['meal'];
    if (nutritionMeals.contains(meal)) _meal = meal as String;
    _items = (widget.result['items'] as List)
        .map((raw) => NutritionEntry.fromJson({
              ...Map<String, dynamic>.from(raw),
              'id': const Uuid().v4(),
              'date': widget.date,
              'meal': _meal,
              'source': widget.source
            }))
        .toList();
  }

  Future<void> _edit(int index) async {
    await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => NutritionEditor(
            service: context.read<NutritionService>(),
            date: widget.date,
            entry: _items[index],
            onConfirm: (value) async {
              setState(() => _items[index] = value);
            }));
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final entries = _items
          .map((e) => NutritionEntry(
              id: e.id,
              date: e.date,
              meal: _meal,
              name: e.name,
              unit: e.unit,
              quantity: e.quantity,
              nutrients: e.nutrients,
              source: e.source))
          .toList();
      await context.read<NutritionService>().saveEntries(entries);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'No se pudo guardar. Puedes reintentar sin duplicar ingredientes.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_saving,
      child: Scaffold(
          appBar: AppBar(title: const Text('Revisar antes de guardar')),
          body: ListView(padding: const EdgeInsets.all(20), children: [
            Text(widget.result['note'] as String),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
                initialValue: _meal,
                decoration: const InputDecoration(labelText: 'Comida'),
                items: nutritionMeals
                    .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                    .toList(),
                onChanged: _saving ? null : (v) => setState(() => _meal = v!)),
            ..._items.asMap().entries.map((e) => Card(
                child: ListTile(
                    title: Text(e.value.name),
                    subtitle: Text(
                        '${e.value.quantity.toStringAsFixed(1)} ${e.value.unit} · ${e.value.nutrients.calories.toStringAsFixed(0)} kcal\nToca para corregir cantidad y nutrientes'),
                    onTap: _saving ? null : () => _edit(e.key),
                    trailing: IconButton(
                        tooltip: 'Quitar ingrediente',
                        onPressed: _saving
                            ? null
                            : () => setState(() => _items.removeAt(e.key)),
                        icon: const Icon(Icons.close))))),
            if (widget.source != 'chat_ai')
              TextButton.icon(
                  onPressed: _saving
                      ? null
                      : () async {
                          final saved = await Navigator.push<bool>(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => MealChatScreen(
                                          date: widget.date,
                                          initialResult: {
                                            ...widget.result,
                                            'items': _items
                                                .map((e) => {
                                                      'name': e.name,
                                                      'unit': e.unit,
                                                      'quantity': e.quantity,
                                                      ...e.nutrients.toJson(),
                                                    })
                                                .toList(),
                                          })));
                          if (saved == true && context.mounted) {
                            Navigator.pop(context, true);
                          }
                        },
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: const Text('Corregir hablando con la IA')),
            TextButton.icon(
                onPressed: _saving
                    ? null
                    : () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        builder: (_) => NutritionEditor(
                            service: context.read<NutritionService>(),
                            date: widget.date,
                            onConfirm: (entry) async {
                              setState(() => _items.add(entry));
                            })),
                icon: const Icon(Icons.add),
                label: const Text('Añadir ingrediente que falta')),
            if (_items.isEmpty)
              const Text(
                  'No hay alimentos para registrar. Vuelve atrás para probar de nuevo o añade los valores manualmente.'),
            if (_error != null) Text(_error!),
            FilledButton(
                onPressed: _saving || _items.isEmpty ? null : _save,
                child: Text(_saving ? 'Guardando…' : 'Confirmar y registrar')),
          ])));
}
