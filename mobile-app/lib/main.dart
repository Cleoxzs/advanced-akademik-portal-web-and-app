import 'dart:async';
import 'package:flutter/material.dart';
import 'screens/login_screen.dart';
import 'screens/role_selection_screen.dart';
import 'screens/student/student_home_screen.dart';
import 'screens/student/student_login_screen.dart';
import 'screens/teacher_shell.dart';
import 'services/resilient_http_overrides.dart';
import 'services/student_service.dart';
import 'services/teacher_service.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  ResilientHttpOverrides.install();
  runApp(const PortalSekolahApp());
}

class PortalSekolahApp extends StatefulWidget {
  const PortalSekolahApp({super.key});

  @override
  State<PortalSekolahApp> createState() => _PortalSekolahAppState();
}

class _PortalSekolahAppState extends State<PortalSekolahApp> {
  final TeacherService _teacherService = TeacherService();
  final StudentService _studentService = StudentService();
  AppRole? _selectedRole;
  Timer? _failsafeTimer;
  Timer? _minSplashTimer;
  bool _minSplashDone = false;

  @override
  void initState() {
    super.initState();
    unawaited(_initBoth());
    _minSplashTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _minSplashDone = true);
    });
    _failsafeTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && (!_teacherService.isInitialized || !_minSplashDone)) {
        _teacherService.isInitialized = true;
        _minSplashDone = true;
        setState(() {});
      }
    });
  }

  Future<void> _initBoth() async {
    await _teacherService.initialize();
    if (_teacherService.isConfigured && _teacherService.teacher == null) {
      await _studentService.restoreSession();
    }
  }

  @override
  void dispose() {
    _minSplashTimer?.cancel();
    _failsafeTimer?.cancel();
    _teacherService.dispose();
    _studentService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_teacherService, _studentService]),
      builder: (context, _) {
        Widget home;
        if (!_teacherService.isInitialized || !_minSplashDone) {
          home = _StartupLoadingScreen(schoolName: _teacherService.schoolName);
        } else if (_teacherService.teacher != null) {
          home = TeacherShell(service: _teacherService);
        } else if (_studentService.student != null) {
          home = StudentHomeScreen(service: _studentService);
        } else if (_selectedRole == AppRole.siswa) {
          home = StudentLoginScreen(
            schoolName: _teacherService.schoolName,
            service: _studentService,
            onBackToRole: () => setState(() => _selectedRole = null),
          );
        } else if (_selectedRole == AppRole.pengajar) {
          home = LoginScreen(
            service: _teacherService,
            onBackToRole: () => setState(() => _selectedRole = null),
          );
        } else {
          home = RoleSelectionScreen(
            schoolName: _teacherService.schoolName,
            onSelectRole: (role) => setState(() => _selectedRole = role),
          );
        }

        return MaterialApp(
          title: 'Sekolahin.Remington',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          home: AnimatedSwitcher(
            duration: const Duration(milliseconds: 360),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: KeyedSubtree(
              key: ValueKey(home.runtimeType),
              child: home,
            ),
          ),
        );
      },
    );
  }
}

class _StartupLoadingScreen extends StatelessWidget {
  final String schoolName;

  const _StartupLoadingScreen({required this.schoolName});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/images/banner1.jpg',
            fit: BoxFit.cover,
          ),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppTheme.deepBlue.withValues(alpha: 0.72),
                  AppTheme.royalBlue.withValues(alpha: 0.85),
                ],
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 600),
                curve: Curves.easeOutCubic,
                builder: (context, val, child) => Opacity(
                  opacity: val,
                  child: Transform.scale(
                    scale: 0.9 + (0.1 * val),
                    child: child,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.2),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Image.asset(
                        'assets/images/logo_sekolah.jpg',
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Sekolahin.Remington',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 25,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$schoolName • Portal Siswa & Pengajar',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFDDE3FF),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 28),
                    const SizedBox(
                      width: 26,
                      height: 26,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.6,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
