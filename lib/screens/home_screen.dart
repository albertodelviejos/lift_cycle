import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/services/program_service.dart';
import 'package:lift_cycle/services/workout_service.dart';
import 'package:lift_cycle/services/body_metrics_service.dart';
import 'package:lift_cycle/services/exercise_service.dart';
import 'package:lift_cycle/theme.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final userService = context.watch<UserService>();
    final programService = context.watch<ProgramService>();
    final workoutService = context.watch<WorkoutService>();
    final bodyMetricsService = context.watch<BodyMetricsService>();
    final exerciseService = context.watch<ExerciseService>();

    final activeProgram = programService.activeProgram;
    final sessions = activeProgram != null ? programService.getSessionsForProgram(activeProgram.id) : <dynamic>[];
    final nextSessionId = (activeProgram != null && sessions.isNotEmpty)
        ? workoutService.getNextSessionForProgram(activeProgram, sessions.cast())
        : null;
    final nextSession = nextSessionId != null ? programService.getSessionTypeById(nextSessionId) : null;
    final recentWorkouts = workoutService.getRecentWorkouts(limit: 5);
    final latestMetric = bodyMetricsService.getLatestMetric();
    final user = userService.currentUser;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppSpacing.paddingMd,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: AppSpacing.lg),
              Text('Welcome back,', style: context.textStyles.titleMedium),
              Text(userService.currentUser?.name ?? 'Athlete', style: context.textStyles.headlineLarge?.bold),
              const SizedBox(height: AppSpacing.xl),
              if (nextSession != null) NextSessionCard(session: nextSession),
              const SizedBox(height: AppSpacing.lg),
               QuickStatsRow(
                workoutsThisWeek: workoutService.getWorkoutsInDateRange(
                  DateTime.now().subtract(const Duration(days: 7)),
                  DateTime.now(),
                ).length,
                latestWeight: latestMetric?.weight,
                 useKg: user?.useKg ?? true,
              ),
              const SizedBox(height: AppSpacing.md),
               if (user != null)
                 TodayCaloriesSummaryCard(
                   userId: user.id,
                   userUsesKg: user.useKg,
                   userHeightCm: user.heightCm,
                   userSex: user.sex,
                   bodyMetricsService: bodyMetricsService,
                   workoutService: workoutService,
                   programService: programService,
                   exerciseService: exerciseService,
                 ),
               if (user != null) const SizedBox(height: AppSpacing.md),
              const TodayStepsQuickAddCard(),
              const SizedBox(height: AppSpacing.xl),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Recent Workouts', style: context.textStyles.titleLarge?.semiBold),
                  if (recentWorkouts.isNotEmpty)
                    TextButton(
                      onPressed: () => context.go('/history'),
                      child: const Text('View All'),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              if (recentWorkouts.isEmpty)
                EmptyStateCard(
                  icon: Icons.fitness_center,
                  message: 'No workouts yet',
                  subMessage: 'Start your first workout to track your progress',
                )
              else
                ...recentWorkouts.map((workout) {
                  final session = programService.getSessionTypeById(workout.sessionTypeId);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: RecentWorkoutCard(
                      sessionName: session?.name ?? 'Workout',
                      label: session?.label ?? '',
                      date: workout.startTime,
                      duration: workout.duration,
                      onTap: () => context.go('/history/${workout.id}'),
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
      floatingActionButton: nextSession != null
          ? FloatingActionButton.extended(
              onPressed: () => context.push('/workout/${nextSession.id}'),
              icon: const Icon(Icons.play_arrow),
              label: const Text('Start Workout'),
            )
          : null,
    );
  }
}

class NextSessionCard extends StatelessWidget {
  final dynamic session;

  const NextSessionCard({super.key, required this.session});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: AppSpacing.paddingLg,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [theme.colorScheme.primary, theme.colorScheme.primary.withValues(alpha: 0.8)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: theme.colorScheme.onPrimary.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Text('Session ${session.label}', style: context.textStyles.labelLarge?.copyWith(color: theme.colorScheme.onPrimary)),
              ),
              const Spacer(),
              Icon(Icons.arrow_forward, color: theme.colorScheme.onPrimary),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text('Next Up', style: context.textStyles.labelMedium?.copyWith(color: theme.colorScheme.onPrimary.withValues(alpha: 0.8))),
          const SizedBox(height: AppSpacing.xs),
          Text(session.name, style: context.textStyles.headlineMedium?.semiBold?.copyWith(color: theme.colorScheme.onPrimary)),
          const SizedBox(height: AppSpacing.sm),
          Text('${session.exerciseIds.length} exercises', style: context.textStyles.bodyMedium?.copyWith(color: theme.colorScheme.onPrimary.withValues(alpha: 0.9))),
        ],
      ),
    );
  }
}

class QuickStatsRow extends StatelessWidget {
  final int workoutsThisWeek;
  final double? latestWeight;
  final bool useKg;

  const QuickStatsRow({super.key, required this.workoutsThisWeek, this.latestWeight, required this.useKg});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: StatCard(icon: Icons.check_circle, label: 'This Week', value: '$workoutsThisWeek', color: Theme.of(context).colorScheme.tertiary)),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: StatCard(
            icon: Icons.monitor_weight,
            label: 'Weight',
            value: latestWeight != null ? '${latestWeight!.toStringAsFixed(1)} ${useKg ? 'kg' : 'lb'}' : '--',
            color: Theme.of(context).colorScheme.secondary,
          ),
        ),
      ],
    );
  }
}

class StatCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const StatCard({super.key, required this.icon, required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(height: AppSpacing.sm),
            Text(label, style: context.textStyles.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: AppSpacing.xs),
            Text(value, style: context.textStyles.titleLarge?.bold),
          ],
        ),
      ),
    );
  }
}

class TodayStepsQuickAddCard extends StatefulWidget {
  const TodayStepsQuickAddCard({super.key});

  @override
  State<TodayStepsQuickAddCard> createState() => _TodayStepsQuickAddCardState();
}

class TodayCaloriesSummaryCard extends StatelessWidget {
  final String userId;
  final bool userUsesKg;
  final double? userHeightCm;
  final String? userSex;
  final BodyMetricsService bodyMetricsService;
  final WorkoutService workoutService;
  final ProgramService programService;
  final ExerciseService exerciseService;

  const TodayCaloriesSummaryCard({
    super.key,
    required this.userId,
    required this.userUsesKg,
    required this.userHeightCm,
    required this.userSex,
    required this.bodyMetricsService,
    required this.workoutService,
    required this.programService,
    required this.exerciseService,
  });

  DateTime _startOfToday() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  DateTime _endOfToday() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final today = _startOfToday();

    // Steps for today (prefer newest update).
    final todayMetrics = bodyMetricsService.metrics
        .where((m) => m.date.year == today.year && m.date.month == today.month && m.date.day == today.day)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final todaySteps = todayMetrics.isNotEmpty ? todayMetrics.first.steps : null;

    final weightKg = bodyMetricsService.getWeightKgForDate(today, userUsesKg: userUsesKg);
    // estimateKcalFromSteps expects weight in user's unit; easiest is to pass KG directly.
    final stepsKcal = (todaySteps != null && weightKg != null)
        ? bodyMetricsService.estimateKcalFromSteps(
            steps: todaySteps,
            userUsesKg: true,
            weight: weightKg,
            heightCm: userHeightCm,
            sex: userSex,
          )
        : null;

    // Workout calories for today.
    final workoutsToday = workoutService.getCompletedWorkouts(start: today, end: _endOfToday());
    double? workoutKcalTotal;
    if (workoutsToday.isNotEmpty && weightKg != null) {
      double sum = 0;
      var any = false;
      for (final w in workoutsToday) {
        final session = programService.getSessionTypeById(w.sessionTypeId);
        final exerciseIds = (session?.exerciseIds ?? const <String>[]).cast<String>();
        final exercises = exerciseService.getExercisesByIds(exerciseIds);
        final kcal = workoutService.estimateCaloriesForWorkout(workout: w, exercises: exercises, weightKg: weightKg);
        if (kcal != null) {
          sum += kcal;
          any = true;
        }
      }
      if (any) workoutKcalTotal = sum;
    }

    final total = (stepsKcal ?? 0) + (workoutKcalTotal ?? 0);
    final hasAny = (stepsKcal != null) || (workoutKcalTotal != null);

    return Card(
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: cs.tertiaryContainer,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Icon(Icons.local_fire_department, color: cs.onTertiaryContainer),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Calorías de hoy', style: context.textStyles.titleMedium?.semiBold),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        hasAny ? 'Total estimado (pasos + entreno)' : 'Añade tus pasos y registra un entreno para ver el total',
                        style: context.textStyles.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Text(
                    hasAny ? '${total.toStringAsFixed(0)} kcal' : '--',
                    style: context.textStyles.titleMedium?.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            _CaloriesBreakdownRow(
              icon: Icons.directions_walk,
              label: 'Pasos',
              value: stepsKcal != null ? '${stepsKcal.toStringAsFixed(0)} kcal' : '--',
            ),
            const SizedBox(height: AppSpacing.xs),
            _CaloriesBreakdownRow(
              icon: Icons.fitness_center,
              label: 'Entreno',
              value: workoutKcalTotal != null ? '${workoutKcalTotal.toStringAsFixed(0)} kcal' : '--',
            ),
            if (weightKg == null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Para estimar kcal necesitas peso (manual o Apple Health).',
                style: context.textStyles.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CaloriesBreakdownRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _CaloriesBreakdownRow({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 18, color: cs.onSurfaceVariant),
        const SizedBox(width: AppSpacing.xs),
        Expanded(child: Text(label, style: context.textStyles.bodyMedium?.copyWith(color: cs.onSurfaceVariant))),
        Text(value, style: context.textStyles.bodyMedium?.semiBold),
      ],
    );
  }
}

class _TodayStepsQuickAddCardState extends State<TodayStepsQuickAddCard> {
  final _stepsController = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _stepsController.dispose();
    super.dispose();
  }

  DateTime _startOfToday() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  int? _parseSteps(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return null;
    final v = int.tryParse(cleaned);
    if (v == null) return null;
    if (v < 0 || v > 200000) return null;
    return v;
  }

  Future<void> _saveSteps() async {
    final userService = context.read<UserService>();
    final bodyMetricsService = context.read<BodyMetricsService>();
    final user = userService.currentUser;
    if (user == null) return;

    final steps = _parseSteps(_stepsController.text);
    if (_stepsController.text.trim().isNotEmpty && steps == null) {
      setState(() => _error = 'Pasos inválidos (0–200000)');
      return;
    }

    setState(() {
      _error = null;
      _saving = true;
    });

    try {
      await bodyMetricsService.upsertTodayMetric(userId: user.id, steps: steps);
      if (!mounted) return;
      FocusScope.of(context).unfocus();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pasos guardados')));
    } catch (e) {
      debugPrint('Failed to save today steps: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudieron guardar los pasos')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final userService = context.watch<UserService>();
    final bodyMetricsService = context.watch<BodyMetricsService>();
    final cs = Theme.of(context).colorScheme;
    final user = userService.currentUser;
    if (user == null) return const SizedBox.shrink();

    final today = _startOfToday();
    final todayMetric = bodyMetricsService.metrics
        .where((m) => m.date.year == today.year && m.date.month == today.month && m.date.day == today.day)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final todaySteps = todayMetric.isNotEmpty ? todayMetric.first.steps : null;

    if (_stepsController.text.isEmpty && todaySteps != null) {
      // Keep the field in sync when returning to Home.
      _stepsController.text = todaySteps.toString();
    }

    final parsedSteps = _parseSteps(_stepsController.text) ?? todaySteps;
    final latest = bodyMetricsService.getLatestMetric();
    final kcal = (parsedSteps != null)
        ? bodyMetricsService.estimateKcalFromSteps(
            steps: parsedSteps,
            userUsesKg: user.useKg,
            weight: latest?.weight,
            heightCm: user.heightCm,
            sex: user.sex,
          )
        : null;

    return Card(
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: cs.secondaryContainer,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Icon(Icons.directions_walk, color: cs.onSecondaryContainer),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Pasos de hoy', style: context.textStyles.titleMedium?.semiBold),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        todaySteps != null ? 'Guardados: $todaySteps' : 'Añádelos rápido sin ir a Settings',
                        style: context.textStyles.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _saving ? null : _saveSteps,
                  child: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Guardar'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _stepsController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Pasos',
                hintText: 'Ej. 8000',
                errorText: _error,
                prefixIcon: Icon(Icons.edit, color: cs.onSurfaceVariant),
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
                setState(() {});
              },
              onSubmitted: (_) => _saving ? null : _saveSteps,
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Icon(Icons.local_fire_department, size: 18, color: cs.tertiary),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    kcal != null
                        ? 'Estimación: ${kcal.toStringAsFixed(0)} kcal (según tu peso/altura)'
                        : 'Para estimar kcal, guarda también tu peso (puede venir de Apple Health).',
                    style: context.textStyles.bodySmall?.copyWith(color: cs.onSurfaceVariant),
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

class RecentWorkoutCard extends StatelessWidget {
  final String sessionName;
  final String label;
  final DateTime date;
  final Duration? duration;
  final VoidCallback onTap;

  const RecentWorkoutCard({
    super.key,
    required this.sessionName,
    required this.label,
    required this.date,
    this.duration,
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
                child: Center(
                  child: Text(label, style: context.textStyles.titleMedium?.bold?.copyWith(color: theme.colorScheme.onPrimaryContainer)),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(sessionName, style: context.textStyles.titleMedium?.semiBold, maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      '${DateFormat.MMMd().format(date)}${duration != null ? ' • ${duration!.inMinutes}min' : ''}',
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

class EmptyStateCard extends StatelessWidget {
  final IconData icon;
  final String message;
  final String subMessage;

  const EmptyStateCard({super.key, required this.icon, required this.message, required this.subMessage});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5)),
            const SizedBox(height: AppSpacing.md),
            Text(message, style: context.textStyles.titleMedium?.semiBold),
            const SizedBox(height: AppSpacing.xs),
            Text(subMessage, style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant), textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
