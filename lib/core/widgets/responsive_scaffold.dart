import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/core/widgets/notebook_widgets.dart';

class ResponsiveScaffold extends StatelessWidget {
  const ResponsiveScaffold({
    super.key,
    required this.currentPath,
    required this.child,
  });

  final String currentPath;
  final Widget child;

  static const _tabs = [
    _NavTab(label: 'Home', icon: Icons.home_outlined, activeIcon: Icons.home_rounded, route: '/home'),
    _NavTab(label: 'Library', icon: Icons.menu_book_outlined, activeIcon: Icons.menu_book_rounded, route: '/games'),
    _NavTab(label: 'Social', icon: Icons.people_outline_rounded, activeIcon: Icons.people_rounded, route: '/social'),
    _NavTab(label: 'Ranks', icon: Icons.emoji_events_outlined, activeIcon: Icons.emoji_events_rounded, route: '/leaderboards'),
    _NavTab(label: 'Profile', icon: Icons.person_outline_rounded, activeIcon: Icons.person_rounded, route: '/profile'),
  ];

  int _selectedIndex() {
    if (currentPath == '/games') return 1;
    if (currentPath.startsWith('/social')) return 2;
    if (currentPath.startsWith('/leaderboards')) return 3;
    if (currentPath.startsWith('/profile') || currentPath.startsWith('/settings')) {
      return 4;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final colors = context.notebookColors;
    final selectedIndex = _selectedIndex();

    if (width >= 740) {
      final extended = width >= 1120;
      return Scaffold(
        body: RuledPaperBackground(
          showMargin: false,
          child: Row(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: colors.paperCard,
                  border: Border(
                    right: BorderSide(color: colors.borderSketch, width: 1.6),
                  ),
                ),
                child: SafeArea(
                  child: NavigationRail(
                    extended: extended,
                    labelType: extended
                        ? NavigationRailLabelType.none
                        : NavigationRailLabelType.all,
                    backgroundColor: Colors.transparent,
                    selectedIndex: selectedIndex,
                    indicatorColor: colors.accentBlue.withValues(alpha: 0.16),
                    selectedIconTheme: IconThemeData(color: colors.accentBlue),
                    selectedLabelTextStyle: TextStyle(
                      color: colors.accentBlue,
                      fontWeight: FontWeight.w800,
                    ),
                    unselectedLabelTextStyle: TextStyle(
                      color: colors.inkMuted,
                      fontWeight: FontWeight.w600,
                    ),
                    leading: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 16, 12, 24),
                      child: extended
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.menu_book_rounded,
                                    color: colors.accentBlue, size: 28),
                                const SizedBox(width: 10),
                                Text(
                                  'Notebook Club',
                                  style: NotebookTheme.handwritten(
                                    fontSize: 24,
                                    color: colors.ink,
                                  ),
                                ),
                              ],
                            )
                          : Icon(Icons.menu_book_rounded,
                              color: colors.accentBlue, size: 28),
                    ),
                    onDestinationSelected: (idx) => context.go(_tabs[idx].route),
                    destinations: _tabs
                        .map(
                          (t) => NavigationRailDestination(
                            icon: Icon(t.icon),
                            selectedIcon: Icon(t.activeIcon),
                            label: Text(t.label),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
              Expanded(child: child),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: RuledPaperBackground(showMargin: false, child: child),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: colors.paperCard,
          border: Border(
            top: BorderSide(color: colors.borderSketch, width: 1.6),
          ),
        ),
        child: NavigationBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          selectedIndex: selectedIndex,
          indicatorColor: colors.accentBlue.withValues(alpha: 0.16),
          onDestinationSelected: (idx) => context.go(_tabs[idx].route),
          destinations: _tabs
              .map(
                (t) => NavigationDestination(
                  icon: Icon(t.icon),
                  selectedIcon: Icon(t.activeIcon, color: colors.accentBlue),
                  label: t.label,
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}

class _NavTab {
  const _NavTab({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.route,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final String route;
}
