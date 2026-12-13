import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lift_cycle/auth/supabase_auth_manager.dart';
import 'package:lift_cycle/nav.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/services/workout_service.dart';
import 'package:lift_cycle/services/body_metrics_service.dart';
import 'package:lift_cycle/services/program_service.dart';
import 'package:lift_cycle/services/streak_service.dart';
import 'package:lift_cycle/theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _nameController = TextEditingController();
  final _heightController = TextEditingController();
  final _weightController = TextEditingController();
  final _bodyFatController = TextEditingController();
  final _stepsController = TextEditingController();

  DateTime? _birthDate;
  String? _sex;

  bool _savingName = false;
  String? _nameError;

  bool _savingProfile = false;
  bool _changingUnits = false;
  bool _deletingAccount = false;
  String? _profileError;

  bool _loadingSpecialShortcut = false;
  bool? _specialShortcutUsed;

  // New key so the previous one-time access (Legs #2) doesn't carry over.
  String _specialShortcutKey(String userId) => 'force_session_arms_weak_points_2_used:$userId';

  Future<void> _loadSpecialShortcutUsed() async {
    final userId = context.read<UserService>().currentUser?.id;
    if (userId == null) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      final used = prefs.getBool(_specialShortcutKey(userId)) ?? false;
      if (mounted) setState(() => _specialShortcutUsed = used);
    } catch (e) {
      debugPrint('SettingsScreen: failed to read special shortcut prefs: $e');
      // If prefs fail (e.g., plugin issue on some platforms), default to not used.
      if (mounted) setState(() => _specialShortcutUsed = false);
    }
  }

  String? _findArmsWeakPoints2SessionTypeId() {
    final programService = context.read<ProgramService>();
    final activeProgram = programService.activeProgram;
    if (activeProgram == null) return null;

    final sessions = programService.getSessionsForProgram(activeProgram.id);
    // Match rules (flexible):
    // - label == "2" AND name contains "arms" or "weak" (case-insensitive)
    // - OR name contains "arms & weak points #2" variants
    for (final s in sessions) {
      final name = s.name.trim().toLowerCase();
      final label = s.label.trim();
      final looksLikeTarget = name.contains('arms') || name.contains('weak');
      final looksLikeTwo = label == '2' || name.contains('#2') || name.contains(' 2') || name.contains('2 ');
      if (looksLikeTarget && looksLikeTwo) return s.id;
    }
    return null;
  }

  Future<void> _startArmsWeakPoints2Once() async {
    final user = context.read<UserService>().currentUser;
    if (user == null) return;

    if (_specialShortcutUsed == true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('This shortcut has already been used.')));
      return;
    }

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (_) {
        final theme = Theme.of(context);
        return SafeArea(
          child: Padding(
            padding: AppSpacing.paddingLg,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Special shortcut', style: context.textStyles.titleLarge?.semiBold),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'This will start the "Arms & Weak Points #2" session from your active program.\n\n'
                  'It is a one-time shortcut and will be disabled afterwards.',
                  style: context.textStyles.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    Expanded(child: OutlinedButton(onPressed: () => context.pop(false), child: const Text('Cancel'))),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(child: FilledButton(onPressed: () => context.pop(true), child: const Text('Start'))),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() => _loadingSpecialShortcut = true);
    try {
      final sessionTypeId = _findArmsWeakPoints2SessionTypeId();
      if (sessionTypeId == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Couldn\'t find an "Arms & Weak Points #2" session in your active program.')),
        );
        return;
      }

      // Mark as used BEFORE navigating to avoid double taps.
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_specialShortcutKey(user.id), true);
      } catch (e) {
        debugPrint('SettingsScreen: failed to persist special shortcut prefs: $e');
      }

      if (!mounted) return;
      setState(() => _specialShortcutUsed = true);
      context.push('${AppRoutes.workout}/$sessionTypeId');
    } catch (e, st) {
      debugPrint('SettingsScreen: start special session failed: $e');
      debugPrint('$st');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn\'t start the session.')),
      );
    } finally {
      if (mounted) setState(() => _loadingSpecialShortcut = false);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _heightController.dispose();
    _weightController.dispose();
    _bodyFatController.dispose();
    _stepsController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final user = context.read<UserService>().currentUser;
    final bodyMetrics = context.read<BodyMetricsService>();
    if (user != null && _nameController.text.isEmpty) {
      _nameController.text = user.name;
    }

    if (user != null && _heightController.text.isEmpty && user.heightCm != null) {
      _heightController.text = user.heightCm!.toStringAsFixed(user.heightCm!.truncateToDouble() == user.heightCm ? 0 : 1);
    }
    _sex ??= user?.sex;
    _birthDate ??= user?.birthDate;

    final latest = bodyMetrics.getLatestMetric();
    if (latest != null && _weightController.text.isEmpty && latest.weight != null) {
      _weightController.text = latest.weight!.toStringAsFixed(latest.weight!.truncateToDouble() == latest.weight ? 0 : 1);
    }
    if (latest != null && _bodyFatController.text.isEmpty && latest.bodyFat != null) {
      _bodyFatController.text = latest.bodyFat!.toStringAsFixed(latest.bodyFat!.truncateToDouble() == latest.bodyFat ? 0 : 1);
    }
    if (latest != null && _stepsController.text.isEmpty && latest.steps != null) {
      _stepsController.text = latest.steps!.toString();
    }

    // Load one-time shortcut state once the user is available.
    if (_specialShortcutUsed == null) {
      _loadSpecialShortcutUsed();
    }
  }

  Future<void> _saveName() async {
    final userService = context.read<UserService>();
    final user = userService.currentUser;
    if (user == null) return;

    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Name can\'t be empty');
      return;
    }

    setState(() {
      _nameError = null;
      _savingName = true;
    });

    try {
      await userService.updateUser(user.copyWith(name: name, updatedAt: DateTime.now()));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profile updated')));
      }
    } catch (e) {
      debugPrint('Failed to update profile: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Couldn\'t save profile')));
      }
    } finally {
      if (mounted) setState(() => _savingName = false);
    }
  }

  Future<void> _signOut() async {
    final auth = context.read<SupabaseAuthManager>();
    try {
      await auth.signOut();
      if (mounted) context.go(AppRoutes.login);
    } catch (e) {
      debugPrint('Sign out error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Couldn\'t sign out')));
      }
    }
  }

  Future<void> _deleteAccount() async {
    final user = context.read<UserService>().currentUser;
    if (user == null) return;
    final auth = context.read<SupabaseAuthManager>();
    final workouts = context.read<WorkoutService>();

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final cs = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: Padding(
            padding: AppSpacing.paddingLg,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Delete account?', style: sheetContext.textStyles.titleLarge?.semiBold),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'This permanently deletes your account and everything in it: programs, exercises, '
                  'workout history, body metrics and food log. Workouts on this phone that haven\'t '
                  'been uploaded yet are deleted too.\n\nThis can\'t be undone.',
                  style: sheetContext.textStyles.bodyMedium?.withColor(cs.onSurfaceVariant),
                ),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    Expanded(child: OutlinedButton(onPressed: () => sheetContext.pop(false), child: const Text('Cancel'))),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => sheetContext.pop(true),
                        style: FilledButton.styleFrom(backgroundColor: cs.error, foregroundColor: cs.onError),
                        child: const Text('Delete'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deletingAccount = true);
    try {
      await auth.deleteUser(context);
    } catch (e) {
      debugPrint('Delete account failed: $e');
      if (mounted) {
        setState(() => _deletingAccount = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Couldn\'t delete your account. Check your connection and try again.')),
        );
      }
      return;
    }
    await workouts.forgetUser(user.id);
    if (mounted) context.go(AppRoutes.login);
  }

  int? _computedAgeFromBirthDate(DateTime? birthDate) {
    if (birthDate == null) return null;
    final now = DateTime.now();
    var age = now.year - birthDate.year;
    final hadBirthdayThisYear = (now.month > birthDate.month) || (now.month == birthDate.month && now.day >= birthDate.day);
    if (!hadBirthdayThisYear) age -= 1;
    return age.clamp(0, 120);
  }

  double? _parseNullableDouble(String raw) {
    final cleaned = raw.trim().replaceAll(',', '.');
    if (cleaned.isEmpty) return null;
    final v = double.tryParse(cleaned);
    if (v == null) return null;
    if (v.isNaN || v.isInfinite) return null;
    return v;
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final initial = _birthDate ?? DateTime(now.year - 25, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 120, 1, 1),
      lastDate: now,
      helpText: 'Date of birth',
    );
    if (picked != null && mounted) {
      setState(() => _birthDate = picked);
    }
  }

  String _formatDateYmd(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _saveProfile() async {
    final userService = context.read<UserService>();
    final bodyMetricsService = context.read<BodyMetricsService>();
    final user = userService.currentUser;
    if (user == null) return;

    final height = _parseNullableDouble(_heightController.text);
    final weight = _parseNullableDouble(_weightController.text);
    final bodyFat = _parseNullableDouble(_bodyFatController.text);
    final steps = int.tryParse(_stepsController.text.trim());

    if (height != null && (height < 50 || height > 260)) {
      setState(() => _profileError = 'Invalid height (use cm: 50–260)');
      return;
    }
    if (weight != null && (weight <= 0 || weight > 1000)) {
      setState(() => _profileError = 'Invalid weight');
      return;
    }
    if (bodyFat != null && (bodyFat < 0 || bodyFat > 80)) {
      setState(() => _profileError = 'Invalid body fat % (0–80)');
      return;
    }
    if (_stepsController.text.trim().isNotEmpty && (steps == null || steps < 0 || steps > 200000)) {
      setState(() => _profileError = 'Invalid steps (0–200000)');
      return;
    }

    setState(() {
      _profileError = null;
      _savingProfile = true;
    });

    try {
      await userService.updateUser(
        user.copyWith(
          sex: (_sex ?? '').trim().isEmpty ? null : _sex,
          birthDate: _birthDate,
          heightCm: height,
          updatedAt: DateTime.now(),
        ),
      );

      // Save weight/body fat as a body_metrics entry for today.
      if (weight != null || bodyFat != null || steps != null) {
        await bodyMetricsService.upsertTodayMetric(userId: user.id, weight: weight, bodyFat: bodyFat, steps: steps);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Details saved')));
      }
    } catch (e) {
      debugPrint('Failed to save profile: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Couldn\'t save details')));
      }
    } finally {
      if (mounted) setState(() => _savingProfile = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final userService = context.watch<UserService>();
    final bodyMetricsService = context.watch<BodyMetricsService>();
    final streakService = context.watch<StreakService?>() ?? StreakService.instance;
    // Keep ProgramService in scope so the one-time shortcut can find sessions.
    context.watch<ProgramService>();
    final useKg = userService.currentUser?.useKg ?? true;
    final cs = Theme.of(context).colorScheme;
    final user = userService.currentUser;
    final age = _computedAgeFromBirthDate(_birthDate);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: AppSpacing.paddingMd,
        children: [
          const SizedBox(height: AppSpacing.md),
          Text('Account', style: context.textStyles.titleLarge?.semiBold),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: Padding(
              padding: AppSpacing.paddingMd,
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                        ),
                        child: Icon(Icons.person_outline, color: cs.onPrimaryContainer),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(user?.name ?? 'User', style: context.textStyles.titleMedium?.semiBold),
                            const SizedBox(height: AppSpacing.xs),
                            Text(user?.email ?? '', style: context.textStyles.bodySmall?.withColor(cs.onSurfaceVariant)),
                          ],
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _savingName ? null : _signOut,
                        icon: Icon(Icons.logout, color: cs.primary),
                        label: Text('Sign out', style: TextStyle(color: cs.primary)),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _nameController,
                    decoration: InputDecoration(
                      labelText: 'Name',
                      prefixIcon: const Icon(Icons.badge_outlined),
                      errorText: _nameError,
                    ),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _saveName(),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: (_savingName || user == null) ? null : _saveName,
                      icon: _savingName
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: cs.onPrimary),
                            )
                          : Icon(Icons.save_outlined, color: cs.onPrimary),
                      label: Text(_savingName ? 'Saving...' : 'Save changes', style: TextStyle(color: cs.onPrimary)),
                    ),
                  ),
                  if (kIsWeb) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'You stay signed in on this browser. You can sign out at any time.',
                      style: context.textStyles.bodySmall?.withColor(cs.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text('Reminders', style: context.textStyles.titleLarge?.semiBold),
          const SizedBox(height: AppSpacing.md),
          Card(child: Column(children: [
            SwitchListTile(
              secondary: const Icon(Icons.fitness_center_rounded),
              title: const Text('Workout reminder'),
              subtitle: const Text('Notify me at 20:00 if I haven\'t logged a workout'),
              value: streakService.workoutReminder,
              onChanged: user == null ? null : (enabled) async {
                final granted = await streakService.setReminder(user.id, meals: false, enabled: enabled);
                if (!granted && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Turn on Lift Cycle notifications in Settings to get reminders.')));
                }
              },
            ),
            SwitchListTile(
              secondary: const Icon(Icons.restaurant_rounded),
              title: const Text('Meal logging reminder'),
              subtitle: const Text('Notify me at 21:00 if I haven\'t logged any meals'),
              value: streakService.mealReminder,
              onChanged: user == null ? null : (enabled) async {
                final granted = await streakService.setReminder(user.id, meals: true, enabled: enabled);
                if (!granted && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Turn on Lift Cycle notifications in Settings to get reminders.')));
                }
              },
            ),
          ])),
          const SizedBox(height: AppSpacing.xl),
          Text('Library', style: context.textStyles.titleLarge?.semiBold),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(color: cs.tertiaryContainer, borderRadius: BorderRadius.circular(AppRadius.lg)),
                    child: Icon(Icons.fitness_center, color: cs.onTertiaryContainer),
                  ),
                  title: const Text('Exercises'),
                  subtitle: const Text('Create and edit your exercise library'),
                  trailing: Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
                  onTap: user == null ? null : () => context.push(AppRoutes.exercises),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Text('Personal details', style: context.textStyles.titleLarge?.semiBold),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: Padding(
              padding: AppSpacing.paddingMd,
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: cs.secondaryContainer,
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                        ),
                        child: Icon(Icons.manage_accounts_outlined, color: cs.onSecondaryContainer),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Profile', style: context.textStyles.titleMedium?.semiBold),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              'Used for calculations like calories and progress.',
                              style: context.textStyles.bodySmall?.withColor(cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  DropdownButtonFormField<String>(
                    key: ValueKey(_sex),
                    isExpanded: true,
                    initialValue: (_sex == null || (_sex ?? '').isEmpty) ? null : _sex,
                    decoration: const InputDecoration(
                      labelText: 'Sex',
                      prefixIcon: Icon(Icons.wc_outlined),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'male', child: Text('Male')),
                      DropdownMenuItem(value: 'female', child: Text('Female')),
                      DropdownMenuItem(value: 'other', child: Text('Other')),
                      DropdownMenuItem(value: 'unspecified', child: Text('Prefer not to say')),
                    ],
                    onChanged: _savingProfile ? null : (v) => setState(() => _sex = v),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  InkWell(
                    onTap: _savingProfile ? null : _pickBirthDate,
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Date of birth',
                        prefixIcon: Icon(Icons.cake_outlined),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _birthDate == null
                                  ? 'Select'
                                  : _formatDateYmd(_birthDate!),
                              style: context.textStyles.bodyMedium,
                            ),
                          ),
                          if (age != null)
                            Text(
                              '$age yrs',
                              style: context.textStyles.bodySmall?.withColor(cs.onSurfaceVariant),
                            ),
                          const SizedBox(width: AppSpacing.sm),
                          Icon(Icons.calendar_month_outlined, color: cs.primary),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _heightController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Height (cm)',
                            prefixIcon: Icon(Icons.height_outlined),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: TextField(
                          controller: _weightController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: useKg ? 'Weight (kg)' : 'Weight (lb)',
                            prefixIcon: const Icon(Icons.monitor_weight_outlined),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _bodyFatController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Body fat (%)',
                      prefixIcon: Icon(Icons.percent_outlined),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _stepsController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Steps (today)',
                      prefixIcon: Icon(Icons.directions_walk_outlined),
                    ),
                  ),
                  if (_profileError != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _profileError!,
                        style: context.textStyles.bodySmall?.withColor(cs.error),
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: (_savingProfile || _changingUnits || user == null) ? null : _saveProfile,
                      icon: _savingProfile
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: cs.onPrimary),
                            )
                          : Icon(Icons.save_outlined, color: cs.onPrimary),
                      label: Text(_savingProfile ? 'Saving...' : 'Save details', style: TextStyle(color: cs.onPrimary)),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Tip: weight, body fat and steps are saved as today\'s body metrics.',
                    style: context.textStyles.bodySmall?.withColor(cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text('Preferences', style: context.textStyles.titleLarge?.semiBold),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Use Kilograms'),
                  subtitle: Text(useKg ? 'Currently using kg' : 'Currently using lb'),
                  value: useKg,
                  onChanged: (_changingUnits || _savingProfile) ? null : (_) async {
                    final workouts = context.read<WorkoutService>();
                    final metrics = context.read<BodyMetricsService>();
                    setState(() => _changingUnits = true);
                    try {
                      await userService.toggleUnits();
                      final user = userService.currentUser!;
                      await Future.wait([workouts.loadWorkouts(user.id), metrics.loadMetrics(user.id)]);
                      if (mounted) {
                        _weightController.clear();
                        setState(() {});
                      }
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not change weight units. Please retry.')));
                      }
                    } finally {
                      if (mounted) setState(() => _changingUnits = false);
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Text('Integrations', style: context.textStyles.titleLarge?.semiBold),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: Column(
              children: [
                Opacity(
                  opacity: bodyMetricsService.isAppleHealthSupported ? 1 : 0.6,
                  child: ListTile(
                    leading: Icon(Icons.favorite, color: Theme.of(context).colorScheme.error),
                    title: const Text('Apple Health'),
                    subtitle: Text(
                      bodyMetricsService.isAppleHealthSupported
                          ? (bodyMetricsService.isHealthConnected ? 'Connected' : 'Not connected')
                          : (kIsWeb ? 'Not available on web preview' : 'Only available on iOS'),
                    ),
                    trailing: bodyMetricsService.isHealthConnected
                        ? Icon(Icons.check_circle, color: Theme.of(context).colorScheme.tertiary)
                        : null,
                    onTap: () async {
                      if (!bodyMetricsService.isAppleHealthSupported) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Apple Health only works on an iPhone (HealthKit). It can\'t be connected from the web preview.')),
                        );
                        return;
                      }

                      final userId = userService.currentUser?.id;
                      if (userId == null) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Sign in to sync.')),
                        );
                        return;
                      }

                      try {
                        if (!bodyMetricsService.isHealthConnected) {
                          final granted = await bodyMetricsService.requestHealthPermissions();
                          if (!granted) {
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Permission not granted. Check Health permissions in Settings.')),
                            );
                            return;
                          }
                        }

                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Syncing with Apple Health...')));

                        await bodyMetricsService.syncFromHealth(userId, userUsesKg: useKg);

                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Apple Health synced (weight, body fat and steps).')),
                        );
                      } catch (e) {
                        debugPrint('Apple Health sync failed: $e');
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Couldn\'t sync. Check Health permissions and try again.')),
                          );
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Text('Special shortcuts', style: context.textStyles.titleLarge?.semiBold),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(AppRadius.lg)),
                    child: Icon(Icons.bolt, color: cs.onPrimaryContainer),
                  ),
                  title: const Text('Start “Arms & Weak Points #2” (one time only)'),
                  subtitle: Text(
                    (_specialShortcutUsed ?? false) ? 'Already used' : 'One time only, on your account',
                    style: context.textStyles.bodySmall?.withColor(cs.onSurfaceVariant),
                  ),
                  trailing: _loadingSpecialShortcut
                      ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: cs.primary))
                      : Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
                  onTap: (user == null || _loadingSpecialShortcut || (_specialShortcutUsed ?? false))
                      ? null
                      : _startArmsWeakPoints2Once,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Text('About', style: context.textStyles.titleLarge?.semiBold),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.fitness_center),
                  title: Text('Lift Cycle'),
                  subtitle: Text('Version 1.0.0'),
                ),
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('About'),
                  subtitle: const Text('Smart workout tracker for cyclical strength programs'),
                  onTap: () => showAboutDialog(
                    context: context,
                    applicationName: 'Lift Cycle',
                    applicationVersion: '1.0.0',
                    applicationIcon: const Icon(Icons.fitness_center, size: 48),
                    children: [
                      const Text('Track your strength training progress with cyclical programs, smart suggestions, and comprehensive analytics.'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Card(
            child: ListTile(
              leading: Icon(Icons.delete_forever_outlined, color: cs.error),
              title: Text('Delete account', style: TextStyle(color: cs.error)),
              subtitle: const Text('Permanently delete your account and all its data'),
              trailing: _deletingAccount
                  ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: cs.error))
                  : null,
              onTap: (user == null || _deletingAccount) ? null : _deleteAccount,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
      ),
    );
  }
}
