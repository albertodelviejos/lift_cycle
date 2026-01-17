import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lift_cycle/theme.dart';

/// Monthly calendar that highlights days that have at least one workout.
///
/// - Uses a 7-column grid (Mon-Sun).
/// - `workoutDayKeys` must be normalized as `yyyy-MM-dd` in local time.
/// - When a day is tapped, calls [onDaySelected] with the local date.
class WorkoutCalendar extends StatefulWidget {
  final Set<String> workoutDayKeys;
  final ValueChanged<DateTime>? onDaySelected;
  final DateTime? initialMonth;

  const WorkoutCalendar({super.key, required this.workoutDayKeys, this.onDaySelected, this.initialMonth});

  static String dayKey(DateTime date) {
    final local = DateTime(date.year, date.month, date.day);
    return DateFormat('yyyy-MM-dd').format(local);
  }

  @override
  State<WorkoutCalendar> createState() => _WorkoutCalendarState();
}

class _WorkoutCalendarState extends State<WorkoutCalendar> {
  late DateTime _visibleMonth;
  DateTime? _selectedDay;

  @override
  void initState() {
    super.initState();
    final base = widget.initialMonth ?? DateTime.now();
    _visibleMonth = DateTime(base.year, base.month);
  }

  void _shiftMonth(int delta) {
    setState(() {
      _visibleMonth = DateTime(_visibleMonth.year, _visibleMonth.month + delta);
      _selectedDay = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final monthLabel = DateFormat('MMMM y').format(_visibleMonth);

    final firstDayOfMonth = DateTime(_visibleMonth.year, _visibleMonth.month, 1);
    final daysInMonth = DateTime(_visibleMonth.year, _visibleMonth.month + 1, 0).day;

    // DateTime.weekday is Mon=1..Sun=7.
    final firstWeekday = firstDayOfMonth.weekday;
    final leadingEmptyCells = firstWeekday - 1;
    final totalCells = leadingEmptyCells + daysInMonth;
    final trailingEmptyCells = (7 - (totalCells % 7)) % 7;
    final gridCount = totalCells + trailingEmptyCells;

    return Card(
      child: Padding(
        padding: AppSpacing.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: Text(
                      monthLabel,
                      key: ValueKey(monthLabel),
                      style: context.textStyles.titleMedium?.semiBold,
                    ),
                  ),
                ),
                _MonthIconButton(
                  icon: Icons.chevron_left,
                  onPressed: () => _shiftMonth(-1),
                ),
                const SizedBox(width: AppSpacing.xs),
                _MonthIconButton(
                  icon: Icons.chevron_right,
                  onPressed: () => _shiftMonth(1),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            _WeekdayHeaderRow(),
            const SizedBox(height: AppSpacing.sm),
            GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              shrinkWrap: true,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: gridCount,
              itemBuilder: (context, index) {
                final dayIndex = index - leadingEmptyCells + 1;
                if (dayIndex < 1 || dayIndex > daysInMonth) return const SizedBox.shrink();

                final date = DateTime(_visibleMonth.year, _visibleMonth.month, dayIndex);
                final key = WorkoutCalendar.dayKey(date);

                final hasWorkout = widget.workoutDayKeys.contains(key);
                final isToday = _isSameDay(date, DateTime.now());
                final isSelected = _selectedDay != null && _isSameDay(date, _selectedDay!);

                final bg = isSelected
                    ? theme.colorScheme.primary
                    : hasWorkout
                    ? theme.colorScheme.secondaryContainer
                    : theme.colorScheme.surface;
                final fg = isSelected
                    ? theme.colorScheme.onPrimary
                    : hasWorkout
                    ? theme.colorScheme.onSecondaryContainer
                    : theme.colorScheme.onSurface;

                return _DayCell(
                  day: dayIndex,
                  isToday: isToday,
                  hasWorkout: hasWorkout,
                  background: bg,
                  foreground: fg,
                  outline: isToday && !isSelected ? theme.colorScheme.primary : null,
                  onTap: () {
                    setState(() => _selectedDay = date);
                    widget.onDaySelected?.call(date);
                  },
                );
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text('Día con entreno', style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                const Spacer(),
                Text('Toca un día para ver detalle', style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  bool _isSameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
}

class _MonthIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onPressed;

  const _MonthIconButton({required this.icon, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IconButton(
      onPressed: onPressed,
      icon: Icon(icon, color: theme.colorScheme.onSurface),
      style: IconButton.styleFrom(
        backgroundColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      ),
    );
  }
}

class _WeekdayHeaderRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labels = const ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
    return Row(
      children: labels
          .map(
            (d) => Expanded(
              child: Center(
                child: Text(
                  d,
                  style: context.textStyles.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ),
          )
          .toList(),
    );
  }
}

class _DayCell extends StatelessWidget {
  final int day;
  final bool isToday;
  final bool hasWorkout;
  final Color background;
  final Color foreground;
  final Color? outline;
  final VoidCallback onTap;

  const _DayCell({
    required this.day,
    required this.isToday,
    required this.hasWorkout,
    required this.background,
    required this.foreground,
    required this.onTap,
    this.outline,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(
              color: outline ?? theme.colorScheme.outline.withValues(alpha: hasWorkout ? 0 : 0.15),
              width: outline != null ? 1.5 : 1,
            ),
          ),
          child: Center(
            child: Text(
              '$day',
              style: context.textStyles.bodyMedium?.copyWith(
                color: foreground,
                fontWeight: hasWorkout || isToday ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
