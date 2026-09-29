import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lift_cycle/models/session_type.dart';
import 'package:lift_cycle/widgets/entrance.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/services/program_service.dart';
import 'package:lift_cycle/services/workout_service.dart';
import 'package:lift_cycle/services/body_metrics_service.dart';
import 'package:lift_cycle/services/exercise_service.dart';
import 'package:lift_cycle/services/streak_service.dart';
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
    final streaks = context.watch<StreakService?>() ?? StreakService.instance;

    final activeProgram = programService.activeProgram;
    final sessions = activeProgram != null ? programService.getSessionsForProgram(activeProgram.id) : <dynamic>[];
    final nextSessionId = (activeProgram != null && sessions.isNotEmpty)
        ? workoutService.getNextSessionForProgram(activeProgram, sessions.cast())
        : null;
    final nextSession = nextSessionId != null ? programService.getSessionTypeById(nextSessionId) : null;
    final recentWorkouts = workoutService.getRecentWorkouts(limit: 5);
    final latestMetric = bodyMetricsService.getLatestMetric();
    final user = userService.currentUser;

    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(DateFormat('EEEE, d MMM').format(DateTime.now()).toUpperCase(),
                    style: context.textStyles.labelSmall?.copyWith(letterSpacing: 1.8, color: cs.onSurfaceVariant)),
                  const SizedBox(height: 8),
                  Text('Your next rep.', style: context.textStyles.headlineLarge),
                ])),
                IconButton.filledTonal(
                  tooltip: 'Profile and settings',
                  onPressed: () => context.push('/settings'),
                  icon: const Icon(Icons.tune_rounded),
                ),
              ]),
              const SizedBox(height: 24),
              if (nextSession != null)
                Entrance(child: NextSessionCard(session: nextSession, programName: activeProgram!.name))
              else
                Card(child: Padding(padding: AppSpacing.paddingLg, child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(activeProgram == null ? 'Build your routine' : 'Cycle complete',
                      style: context.textStyles.headlineSmall),
                    const SizedBox(height: 8),
                    Text(activeProgram == null ? 'Choose a program to start your next session.' : 'Your history is saved. Visit your program to plan what comes next.'),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: () => context.go('/programs'), child: const Text('View program')),
                  ],
                ))),
              const SizedBox(height: 24),
              _TrainingWeek(workoutService: workoutService),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: _StreakCard(icon: Icons.local_fire_department_rounded, label: 'Workout streak', days: streaks.workoutStreak)),
                const SizedBox(width: 12),
                Expanded(child: _StreakCard(icon: Icons.restaurant_rounded, label: 'Meal streak', days: streaks.mealStreak)),
              ]),
              const SizedBox(height: 16),
              QuickStatsRow(
                workoutsThisWeek: workoutService.getWorkoutsInDateRange(
                  DateTime.now().subtract(const Duration(days: 7)), DateTime.now()).length,
                latestWeight: latestMetric?.weight, useKg: user?.useKg ?? true,
              ),
              const SizedBox(height: 28),
              Row(children: [
                Expanded(child: Text('Recent sessions', style: context.textStyles.titleLarge)),
                if (recentWorkouts.isNotEmpty)
                  TextButton(onPressed: () => context.go('/history'), child: const Text('View all')),
              ]),
              const SizedBox(height: 12),
              if (recentWorkouts.isEmpty)
                const EmptyStateCard(icon: Icons.fitness_center_rounded, message: 'Your story starts here',
                  subMessage: 'Complete a session and watch your training build up.')
              else
                ...recentWorkouts.take(3).map((workout) {
                  final session = programService.getSessionTypeById(workout.sessionTypeId);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: RecentWorkoutCard(sessionName: session?.name ?? 'Workout',
                      label: session?.label ?? '', date: workout.startTime, duration: workout.duration,
                      onTap: () => context.push('/history/${workout.id}')),
                  );
                }),
              const SizedBox(height: 24),
              Text('Beyond the gym', style: context.textStyles.titleLarge),
              const SizedBox(height: 12),
              if (user != null) ...[
                TodayCaloriesSummaryCard(userId: user.id, userUsesKg: user.useKg,
                  userHeightCm: user.heightCm, userSex: user.sex,
                  bodyMetricsService: bodyMetricsService, workoutService: workoutService,
                  programService: programService, exerciseService: exerciseService),
                const SizedBox(height: 12),
              ],
              const TodayStepsQuickAddCard(),
            ],
          ),
        ),
      ),
    );
  }
}

class _StreakCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final int days;
  const _StreakCard({required this.icon, required this.label, required this.days});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(children: [
        Icon(icon, color: cs.primary),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$days ${days == 1 ? 'day' : 'days'}', style: context.textStyles.titleLarge?.semiBold),
          Text(label, style: context.textStyles.bodySmall?.withColor(cs.onSurfaceVariant)),
        ])),
      ]),
    ));
  }
}

class NextSessionCard extends StatelessWidget {
  final SessionType session;
  final String? programName;
  const NextSessionCard({super.key, required this.session, this.programName});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: LiftColors.ink,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0xFF354734)),
      ),
      child: Stack(children: [
        Positioned(right: -56, top: -65, child: ExcludeSemantics(child: IgnorePointer(
          child: Container(width: 220, height: 220, decoration: BoxDecoration(
            shape: BoxShape.circle, border: Border.all(color: LiftColors.lime.withValues(alpha: 0.09), width: 38),
          )),
        ))),
        Padding(padding: const EdgeInsets.all(24), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.bolt_rounded, color: LiftColors.lime, size: 18),
              const SizedBox(width: 6),
              Text('UP NEXT', style: context.textStyles.labelSmall?.copyWith(color: LiftColors.lime, letterSpacing: 2)),
              const Spacer(),
              Text('SESSION ${session.label}', style: context.textStyles.labelSmall?.copyWith(color: const Color(0xFFBCC9B5), letterSpacing: 1)),
            ]),
            const SizedBox(height: 24),
            Text(session.name, style: context.textStyles.headlineLarge?.copyWith(color: Colors.white)),
            if (programName != null) ...[
              const SizedBox(height: 8),
              Text(programName!, style: context.textStyles.bodyMedium?.copyWith(color: const Color(0xFFBCC9B5))),
            ],
            const SizedBox(height: 16),
            Text('${session.exerciseIds.length} exercises · One session stronger',
              style: context.textStyles.bodySmall?.copyWith(color: const Color(0xFFBCC9B5))),
            const SizedBox(height: 24),
            SizedBox(width: double.infinity, child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: LiftColors.lime, foregroundColor: LiftColors.ink),
              onPressed: () {
                HapticFeedback.lightImpact();
                context.push('/workout/${session.id}');
              },
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Start session'),
            )),
          ],
        )),
      ]),
    );
  }
}

class _TrainingWeek extends StatelessWidget {
  final WorkoutService workoutService;
  const _TrainingWeek({required this.workoutService});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final completed = workoutService.workoutLogs.where((w) => w.isCompleted).map((w) {
      final d = w.startTime.toLocal();
      return DateTime(d.year, d.month, d.day);
    }).toSet();
    return Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('THIS WEEK', style: context.textStyles.labelSmall?.copyWith(letterSpacing: 1.5, color: cs.onSurfaceVariant)),
        const SizedBox(height: 16),
        Row(children: List.generate(7, (i) {
          final day = monday.add(Duration(days: i));
          final trained = completed.contains(day);
          final isToday = day == today;
          return Expanded(child: Semantics(
            label: '${DateFormat('EEEE d MMM').format(day)}, ${trained ? 'workout completed' : 'no workout'}${isToday ? ', today' : ''}',
            excludeSemantics: true,
            child: Column(children: [
              Text(DateFormat('EEEEE').format(day), style: context.textStyles.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 8),
              Container(
                width: 34, height: 34, alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: trained ? cs.primary : isToday ? cs.primaryContainer : Colors.transparent,
                  shape: BoxShape.circle,
                  border: isToday ? Border.all(color: cs.primary, width: 1.5) : null,
                ),
                child: trained ? Icon(Icons.check_rounded, size: 18, color: cs.onPrimary)
                  : Text('${day.day}', style: context.textStyles.labelMedium?.copyWith(
                      color: isToday ? cs.onPrimaryContainer : cs.onSurface, fontFeatures: metricFigures)),
              ),
            ]),
          ));
        })),
      ],
    )));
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
        Expanded(child: StatCard(icon: Icons.check_circle, label: 'Last 7 days', value: '$workoutsThisWeek', color: Theme.of(context).colorScheme.tertiary)),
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
            Text(value, style: context.textStyles.headlineSmall?.copyWith(fontFeatures: metricFigures)),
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
                      Text('Today\'s calories', style: context.textStyles.titleMedium?.semiBold),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        hasAny ? 'Estimated total (steps + workout)' : 'Add your steps and log a workout to see the total',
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
              label: 'Steps',
              value: stepsKcal != null ? '${stepsKcal.toStringAsFixed(0)} kcal' : '--',
            ),
            const SizedBox(height: AppSpacing.xs),
            _CaloriesBreakdownRow(
              icon: Icons.fitness_center,
              label: 'Workout',
              value: workoutKcalTotal != null ? '${workoutKcalTotal.toStringAsFixed(0)} kcal' : '--',
            ),
            if (weightKg == null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'To estimate kcal, log your weight (manually or via Apple Health).',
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
      setState(() => _error = 'Invalid steps (0–200000)');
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
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Steps saved')));
    } catch (e) {
      debugPrint('Failed to save today steps: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Couldn\'t save steps')));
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
                      Text('Today\'s steps', style: context.textStyles.titleMedium?.semiBold),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        todaySteps != null ? 'Saved: $todaySteps' : 'Add them here without opening Settings',
                        style: context.textStyles.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _saving ? null : _saveSteps,
                  child: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Save'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _stepsController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Steps',
                hintText: 'e.g. 8000',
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
                        ? 'Estimate: ${kcal.toStringAsFixed(0)} kcal (based on your weight/height)'
                        : 'To estimate kcal, also save your weight (it can come from Apple Health).',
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
                  child: Text(label, style: context.textStyles.titleMedium?.bold.copyWith(color: theme.colorScheme.onPrimaryContainer)),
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
