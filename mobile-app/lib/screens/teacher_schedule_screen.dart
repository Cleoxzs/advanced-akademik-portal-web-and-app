import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/teacher_models.dart';
import '../services/teacher_service.dart';
import '../theme/app_theme.dart';

class TeacherScheduleScreen extends StatefulWidget {
  final TeacherService service;

  const TeacherScheduleScreen({super.key, required this.service});

  @override
  State<TeacherScheduleScreen> createState() => _TeacherScheduleScreenState();
}

class _TeacherScheduleScreenState extends State<TeacherScheduleScreen> {
  DateTime _selectedDate = DateTime.now();

  static const _dayNames = {
    1: 'Senin',
    2: 'Selasa',
    3: 'Rabu',
    4: 'Kamis',
    5: 'Jumat',
    6: 'Sabtu',
    7: 'Minggu',
  };

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final service = widget.service;

    // Notifikasi H-1 pengumpulan tugas per kelas (deadline = besok dari _selectedDate / hari ini)
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final hMinusOneAssignments = service.assignments
        .where((a) => _isSameDay(a.dueAt, tomorrow))
        .toList();

    final selectedNotes = service.notes
        .where((n) => _isSameDay(n.noteDate, _selectedDate))
        .toList();

    final selectedReminders = service.assignments
        .where((a) => _isSameDay(a.dueAt.subtract(const Duration(days: 1)), _selectedDate))
        .toList();

    return RefreshIndicator(
      onRefresh: service.refreshAll,
      color: AppTheme.royalBlue,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
              decoration: const BoxDecoration(
                color: AppTheme.royalBlue,
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(28),
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Image.asset('icon-app/Teacher-Gif Icon/calendar.gif'),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Jadwal & Calendar Pengingat',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 3),
                          Text(
                            'Pengingat H-1 pengumpulan tugas per kelas & catatan pribadi',
                            style: TextStyle(color: Color(0xFFD6DCFF), fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Banner Notifikasi H-1 Pengumpulan Tugas
                  if (hMinusOneAssignments.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppTheme.amber),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.notifications_active, color: AppTheme.amber, size: 20),
                              SizedBox(width: 8),
                              Text(
                                'Pengingat H-1 Pengumpulan Tugas',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ...hMinusOneAssignments.map(
                            (a) => Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                '• Besok (${DateFormat('HH:mm').format(a.dueAt)}) — ${a.className}: ${a.title}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF78350F),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Calendar Picker
                  Container(
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: CalendarDatePicker(
                      initialDate: _selectedDate,
                      firstDate: DateTime(2024),
                      lastDate: DateTime(2030),
                      onDateChanged: (d) => setState(() => _selectedDate = d),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Pengingat & Catatan untuk tanggal terpilih
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Catatan • ${DateFormat('dd MMM yyyy').format(_selectedDate)}',
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => _openAddNoteDialog(context, service),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Tambah Catatan'),
                      ),
                    ],
                  ),
                  ...selectedReminders.map(
                    (a) => Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Text(
                        'H-1 Deadline (${a.className}): ${a.title} besok pukul ${DateFormat('HH:mm').format(a.dueAt)}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ),
                  ),
                  if (selectedNotes.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: const Text(
                        'Belum ada catatan pribadi pada tanggal ini.',
                        style: TextStyle(fontSize: 13, color: AppTheme.muted),
                      ),
                    )
                  else
                    ...selectedNotes.map(
                      (n) => Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    n.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                  if (n.content.isNotEmpty)
                                    Text(
                                      n.content,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: AppTheme.muted,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: () => service.deleteNote(n.id),
                              icon: const Icon(Icons.delete_outline, color: AppTheme.crimson),
                            ),
                          ],
                        ),
                      ),
                    ),

                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Jadwal Mengajar Guru',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      TextButton.icon(
                        onPressed: () => _openClassAnnouncementDialog(context, service),
                        icon: const Icon(Icons.campaign_outlined, size: 18),
                        label: const Text('Pengumuman Kelas'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (service.schedules.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: const Text(
                        'Belum ada jadwal mengajar.',
                        style: TextStyle(fontSize: 13, color: AppTheme.muted),
                      ),
                    )
                  else
                    ...service.schedules.map(
                      (s) => Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 78,
                              padding: const EdgeInsets.symmetric(
                                vertical: 8,
                                horizontal: 6,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.royalBlue.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    _dayNames[s.dayOfWeek] ?? '-',
                                    style: const TextStyle(
                                      color: AppTheme.royalBlue,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                  ),
                                  Text(
                                    '${s.startTime}-${s.endTime}',
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: AppTheme.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${s.className} • ${s.subject}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    'Ruang ${s.room}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.muted,
                                    ),
                                  ),
                                ],
                              ),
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
      ),
    );
  }

  Future<void> _openAddNoteDialog(
    BuildContext context,
    TeacherService service,
  ) async {
    final titleCtrl = TextEditingController();
    final contentCtrl = TextEditingController();
    TimeOfDay noteTime = TimeOfDay.now();
    bool isExamAgenda = false;
    String? chosenClassId = service.classes.isNotEmpty ? service.classes.first.id : null;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text(
            'Catatan / Agenda • ${DateFormat('dd MMM yyyy').format(_selectedDate)}',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Judul Catatan / Agenda'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: contentCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Isi Catatan'),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showTimePicker(context: ctx, initialTime: noteTime);
                    if (picked != null) setModalState(() => noteTime = picked);
                  },
                  icon: const Icon(Icons.access_time, size: 17),
                  label: Text('Jam: ${noteTime.format(ctx)}'),
                ),
                SwitchListTile(
                  value: isExamAgenda,
                  onChanged: (v) => setModalState(() => isExamAgenda = v),
                  title: const Text('Agenda Ujian Kelas', style: TextStyle(fontSize: 13)),
                  contentPadding: EdgeInsets.zero,
                ),
                if (isExamAgenda && service.classes.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: chosenClassId,
                    decoration: const InputDecoration(labelText: 'Untuk Kelas'),
                    items: service.classes
                        .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                        .toList(),
                    onChanged: (v) => setModalState(() => chosenClassId = v),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () async {
                if (titleCtrl.text.trim().isEmpty) return;
                final timeStr =
                    '${noteTime.hour.toString().padLeft(2, '0')}:${noteTime.minute.toString().padLeft(2, '0')}';
                await service.addNote(
                  date: _selectedDate,
                  timeStr: timeStr,
                  title: titleCtrl.text,
                  content: contentCtrl.text,
                  isExamAgenda: isExamAgenda,
                  classId: isExamAgenda ? chosenClassId : null,
                );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openClassAnnouncementDialog(
    BuildContext context,
    TeacherService service,
  ) async {
    if (service.classes.isEmpty) return;
    String chosenClassId = service.classes.first.id;
    final titleCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pengumuman Kelas'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: chosenClassId,
              decoration: const InputDecoration(labelText: 'Kelas'),
              items: service.classes
                  .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                  .toList(),
              onChanged: (v) {
                if (v != null) chosenClassId = v;
              },
            ),
            const SizedBox(height: 10),
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(labelText: 'Judul'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: bodyCtrl,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Isi Pengumuman'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          ElevatedButton(
            onPressed: () async {
              if (titleCtrl.text.trim().isEmpty) return;
              await service.sendClassAnnouncement(
                classId: chosenClassId,
                title: titleCtrl.text,
                body: bodyCtrl.text,
              );
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Kirim'),
          ),
        ],
      ),
    );
  }
}
