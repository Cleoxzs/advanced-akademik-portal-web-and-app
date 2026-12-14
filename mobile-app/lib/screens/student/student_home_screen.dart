import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/student_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/student_avatar.dart';
import 'student_pages.dart';

class StudentHomeScreen extends StatelessWidget {
  final StudentService service;

  const StudentHomeScreen({super.key, required this.service});

  Future<void> _open(BuildContext context, Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    await service.refreshAll();
  }

  @override
  Widget build(BuildContext context) {
    final s = service.student!;
    final pendingTasks = service.assignments.where((a) => !a.isSubmitted).toList();

    return Scaffold(
      backgroundColor: AppTheme.canvas,
      body: RefreshIndicator(
        onRefresh: service.refreshAll,
        color: AppTheme.royalBlue,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Profil Murid (Biru Royal)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                decoration: const BoxDecoration(
                  color: AppTheme.royalBlue,
                  borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Row(
                    children: [
                      StudentAvatar(
                        photoUrl: s.photoUrl,
                        fullName: s.fullName,
                        size: 56,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.fullName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${s.className} • NISN ${s.nisn}',
                              style: const TextStyle(
                                color: Color(0xFFD6DCFF),
                                fontSize: 12.5,
                              ),
                            ),
                            if (s.homeroomTeacherName != null)
                              Text(
                                'Wali Kelas: ${s.homeroomTeacherName}',
                                style: const TextStyle(
                                  color: Color(0xFFD6DCFF),
                                  fontSize: 11.5,
                                ),
                              ),
                            const SizedBox(height: 5),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: service.isHolidayToday
                                    ? AppTheme.amber
                                    : (service.hasAttendedToday ? AppTheme.emerald : AppTheme.tileBlue),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                service.isHolidayToday
                                    ? 'Libur'
                                    : (service.hasAttendedToday ? 'Hadir Hari Ini' : 'Belum Absen'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: service.logout,
                        tooltip: 'Keluar',
                        icon: const Icon(Icons.logout, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),

              Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Menu Siswa',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                    const SizedBox(height: 12),
                    GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 1.28,
                      children: [
                        _MenuCard(
                          gifPath: 'icon-app/Student-Gif Icon/approved.gif',
                          title: 'QR Absensi',
                          subtitle: service.hasAttendedToday
                              ? 'Sudah terabsensi hari ini'
                              : 'Tunjukkan QR absensi',
                          onTap: () => _open(
                            context,
                            StudentQrPage(service: service),
                          ),
                        ),
                        _MenuCard(
                          gifPath: 'icon-app/Student-Gif Icon/assignment.gif',
                          title: 'Tugas',
                          subtitle: pendingTasks.isEmpty
                              ? 'Semua beres'
                              : '${pendingTasks.length} belum dikerjakan',
                          badgeCount: pendingTasks.length,
                          onTap: () => _open(
                            context,
                            StudentTasksPage(service: service),
                          ),
                        ),
                        _MenuCard(
                          gifPath: 'icon-app/Student-Gif Icon/calendar.gif',
                          title: 'Kalender & Jadwal',
                          subtitle: 'Jadwal & deadline',
                          onTap: () => _open(
                            context,
                            StudentCalendarPage(service: service),
                          ),
                        ),
                        _MenuCard(
                          gifPath: 'icon-app/Student-Gif Icon/nilai.gif',
                          title: 'Nilai',
                          subtitle: 'Nilai yang dirilis',
                          onTap: () => _open(
                            context,
                            StudentGradesPage(service: service),
                          ),
                        ),
                        _MenuCard(
                          gifPath: 'icon-app/Student-Gif Icon/stats.gif',
                          title: 'Kehadiranku',
                          subtitle: 'Rekap absensi',
                          onTap: () => _open(
                            context,
                            StudentAttendancePage(service: service),
                          ),
                        ),
                        _MenuCard(
                          gifPath: 'icon-app/Student-Gif Icon/news.gif',
                          title: 'Pengumuman',
                          subtitle: 'Dari sekolah & guru',
                          onTap: () => _open(
                            context,
                            StudentAnnouncementsPage(service: service),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 20),
                    const Text(
                      'Deadline Terdekat',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (pendingTasks.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: const Text(
                          'Tidak ada tugas yang menunggu.',
                          style: TextStyle(fontSize: 13, color: AppTheme.muted),
                        ),
                      )
                    else
                      ...pendingTasks.take(3).map(
                        (t) => Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: AppTheme.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: ListTile(
                            onTap: () => _open(
                              context,
                              StudentTasksPage(service: service),
                            ),
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFFEEF2FF),
                              child: Icon(
                                Icons.assignment_outlined,
                                color: AppTheme.royalBlue,
                              ),
                            ),
                            title: Text(
                              t.title,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              '${t.subject} • ${DateFormat('dd MMM, HH:mm').format(t.dueAt)}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: Icon(
                              t.isLocked ? Icons.lock : Icons.chevron_right,
                              color: t.isLocked ? AppTheme.crimson : AppTheme.muted,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MenuCard extends StatefulWidget {
  final String gifPath;
  final String title;
  final String subtitle;
  final int badgeCount;
  final VoidCallback onTap;

  const _MenuCard({
    required this.gifPath,
    required this.title,
    required this.subtitle,
    this.badgeCount = 0,
    required this.onTap,
  });

  @override
  State<_MenuCard> createState() => _MenuCardState();
}

class _MenuCardState extends State<_MenuCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (context, val, child) => Opacity(
        opacity: val,
        child: Transform.translate(
          offset: Offset(0, 16 * (1 - val)),
          child: child,
        ),
      ),
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: (v) => setState(() => _pressed = v),
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Image.asset(
                      widget.gifPath,
                      width: 40,
                      height: 40,
                      errorBuilder: (_, _, _) => Image.asset(
                        'icon-app/Stats.png',
                        width: 34,
                        height: 34,
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.apps_rounded,
                          size: 32,
                          color: AppTheme.royalBlue,
                        ),
                      ),
                    ),
                    if (widget.badgeCount > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppTheme.amber,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${widget.badgeCount}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
                const Spacer(),
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: AppTheme.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
