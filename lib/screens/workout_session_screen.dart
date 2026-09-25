import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/services/program_service.dart';
import 'package:lift_cycle/services/exercise_service.dart';
import 'package:lift_cycle/services/workout_service.dart';
import 'dart:async';
import 'package:lift_cycle/services/rest_timer_service.dart';
import 'package:lift_cycle/services/watch_bridge.dart';
import 'package:lift_cycle/models/workout_log.dart';
import 'package:lift_cycle/models/set_log.dart';
import 'package:lift_cycle/theme.dart';
import 'package:lift_cycle/widgets/in_app_webview_sheet.dart';
import 'package:lift_cycle/widgets/youtube_inline_player.dart';

class WorkoutSessionScreen extends StatefulWidget {
  final String sessionTypeId;

  const WorkoutSessionScreen({super.key, required this.sessionTypeId});

  @override
  State<WorkoutSessionScreen> createState() => _WorkoutSessionScreenState();
}

class _WorkoutSessionScreenState extends State<WorkoutSessionScreen> {
  WorkoutLog? _currentWorkout;
  final Map<String, List<SetLog>> _exerciseSets = {};
  // Previous workout values for this exact exercise, used as UI hints (not prefilled values).
  final Map<String, List<SetLog?>> _exerciseSetHints = {};
  bool _isLoading = true;
  bool _isSaving = false;
  bool _workoutUsesKg = true;
  String? _loadError;

  int _defaultSetCountForExercise(dynamic exercise) {
    final warmup = (exercise.warmupSets as int?) ?? 0;
    final working = (exercise.workingSets as int?) ?? 0;
    final total = warmup + working;
    // If the template is missing (nulls or zeros) we still need at least 1 row
    // so the workout screen is never “empty”.
    if (total <= 0) return 1;
    return total;
  }

  StreamSubscription<WatchEvent>? _watchSub;

  @override
  void initState() {
    super.initState();
    _watchSub = WatchBridge.instance.events.listen(_onWatchEvent);
    RestTimerService.instance.addListener(_publishWatch);
    _initializeWorkout();
  }

  @override
  void dispose() {
    _watchSub?.cancel();
    RestTimerService.instance.removeListener(_publishWatch);
    WatchBridge.instance.clear();
    super.dispose();
  }

  /// The set the watch should show: the first one without weight and reps.
  void _publishWatch() {
    final workout = _currentWorkout;
    if (!mounted || workout == null) return;
    final session = context.read<ProgramService>().getSessionTypeById(widget.sessionTypeId);
    if (session == null) return;
    final exercises = context.read<ExerciseService>().getExercisesByIds(session.exerciseIds);
    final all = _exerciseSets.values.expand((v) => v).toList();
    Map<String, Object?>? current;
    for (final exercise in exercises) {
      final sets = _exerciseSets[exercise.id] ?? const <SetLog>[];
      final index = sets.indexWhere((s) => !_done(s));
      if (index == -1) continue;
      final hints = _exerciseSetHints[exercise.id] ?? const <SetLog?>[];
      final hint = index < hints.length ? hints[index] : null;
      final warmup = exercise.warmupSets ?? 0;
      final isWarmup = warmup > 0 && index < warmup;
      current = {
        'id': exercise.id,
        'name': exercise.name,
        'setId': sets[index].id,
        'setNumber': index + 1,
        'totalSets': sets.length,
        'isWarmup': isWarmup,
        'previousWeight': (hint?.weight ?? 0) > 0 ? hint!.weight : null,
        'previousReps': (hint?.reps ?? 0) > 0 ? hint!.reps : null,
        'suggestedWeight': isWarmup
            ? null
            : suggestedWeight(
                previousWorking: hints.skip(warmup).whereType<SetLog>().toList(),
                repsMax: exercise.repsMax,
                useKg: _workoutUsesKg),
        'repsMin': exercise.repsMin,
      };
      break;
    }
    final rest = RestTimerService.instance.endsAt;
    WatchBridge.instance.publish({
      'active': true,
      'workoutId': workout.id,
      'session': session.name,
      'unit': _workoutUsesKg ? 'kg' : 'lb',
      'done': all.where(_done).length,
      'total': all.length,
      'restEndsAt': rest == null ? 0 : rest.millisecondsSinceEpoch / 1000,
      'exercise': current,
    });
  }

  void _onWatchEvent(WatchEvent event) {
    if (event.workoutId != _currentWorkout?.id) return;
    if (event.type == 'skipRest') {
      RestTimerService.instance.skip();
      return;
    }
    if (event.type != 'completeSet') return;
    final weight = event.weight, reps = event.reps;
    final sets = _exerciseSets[event.exerciseId];
    final set = sets?.where((s) => s.id == event.setId).firstOrNull;
    if (set == null || weight == null || reps == null || weight <= 0 || reps <= 0) return;
    _updateSet(event.exerciseId!,
        set.copyWith(weight: weight, reps: reps, updatedAt: DateTime.now()));
  }

  Future<void> _initializeWorkout() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }

    try {
      final userService = context.read<UserService>();
      final programService = context.read<ProgramService>();
      final workoutService = context.read<WorkoutService>();
      final exerciseService = context.read<ExerciseService>();

      final user = userService.currentUser;
      if (user == null) {
        throw 'No user loaded. Please log in again.';
      }

      final session = programService.getSessionTypeById(widget.sessionTypeId);
      if (session == null) {
        throw 'Session not found (id: ${widget.sessionTypeId}).';
      }

      debugPrint('WorkoutSessionScreen: starting workout for sessionTypeId=${session.id} programId=${session.programId}');

      // Resume an unfinished session of this type (app closed, battery died...).
      final draft = await workoutService.loadDraft(user.id, session.id);
      final workout = draft?.workout ??
          await workoutService.startWorkout(
              userId: user.id, sessionTypeId: session.id, programId: session.programId);

      // Pre-populate set rows.
      // Rule: the number of sets comes from the Exercise template (warmup + working)
      // and should not be user-editable in the workout view.
      _exerciseSets.clear();
      _exerciseSetHints.clear();

      // The workout view depends on exercise templates being loaded.
      // If the user just logged in, it's possible the services haven't finished
      // loading yet. Ensure we have the needed exercises before building sets.
      var exercises = exerciseService.getExercisesByIds(session.exerciseIds);
      if (session.exerciseIds.isNotEmpty && exercises.length < session.exerciseIds.length) {
        await exerciseService.loadExercises(user.id);
        exercises = exerciseService.getExercisesByIds(session.exerciseIds);
      }

      for (final exercise in exercises) {
        final defaultCount = _defaultSetCountForExercise(exercise);
        final suggestedSets = workoutService.getSuggestedSetsForExercise(session.id, exercise.id);

        debugPrint(
          'WorkoutSessionScreen: prefill sets for exerciseId=${exercise.id} name="${exercise.name}" warmup=${exercise.warmupSets} working=${exercise.workingSets} defaultCount=$defaultCount suggested=${suggestedSets.length}',
        );

        // We show the previous session's values as hints, but we DO NOT prefill
        // the current workout values.
        final hints = <SetLog?>[];
        if (defaultCount > 0) {
          final clamped = suggestedSets.take(defaultCount).toList();
          hints.addAll(clamped);
          // If the template has more sets than history, reuse the last known set as a hint.
          final lastHint = clamped.isNotEmpty ? clamped.last : null;
          while (hints.length < defaultCount) {
            hints.add(lastHint);
          }
        } else {
          hints.addAll(suggestedSets);
        }

        final base = <SetLog>[];
        for (int i = 0; i < (defaultCount > 0 ? defaultCount : 1); i++) {
          final hint = i < hints.length ? hints[i] : null;
          base.add(
            SetLog(
              id: const Uuid().v4(),
              workoutLogId: workout.id,
              exerciseId: exercise.id,
              setNumber: i + 1,
              weight: 0,
              reps: 0,
              rpe: hint?.rpe,
              restSeconds: hint?.restSeconds ?? exercise.restSeconds,
              notes: hint?.notes,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
            ),
          );
        }

        // Ensure sequential numbering.
        for (int i = 0; i < base.length; i++) {
          base[i] = base[i].copyWith(setNumber: i + 1);
        }

        final saved = draft?.sets[exercise.id];
        _exerciseSets[exercise.id] =
            saved != null && saved.length == base.length ? saved : base;
        _exerciseSetHints[exercise.id] = hints;
      }

      // If the session references exercises that are missing from cache/DB,
      // still allow the workout to start, but surface a helpful debug log.
      final missingCount = session.exerciseIds.length - exercises.length;
      if (missingCount > 0) {
        debugPrint('WorkoutSessionScreen: $missingCount exercise(s) referenced by session but not found in ExerciseService cache.');
      }

      if (!mounted) return;
      setState(() {
        _currentWorkout = workout;
        _workoutUsesKg = user.useKg;
        _isLoading = false;
        _loadError = null;
      });
      _publishWatch();
      if (draft != null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Unfinished session restored.')));
      }
    } catch (e, st) {
      debugPrint('WorkoutSessionScreen: failed to initialize workout: $e');
      debugPrint('$st');
      if (!mounted) return;
      setState(() {
        _currentWorkout = null;
        _isLoading = false;
        _loadError = e.toString();
      });
    }
  }

  Future<void> _completeWorkout() async {
    // Ensure keyboard is dismissed before attempting to complete.
    FocusManager.instance.primaryFocus?.unfocus();
    if (_currentWorkout == null || _isSaving) return;

    final workoutService = context.read<WorkoutService>();

    final allSets = _exerciseSets.values.expand((v) => v).toList();
    final validSets = allSets.where((s) => s.weight > 0 && s.weight.isFinite && s.reps > 0).toList();

    if (validSets.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one set (weight + reps) before completing.')),
      );
      return;
    }

    if (validSets.length < allSets.length) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Incomplete sets'),
          content: Text(
            'You filled ${validSets.length} of ${allSets.length} sets. Save only the completed sets and finish the workout?',
          ),
          actions: [
            TextButton(onPressed: () => context.pop(false), child: const Text('Keep editing')),
            FilledButton(onPressed: () => context.pop(true), child: const Text('Save & finish')),
          ],
        ),
      );
      if (proceed != true) return;
    }

    if (!mounted || _isSaving) return;
    setState(() => _isSaving = true);
    try {
      final synced = await workoutService.completeWorkout(
        _currentWorkout!, sets: validSets, useKg: _workoutUsesKg,
      );
      await workoutService.clearDraft(_currentWorkout!.userId, _currentWorkout!.sessionTypeId);
      await RestTimerService.instance.skip();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(synced
            ? 'Workout completed! 🎉'
            : 'Workout saved on this phone. It will upload when you are back online.')),
      );
      context.go('/');
    } catch (e, st) {
      debugPrint('WorkoutSessionScreen: failed to complete workout: $e');
      debugPrint('$st');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().contains('units_changed')
            ? 'Weight units changed. Switch back to the original units before saving.'
            : 'Could not save workout. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  static bool _done(SetLog s) => s.weight > 0 && s.weight.isFinite && s.reps > 0;

  void _updateSet(String exerciseId, SetLog updatedSet) {
    SetLog? previous;
    setState(() {
      final sets = _exerciseSets[exerciseId] ?? [];
      final index = sets.indexWhere((s) => s.id == updatedSet.id);
      if (index != -1) {
        previous = sets[index];
        sets[index] = updatedSet;
      }
    });
    final workout = _currentWorkout;
    if (workout != null) {
      context.read<WorkoutService>().saveDraft(workout, _exerciseSets);
    }
    _publishWatch();
    // Start resting the moment a set gets both weight and reps.
    if (previous != null && !_done(previous!) && _done(updatedSet)) {
      final exercise = context.read<ExerciseService>().getExercisesByIds([exerciseId]).firstOrNull;
      final seconds = updatedSet.restSeconds ?? exercise?.restSeconds ?? 0;
      RestTimerService.instance.start(seconds, exercise: exercise?.name ?? '');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_loadError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Start training')),
        body: Padding(
          padding: AppSpacing.paddingMd,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Could not start this workout', style: context.textStyles.titleMedium?.semiBold),
              const SizedBox(height: AppSpacing.sm),
              Text(
                _loadError!,
                style: context.textStyles.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const Spacer(),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => context.pop(),
                      child: const Text('Back'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: FilledButton(
                      onPressed: _initializeWorkout,
                      child: const Text('Retry'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (_currentWorkout == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Start training')),
        body: Center(
          child: Padding(
            padding: AppSpacing.paddingMd,
            child: FilledButton(
              onPressed: _initializeWorkout,
              child: const Text('Start again'),
            ),
          ),
        ),
      );
    }

    final programService = context.watch<ProgramService>();
    final exerciseService = context.watch<ExerciseService>();
    final session = programService.getSessionTypeById(widget.sessionTypeId)!;
    final exercises = exerciseService.getExercisesByIds(session.exerciseIds);
    final allSets = _exerciseSets.values.expand((sets) => sets).toList();
    final entered = allSets.where((s) => s.weight > 0 && s.weight.isFinite && s.reps > 0).length;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(session.name, style: context.textStyles.titleMedium?.semiBold),
            Text('Session ${session.label}', style: context.textStyles.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _isSaving ? null : () async {
              final workoutService = context.read<WorkoutService>();
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Cancel Workout?'),
                  content: const Text('Your progress will not be saved.'),
                  actions: [
                    TextButton(onPressed: () => context.pop(false), child: const Text('Continue')),
                    TextButton(
                      onPressed: () => context.pop(true),
                      style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              );
              if (confirmed == true && context.mounted) {
                // The workout only exists on this phone until it is finished.
                await workoutService.clearDraft(
                    _currentWorkout!.userId, _currentWorkout!.sessionTypeId);
                await RestTimerService.instance.skip();
                if (context.mounted) context.pop();
              }
            },
            child: const Text('Cancel'),
          ),
        ],
      ),
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: AppSpacing.paddingMd,
          child: Column(
            children: exercises.map((exercise) {
              final sets = _exerciseSets[exercise.id] ?? [];
              final hints = _exerciseSetHints[exercise.id] ?? const <SetLog?>[];
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                child: ExerciseBlock(
                  exercise: exercise,
                  sets: sets,
                  setHints: hints,
                  onUpdateSet: (set) => _updateSet(exercise.id, set),
                ),
              );
            }).toList(),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          padding: AppSpacing.paddingMd.add(EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const RestTimerBar(),
              Row(children: [
                Expanded(child: Text('Session progress', style: context.textStyles.labelMedium)),
                Text('$entered / ${allSets.length} sets entered',
                  style: context.textStyles.labelSmall?.copyWith(fontFeatures: metricFigures)),
              ]),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: allSets.isEmpty ? 0 : entered / allSets.length,
                minHeight: 4, borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 12),
              SizedBox(width: double.infinity, child: FilledButton.icon(
                onPressed: _isSaving ? null : () {
                  HapticFeedback.lightImpact();
                  _completeWorkout();
                },
                icon: _isSaving
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check_rounded),
                label: Text(_isSaving ? 'Saving session…' : 'Finish session'),
              )),
            ],
          ),
        ),
      ),
    );
  }
}

class ExerciseBlock extends StatelessWidget {
  final dynamic exercise;
  final List<SetLog> sets;
  final List<SetLog?> setHints;
  final Function(SetLog) onUpdateSet;

  const ExerciseBlock({
    super.key,
    required this.exercise,
    required this.sets,
    required this.setHints,
    required this.onUpdateSet,
  });

  String _formatRepsRange() {
    final min = exercise.repsMin as int?;
    final max = exercise.repsMax as int?;
    if (min == null && max == null) return '';
    if (min != null && max != null) {
      if (min == max) return '$min reps';
      return '$min–$max reps';
    }
    return '${min ?? max} reps';
  }

  String _formatRest() {
    final rest = exercise.restSeconds as int?;
    if (rest == null || rest <= 0) return '';
    if (rest < 60) return '${rest}s rest';
    final m = rest ~/ 60;
    final s = rest % 60;
    return s == 0 ? '${m}m rest' : '${m}m ${s}s rest';
  }

  String _formatRpeTarget() {
    final early = exercise.earlySetRpe as double?;
    final last = exercise.lastSetRpe as double?;
    if (early == null && last == null) return '';
    if (early != null && last != null && early != last) return 'RPE ${early.toStringAsFixed(1)} → ${last.toStringAsFixed(1)}';
    final v = (early ?? last)!;
    return 'RPE ${v.toStringAsFixed(1)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final repsRange = _formatRepsRange();
    final rest = _formatRest();
    final rpe = _formatRpeTarget();
    final warmup = (exercise.warmupSets as int?) ?? 0;
    final working = (exercise.workingSets as int?) ?? 0;
    final totalSets = warmup + working;

    return Card(
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(exercise.name, style: context.textStyles.titleMedium?.semiBold),
                      const SizedBox(height: AppSpacing.xs),
                      Text('${exercise.muscleGroup}${exercise.equipment != null ? ' • ${exercise.equipment}' : ''}',
                        style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                if (repsRange.isNotEmpty) _InfoChip(text: repsRange, icon: Icons.repeat),
                if (rpe.isNotEmpty) _InfoChip(text: rpe, icon: Icons.speed),
                if (rest.isNotEmpty) _InfoChip(text: rest, icon: Icons.timer_outlined),
                if (totalSets > 0) _InfoChip(text: '$totalSets sets (${warmup}W + ${working}S)', icon: Icons.format_list_numbered),
                if ((exercise.lastSetIntensityTechnique as String?)?.trim().isNotEmpty ?? false)
                  _InfoChip(text: (exercise.lastSetIntensityTechnique as String).trim(), icon: Icons.flash_on_outlined),
              ],
            ),

            if ((exercise.videoUrl as String?)?.trim().isNotEmpty ?? false) ...[
              const SizedBox(height: AppSpacing.sm),
              Builder(
                builder: (context) {
                  final url = (exercise.videoUrl as String).trim();
                  final youtubeId = YoutubeInlinePlayer.extractVideoId(url);
                  if (youtubeId != null) {
                    return ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      leading: const Icon(Icons.play_circle_outline_rounded),
                      title: const Text('Technique video'),
                      children: [YoutubeInlinePlayer(url: url, title: exercise.name as String? ?? 'Video')],
                    );
                  }

                  return _KeyValueRow(
                    label: 'Video',
                    value: url,
                    icon: Icons.link,
                    onTap: () => InAppWebViewSheet.show(
                      context,
                      url: url,
                      title: exercise.name as String? ?? 'Video',
                    ),
                  );
                },
              ),
            ],

            if ((exercise.notes as String?)?.trim().isNotEmpty ?? false) ...[
              const SizedBox(height: AppSpacing.sm),
              _KeyValueRow(label: 'Notes', value: (exercise.notes as String).trim(), icon: Icons.notes),
            ],

            if (sets.isEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Center(
                child: Text('No sets configured for this exercise.', style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ),
              const SizedBox(height: AppSpacing.sm),
            ] else ...[
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  const SizedBox(width: 44),
                  Expanded(child: Text('Weight (${context.watch<UserService>().currentUser?.useKg == false ? 'lb' : 'kg'})', style: context.textStyles.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant), textAlign: TextAlign.center)),
                  Expanded(child: Text('Reps', style: context.textStyles.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant), textAlign: TextAlign.center)),
                  const SizedBox(width: 8),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text('Previous marks appear below each set.',
                style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: AppSpacing.sm),
              ...sets.asMap().entries.map((entry) {
                final index = entry.key;
                final set = entry.value;
                final hint = index < setHints.length ? setHints[index] : null;
                final isWarmup = warmup > 0 && (index + 1) <= warmup;
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: SetRow(
                    setNumber: index + 1,
                    set: set,
                    hintSet: hint,
                    onUpdate: onUpdateSet,
                    isWarmup: isWarmup,
                    suggestedWeight: isWarmup ? null : suggestedWeight(
                      previousWorking: setHints.skip(warmup).whereType<SetLog>().toList(),
                      repsMax: exercise.repsMax as int?,
                      useKg: context.watch<UserService>().currentUser?.useKg != false,
                    ),
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }
}

/// Double progression: when every working set last time reached the top of
/// the rep range, suggest the next weight step. Otherwise keep the weight.
double? suggestedWeight({
  required List<SetLog> previousWorking,
  required int? repsMax,
  required bool useKg,
}) {
  if (repsMax == null || repsMax <= 0 || previousWorking.isEmpty) return null;
  if (previousWorking.any((s) => s.weight <= 0 || s.reps < repsMax)) return null;
  final top = previousWorking.map((s) => s.weight).reduce((a, b) => a > b ? a : b);
  return top + (useKg ? 2.5 : 5);
}

class SetRow extends StatefulWidget {
  final int setNumber;
  final SetLog set;
  final SetLog? hintSet;
  final Function(SetLog) onUpdate;
  final bool isWarmup;
  final double? suggestedWeight;

  const SetRow({
    super.key,
    required this.setNumber,
    required this.set,
    required this.hintSet,
    required this.onUpdate,
    required this.isWarmup,
    this.suggestedWeight,
  });

  @override
  State<SetRow> createState() => _SetRowState();
}

class _SetRowState extends State<SetRow> {
  late final TextEditingController _weightController;
  late final TextEditingController _repsController;

  String? get _weightHint {
    final w = widget.hintSet?.weight;
    if (w == null || w <= 0) return null;
    // Avoid showing "12.0" when it's effectively an int.
    if (w % 1 == 0) return w.toInt().toString();
    return w.toString();
  }

  String? get _repsHint {
    final r = widget.hintSet?.reps;
    if (r == null || r <= 0) return null;
    return r.toString();
  }

  @override
  void initState() {
    super.initState();
    _weightController = TextEditingController(text: widget.set.weight > 0 ? widget.set.weight.toString() : '');
    _repsController = TextEditingController(text: widget.set.reps > 0 ? widget.set.reps.toString() : '');
  }

  @override
  void didUpdateWidget(covariant SetRow oldWidget) {
    super.didUpdateWidget(oldWidget);

    // If the set instance changes externally (e.g., prefill), keep controllers in sync
    // without fighting the user while typing.
    if (oldWidget.set.id != widget.set.id) {
      _weightController.text = widget.set.weight > 0 ? widget.set.weight.toString() : '';
      _repsController.text = widget.set.reps > 0 ? widget.set.reps.toString() : '';
      return;
    }
    // Values entered on the Apple Watch: show them without fighting the user
    // while typing ("60," parses to the same value and is left alone).
    final typedWeight = double.tryParse(_weightController.text.replaceAll(',', '.')) ?? 0;
    if (typedWeight != widget.set.weight) {
      _weightController.text = widget.set.weight > 0 ? widget.set.weight.toString() : '';
    }
    final typedReps = int.tryParse(_repsController.text) ?? 0;
    if (typedReps != widget.set.reps) {
      _repsController.text = widget.set.reps > 0 ? widget.set.reps.toString() : '';
    }
  }

  @override
  void dispose() {
    _weightController.dispose();
    _repsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final hasValues = widget.set.weight > 0 && widget.set.weight.isFinite && widget.set.reps > 0;
    final cs = theme.colorScheme;
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 180),
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: hasValues ? cs.primaryContainer.withValues(alpha: 0.35) : cs.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: hasValues ? cs.primary.withValues(alpha: 0.35) : cs.outlineVariant),
      ),
      child: Column(children: [
        Row(children: [
          SizedBox(width: 36, child: Column(children: [
            Text('${widget.setNumber}', style: context.textStyles.titleMedium?.copyWith(fontFeatures: metricFigures)),
            Text(widget.isWarmup ? 'WARM' : 'SET',
              style: context.textStyles.labelSmall?.copyWith(fontSize: 9, letterSpacing: 0.6, color: cs.onSurfaceVariant)),
          ])),
          Expanded(child: Semantics(label: 'Set ${widget.setNumber} weight', child: TextField(
            controller: _weightController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.next,
            style: context.textStyles.titleMedium?.copyWith(fontFeatures: metricFigures),
            textAlign: TextAlign.center,
            decoration: InputDecoration(hintText: _weightHint ?? '—',
              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14)),
            onChanged: (value) {
              final weight = double.tryParse(value.replaceAll(',', '.')) ?? 0;
              widget.onUpdate(widget.set.copyWith(weight: weight, updatedAt: DateTime.now()));
            },
          ))),
          const SizedBox(width: 8),
          Expanded(child: Semantics(label: 'Set ${widget.setNumber} repetitions', child: TextField(
            controller: _repsController,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            style: context.textStyles.titleMedium?.copyWith(fontFeatures: metricFigures),
            textAlign: TextAlign.center,
            decoration: InputDecoration(hintText: _repsHint ?? '—',
              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14)),
            onChanged: (value) {
              final reps = int.tryParse(value) ?? 0;
              widget.onUpdate(widget.set.copyWith(reps: reps, updatedAt: DateTime.now()));
            },
            onSubmitted: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          ))),
        ]),
        if (_weightHint != null || _repsHint != null) Padding(
          padding: const EdgeInsets.only(top: 8, left: 36),
          child: Row(children: [
            Icon(Icons.history_rounded, size: 13, color: cs.onSurfaceVariant),
            const SizedBox(width: 5),
            Expanded(child: Text('Previous: ${_weightHint ?? '—'} × ${_repsHint ?? '—'}',
              style: context.textStyles.labelSmall?.copyWith(color: cs.onSurfaceVariant, fontFeatures: metricFigures))),
            if (hasValues) Icon(Icons.check_circle_rounded, size: 16, color: cs.primary),
          ]),
        ),
        if (widget.suggestedWeight != null) Padding(
          padding: const EdgeInsets.only(top: 4, left: 36),
          child: Row(children: [
            Icon(Icons.trending_up_rounded, size: 13, color: cs.primary),
            const SizedBox(width: 5),
            Expanded(child: Text(
              'You hit the top of the range: try ${widget.suggestedWeight! % 1 == 0 ? widget.suggestedWeight!.toInt() : widget.suggestedWeight}',
              style: context.textStyles.labelSmall?.copyWith(color: cs.primary, fontFeatures: metricFigures))),
          ]),
        ),
      ]),
    );
  }
}

class _InfoChip extends StatelessWidget {
  final String text;
  final IconData icon;

  const _InfoChip({required this.text, required this.icon});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Text(text, style: context.textStyles.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _KeyValueRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final VoidCallback? onTap;

  const _KeyValueRow({required this.label, required this.value, required this.icon, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final base = Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: context.textStyles.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                const SizedBox(height: 2),
                Text(value, style: context.textStyles.bodySmall?.copyWith(height: 1.35)),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: AppSpacing.xs),
            Icon(Icons.chevron_right, color: theme.colorScheme.onSurfaceVariant),
          ],
        ],
      ),
    );

    if (onTap == null) return base;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        splashFactory: NoSplash.splashFactory,
        overlayColor: WidgetStateProperty.resolveWith(
          (states) {
            if (states.contains(WidgetState.pressed)) {
              return theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35);
            }
            if (states.contains(WidgetState.hovered)) {
              return theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.2);
            }
            return Colors.transparent;
          },
        ),
        child: base,
      ),
    );
  }
}

/// Countdown shown above "Finish session" while resting between sets.
class RestTimerBar extends StatelessWidget {
  const RestTimerBar({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: RestTimerService.instance,
      builder: (context, _) {
        final timer = RestTimerService.instance;
        if (!timer.running) return const SizedBox.shrink();
        final left = timer.remaining;
        final cs = Theme.of(context).colorScheme;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
            decoration: BoxDecoration(
                color: cs.secondaryContainer,
                borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              Icon(Icons.timer_outlined, color: cs.onSecondaryContainer),
              const SizedBox(width: 10),
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Rest ${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}',
                      style: context.textStyles.titleMedium?.copyWith(
                          fontFeatures: metricFigures, color: cs.onSecondaryContainer)),
                  const SizedBox(height: 4),
                  LinearProgressIndicator(
                      value: timer.total == 0 ? 0 : 1 - left / timer.total,
                      minHeight: 3, borderRadius: BorderRadius.circular(3)),
                ],
              )),
              TextButton(onPressed: () => timer.add(30), child: const Text('+30s')),
              TextButton(onPressed: timer.skip, child: const Text('Skip')),
            ]),
          ),
        );
      });
}
