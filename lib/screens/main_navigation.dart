import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lift_cycle/widgets/entrance.dart';
import 'package:go_router/go_router.dart';
import 'package:lift_cycle/screens/home_screen.dart';
import 'package:lift_cycle/screens/programs_screen.dart';
import 'package:lift_cycle/screens/history_screen.dart';
import 'package:lift_cycle/screens/progress_screen.dart';
import 'package:lift_cycle/screens/nutrition_screen.dart';

class MainNavigation extends StatefulWidget {
  final int initialIndex;

  const MainNavigation({super.key, this.initialIndex = 0});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
  }

  @override
  void didUpdateWidget(covariant MainNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialIndex != widget.initialIndex) {
      _currentIndex = widget.initialIndex;
    }
  }

  final List<Widget> _screens = const [
    HomeScreen(),
    ProgramsScreen(),
    HistoryScreen(),
    ProgressScreen(),
    SizedBox.shrink(),
  ];

  void _onTap(int index) {
    if (index == _currentIndex) return;
    HapticFeedback.selectionClick();
    setState(() => _currentIndex = index);
    switch (index) {
      case 0:
        context.go('/');
        break;
      case 1:
        context.go('/programs');
        break;
      case 2:
        context.go('/history');
        break;
      case 3:
        context.go('/progress');
        break;
      case 4:
        context.go('/nutrition');
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Entrance(
          child: IndexedStack(index: _currentIndex, children: [
        ..._screens.take(4),
        if (_currentIndex == 4)
          const NutritionScreen()
        else
          const SizedBox.shrink(),
      ])),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
            border: Border(
                top: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant))),
        child: NavigationBar(
          selectedIndex: _currentIndex,
          onDestinationSelected: _onTap,
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: 'Today'),
            NavigationDestination(
                icon: Icon(Icons.fitness_center_rounded), label: 'Program'),
            NavigationDestination(icon: Icon(Icons.history), label: 'History'),
            NavigationDestination(
                icon: Icon(Icons.insights_rounded), label: 'Progress'),
            NavigationDestination(
                icon: Icon(Icons.restaurant_menu), label: 'Food'),
          ],
        ),
      ),
    );
  }
}
