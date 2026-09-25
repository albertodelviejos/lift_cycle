import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lift_cycle/models/workout_log.dart';
import 'package:lift_cycle/models/exercise.dart';
import 'package:lift_cycle/services/workout_service.dart';
import 'package:lift_cycle/services/program_service.dart';
import 'package:lift_cycle/services/exercise_service.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/services/body_metrics_service.dart';
import 'package:lift_cycle/theme.dart';
import 'package:lift_cycle/widgets/workout_calendar.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final workoutService = context.watch<WorkoutService>();
    final programService = context.watch<ProgramService>();
    final exerciseService = context.watch<ExerciseService>();
    final userService = context.watch<UserService>();
    final bodyMetricsService = context.watch<BodyMetricsService>();

    final currentUser = userService.currentUser;
    final workouts = workoutService.workoutLogs
        .where((w) => w.isCompleted)
        .toList()
      ..sort((a, b) => b.startTime.compareTo(a.startTime));

    final workoutsByDay = <String, List<WorkoutLog>>{};
    for (final w in workouts) {
      final k = WorkoutCalendar.dayKey(w.startTime);
      (workoutsByDay[k] ??= []).add(w);
    }
    final workoutDayKeys = workoutsByDay.keys.toSet();

    final pending = workoutService.pendingCount;
    return Scaffold(
      appBar: AppBar(
        title: const Text('History'),
        bottom: pending == 0 && workoutService.syncError == null
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(44),
                child: Material(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.cloud_upload_outlined),
                    title: Text(workoutService.syncError ??
                        '$pending workout${pending == 1 ? '' : 's'} saved on this phone, waiting for connection'),
                    trailing: currentUser == null
                        ? null
                        : TextButton(
                            onPressed: () => workoutService.syncPending(currentUser.id),
                            child: const Text('Retry')),
                  ),
                ),
              ),
      ),
      body: workouts.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.history, size: 64, color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.5)),
                  const SizedBox(height: AppSpacing.md),
                  Text('No workouts yet', style: context.textStyles.titleMedium),
                  const SizedBox(height: AppSpacing.xs),
                  Text('Complete your first workout to see it here', style: context.textStyles.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ],
              ),
            )
          : ListView.builder(
              padding: AppSpacing.paddingMd,
              itemCount: workouts.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${workouts.length} sessions. All yours.', style: context.textStyles.headlineSmall),
                      const SizedBox(height: 6),
                      Text('Every rep adds up. Tap a training day to revisit it.',
                        style: context.textStyles.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                      const SizedBox(height: 20),
                      WorkoutCalendar(
                      workoutDayKeys: workoutDayKeys,
                      onDaySelected: (day) {
                        final key = WorkoutCalendar.dayKey(day);
                        final dayWorkouts = workoutsByDay[key] ?? const <WorkoutLog>[];
                        if (dayWorkouts.isEmpty) return;
                        _showWorkoutsForDaySheet(
                          context: context,
                          programService: programService,
                          day: day,
                          workouts: dayWorkouts,
                        );
                      },
                    ),
                    ]),
                  );
                }

                final workout = workouts[index - 1];
                final session = programService.getSessionTypeById(workout.sessionTypeId);

                final weightKg = currentUser == null
                    ? null
                    : bodyMetricsService.getWeightKgForDate(workout.startTime, userUsesKg: currentUser.useKg);
                final List<Exercise> exercises = session == null
                    ? const <Exercise>[]
                    : exerciseService.getExercisesByIds(session.exerciseIds);
                final calories = session == null
                    ? null
                    : workoutService.estimateCaloriesForWorkout(
                        workout: workout,
                        exercises: exercises,
                        weightKg: weightKg,
                      );
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: WorkoutHistoryCard(
                    sessionName: session?.name ?? 'Workout',
                    label: session?.label ?? '',
                    date: workout.startTime,
                    duration: workout.duration,
                    calories: calories,
                    onTap: () => context.push('/history/${workout.id}'),
                  ),
                );
              },
            ),
    );
  }

  static Future<void> _showWorkoutsForDaySheet({
    required BuildContext context,
    required ProgramService programService,
    required DateTime day,
    required List<WorkoutLog> workouts,
  }) async {
    try {
      final rootContext = context;
      final theme = Theme.of(context);
      await showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: theme.colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
        ),
        builder: (context) {
          final sorted = workouts.toList()..sort((a, b) => b.startTime.compareTo(a.startTime));
          return Padding(
            padding: const EdgeInsets.only(left: AppSpacing.md, right: AppSpacing.md, bottom: AppSpacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Entrenos del ${DateFormat('d MMM y').format(day)}', style: context.textStyles.titleMedium?.semiBold),
                const SizedBox(height: AppSpacing.sm),
                Text('Toca un entreno para ver el detalle.', style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                const SizedBox(height: AppSpacing.md),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 420),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: sorted.length,
                    separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
                    itemBuilder: (context, index) {
                      final w = sorted[index];
                      final session = programService.getSessionTypeById(w.sessionTypeId);
                      return WorkoutHistoryCard(
                        sessionName: session?.name ?? 'Workout',
                        label: session?.label ?? '',
                        date: w.startTime,
                        duration: w.duration,
                        onTap: () {
                          context.pop();
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (rootContext.mounted) rootContext.push('/history/${w.id}');
                          });
                        },
                      );
                    },
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
            ),
          );
        },
      );
    } catch (e) {
      debugPrint('Failed to open day sheet: $e');
    }
  }
}

class WorkoutHistoryCard extends StatelessWidget {
  final String sessionName;
  final String label;
  final DateTime date;
  final Duration? duration;
  final double? calories;
  final VoidCallback onTap;

  const WorkoutHistoryCard({
    super.key,
    required this.sessionName,
    required this.label,
    required this.date,
    this.duration,
    this.calories,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: Padding(
          padding: AppSpacing.paddingMd,
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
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
                    Text(sessionName, style: context.textStyles.titleMedium?.semiBold, maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      '${DateFormat('MMM d, y').format(date)}'
                      '${duration != null ? ' • ${duration!.inMinutes}min' : ''}'
                      '${calories != null ? ' • ~${calories!.round()} kcal' : ''}',
                      style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: theme.colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class WorkoutDetailScreen extends StatelessWidget {
  final String workoutId;

  const WorkoutDetailScreen({super.key, required this.workoutId});

  @override
  Widget build(BuildContext context) {
    final workoutService = context.watch<WorkoutService>();
    final programService = context.watch<ProgramService>();
    final exerciseService = context.watch<ExerciseService>();
    final userService = context.watch<UserService>();
    final bodyMetricsService = context.watch<BodyMetricsService>();

    final workout = workoutService.workoutLogs.where((w) => w.id == workoutId).firstOrNull;
    if (workout == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('Workout not found')));
    }

    final session = programService.getSessionTypeById(workout.sessionTypeId);
    final sets = workoutService.getSetsForWorkout(workoutId);
    final groupedSets = <String, List<dynamic>>{};

    final user = userService.currentUser;
    final weightKg = user == null ? null : bodyMetricsService.getWeightKgForDate(workout.startTime, userUsesKg: user.useKg);
    final exercises = session == null ? const <Exercise>[] : exerciseService.getExercisesByIds(session.exerciseIds);
    final calories = session == null
        ? null
        : workoutService.estimateCaloriesForWorkout(workout: workout, exercises: exercises, weightKg: weightKg);

    for (final set in sets) {
      groupedSets.putIfAbsent(set.exerciseId, () => []).add(set);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(session?.name ?? 'Workout Detail'),
      ),
      body: SingleChildScrollView(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Card(
              child: Padding(
                padding: AppSpacing.paddingMd,
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(Icons.calendar_today, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
                        const SizedBox(width: AppSpacing.sm),
                        Text(DateFormat('EEEE, MMMM d, y').format(workout.startTime), style: context.textStyles.bodyMedium),
                      ],
                    ),
                    if (workout.duration != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        children: [
                          Icon(Icons.timer, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
                          const SizedBox(width: AppSpacing.sm),
                          Text('${workout.duration!.inMinutes} minutes', style: context.textStyles.bodyMedium),
                        ],
                      ),
                    ],

                    if (calories != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        children: [
                          Icon(Icons.local_fire_department_outlined, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
                          const SizedBox(width: AppSpacing.sm),
                          Text('~${calories.round()} kcal (estimate)', style: context.textStyles.bodyMedium),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Exercises', style: context.textStyles.titleLarge?.semiBold),
            const SizedBox(height: AppSpacing.md),
            ...groupedSets.entries.map((entry) {
              final exercise = exerciseService.getExerciseById(entry.key);
              final exerciseSets = entry.value;
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: Card(
                  child: Padding(
                    padding: AppSpacing.paddingMd,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(exercise?.name ?? 'Exercise', style: context.textStyles.titleMedium?.semiBold),
                        const SizedBox(height: AppSpacing.md),
                        ...exerciseSets.map((set) => Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                          child: Text('Set ${set.setNumber}: ${set.weight} ${user?.useKg == false ? 'lb' : 'kg'} × ${set.reps} reps', style: context.textStyles.bodyMedium),
                        )),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
