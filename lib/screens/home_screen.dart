import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/services/program_service.dart';
import 'package:lift_cycle/services/workout_service.dart';
import 'package:lift_cycle/services/body_metrics_service.dart';
import 'package:lift_cycle/theme.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final userService = context.watch<UserService>();
    final programService = context.watch<ProgramService>();
    final workoutService = context.watch<WorkoutService>();
    final bodyMetricsService = context.watch<BodyMetricsService>();

    final activeProgram = programService.activeProgram;
    final sessions = activeProgram != null ? programService.getSessionsForProgram(activeProgram.id) : <dynamic>[];
    final nextSessionId = (activeProgram != null && sessions.isNotEmpty)
        ? workoutService.getNextSessionForProgram(activeProgram, sessions.cast())
        : null;
    final nextSession = nextSessionId != null ? programService.getSessionTypeById(nextSessionId) : null;
    final recentWorkouts = workoutService.getRecentWorkouts(limit: 5);
    final latestMetric = bodyMetricsService.getLatestMetric();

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
                useKg: userService.currentUser?.useKg ?? true,
              ),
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
