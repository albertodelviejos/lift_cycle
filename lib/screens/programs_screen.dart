import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:lift_cycle/services/workout_service.dart';
import 'package:lift_cycle/services/program_service.dart';
import 'package:lift_cycle/services/exercise_service.dart';
import 'package:lift_cycle/models/program.dart';
import 'package:lift_cycle/models/session_type.dart';
import 'package:lift_cycle/models/exercise.dart';
import 'package:lift_cycle/screens/exercises_screen.dart' show ExerciseEditorSheet;
import 'package:lift_cycle/supabase/supabase_config.dart';
import 'package:lift_cycle/theme.dart';
import 'package:lift_cycle/widgets/exercise_order_editor.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

String _deleteProgramErrorLabel(Object e) {
  final msg = e.toString();
  if (msg.contains('permission denied') || msg.contains('not allowed')) {
    return 'No permission to delete this program';
  }
  if (msg.contains('foreign key') || msg.contains('violates foreign key')) {
    return 'Program is in use (cannot delete due to linked data)';
  }
  return 'Failed to delete program';
}

class ProgramsScreen extends StatelessWidget {
  const ProgramsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final programService = context.watch<ProgramService>();
    final exerciseService = context.watch<ExerciseService>();
    final programs = programService.programs;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Program'),
      ),
      body: programs.isEmpty
          ? const _EmptyProgramsState()
          : _ProgramsBody(programs: programs, programService: programService, exerciseService: exerciseService),
    );
  }
}

class _ProgramsBody extends StatelessWidget {
  final List<Program> programs;
  final ProgramService programService;
  final ExerciseService exerciseService;

  const _ProgramsBody({required this.programs, required this.programService, required this.exerciseService});

  @override
  Widget build(BuildContext context) {
    final activeProgram = programService.activeProgram ?? programs.first;
    final sessions = programService.getSessionsForProgram(activeProgram.id);
    final nextId = context.watch<WorkoutService>().getNextSessionForProgram(activeProgram, sessions);

    return Stack(
      children: [
        SingleChildScrollView(
          padding: AppSpacing.paddingMd,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(child: Text('Your programs', style: context.textStyles.titleLarge?.semiBold)),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: programs.length,
                  separatorBuilder: (_, __) => const SizedBox(width: AppSpacing.xs),
                  itemBuilder: (context, index) {
                    final p = programs[index];
                    final selected = p.id == activeProgram.id;
                    return GestureDetector(
                      onLongPress: () async {
                        final confirmed = await showModalBottomSheet<bool>(
                          context: context,
                          showDragHandle: true,
                          builder: (_) => _ConfirmDeleteSheet(
                            title: 'Delete program?',
                            message: 'This will permanently delete "${p.name}" and its session templates.',
                            confirmLabel: 'Delete program',
                          ),
                        );
                        if (confirmed != true || !context.mounted) return;
                        try {
                          await context.read<ProgramService>().deleteProgram(p.id);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Program deleted')));
                          }
                        } catch (e) {
                          debugPrint('Failed to delete program: $e');
                          if (context.mounted) {
                            ScaffoldMessenger.of(context)
                                .showSnackBar(SnackBar(content: Text(_deleteProgramErrorLabel(e))));
                          }
                        }
                      },
                      child: ChoiceChip(
                        selected: selected,
                        label: Text(p.name, overflow: TextOverflow.ellipsis),
                        onSelected: (v) async {
                          if (!v || selected) return;
                          try {
                            await programService.setActiveProgram(p.id);
                          } catch (e) {
                            debugPrint('Failed to set active program: $e');
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Failed to switch program')));
                            }
                          }
                        },
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              Row(
                children: [
                  Expanded(child: Text(activeProgram.name, style: context.textStyles.headlineMedium?.bold)),
                  IconButton(
                    tooltip: 'Delete program',
                    onPressed: programs.isEmpty
                        ? null
                        : () async {
                            final confirmed = await showModalBottomSheet<bool>(
                              context: context,
                              showDragHandle: true,
                              builder: (_) => _ConfirmDeleteSheet(
                                title: 'Delete program?',
                                message: 'This will permanently delete "${activeProgram.name}" and its session templates.',
                                confirmLabel: 'Delete program',
                              ),
                            );
                            if (confirmed != true || !context.mounted) return;
                            try {
                              await context.read<ProgramService>().deleteProgram(activeProgram.id);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Program deleted')));
                              }
                            } catch (e) {
                              debugPrint('Failed to delete program: $e');
                              if (context.mounted) {
                                ScaffoldMessenger.of(context)
                                    .showSnackBar(SnackBar(content: Text(_deleteProgramErrorLabel(e))));
                              }
                            }
                          },
                    icon: const Icon(Icons.delete_outline),
                    color: Theme.of(context).colorScheme.error,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '${sessions.length} sessions • ${activeProgram.maxCycles == null ? '∞ cycles' : '${activeProgram.maxCycles} cycles'}',
                style: context.textStyles.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.xl),
              Text('Sessions', style: context.textStyles.titleLarge?.semiBold),
              const SizedBox(height: AppSpacing.md),
              ...sessions.map((session) {
                final exercises = exerciseService.getExercisesByIds(session.exerciseIds);
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: SessionCard(
                    isNext: session.id == nextId,
                    label: session.label,
                    name: session.name,
                    exerciseCount: exercises.length,
                    exercises: exercises.map((e) => e.name).toList(),
                    onEdit: () async {
                      final updated = await showModalBottomSheet<bool>(
                        context: context,
                        isScrollControlled: true,
                        showDragHandle: true,
                        builder: (_) => EditSessionTypeSheet(program: activeProgram, session: session),
                      );
                      if (updated == true && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Session updated')));
                      }
                    },
                    onDelete: () async {
                      final confirmed = await showModalBottomSheet<bool>(
                        context: context,
                        showDragHandle: true,
                        builder: (_) => _ConfirmDeleteSheet(
                          title: 'Delete session?',
                          message: 'This will remove the session template from your program.',
                          confirmLabel: 'Delete',
                        ),
                      );
                      if (confirmed != true || !context.mounted) return;
                      try {
                        await context.read<ProgramService>().deleteSessionTypeFromProgram(program: activeProgram, sessionTypeId: session.id);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Session deleted')));
                        }
                      } catch (e) {
                        debugPrint('Failed to delete session: $e');
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().contains('foreign key') ? 'This session has workout history and cannot be deleted.' : 'Failed to delete session')));
                        }
                      }
                    },
                  ),
                );
              }),
              if (sessions.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Text(
                    'No sessions yet. Add your first session template to start your cycle.',
                    style: context.textStyles.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              const SizedBox(height: 96),
            ],
          ),
        ),
        Positioned(
          right: AppSpacing.md,
          bottom: AppSpacing.md,
          child: FloatingActionButton.extended(
            onPressed: () async {
              final created = await showModalBottomSheet<bool>(
                context: context,
                showDragHandle: true,
                builder: (_) => ProgramActionsSheet(
                  onCreateProgram: () async {
                    final service = context.read<ProgramService>();
                    final created = await showModalBottomSheet<bool>(
                      context: context,
                      isScrollControlled: true,
                      showDragHandle: true,
                      builder: (_) => CreateProgramSheet(programService: service),
                    );
                    return created == true;
                  },
                  onAddSession: () async {
                    final userId = SupabaseConfig.auth.currentUser?.id;
                    if (userId == null) return false;
                    final created = await showModalBottomSheet<bool>(
                      context: context,
                      isScrollControlled: true,
                      showDragHandle: true,
                      builder: (context) => AddSessionTypeSheet(program: activeProgram, existingSessions: sessions),
                    );
                    return created == true;
                  },
                ),
              );

              if (created == true && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Done')));
              }
            },
            icon: const Icon(Icons.add),
            label: const Text('Actions'),
          ),
        ),
      ],
    );
  }
}

class ProgramActionsSheet extends StatelessWidget {
  final Future<bool> Function() onCreateProgram;

  final Future<bool> Function() onAddSession;

  const ProgramActionsSheet({super.key, required this.onCreateProgram, required this.onAddSession});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.auto_awesome, color: theme.colorScheme.primary),
              title: const Text('Create program'),
              subtitle: const Text('Start a new cycle program'),
              onTap: () async {
                final created = await onCreateProgram();
                if (context.mounted) context.pop(created);
              },
            ),
            ListTile(
              leading: Icon(Icons.fitness_center, color: theme.colorScheme.primary),
              title: const Text('Add session'),
              subtitle: const Text('Add a new session template to the cycle'),
              onTap: () async {
                final created = await onAddSession.call();
                if (context.mounted) context.pop(created);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyProgramsState extends StatelessWidget {
  const _EmptyProgramsState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: AppSpacing.paddingLg,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
              child: Icon(Icons.auto_awesome, color: theme.colorScheme.onPrimaryContainer, size: 30),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Create your first program', style: context.textStyles.titleLarge?.semiBold, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'A program contains your cyclical session templates. You can create the program now, then add sessions.'
              '\n\nTip: Start with just names. You can fill exercises later.',
              style: context.textStyles.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton.icon(
              onPressed: () async {
                final service = context.read<ProgramService>();
                final created = await showModalBottomSheet<bool>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (_) => CreateProgramSheet(programService: service),
                );
                if (created == true && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Program created')));
                }
              },
              icon: const Icon(Icons.add),
              label: const Text('Create program'),
            ),
          ],
        ),
      ),
    );
  }
}

class CreateProgramSheet extends StatefulWidget {
  final ProgramService programService;

  const CreateProgramSheet({super.key, required this.programService});

  @override
  State<CreateProgramSheet> createState() => _CreateProgramSheetState();
}

class _CreateProgramSheetState extends State<CreateProgramSheet> {
  final TextEditingController _nameController = TextEditingController(text: 'My Cycle');
  final TextEditingController _cyclesController = TextEditingController();
  bool _isSaving = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _cyclesController.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final userId = SupabaseConfig.auth.currentUser?.id;
    if (userId == null) return;

    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Please enter a program name');
      return;
    }

    final cyclesText = _cyclesController.text.trim();
    final int? maxCycles = cyclesText.isEmpty ? null : int.tryParse(cyclesText);
    if (cyclesText.isNotEmpty && (maxCycles == null || maxCycles <= 0)) {
      setState(() => _error = 'Cycles must be a positive number');
      return;
    }

    setState(() {
      _isSaving = true;
      _error = null;
    });

    try {
      await widget.programService.createProgram(userId: userId, name: name, maxCycles: maxCycles, makeActive: true);
      if (mounted) context.pop(true);
    } catch (e) {
      debugPrint('Create program failed: $e');
      if (!mounted) return;
      setState(() => _error = 'Failed to create program. Please try again.');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: AppSpacing.md,
          right: AppSpacing.md,
          top: AppSpacing.sm,
          bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Create program', style: context.textStyles.titleLarge?.semiBold),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'This will be your active program. Next, add session templates to build your cycle.',
              style: context.textStyles.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.lg),
            TextField(
              controller: _nameController,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(labelText: 'Program name'),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _cyclesController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Max cycles (optional)',
                hintText: 'Leave blank for infinite',
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            const SizedBox(height: AppSpacing.md),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: _error == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: Text(_error!, style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.error)),
                    ),
            ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _isSaving ? null : () => context.pop(false),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: FilledButton(
                    onPressed: _isSaving ? null : _create,
                    child: _isSaving
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Create'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ),
      ),
    );
  }
}

// Cycle sessions are fully dynamic; the UI allows adding as many sessions as needed.

class SessionCard extends StatelessWidget {
  final String label;
  final String name;
  final int exerciseCount;
  final List<String> exercises;
  final bool isNext;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const SessionCard({
    super.key,
    required this.label,
    required this.name,
    required this.exerciseCount,
    required this.exercises,
    this.isNext = false,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: isNext ? theme.colorScheme.primary : theme.colorScheme.outlineVariant, width: isNext ? 1.5 : 1)),
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isNext) Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('UP NEXT', style: context.textStyles.labelSmall?.copyWith(color: theme.colorScheme.primary, letterSpacing: 1.6, fontWeight: FontWeight.w700)),
            ),
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Center(child: Text(label, style: context.textStyles.titleMedium?.bold?.copyWith(color: theme.colorScheme.onPrimaryContainer))),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: context.textStyles.titleMedium?.semiBold, maxLines: 2, overflow: TextOverflow.ellipsis),
                      Text('$exerciseCount exercises', style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                if (onEdit != null)
                  IconButton(
                    tooltip: 'Edit session',
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 20),
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                if (onDelete != null)
                  IconButton(
                    tooltip: 'Delete session',
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline, size: 20),
                    color: theme.colorScheme.error,
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            if (exercises.isEmpty)
              Text(
                'No exercises yet',
                style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              )
            else
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: exercises
                    .map((name) => Chip(
                          label: Text(name, style: context.textStyles.labelSmall),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                          visualDensity: VisualDensity.compact,
                        ))
                    .toList(),
              ),
          ],
        ),
      ),
    );
  }
}

class AddSessionTypeSheet extends StatefulWidget {
  final Program program;

  /// Existing sessions for label availability checks.
  final List<SessionType> existingSessions;

  const AddSessionTypeSheet({super.key, required this.program, required this.existingSessions});

  @override
  State<AddSessionTypeSheet> createState() => _AddSessionTypeSheetState();
}

class EditSessionTypeSheet extends StatefulWidget {
  final Program program;
  final SessionType session;

  const EditSessionTypeSheet({super.key, required this.program, required this.session});

  @override
  State<EditSessionTypeSheet> createState() => _EditSessionTypeSheetState();
}

class _ModalSheetScaffold extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget body;
  final Widget bottomActions;

  const _ModalSheetScaffold({required this.title, required this.subtitle, required this.body, required this.bottomActions});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          return Padding(
            padding: EdgeInsets.only(
              left: AppSpacing.md,
              right: AppSpacing.md,
              top: AppSpacing.sm,
              bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.md,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: constraints.maxHeight),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.textStyles.titleLarge?.semiBold),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    subtitle,
                    style: context.textStyles.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Expanded(
                    child: SingleChildScrollView(
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      child: body,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  bottomActions,
                  const SizedBox(height: AppSpacing.sm),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _EditSessionTypeSheetState extends State<EditSessionTypeSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _labelController;
  late List<String> _exerciseIds;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.session.name);
    _labelController = TextEditingController(text: widget.session.label);
    _exerciseIds = [...widget.session.exerciseIds];
  }

  @override
  void dispose() {
    _nameController.dispose();
    _labelController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final programService = context.read<ProgramService>();
    final name = _nameController.text.trim();
    final label = _labelController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Please enter a name');
      return;
    }
    if (label.isEmpty) {
      setState(() => _error = 'Please enter a label');
      return;
    }

    setState(() {
      _error = null;
      _isSaving = true;
    });

    try {
      final updated = widget.session.copyWith(
        name: name,
        label: label,
        exerciseIds: _exerciseIds,
        updatedAt: DateTime.now(),
      );
      await programService.updateSessionType(updated);
      if (mounted) context.pop(true);
    } catch (e) {
      debugPrint('Edit session failed: $e');
      if (!mounted) return;
      setState(() => _error = 'Failed to save. Please try again.');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _createExerciseAndSelect() async {
    final userId = SupabaseConfig.auth.currentUser?.id;
    if (userId == null) return;

    final created = await showModalBottomSheet<Exercise>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => ExerciseEditorSheet(userId: userId),
    );

    if (!mounted || created == null) return;
    setState(() {
      if (!_exerciseIds.contains(created.id)) _exerciseIds = [..._exerciseIds, created.id];
      _error = null;
    });
  }

  void _toggleExercise(String id) {
    setState(() {
      if (_exerciseIds.contains(id)) {
        _exerciseIds = _exerciseIds.where((x) => x != id).toList();
      } else {
        _exerciseIds = [..._exerciseIds, id];
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final exercises = context.watch<ExerciseService>().exercises;

    return _ModalSheetScaffold(
      title: 'Edit session',
      subtitle: 'Update the session template for this program.',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _nameController,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(labelText: 'Session name'),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                flex: 1,
                child: TextField(
                  controller: _labelController,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(labelText: 'Label'),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(child: Text('Exercises', style: context.textStyles.titleMedium?.semiBold)),
              IconButton(
                tooltip: 'Create exercise',
                onPressed: _isSaving ? null : _createExerciseAndSelect,
                icon: const Icon(Icons.add_circle_outline),
                color: theme.colorScheme.primary,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          ExerciseOrderEditor(
            allExercises: exercises,
            selectedExerciseIds: _exerciseIds,
            onToggle: _isSaving ? (_) {} : _toggleExercise,
            onReorder: _isSaving ? (_) {} : (ids) => setState(() => _exerciseIds = ids),
          ),
          const SizedBox(height: AppSpacing.md),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: _error == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Text(_error!, style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.error)),
                  ),
          ),
        ],
      ),
      bottomActions: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _isSaving ? null : () => context.pop(false),
              child: const Text('Cancel'),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: FilledButton(
              onPressed: _isSaving ? null : _save,
              child: _isSaving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Save'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConfirmDeleteSheet extends StatelessWidget {
  final String title;
  final String message;
  final String confirmLabel;

  const _ConfirmDeleteSheet({required this.title, required this.message, this.confirmLabel = 'Delete'});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: AppSpacing.paddingLg,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: context.textStyles.titleLarge?.semiBold),
            const SizedBox(height: AppSpacing.sm),
            Text(message, style: context.textStyles.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Expanded(child: OutlinedButton(onPressed: () => context.pop(false), child: const Text('Cancel'))),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: FilledButton(
                    onPressed: () => context.pop(true),
                    style: FilledButton.styleFrom(backgroundColor: theme.colorScheme.error),
                    child: Text(confirmLabel, style: TextStyle(color: theme.colorScheme.onError)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AddSessionTypeSheetState extends State<AddSessionTypeSheet> {
  final TextEditingController _nameController = TextEditingController();
  late final TextEditingController _labelController;
  List<String> _exerciseIds = const [];
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final suggested = (widget.existingSessions.length + 1).toString();
    _labelController = TextEditingController(text: suggested);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _labelController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final programService = context.read<ProgramService>();
    final userId = SupabaseConfig.auth.currentUser?.id;
    if (userId == null) return;

    final name = _nameController.text.trim();
    final labelText = _labelController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Please enter a name');
      return;
    }

    final label = labelText.isEmpty ? (widget.existingSessions.length + 1).toString() : labelText;

    setState(() {
      _error = null;
      _isSaving = true;
    });

    try {
      final now = DateTime.now();
      final session = SessionType(
        id: const Uuid().v4(),
        userId: userId,
        programId: widget.program.id,
        name: name,
        label: label,
        exerciseIds: _exerciseIds,
        createdAt: now,
        updatedAt: now,
      );

      await programService.addSessionTypeToProgram(program: widget.program, session: session);
      if (mounted) context.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Failed to save. Please try again.');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _createExerciseAndSelect() async {
    final userId = SupabaseConfig.auth.currentUser?.id;
    if (userId == null) return;

    final created = await showModalBottomSheet<Exercise>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => ExerciseEditorSheet(userId: userId),
    );

    if (!mounted || created == null) return;
    setState(() {
      if (!_exerciseIds.contains(created.id)) _exerciseIds = [..._exerciseIds, created.id];
      _error = null;
    });
  }

  void _toggleExercise(String id) {
    setState(() {
      if (_exerciseIds.contains(id)) {
        _exerciseIds = _exerciseIds.where((x) => x != id).toList();
      } else {
        _exerciseIds = [..._exerciseIds, id];
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final exercises = context.watch<ExerciseService>().exercises;

    return _ModalSheetScaffold(
      title: 'Add session',
      subtitle: 'Create a new session template for this program.',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _nameController,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(labelText: 'Session name (e.g., Upper strength)'),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                flex: 1,
                child: TextField(
                  controller: _labelController,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(labelText: 'Label', hintText: '1, 2, Pull…'),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(child: Text('Exercises', style: context.textStyles.titleMedium?.semiBold)),
              IconButton(
                tooltip: 'Create exercise',
                onPressed: _isSaving ? null : _createExerciseAndSelect,
                icon: const Icon(Icons.add_circle_outline),
                color: theme.colorScheme.primary,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          ExerciseOrderEditor(
            allExercises: exercises,
            selectedExerciseIds: _exerciseIds,
            onToggle: _isSaving ? (_) {} : _toggleExercise,
            onReorder: _isSaving ? (_) {} : (ids) => setState(() => _exerciseIds = ids),
          ),
          const SizedBox(height: AppSpacing.md),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: _error == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Text(_error!, style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.error)),
                  ),
          ),
        ],
      ),
      bottomActions: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _isSaving ? null : () => context.pop(false),
              child: const Text('Cancel'),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: FilledButton(
              onPressed: _isSaving ? null : _save,
              child: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Save'),
            ),
          ),
        ],
      ),
    );
  }
}



