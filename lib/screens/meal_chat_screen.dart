import 'package:flutter/material.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/screens/nutrition_capture_screen.dart';
import 'package:lift_cycle/services/nutrition_capture_service.dart';

/// Log food by describing it: the assistant keeps the full list up to date
/// with each correction, and nothing is saved until the review is confirmed.
class MealChatScreen extends StatefulWidget {
  final String date;
  final NutritionCaptureService? service;

  /// A photo estimate to refine by chatting ("it was 200 g", "remove the bread").
  final Map<String, dynamic>? initialResult;
  const MealChatScreen(
      {super.key, required this.date, this.service, this.initialResult});
  @override
  State<MealChatScreen> createState() => _MealChatScreenState();
}

class _MealChatScreenState extends State<MealChatScreen> {
  late final NutritionCaptureService _capture =
      widget.service ?? NutritionCaptureService();
  final _message = TextEditingController();
  final _scroll = ScrollController();
  final List<Map<String, String>> _messages = [];
  Map<String, dynamic>? _result;
  bool _busy = false;
  String? _error;

  static const _examples = [
    'For breakfast I had a latte and toast with olive oil',
    'For lunch I had lentil stew with chorizo and an apple',
    'As a snack, a Greek yogurt and a handful of walnuts',
  ];

  @override
  void initState() {
    super.initState();
    final initial = widget.initialResult;
    if (initial != null) {
      final items = (initial['items'] as List).map((raw) {
        final item = raw as Map;
        return '${item['name']} (${item['quantity']} ${unitLabel(item['unit'] as String)})';
      }).join(', ');
      final note = (initial['note'] as String? ?? '').trim();
      final text = 'From the photo I estimated: $items. $note';
      _messages.add({
        'role': 'assistant',
        'text': text.length > 1900 ? text.substring(0, 1900) : text
      });
      _result = initial;
    }
  }

  @override
  void dispose() {
    _message.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _message.text).trim();
    if (_busy || text.isEmpty) return;
    if (_messages.length >= 19) {
      setState(() => _error =
          'This conversation is too long. Review what\'s logged or start over.');
      return;
    }
    setState(() {
      _messages.add({'role': 'user', 'text': text});
      _message.clear();
      _busy = true;
      _error = null;
    });
    _scrollDown();
    try {
      final result = await _capture.chat(_messages);
      if (!mounted) return;
      setState(() {
        _messages.add({'role': 'assistant', 'text': result['reply'] as String});
        _result = result;
      });
    } catch (e) {
      if (!mounted) return;
      // Give the text back so a retry does not require retyping it.
      setState(() {
        _messages.removeLast();
        _message.text = text;
        _error = e is StateError
            ? e.message
            : 'Couldn\'t understand the message. Try again.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
      _scrollDown();
    }
  }

  void _scrollDown() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut);
        }
      });

  Future<void> _review() async {
    final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
            builder: (_) => NutritionAiReview(
                date: widget.date, result: _result!, source: 'chat_ai')));
    if (saved == true && mounted) Navigator.pop(context, true);
  }

  void _restart() => setState(() {
        _messages.clear();
        _result = null;
        _error = null;
      });

  List get _items => (_result?['items'] as List?) ?? const [];

  Widget _bubble(Map<String, String> message) {
    final user = message['role'] == 'user';
    final colors = Theme.of(context).colorScheme;
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Align(
            alignment: user ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
                constraints: const BoxConstraints(maxWidth: 520),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                    color: user
                        ? colors.primaryContainer
                        : colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(16)),
                child: SelectableText(message['text']!))));
  }

  Widget _summary() {
    final kcal = _items.fold<double>(
        0, (sum, item) => sum + ((item as Map)['calories'] as num).toDouble());
    return Card(
        margin: const EdgeInsets.only(top: 8),
        child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('What I\'ll log · ${kcal.toStringAsFixed(0)} kcal',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 6),
                  for (final raw in _items)
                    Text(
                        '• ${raw['name']} — ${(raw['quantity'] as num).toStringAsFixed((raw['quantity'] as num) % 1 == 0 ? 0 : 1)} ${unitLabel(raw['unit'] as String)} · ${(raw['calories'] as num).toStringAsFixed(0)} kcal'),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                      onPressed: _busy ? null : _review,
                      icon: const Icon(Icons.check),
                      label: const Text('Review and log')),
                  const SizedBox(height: 4),
                  const Text(
                      'Something off? Say so below: “it was 200 g”, “remove the bread”, “add a coffee”.',
                      textAlign: TextAlign.center),
                ])));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Describe what I ate'), actions: [
        if (_messages.isNotEmpty)
          IconButton(
              tooltip: 'Start over',
              onPressed: _busy ? null : _restart,
              icon: const Icon(Icons.refresh))
      ]),
      body: SafeArea(
          child: Column(children: [
        Expanded(
            child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.all(16),
                children: [
              if (_messages.isEmpty) ...[
                Text('Tell me what you ate and I\'ll log it for you.',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                const Text(
                    'The more detail (amounts, how it was cooked), the better the estimate. You can also dictate with the keyboard mic. Your message is sent to OpenAI to interpret it, and you always review before saving.'),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final example in _examples)
                    ActionChip(
                        label: Text(example),
                        onPressed: _busy ? null : () => _send(example)),
                ]),
              ],
              for (final message in _messages) _bubble(message),
              if (_busy)
                const Padding(
                    padding: EdgeInsets.all(12),
                    child: Row(children: [
                      SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2)),
                      SizedBox(width: 12),
                      Text('Calculating…'),
                    ])),
              if (!_busy && _items.isNotEmpty) _summary(),
            ])),
        if (_error != null)
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(_error!,
                  style:
                      TextStyle(color: Theme.of(context).colorScheme.error))),
        Padding(
            padding: const EdgeInsets.all(12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                  child: TextField(
                      controller: _message,
                      enabled: !_busy,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 2000,
                      textCapitalization: TextCapitalization.sentences,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                          hintText: _messages.isEmpty
                              ? 'I ate…'
                              : 'Correct or add something…',
                          counterText: ''))),
              const SizedBox(width: 8),
              IconButton.filled(
                  tooltip: 'Send',
                  onPressed: _busy ? null : () => _send(),
                  icon: const Icon(Icons.send))
            ])),
      ])));
}
