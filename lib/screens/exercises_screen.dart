import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import 'package:lift_cycle/models/exercise.dart';
import 'package:lift_cycle/services/exercise_service.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/theme.dart';

class ExercisesScreen extends StatelessWidget {
  const ExercisesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final user = context.watch<UserService>().currentUser;
    final exerciseService = context.watch<ExerciseService>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Exercises'),
        actions: [
          IconButton(
            tooltip: 'Add exercise',
            icon: const Icon(Icons.add),
            onPressed: user == null
                ? null
                : () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      showDragHandle: true,
                      builder: (_) => ExerciseEditorSheet(userId: user.id),
                    ),
          ),
        ],
      ),
      body: user == null
          ? Center(
              child: Text(
                'Inicia sesión para crear ejercicios.',
                style: context.textStyles.bodyMedium?.withColor(cs.onSurfaceVariant),
              ),
            )
          : RefreshIndicator(
              onRefresh: () => context.read<ExerciseService>().loadExercises(user.id),
              child: ListView(
                padding: AppSpacing.paddingMd,
                children: [
                  if (exerciseService.isLoading) ...[
                    const SizedBox(height: AppSpacing.md),
                    const Center(child: CircularProgressIndicator()),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  if (!exerciseService.isLoading && exerciseService.exercises.isEmpty) ...[
                    const SizedBox(height: AppSpacing.xl),
                    _EmptyExercisesCard(onCreate: () {
                      showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        showDragHandle: true,
                        builder: (_) => ExerciseEditorSheet(userId: user.id),
                      );
                    }),
                  ] else ...[
                    ...exerciseService.exercises.map((e) => _ExerciseListTile(exercise: e)),
                    const SizedBox(height: AppSpacing.xl),
                  ],
                ],
              ),
            ),
      floatingActionButton: user == null
          ? null
          : FloatingActionButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                showDragHandle: true,
                builder: (_) => ExerciseEditorSheet(userId: user.id),
              ),
              backgroundColor: cs.primary,
              child: Icon(Icons.add, color: cs.onPrimary),
            ),
    );
  }
}

class _EmptyExercisesCard extends StatelessWidget {
  final VoidCallback onCreate;
  const _EmptyExercisesCard({required this.onCreate});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: AppSpacing.paddingLg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Crea tu primer ejercicio', style: context.textStyles.titleMedium?.semiBold),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Define sets, rango de reps, RPE, descanso y más. Luego podrás asignarlos a sesiones.',
              style: context.textStyles.bodyMedium?.withColor(cs.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              height: 46,
              child: ElevatedButton.icon(
                onPressed: onCreate,
                icon: Icon(Icons.add_circle_outline, color: cs.onPrimary),
                label: Text('Crear ejercicio', style: TextStyle(color: cs.onPrimary)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExerciseListTile extends StatelessWidget {
  final Exercise exercise;
  const _ExerciseListTile({required this.exercise});

  Future<bool> _confirmDelete(BuildContext context) async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => _ConfirmDeleteSheet(title: 'Eliminar "${exercise.name}"?'),
    );
    return confirmed ?? false;
  }

  Future<bool> _delete(BuildContext context, {required String? userId}) async {
    try {
      await context.read<ExerciseService>().deleteExercise(exercise.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ejercicio eliminado: ${exercise.name}')),
        );
      }
      return true;
    } catch (e) {
      debugPrint('Delete exercise error: $e');
      if (context.mounted) {
        final msg = e.toString().toLowerCase();
        final isFk = msg.contains('foreign key') || msg.contains('violates foreign key') || msg.contains('23503');
        final isRls = msg.contains('permission') || msg.contains('rls') || msg.contains('row-level') || msg.contains('42501');
        final text = isFk
            ? 'No se puede eliminar un ejercicio con historial de entrenamientos.'
            : isRls
                ? 'No se pudo eliminar por permisos (RLS).'
                : 'No se pudo eliminar.';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
        if (userId != null) await context.read<ExerciseService>().loadExercises(userId);
      }
      return false;
    }
  }

  String _subtitle() {
    final parts = <String>[];
    if ((exercise.workingSets ?? 0) > 0) parts.add('${exercise.workingSets} working');
    if ((exercise.warmupSets ?? 0) > 0) parts.add('${exercise.warmupSets} warm-up');
    if (exercise.repsMin != null || exercise.repsMax != null) {
      final min = exercise.repsMin?.toString() ?? '—';
      final max = exercise.repsMax?.toString() ?? '—';
      parts.add('reps $min-$max');
    }
    if (exercise.restSeconds != null) parts.add('rest ${exercise.restSeconds}s');
    if (parts.isEmpty) return exercise.muscleGroup;
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final userId = context.read<UserService>().currentUser?.id;
    return Dismissible(
      key: ValueKey('exercise-${exercise.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        decoration: BoxDecoration(
          color: cs.errorContainer,
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        padding: AppSpacing.paddingMd,
        alignment: Alignment.centerRight,
        child: Icon(Icons.delete_outline, color: cs.onErrorContainer),
      ),
      confirmDismiss: (_) async {
        if (!await _confirmDelete(context) || !context.mounted) return false;
        return _delete(context, userId: userId);
      },
      child: Card(
        child: ListTile(
          title: Text(exercise.name),
          subtitle: Text(_subtitle(), maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: userId == null
              ? Icon(Icons.chevron_right, color: cs.onSurfaceVariant)
              : PopupMenuButton<_ExerciseRowAction>(
                  tooltip: 'Acciones',
                  icon: Icon(Icons.more_horiz, color: cs.onSurfaceVariant),
                  onSelected: (action) async {
                    if (action == _ExerciseRowAction.edit) {
                      await showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        showDragHandle: true,
                        builder: (_) => ExerciseEditorSheet(userId: userId, existing: exercise),
                      );
                    } else if (action == _ExerciseRowAction.delete) {
                      final ok = await _confirmDelete(context);
                      if (!ok || !context.mounted) return;
                      await _delete(context, userId: userId);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: _ExerciseRowAction.edit, child: Text('Editar')),
                    PopupMenuItem(value: _ExerciseRowAction.delete, child: Text('Eliminar')),
                  ],
                ),
          onTap: userId == null
              ? null
              : () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    showDragHandle: true,
                    builder: (_) => ExerciseEditorSheet(userId: userId, existing: exercise),
                  ),
        ),
      ),
    );
  }
}

enum _ExerciseRowAction { edit, delete }

class _ConfirmDeleteSheet extends StatelessWidget {
  final String title;
  const _ConfirmDeleteSheet({required this.title});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: AppSpacing.paddingLg,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: context.textStyles.titleMedium?.semiBold),
          const SizedBox(height: AppSpacing.sm),
          Text('Esta acción no se puede deshacer.', style: context.textStyles.bodyMedium?.withColor(cs.onSurfaceVariant)),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => context.pop(false),
                  child: const Text('Cancelar'),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: cs.error),
                  onPressed: () => context.pop(true),
                  child: Text('Eliminar', style: TextStyle(color: cs.onError)),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
      ),
    );
  }
}

class ExerciseEditorSheet extends StatefulWidget {
  final String userId;
  final Exercise? existing;
  const ExerciseEditorSheet({super.key, required this.userId, this.existing});

  @override
  State<ExerciseEditorSheet> createState() => _ExerciseEditorSheetState();
}

class _ExerciseEditorSheetState extends State<ExerciseEditorSheet> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _name;
  late final TextEditingController _muscleGroup;
  late final TextEditingController _equipment;
  late final TextEditingController _videoUrl;
  late final TextEditingController _lastSetTechnique;
  late final TextEditingController _warmupSets;
  late final TextEditingController _workingSets;
  late final TextEditingController _repsMin;
  late final TextEditingController _repsMax;
  late final TextEditingController _earlyRpe;
  late final TextEditingController _lastRpe;
  late final TextEditingController _restSeconds;
  late final TextEditingController _notes;

  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.name ?? '');
    _muscleGroup = TextEditingController(text: e?.muscleGroup ?? 'General');
    _equipment = TextEditingController(text: e?.equipment ?? '');
    _videoUrl = TextEditingController(text: e?.videoUrl ?? '');
    _lastSetTechnique = TextEditingController(text: e?.lastSetIntensityTechnique ?? '');
    _warmupSets = TextEditingController(text: e?.warmupSets?.toString() ?? '');
    _workingSets = TextEditingController(text: e?.workingSets?.toString() ?? '');
    _repsMin = TextEditingController(text: e?.repsMin?.toString() ?? '');
    _repsMax = TextEditingController(text: e?.repsMax?.toString() ?? '');
    _earlyRpe = TextEditingController(text: e?.earlySetRpe?.toString() ?? '');
    _lastRpe = TextEditingController(text: e?.lastSetRpe?.toString() ?? '');
    _restSeconds = TextEditingController(text: e?.restSeconds?.toString() ?? '');
    _notes = TextEditingController(text: e?.notes ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _muscleGroup.dispose();
    _equipment.dispose();
    _videoUrl.dispose();
    _lastSetTechnique.dispose();
    _warmupSets.dispose();
    _workingSets.dispose();
    _repsMin.dispose();
    _repsMax.dispose();
    _earlyRpe.dispose();
    _lastRpe.dispose();
    _restSeconds.dispose();
    _notes.dispose();
    super.dispose();
  }

  int? _tryInt(String v) {
    final t = v.trim();
    if (t.isEmpty) return null;
    return int.tryParse(t);
  }

  double? _tryDouble(String v) {
    final t = v.trim();
    if (t.isEmpty) return null;
    return double.tryParse(t);
  }

  List<String> _notPersistedFields(Exercise intended, Exercise stored) {
    final missing = <String>[];
    if (intended.videoUrl != null && stored.videoUrl == null) missing.add('video_url');
    if (intended.lastSetIntensityTechnique != null && stored.lastSetIntensityTechnique == null) {
      missing.add('last_set_intensity_technique');
    }
    if (intended.warmupSets != null && stored.warmupSets == null) missing.add('warmup_sets');
    if (intended.workingSets != null && stored.workingSets == null) missing.add('working_sets');
    if (intended.repsMin != null && stored.repsMin == null) missing.add('reps_min');
    if (intended.repsMax != null && stored.repsMax == null) missing.add('reps_max');
    if (intended.earlySetRpe != null && stored.earlySetRpe == null) missing.add('early_set_rpe');
    if (intended.lastSetRpe != null && stored.lastSetRpe == null) missing.add('last_set_rpe');
    if (intended.restSeconds != null && stored.restSeconds == null) missing.add('rest_seconds');
    if (intended.notes != null && stored.notes == null) missing.add('notes');
    return missing;
  }

  Future<void> _save() async {
    if (_saving) return;
    final ok = _formKey.currentState?.validate() ?? false;
    if (!ok) return;

    final now = DateTime.now();
    final uuid = const Uuid();
    final id = widget.existing?.id ?? uuid.v4();
    final createdAt = widget.existing?.createdAt ?? now;
    final exercise = Exercise(
      id: id,
      userId: widget.userId,
      name: _name.text.trim(),
      muscleGroup: _muscleGroup.text.trim().isEmpty ? 'General' : _muscleGroup.text.trim(),
      equipment: _equipment.text.trim().isEmpty ? null : _equipment.text.trim(),
      videoUrl: _videoUrl.text.trim().isEmpty ? null : _videoUrl.text.trim(),
      lastSetIntensityTechnique: _lastSetTechnique.text.trim().isEmpty ? null : _lastSetTechnique.text.trim(),
      warmupSets: _tryInt(_warmupSets.text),
      workingSets: _tryInt(_workingSets.text),
      repsMin: _tryInt(_repsMin.text),
      repsMax: _tryInt(_repsMax.text),
      earlySetRpe: _tryDouble(_earlyRpe.text),
      lastSetRpe: _tryDouble(_lastRpe.text),
      restSeconds: _tryInt(_restSeconds.text),
      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      createdAt: createdAt,
      updatedAt: now,
    );

    setState(() => _saving = true);
    try {
      final service = context.read<ExerciseService>();
      Exercise stored;
      if (widget.existing == null) {
        stored = await service.addExercise(exercise);
      } else {
        stored = await service.updateExercise(exercise);
      }

      final missing = _notPersistedFields(exercise, stored);
      if (missing.isNotEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Aviso: algunos campos no se guardaron en Supabase (faltan columnas en la tabla "exercises"): ${missing.join(', ')}',
            ),
            duration: const Duration(seconds: 5),
          ),
        );
      }
      if (mounted) context.pop(stored);
    } catch (e) {
      debugPrint('Save exercise error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo guardar el ejercicio. Revisa Supabase/columnas.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteExisting() async {
    if (widget.existing == null || _saving) return;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (_) => _ConfirmDeleteSheet(title: 'Eliminar "${widget.existing!.name}"?'),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await context.read<ExerciseService>().deleteExercise(widget.existing!.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ejercicio eliminado: ${widget.existing!.name}')),
        );
        context.pop(true);
      }
    } catch (e) {
      debugPrint('Delete exercise (editor) error: $e');
      if (mounted) {
        final msg = e.toString().toLowerCase();
        final isFk = msg.contains('foreign key') || msg.contains('violates foreign key') || msg.contains('23503');
        final isRls = msg.contains('permission') || msg.contains('rls') || msg.contains('row-level') || msg.contains('42501');
        final text = isFk
            ? 'No se puede eliminar un ejercicio con historial de entrenamientos.'
            : isRls
                ? 'No se pudo eliminar por permisos (RLS).'
                : 'No se pudo eliminar.';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isEditing = widget.existing != null;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return AnimatedPadding(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SingleChildScrollView(
        padding: AppSpacing.paddingLg,
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(isEditing ? 'Edit exercise' : 'New exercise', style: context.textStyles.titleLarge?.semiBold),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Estos datos se usarán como “plantilla” al agregar el ejercicio a una sesión.',
                style: context.textStyles.bodySmall?.withColor(cs.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.lg),
              TextFormField(
                controller: _name,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Nombre', prefixIcon: Icon(Icons.drive_file_rename_outline)),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'El nombre es obligatorio' : null,
              ),
              const SizedBox(height: AppSpacing.md),
              _TwoColRow(
                left: TextFormField(
                  controller: _muscleGroup,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Muscle group', prefixIcon: Icon(Icons.grid_view_outlined)),
                ),
                right: TextFormField(
                  controller: _equipment,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Equipment', prefixIcon: Icon(Icons.handyman_outlined)),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _videoUrl,
                textInputAction: TextInputAction.next,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(labelText: 'Video URL', prefixIcon: Icon(Icons.ondemand_video_outlined)),
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _lastSetTechnique,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Last-Set Intensity Technique',
                  prefixIcon: Icon(Icons.bolt_outlined),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              _TwoColRow(
                left: TextFormField(
                  controller: _warmupSets,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Warm-up sets', prefixIcon: Icon(Icons.local_fire_department_outlined)),
                  validator: (v) {
                    final n = _tryInt(v ?? '');
                    if ((v ?? '').trim().isEmpty) return null;
                    if (n == null || n < 0) return 'Número inválido';
                    return null;
                  },
                ),
                right: TextFormField(
                  controller: _workingSets,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Working sets', prefixIcon: Icon(Icons.fitness_center_outlined)),
                  validator: (v) {
                    final t = (v ?? '').trim();
                    if (t.isEmpty) return 'Obligatorio';
                    final n = _tryInt(t);
                    if (n == null || n <= 0) return 'Debe ser > 0';
                    return null;
                  },
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _TwoColRow(
                left: TextFormField(
                  controller: _repsMin,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Reps min', prefixIcon: Icon(Icons.exposure_minus_1_outlined)),
                  validator: (v) {
                    final n = _tryInt(v ?? '');
                    if ((v ?? '').trim().isEmpty) return null;
                    if (n == null || n <= 0) return 'Inválido';
                    return null;
                  },
                ),
                right: TextFormField(
                  controller: _repsMax,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Reps max', prefixIcon: Icon(Icons.exposure_plus_1_outlined)),
                  validator: (v) {
                    final n = _tryInt(v ?? '');
                    if ((v ?? '').trim().isEmpty) return null;
                    if (n == null || n <= 0) return 'Inválido';
                    final min = _tryInt(_repsMin.text);
                    if (min != null && n < min) return 'Debe ser ≥ min';
                    return null;
                  },
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _TwoColRow(
                left: TextFormField(
                  controller: _earlyRpe,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Early set RPE', prefixIcon: Icon(Icons.trending_up_outlined)),
                  validator: (v) {
                    final t = (v ?? '').trim();
                    if (t.isEmpty) return null;
                    final n = _tryDouble(t);
                    if (n == null || n < 0 || n > 10) return '0-10';
                    return null;
                  },
                ),
                right: TextFormField(
                  controller: _lastRpe,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Last set RPE', prefixIcon: Icon(Icons.trending_down_outlined)),
                  validator: (v) {
                    final t = (v ?? '').trim();
                    if (t.isEmpty) return null;
                    final n = _tryDouble(t);
                    if (n == null || n < 0 || n > 10) return '0-10';
                    return null;
                  },
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _restSeconds,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Rest (seconds)', prefixIcon: Icon(Icons.timer_outlined)),
                validator: (v) {
                  final t = (v ?? '').trim();
                  if (t.isEmpty) return null;
                  final n = _tryInt(t);
                  if (n == null || n < 0) return 'Número inválido';
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _notes,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Notes', prefixIcon: Icon(Icons.notes_outlined), alignLabelWithHint: true),
              ),
              const SizedBox(height: AppSpacing.lg),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: cs.onPrimary))
                      : Icon(Icons.save_outlined, color: cs.onPrimary),
                  label: Text(_saving ? 'Guardando...' : 'Guardar', style: TextStyle(color: cs.onPrimary)),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              if (isEditing) ...[
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: _saving ? null : _deleteExisting,
                    icon: Icon(Icons.delete_outline, color: cs.error),
                    label: Text('Eliminar ejercicio', style: TextStyle(color: cs.error)),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (kIsWeb)
                Text(
                  'Tip: si usas YouTube, pega el link completo. Luego puedes abrirlo desde el detalle del ejercicio (próximo paso).',
                  style: context.textStyles.bodySmall?.withColor(cs.onSurfaceVariant),
                ),
              const SizedBox(height: AppSpacing.sm),
            ],
          ),
        ),
      ),
    );
  }
}

class _TwoColRow extends StatelessWidget {
  final Widget left;
  final Widget right;
  const _TwoColRow({required this.left, required this.right});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: left),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: right),
      ],
    );
  }
}
