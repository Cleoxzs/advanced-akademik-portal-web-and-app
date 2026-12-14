import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

enum AppRole { siswa, pengajar }

class RoleSelectionScreen extends StatelessWidget {
  final String schoolName;
  final ValueChanged<AppRole> onSelectRole;

  const RoleSelectionScreen({
    super.key,
    required this.schoolName,
    required this.onSelectRole,
  });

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
                  AppTheme.royalBlue.withValues(alpha: 0.88),
                ],
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                Expanded(
                  flex: 4,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          schoolName,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Portal Siswa & Pengajar',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFFDDE3FF),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.0, end: 1.0),
                  duration: const Duration(milliseconds: 450),
                  curve: Curves.easeOutCubic,
                  builder: (context, val, child) => Opacity(
                    opacity: val,
                    child: Transform.translate(
                      offset: Offset(0, 28 * (1 - val)),
                      child: child,
                    ),
                  ),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(22, 26, 22, 34),
                    decoration: const BoxDecoration(
                      color: AppTheme.canvas,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(32),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Pilih Masuk Sebagai',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Silakan pilih portal sesuai peran Anda di sekolah.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12.5, color: AppTheme.muted),
                        ),
                        const SizedBox(height: 18),
                        _RoleCard(
                          iconPath: 'icon-app/students.png',
                          title: 'Siswa',
                          subtitle: 'QR Absensi, Tugas, Nilai, Jadwal & Pengumuman',
                          accentColor: AppTheme.royalBlue,
                          onTap: () => onSelectRole(AppRole.siswa),
                        ),
                        const SizedBox(height: 14),
                        _RoleCard(
                          iconPath: 'icon-app/staff.png',
                          title: 'Pengajar (Guru)',
                          subtitle:
                              'QR Kantor, Tugas, Penilaian Kelas, Koreksi Wali & Rekap',
                          accentColor: AppTheme.emerald,
                          onTap: () => onSelectRole(AppRole.pengajar),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  final String iconPath;
  final String title;
  final String subtitle;
  final Color accentColor;
  final VoidCallback onTap;

  const _RoleCard({
    required this.iconPath,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppTheme.border, width: 1.2),
        ),
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Image.asset(iconPath),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.muted,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_ios, size: 17, color: accentColor),
          ],
        ),
      ),
    );
  }
}
