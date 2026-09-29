import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lift_cycle/models/exercise.dart';
import 'package:lift_cycle/theme.dart';

/// Editor to select exercises and define their order inside a session template.
///
/// - Selection is done via chips.
/// - Ordering is done via drag & drop in a ReorderableListView.
class ExerciseOrderEditor extends StatelessWidget {
  final List<Exercise> allExercises;
  final List<String> selectedExerciseIds;
  final ValueChanged<String> onToggle;
  final ValueChanged<List<String>> onReorder;

  const ExerciseOrderEditor({
    super.key,
    required this.allExercises,
    required this.selectedExerciseIds,
    required this.onToggle,
    required this.onReorder,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final idToExercise = <String, Exercise>{for (final e in allExercises) e.id: e};
    final selected = [
      for (final id in selectedExerciseIds)
        if (idToExercise[id] != null) idToExercise[id]!,
    ];

    final estimatedHeight = selected.length * 56.0 + 16.0;
    final listHeight = math.min(estimatedHeight, 280.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('Order', style: context.textStyles.titleMedium?.semiBold)),
            Text(
              '${selected.length} selected',
              style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        if (selected.isEmpty)
          Text(
            'Select exercises below, then drag them here to reorder.',
            style: context.textStyles.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          )
        else
          SizedBox(
            height: listHeight,
            child: ReorderableListView.builder(
              itemCount: selected.length,
              buildDefaultDragHandles: false,
              onReorder: (oldIndex, newIndex) {
                final next = [...selectedExerciseIds];
                if (newIndex > oldIndex) newIndex -= 1;
                if (oldIndex < 0 || oldIndex >= next.length) return;
                if (newIndex < 0 || newIndex >= next.length) return;
                final moved = next.removeAt(oldIndex);
                next.insert(newIndex, moved);
                onReorder(next);
              },
              itemBuilder: (context, index) {
                final e = selected[index];
                return Material(
                  key: ValueKey('exercise_order_${e.id}'),
                  color: Colors.transparent,
                  child: ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    leading: ReorderableDragStartListener(
                      index: index,
                      child: Icon(Icons.drag_handle, color: theme.colorScheme.onSurfaceVariant),
                    ),
                    title: Text(e.name, style: context.textStyles.bodyMedium?.semiBold),
                    trailing: IconButton(
                      tooltip: 'Remove',
                      onPressed: () => onToggle(e.id),
                      icon: const Icon(Icons.close),
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                );
              },
            ),
          ),
        const SizedBox(height: AppSpacing.lg),
        Text('Exercises', style: context.textStyles.titleMedium?.semiBold),
        const SizedBox(height: AppSpacing.sm),
        if (allExercises.isEmpty)
          Text(
            'You don\'t have any exercises yet. Create your first one here and it will be added to this session.',
            style: context.textStyles.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          )
        else
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: allExercises.map((e) {
              final isSelected = selectedExerciseIds.contains(e.id);
              return FilterChip(
                selected: isSelected,
                label: Text(e.name, style: context.textStyles.labelMedium),
                onSelected: (_) => onToggle(e.id),
              );
            }).toList(),
          ),
      ],
    );
  }
}
