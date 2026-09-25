import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:lift_cycle/services/workout_service.dart';
import 'package:lift_cycle/services/exercise_service.dart';
import 'package:lift_cycle/services/body_metrics_service.dart';
import 'package:lift_cycle/services/program_service.dart';
import 'package:lift_cycle/models/session_type.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/theme.dart';

class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key});

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> {
  String? _selectedExerciseId;
  String? _selectedSessionTypeId;
  DateTimeRange? _dateRange;
  final TextEditingController _repPrWeightCtrl = TextEditingController(text: '60');

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _dateRange = DateTimeRange(start: now.subtract(const Duration(days: 84)), end: now);
  }

  @override
  void dispose() {
    _repPrWeightCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final exerciseService = context.watch<ExerciseService>();
    final workoutService = context.watch<WorkoutService>();
    final bodyMetricsService = context.watch<BodyMetricsService>();
    final programService = context.watch<ProgramService>();
    final userService = context.watch<UserService>();
    final user = userService.currentUser;
    final unit = user?.useKg == false ? 'lb' : 'kg';
    final start = _dateRange?.start;
    final end = _dateRange?.end;

    return Scaffold(
      appBar: AppBar(title: const Text('Progress')),
      body: SingleChildScrollView(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ProgressFiltersBar(
              range: _dateRange,
              sessionTypes: programService.sessionTypes,
              selectedSessionTypeId: _selectedSessionTypeId,
              onSessionTypeChanged: (v) => setState(() => _selectedSessionTypeId = v),
              onPickRange: () async {
                final picked = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now().add(const Duration(days: 1)),
                  initialDateRange: _dateRange,
                );
                if (picked != null) setState(() => _dateRange = picked);
              },
              onQuickRangeChanged: (days) {
                final now = DateTime.now();
                setState(() => _dateRange = DateTimeRange(start: now.subtract(Duration(days: days)), end: now));
              },
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Exercise Progress', style: context.textStyles.titleLarge?.semiBold),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<String>(
              key: ValueKey(_selectedExerciseId),
              initialValue: _selectedExerciseId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Select Exercise',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
              ),
              items: exerciseService.exercises.map((e) => DropdownMenuItem(value: e.id, child: Text(e.name, overflow: TextOverflow.ellipsis))).toList(),
              onChanged: (value) => setState(() => _selectedExerciseId = value),
            ),
            if (_selectedExerciseId != null) ...[
              const SizedBox(height: AppSpacing.lg),
              TimeSeriesLineChartCard(
                title: 'Top Set Weight',
                points: workoutService.getExerciseTopSetWeightSeries(
                  exerciseId: _selectedExerciseId!,
                  start: start,
                  end: end,
                  sessionTypeId: _selectedSessionTypeId,
                ),
                valueFormatter: (v) => '${v.toStringAsFixed(1)} $unit',
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: AppSpacing.lg),
              TimeSeriesLineChartCard(
                title: 'Estimated 1RM',
                points: workoutService.getExerciseEstimatedOneRmSeries(
                  exerciseId: _selectedExerciseId!,
                  start: start,
                  end: end,
                  sessionTypeId: _selectedSessionTypeId,
                ),
                valueFormatter: (v) => '${v.toStringAsFixed(1)} $unit',
                color: Theme.of(context).colorScheme.secondary,
              ),
              const SizedBox(height: AppSpacing.lg),
              TimeSeriesBarChartCard(
                title: 'Volume (Tonnage)',
                points: workoutService.getExerciseTonnageSeries(
                  exerciseId: _selectedExerciseId!,
                  start: start,
                  end: end,
                  sessionTypeId: _selectedSessionTypeId,
                ),
                valueFormatter: (v) => v >= 1000 ? '${(v / 1000).toStringAsFixed(1)}k' : v.toStringAsFixed(0),
                color: Theme.of(context).colorScheme.tertiary,
              ),
              const SizedBox(height: AppSpacing.lg),
              TimeSeriesLineChartCard(
                title: 'RPE Trend',
                points: workoutService.getExerciseRpeTrendSeries(
                  exerciseId: _selectedExerciseId!,
                  start: start,
                  end: end,
                  sessionTypeId: _selectedSessionTypeId,
                ),
                yMin: 1,
                yMax: 10,
                valueFormatter: (v) => v.toStringAsFixed(1),
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: AppSpacing.lg),
              RepPrAtWeightCard(
                controller: _repPrWeightCtrl,
                onChanged: (_) => setState(() {}),
                chart: TimeSeriesLineChartCard(
                  title: 'Rep PRs at Fixed Weight',
                  points: workoutService.getExerciseRepPrAtWeightSeries(
                    exerciseId: _selectedExerciseId!,
                    targetWeightKg: double.tryParse(_repPrWeightCtrl.text.trim()) ?? 0,
                    start: start,
                    end: end,
                    sessionTypeId: _selectedSessionTypeId,
                  ),
                  yMin: 0,
                  valueFormatter: (v) => v.toStringAsFixed(0),
                  color: Theme.of(context).colorScheme.secondary,
                ),
              ),
            ],

            const SizedBox(height: AppSpacing.xl),
            Text('Workout Trends', style: context.textStyles.titleLarge?.semiBold),
            const SizedBox(height: AppSpacing.md),
            TimeSeriesBarChartCard(
              title: 'Workout Volume (Tonnage)',
              points: workoutService.getWorkoutTonnageSeries(start: start, end: end, sessionTypeId: _selectedSessionTypeId),
              valueFormatter: (v) => v >= 1000 ? '${(v / 1000).toStringAsFixed(1)}k' : v.toStringAsFixed(0),
              color: Theme.of(context).colorScheme.tertiary,
            ),
            const SizedBox(height: AppSpacing.lg),
            TimeSeriesLineChartCard(
              title: 'RPE Trend per Session',
              points: workoutService.getWorkoutRpeTrendSeries(start: start, end: end, sessionTypeId: _selectedSessionTypeId),
              yMin: 1,
              yMax: 10,
              valueFormatter: (v) => v.toStringAsFixed(1),
              color: Theme.of(context).colorScheme.secondary,
            ),
            const SizedBox(height: AppSpacing.lg),
            TimeSeriesBarChartCard(
              title: 'Fatigue Index (Volume × RPE)',
              points: workoutService.getWorkoutFatigueIndexSeries(start: start, end: end, sessionTypeId: _selectedSessionTypeId),
              valueFormatter: (v) => v >= 1000 ? '${(v / 1000).toStringAsFixed(1)}k' : v.toStringAsFixed(0),
              color: Theme.of(context).colorScheme.primary,
            ),

            const SizedBox(height: AppSpacing.xl),
            Text('Body Metrics', style: context.textStyles.titleLarge?.semiBold),
            const SizedBox(height: AppSpacing.md),
            if (bodyMetricsService.getWeightTrend().isNotEmpty)
              BodyMetricChart(
                title: 'Weight Trend',
                data: bodyMetricsService.getWeightTrend(),
                color: Theme.of(context).colorScheme.secondary,
              ),
            const SizedBox(height: AppSpacing.lg),
            if (bodyMetricsService.getBodyFatTrend().isNotEmpty)
              BodyMetricChart(
                title: 'Body Fat %',
                data: bodyMetricsService.getBodyFatTrend(),
                color: Theme.of(context).colorScheme.tertiary,
              ),

            const SizedBox(height: AppSpacing.lg),
            if (bodyMetricsService.getStepsTrend().isNotEmpty)
              BodyMetricChart(
                title: 'Daily steps',
                data: bodyMetricsService.getStepsTrend(),
                color: Theme.of(context).colorScheme.primary,
              ),

            const SizedBox(height: AppSpacing.lg),
            if (user != null && bodyMetricsService.getKcalFromStepsTrend(userUsesKg: user.useKg, heightCm: user.heightCm, sex: user.sex).isNotEmpty)
              BodyMetricChart(
                title: 'Kcal from steps (estimate)',
                data: bodyMetricsService.getKcalFromStepsTrend(userUsesKg: user.useKg, heightCm: user.heightCm, sex: user.sex),
                color: Theme.of(context).colorScheme.secondary,
              ),

            const SizedBox(height: AppSpacing.xl),
            Text('Weekly Volume by Muscle Group', style: context.textStyles.titleLarge?.semiBold),
            const SizedBox(height: AppSpacing.md),
            WeeklyMuscleVolumeChartCard(
              weeklyData: workoutService.getWeeklyVolumeByMuscleGroup(
                exerciseIdToMuscleGroup: {
                  for (final e in exerciseService.exercises) e.id: e.muscleGroup,
                },
                start: start,
                end: end,
                sessionTypeId: _selectedSessionTypeId,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ProgressFiltersBar extends StatelessWidget {
  final DateTimeRange? range;
  final List<SessionType> sessionTypes;
  final String? selectedSessionTypeId;
  final VoidCallback onPickRange;
  final void Function(int days) onQuickRangeChanged;
  final void Function(String? sessionTypeId) onSessionTypeChanged;

  const ProgressFiltersBar({
    super.key,
    required this.range,
    required this.sessionTypes,
    required this.selectedSessionTypeId,
    required this.onPickRange,
    required this.onQuickRangeChanged,
    required this.onSessionTypeChanged,
  });

  @override
  Widget build(BuildContext context) {
    final df = DateFormat('MMM d');
    final rangeText = range == null ? 'All time' : '${df.format(range!.start)} → ${df.format(range!.end)}';
    final items = [
      const DropdownMenuItem<String?>(value: null, child: Text('All session types')),
      ...sessionTypes.map((s) {
        return DropdownMenuItem<String?>(value: s.id, child: Text(s.label));
      }),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          onPressed: onPickRange,
          icon: const Icon(Icons.date_range_rounded),
          label: Text(rangeText),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String?>(
          key: ValueKey(selectedSessionTypeId),
          initialValue: selectedSessionTypeId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Session'),
          items: items,
          onChanged: onSessionTypeChanged,
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            _QuickRangeChip(label: '4w', onTap: () => onQuickRangeChanged(28)),
            _QuickRangeChip(label: '12w', onTap: () => onQuickRangeChanged(84)),
            _QuickRangeChip(label: '6m', onTap: () => onQuickRangeChanged(182)),
            _QuickRangeChip(label: '1y', onTap: () => onQuickRangeChanged(365)),
          ],
        ),
      ],
    );
  }
}

class _QuickRangeChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _QuickRangeChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: Text(label, style: context.textStyles.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurface)),
      ),
    );
  }
}

class RepPrAtWeightCard extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final Widget chart;

  const RepPrAtWeightCard({super.key, required this.controller, required this.onChanged, required this.chart});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Rep PRs at fixed weight', style: context.textStyles.titleMedium?.semiBold)),
                const SizedBox(width: AppSpacing.md),
                SizedBox(
                  width: 120,
                  child: TextField(
                    controller: controller,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: onChanged,
                    decoration: InputDecoration(
                      labelText: context.watch<UserService>().currentUser?.useKg == false ? 'lb' : 'kg',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            chart,
          ],
        ),
      ),
    );
  }
}

class TimeSeriesLineChartCard extends StatelessWidget {
  final String title;
  final List<({DateTime date, double value})> points;
  final Color color;
  final String Function(double) valueFormatter;
  final double? yMin;
  final double? yMax;

  const TimeSeriesLineChartCard({
    super.key,
    required this.title,
    required this.points,
    required this.color,
    required this.valueFormatter,
    this.yMin,
    this.yMax,
  });

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return _EmptyChartCard(title: title);
    }
    final sorted = [...points]..sort((a, b) => a.date.compareTo(b.date));
    final spots = sorted.asMap().entries.map((e) => FlSpot(e.key.toDouble(), e.value.value)).toList();
    final labels = sorted.map((p) => DateFormat('MMMd').format(p.date)).toList();

    return Card(
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: context.textStyles.titleMedium?.semiBold)),
                Text(valueFormatter(sorted.last.value), style: context.textStyles.labelLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              height: 220,
              child: LineChart(
                LineChartData(
                  minY: yMin,
                  maxY: yMax,
                  gridData: FlGridData(show: true, drawVerticalLine: false, getDrawingHorizontalLine: (_) => FlLine(color: Theme.of(context).colorScheme.outlineVariant, strokeWidth: 1, dashArray: [4, 4])),
                  titlesData: FlTitlesData(
                    leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 44)),
                    bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 28, interval: _bottomInterval(spots.length), getTitlesWidget: (value, meta) {
                      final idx = value.round();
                      if (idx < 0 || idx >= labels.length) return const SizedBox.shrink();
                      return SideTitleWidget(axisSide: meta.axisSide, child: Text(labels[idx], style: context.textStyles.labelSmall));
                    })),
                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  ),
                  borderData: FlBorderData(show: false),
                  lineBarsData: [
                    LineChartBarData(
                      spots: spots,
                      isCurved: true,
                      preventCurveOverShooting: true,
                      color: color,
                      barWidth: 3,
                      dotData: FlDotData(show: spots.length <= 20),
                      belowBarData: BarAreaData(show: true, gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withValues(alpha: 0.20), color.withValues(alpha: 0.01)])),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TimeSeriesBarChartCard extends StatelessWidget {
  final String title;
  final List<({DateTime date, double value})> points;
  final Color color;
  final String Function(double) valueFormatter;

  const TimeSeriesBarChartCard({super.key, required this.title, required this.points, required this.color, required this.valueFormatter});

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) return _EmptyChartCard(title: title);
    final sorted = [...points]..sort((a, b) => a.date.compareTo(b.date));
    final labels = sorted.map((p) => DateFormat('MMMd').format(p.date)).toList();
    final groups = <BarChartGroupData>[];
    for (int i = 0; i < sorted.length; i++) {
      groups.add(
        BarChartGroupData(
          x: i,
          barRods: [
            BarChartRodData(
              toY: sorted[i].value,
              width: 12,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              color: color,
              backDrawRodData: BackgroundBarChartRodData(show: true, toY: 0, color: color.withValues(alpha: 0.08)),
            ),
          ],
        ),
      );
    }

    final maxY = sorted.map((e) => e.value).reduce((a, b) => a > b ? a : b);

    return Card(
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: context.textStyles.titleMedium?.semiBold)),
                Text(valueFormatter(sorted.last.value), style: context.textStyles.labelLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              height: 220,
              child: BarChart(
                BarChartData(
                  maxY: maxY * 1.12,
                  gridData: FlGridData(show: true, drawVerticalLine: false, getDrawingHorizontalLine: (_) => FlLine(color: Theme.of(context).colorScheme.outlineVariant, strokeWidth: 1, dashArray: [4, 4])),
                  borderData: FlBorderData(show: false),
                  barGroups: groups,
                  titlesData: FlTitlesData(
                    leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 48, getTitlesWidget: (v, meta) {
                      return SideTitleWidget(axisSide: meta.axisSide, child: Text(valueFormatter(v), style: context.textStyles.labelSmall));
                    })),
                    bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 28, interval: _bottomInterval(groups.length), getTitlesWidget: (value, meta) {
                      final idx = value.round();
                      if (idx < 0 || idx >= labels.length) return const SizedBox.shrink();
                      return SideTitleWidget(axisSide: meta.axisSide, child: Text(labels[idx], style: context.textStyles.labelSmall));
                    })),
                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

double _bottomInterval(int count) {
  if (count <= 6) return 1;
  if (count <= 12) return 2;
  if (count <= 24) return 4;
  return 6;
}

class WeeklyMuscleVolumeChartCard extends StatelessWidget {
  final Map<DateTime, Map<String, double>> weeklyData;

  const WeeklyMuscleVolumeChartCard({super.key, required this.weeklyData});

  @override
  Widget build(BuildContext context) {
    if (weeklyData.isEmpty) return const _EmptyChartCard(title: 'Weekly volume');
    final weeks = weeklyData.keys.toList()..sort((a, b) => a.compareTo(b));
    final totalsByMuscle = <String, double>{};
    for (final w in weeks) {
      final map = weeklyData[w] ?? const <String, double>{};
      for (final e in map.entries) {
        totalsByMuscle[e.key] = (totalsByMuscle[e.key] ?? 0) + e.value;
      }
    }

    final musclesSorted = totalsByMuscle.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final topMuscles = musclesSorted.take(5).map((e) => e.key).toList();
    const otherKey = 'Other';
    final palette = [
      Theme.of(context).colorScheme.primary,
      Theme.of(context).colorScheme.secondary,
      Theme.of(context).colorScheme.tertiary,
      Theme.of(context).colorScheme.primaryContainer,
      Theme.of(context).colorScheme.secondaryContainer,
      Theme.of(context).colorScheme.tertiaryContainer,
    ];
    final colorByMuscle = <String, Color>{};
    for (int i = 0; i < topMuscles.length; i++) {
      colorByMuscle[topMuscles[i]] = palette[i % palette.length];
    }
    colorByMuscle[otherKey] = Theme.of(context).colorScheme.surfaceContainerHighest;

    final groups = <BarChartGroupData>[];
    double maxY = 0;
    for (int i = 0; i < weeks.length; i++) {
      final map = weeklyData[weeks[i]] ?? const <String, double>{};
      final stacks = <BarChartRodStackItem>[];
      double running = 0;
      double other = 0;
      for (final e in map.entries) {
        if (!topMuscles.contains(e.key)) other += e.value;
      }
      for (final mg in topMuscles) {
        final v = map[mg] ?? 0;
        if (v <= 0) continue;
        stacks.add(BarChartRodStackItem(running, running + v, colorByMuscle[mg]!));
        running += v;
      }
      if (other > 0) {
        stacks.add(BarChartRodStackItem(running, running + other, colorByMuscle[otherKey]!));
        running += other;
      }
      maxY = running > maxY ? running : maxY;

      groups.add(
        BarChartGroupData(
          x: i,
          barRods: [
            BarChartRodData(
              toY: running,
              rodStackItems: stacks,
              width: 18,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              color: Colors.transparent,
            ),
          ],
        ),
      );
    }

    final labels = weeks.map((d) => DateFormat('MMMd').format(d)).toList();

    return Card(
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Weekly volume by muscle', style: context.textStyles.titleMedium?.semiBold),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                for (final mg in [...topMuscles, otherKey])
                  _LegendPill(label: mg, color: colorByMuscle[mg]!),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              height: 260,
              child: BarChart(
                BarChartData(
                  maxY: maxY * 1.12,
                  gridData: FlGridData(show: true, drawVerticalLine: false, getDrawingHorizontalLine: (_) => FlLine(color: Theme.of(context).colorScheme.outlineVariant, strokeWidth: 1, dashArray: [4, 4])),
                  borderData: FlBorderData(show: false),
                  barGroups: groups,
                  titlesData: FlTitlesData(
                    leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 52, getTitlesWidget: (v, meta) {
                      final txt = v >= 1000 ? '${(v / 1000).toStringAsFixed(1)}k' : v.toStringAsFixed(0);
                      return SideTitleWidget(axisSide: meta.axisSide, child: Text(txt, style: context.textStyles.labelSmall));
                    })),
                    bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 28, interval: _bottomInterval(groups.length), getTitlesWidget: (value, meta) {
                      final idx = value.round();
                      if (idx < 0 || idx >= labels.length) return const SizedBox.shrink();
                      return SideTitleWidget(axisSide: meta.axisSide, child: Text(labels[idx], style: context.textStyles.labelSmall));
                    })),
                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendPill extends StatelessWidget {
  final String label;
  final Color color;

  const _LegendPill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Text(label, style: context.textStyles.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurface)),
        ],
      ),
    );
  }
}

class _EmptyChartCard extends StatelessWidget {
  final String title;

  const _EmptyChartCard({required this.title});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Center(
          child: Text('No data available', style: context.textStyles.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
      ),
    );
  }
}

class BodyMetricChart extends StatelessWidget {
  final String title;
  final Map<String, double> data;
  final Color color;

  const BodyMetricChart({super.key, required this.title, required this.data, required this.color});

  @override
  Widget build(BuildContext context) {
    final entries = data.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final spots = entries.asMap().entries.map((e) => FlSpot(e.key.toDouble(), e.value.value)).toList();

    return Card(
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: context.textStyles.titleMedium?.semiBold),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              height: 200,
              child: LineChart(
                LineChartData(
                  gridData: FlGridData(show: true, drawVerticalLine: false, getDrawingHorizontalLine: (_) => FlLine(color: Theme.of(context).colorScheme.outlineVariant, strokeWidth: 1, dashArray: [4, 4])),
                  titlesData: FlTitlesData(
                    leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 40)),
                    bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  ),
                  borderData: FlBorderData(show: false),
                  lineBarsData: [
                    LineChartBarData(
                      spots: spots,
                      isCurved: true,
                      preventCurveOverShooting: true,
                      color: color,
                      barWidth: 3,
                      dotData: FlDotData(show: true),
                      belowBarData: BarAreaData(
                        show: true,
                        color: color.withValues(alpha: 0.1),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
