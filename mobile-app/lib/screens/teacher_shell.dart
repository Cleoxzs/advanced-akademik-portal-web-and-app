import 'package:flutter/material.dart';
import '../services/teacher_service.dart';
import '../theme/app_theme.dart';
import 'teacher_attendance_screen.dart';
import 'teacher_home_screen.dart';
import 'teacher_schedule_screen.dart';

class TeacherShell extends StatefulWidget {
  final TeacherService service;

  const TeacherShell({super.key, required this.service});

  @override
  State<TeacherShell> createState() => _TeacherShellState();
}

class _TeacherShellState extends State<TeacherShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      TeacherHomeScreen(service: widget.service),
      TeacherAttendanceScreen(service: widget.service, isActive: _index == 1),
      TeacherScheduleScreen(service: widget.service),
    ];

    return Scaffold(
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 240),
        switchInCurve: Curves.easeOutCubic,
        child: KeyedSubtree(
          key: ValueKey(_index),
          child: pages[_index],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AppTheme.surface,
          border: Border(top: BorderSide(color: AppTheme.border)),
        ),
        child: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (i) => setState(() => _index = i),
          backgroundColor: AppTheme.surface,
          indicatorColor: AppTheme.royalBlue.withValues(alpha: 0.12),
          height: 68,
          destinations: [
            NavigationDestination(
              icon: Image.asset('icon-app/home.png', width: 24, height: 24),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Image.asset('icon-app/qr.png', width: 24, height: 24),
              label: 'Absensi',
            ),
            NavigationDestination(
              icon: Image.asset('icon-app/calendar.png', width: 24, height: 24),
              label: 'Jadwal',
            ),
          ],
        ),
      ),
    );
  }
}
