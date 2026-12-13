import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/teacher_models.dart';
import '../services/teacher_service.dart';
import '../theme/app_theme.dart';
import '../widgets/student_avatar.dart';

class TeacherHomeScreen extends StatefulWidget {
  final TeacherService service;

  const TeacherHomeScreen({super.key, required this.service});

  @override
  State<TeacherHomeScreen> createState() => _TeacherHomeScreenState();
}

class _TeacherHomeScreenState extends State<TeacherHomeScreen> {
  int _activeTab = 0; // 0: Tugas, 1: Nilai & Feedback, 2: Input Nilai Kelas
  String? _selectedClassId;
  final _assessmentTitleCtrl = TextEditingController(text: 'Ulangan Harian 1');
  final Map<String, TextEditingController> _gradeControllers = {};
  bool _isSaving = false;

  @override
  void dispose() {
    _assessmentTitleCtrl.dispose();
    for (final c in _gradeControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _controllerForStudent(String studentId) {
    return _gradeControllers.putIfAbsent(studentId, () => TextEditingController());
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.service;
    final teacher = service.teacher!;
    final effectiveClassId = _selectedClassId ??
        (service.classes.isNotEmpty ? service.classes.first.id : null);

    return RefreshIndicator(
      onRefresh: service.refreshAll,
      color: AppTheme.royalBlue,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Kartu Profil Guru (Header Royal Blue)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
              decoration: const BoxDecoration(
                color: AppTheme.royalBlue,
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(28),
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        StudentAvatar(
                          photoUrl: teacher.photoUrl,
                          fullName: teacher.fullName,
                          size: 58,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                teacher.fullName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'NIP/NIY ${teacher.nip}',
                                style: const TextStyle(
                                  color: Color(0xFFD6DCFF),
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  _HeaderBadge(label: teacher.subject),
                                  _HeaderBadge(
                                    label: teacher.isWaliKelas
                                        ? 'Wali Kelas ${teacher.homeroomClassName}'
                                        : 'Guru Mapel',
                                  ),
                                ],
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
                    const SizedBox(height: 14),
                    // Status Masuk / Belum Absen hari ini (otomatis terdeteksi dari scan QR di Kantor Guru)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.tileBlue.withValues(alpha: 0.8),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: (service.hasTeacherAttendedToday || teacher.isMasuk)
                                  ? AppTheme.emerald
                                  : AppTheme.amber,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              service.isHolidayToday
                                  ? 'Status Hari Ini: LIBUR'
                                  : ((service.hasTeacherAttendedToday || teacher.isMasuk)
                                      ? 'Status Hari Ini: MASUK'
                                      : 'Status Hari Ini: BELUM ABSEN'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          Text(
                            (service.hasTeacherAttendedToday || teacher.isMasuk)
                                ? 'Terdeteksi QR'
                                : 'Scan di Kantor',
                            style: const TextStyle(
                              color: Color(0xFFD6DCFF),
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    // Segmented switcher untuk fitur Home Guru
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: AppTheme.tileBlue,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          _SegmentTab(
                            label: 'Tugas',
                            selected: _activeTab == 0,
                            onTap: () => setState(() => _activeTab = 0),
                          ),
                          _SegmentTab(
                            label: 'Jawaban',
                            selected: _activeTab == 1,
                            onTap: () => setState(() => _activeTab = 1),
                          ),
                          _SegmentTab(
                            label: 'Input Nilai',
                            selected: _activeTab == 2,
                            onTap: () => setState(() => _activeTab = 2),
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
                  if (_activeTab == 0) _buildTugasSection(context, service),
                  if (_activeTab == 1) _buildSubmissionsSection(context, service),
                  if (_activeTab == 2)
                    _buildBatchGradesSection(context, service, effectiveClassId),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTugasSection(BuildContext context, TeacherService service) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Image.asset('icon-app/Teacher-Gif Icon/assign-tugas.gif'),
                ),
                const SizedBox(width: 10),
                const Text(
                  'Daftar Tugas',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.ink,
                  ),
                ),
              ],
            ),
            ElevatedButton.icon(
              onPressed: () => _openCreateAssignmentDialog(context, service),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Buat Tugas'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (service.assignments.isEmpty)
          const _EmptyBox(message: 'Belum ada tugas yang dibuat.')
        else
          ...service.assignments.map((a) {
            final locked = a.isLocked;
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppTheme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.royalBlue.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${a.className} • ${a.subject}',
                          style: const TextStyle(
                            color: AppTheme.royalBlue,
                            fontWeight: FontWeight.w700,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: locked
                              ? const Color(0xFFFEF2F2)
                              : const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              locked ? Icons.lock : Icons.lock_open,
                              size: 13,
                              color: locked ? AppTheme.crimson : AppTheme.emerald,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              locked ? 'Terkunci' : 'Aktif',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: locked ? AppTheme.crimson : AppTheme.emerald,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    a.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: AppTheme.ink,
                    ),
                  ),
                  if (a.description.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      a.description,
                      style: const TextStyle(fontSize: 13, color: AppTheme.muted),
                    ),
                  ],
                  if (a.attachmentUrl != null && a.attachmentUrl!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.attach_file, size: 15, color: AppTheme.royalBlue),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            a.attachmentUrl!.split('/').last,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.royalBlue,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    'Release: ${DateFormat('dd MMM yyyy, HH:mm').format(a.releaseAt)}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppTheme.muted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Deadline: ${DateFormat('dd MMM yyyy, HH:mm').format(a.dueAt)}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: locked ? AppTheme.crimson : AppTheme.amber,
                    ),
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildSubmissionsSection(BuildContext context, TeacherService service) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Image.asset('icon-app/Teacher-Gif Icon/nilai.gif'),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Penilaian & Feedback',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => _handleDownloadAll(context, service),
              icon: Image.asset('icon-app/download.png', width: 18, height: 18),
              label: const Text('Download Per Kelas'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.royalBlue,
                side: const BorderSide(color: AppTheme.royalBlue),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (service.submissions.isEmpty)
          const _EmptyBox(message: 'Belum ada jawaban murid yang masuk.')
        else
          ...service.submissions.map(
            (sub) => Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppTheme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      StudentAvatar(
                        photoUrl: sub.studentPhoto,
                        fullName: sub.studentName,
                        size: 40,
                        borderColor: AppTheme.border,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              sub.studentName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                            Text(
                              '${sub.className} • ${sub.assignmentTitle}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (sub.score != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFECFDF5),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            sub.score!.toStringAsFixed(0),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: AppTheme.emerald,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    sub.answerText,
                    style: const TextStyle(fontSize: 13, color: AppTheme.ink),
                  ),
                  if (sub.feedback != null && sub.feedback!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Feedback: ${sub.feedback}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.royalBlue,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => _openGradeSubmissionDialog(context, service, sub),
                      icon: const Icon(Icons.rate_review_outlined, size: 17),
                      label: Text(sub.score == null ? 'Beri Nilai & Feedback' : 'Edit Nilai'),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildBatchGradesSection(
    BuildContext context,
    TeacherService service,
    String? classId,
  ) {
    final classStudents = classId == null
        ? <ClassStudent>[]
        : service.students.where((s) => s.classId == classId).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 34,
              height: 34,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.border),
              ),
              child: Image.asset('icon-app/Teacher-Gif Icon/nilai.gif'),
            ),
            const SizedBox(width: 10),
            const Text(
              'Input Nilai Satu Kelas Penuh',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppTheme.ink,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (service.classes.isNotEmpty)
          DropdownButtonFormField<String>(
            initialValue: classId,
            decoration: const InputDecoration(labelText: 'Pilih Kelas'),
            items: service.classes
                .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                .toList(),
            onChanged: (v) => setState(() => _selectedClassId = v),
          ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _assessmentTitleCtrl,
          decoration: const InputDecoration(
            labelText: 'Nama Penilaian (misal: UH 1 / UTS / Tugas 2)',
          ),
        ),
        const SizedBox(height: 14),
        if (classStudents.isEmpty)
          const _EmptyBox(message: 'Tidak ada murid pada kelas ini.')
        else
          Container(
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              children: classStudents.map((st) {
                final ctrl = _controllerForStudent(st.id);
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: AppTheme.border)),
                  ),
                  child: Row(
                    children: [
                      StudentAvatar(
                        photoUrl: st.photoUrl,
                        fullName: st.fullName,
                        size: 38,
                        borderColor: AppTheme.border,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              st.fullName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13.5,
                              ),
                            ),
                            Text(
                              st.nisn,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: AppTheme.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 78,
                        child: TextField(
                          controller: ctrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          textAlign: TextAlign.center,
                          decoration: const InputDecoration(
                            hintText: '0-100',
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _isSaving
                    ? null
                    : () => _saveBatchGrades(context, service, classStudents, false),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.royalBlue,
                  side: const BorderSide(color: AppTheme.royalBlue),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text('Simpan Draft'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _isSaving
                    ? null
                    : () => _saveBatchGrades(context, service, classStudents, true),
                icon: const Icon(Icons.publish, size: 18),
                label: const Text('Release Nilai'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _saveBatchGrades(
    BuildContext context,
    TeacherService service,
    List<ClassStudent> classStudents,
    bool release,
  ) async {
    final title = _assessmentTitleCtrl.text.trim();
    if (title.isEmpty) {
      _showSnack(context, 'Nama penilaian wajib diisi.');
      return;
    }

    final map = <String, double>{};
    for (final st in classStudents) {
      final raw = _controllerForStudent(st.id).text.trim();
      if (raw.isEmpty) continue;
      final val = double.tryParse(raw);
      if (val != null && val >= 0 && val <= 100) {
        map[st.id] = val;
      }
    }

    if (map.isEmpty) {
      _showSnack(context, 'Isi minimal satu nilai siswa (0-100).');
      return;
    }

    setState(() => _isSaving = true);
    try {
      await service.saveAndReleaseClassGrades(
        assessmentTitle: title,
        scoresByStudentId: map,
        release: release,
      );
      if (context.mounted) {
        _showSnack(
          context,
          release
              ? 'Nilai berhasil disimpan & di-Release ke siswa!'
              : 'Draft nilai berhasil disimpan.',
        );
      }
    } catch (e) {
      if (context.mounted) _showSnack(context, 'Gagal menyimpan nilai: $e');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _handleDownloadAll(BuildContext context, TeacherService service) async {
    try {
      final path = await service.exportSubmissionsPerClass();
      if (context.mounted) {
        _showSnack(context, 'Jawaban murid terbagi per kelas disimpan di: $path');
      }
    } catch (e) {
      if (context.mounted) _showSnack(context, '$e');
    }
  }

  Future<void> _openCreateAssignmentDialog(
    BuildContext context,
    TeacherService service,
  ) async {
    if (service.classes.isEmpty) {
      _showSnack(context, 'Belum ada data kelas.');
      return;
    }

    final selectedClassIds = <String>{service.classes.first.id};
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    DateTime releaseDate = DateTime.now();
    TimeOfDay releaseTime = TimeOfDay.now();
    DateTime dueDate = DateTime.now().add(const Duration(days: 1));
    TimeOfDay dueTime = const TimeOfDay(hour: 23, minute: 59);
    bool allowLate = false;
    String? pickedFileName;
    String? pickedFilePath;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final combinedRelease = DateTime(
            releaseDate.year,
            releaseDate.month,
            releaseDate.day,
            releaseTime.hour,
            releaseTime.minute,
          );
          final combinedDue = DateTime(
            dueDate.year,
            dueDate.month,
            dueDate.day,
            dueTime.hour,
            dueTime.minute,
          );
          return AlertDialog(
            title: const Text('Buat Tugas Baru'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Pilih Kelas Target',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  Wrap(
                    spacing: 6,
                    children: service.classes.map((c) {
                      final isSel = selectedClassIds.contains(c.id);
                      return FilterChip(
                        label: Text(c.name),
                        selected: isSel,
                        onSelected: (v) {
                          setModalState(() {
                            if (v) {
                              selectedClassIds.add(c.id);
                            } else if (selectedClassIds.length > 1) {
                              selectedClassIds.remove(c.id);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(labelText: 'Judul Tugas'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Instruksi / Deskripsi'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<bool>(
                    initialValue: allowLate,
                    decoration: const InputDecoration(labelText: 'Mode Pengumpulan'),
                    items: const [
                      DropdownMenuItem(value: false, child: Text('Kunci Otomatis')),
                      DropdownMenuItem(value: true, child: Text('Terima Terlambat')),
                    ],
                    onChanged: (v) {
                      if (v != null) setModalState(() => allowLate = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final result = await FilePicker.pickFiles();
                      if (result != null &&
                          result.isNotEmpty &&
                          result.first.path != null) {
                        setModalState(() {
                          pickedFileName = result.first.name;
                          pickedFilePath = result.first.path;
                        });
                      }
                    },
                    icon: const Icon(Icons.attach_file, size: 18),
                    label: Text(
                      pickedFileName ?? 'Lampirkan File (Opsional)',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Jadwal Release ke Murid',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: releaseDate,
                              firstDate: DateTime.now().subtract(const Duration(days: 1)),
                              lastDate: DateTime.now().add(const Duration(days: 365)),
                            );
                            if (picked != null) {
                              setModalState(() => releaseDate = picked);
                            }
                          },
                          child: Text(DateFormat('dd MMM yyyy').format(releaseDate)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: ctx,
                            initialTime: releaseTime,
                          );
                          if (picked != null) {
                            setModalState(() => releaseTime = picked);
                          }
                        },
                        child: Text(releaseTime.format(ctx)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Deadline Pengumpulan',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: dueDate,
                              firstDate: DateTime.now().subtract(const Duration(days: 1)),
                              lastDate: DateTime.now().add(const Duration(days: 365)),
                            );
                            if (picked != null) {
                              setModalState(() => dueDate = picked);
                            }
                          },
                          child: Text(DateFormat('dd MMM yyyy').format(dueDate)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: ctx,
                            initialTime: dueTime,
                          );
                          if (picked != null) {
                            setModalState(() => dueTime = picked);
                          }
                        },
                        child: Text(dueTime.format(ctx)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Auto-lock setelah ${DateFormat('dd MMM HH:mm').format(combinedDue)}',
                    style: const TextStyle(fontSize: 11.5, color: AppTheme.muted),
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
                  String? attachmentUrl;
                  if (pickedFileName != null && pickedFilePath != null) {
                    attachmentUrl = await service.uploadAssignmentAttachment(
                      fileName: pickedFileName!,
                      localPath: pickedFilePath!,
                    );
                  }
                  await service.createAssignmentsForClasses(
                    classIds: selectedClassIds.toList(),
                    title: titleCtrl.text,
                    description: descCtrl.text,
                    attachmentUrl: attachmentUrl,
                    releaseAt: combinedRelease,
                    dueAt: combinedDue,
                    allowLate: allowLate,
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Simpan'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openGradeSubmissionDialog(
    BuildContext context,
    TeacherService service,
    SubmissionItem sub,
  ) async {
    final scoreCtrl = TextEditingController(
      text: sub.score != null ? sub.score!.toStringAsFixed(0) : '',
    );
    final fbCtrl = TextEditingController(text: sub.feedback ?? '');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Nilai • ${sub.studentName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: scoreCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Skor (0 - 100)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: fbCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Catatan Feedback (Opsional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () async {
              final val = double.tryParse(scoreCtrl.text.trim());
              if (val == null || val < 0 || val > 100) return;
              await service.gradeSubmission(
                submissionId: sub.id,
                score: val,
                feedback: fbCtrl.text,
              );
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Simpan Nilai'),
          ),
        ],
      ),
    );
  }

  void _showSnack(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}

class _HeaderBadge extends StatelessWidget {
  final String label;

  const _HeaderBadge({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppTheme.tileBlue,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SegmentTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SegmentTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: selected ? AppTheme.royalBlue : Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyBox extends StatelessWidget {
  final String message;

  const _EmptyBox({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
      ),
      child: Text(
        message,
        style: const TextStyle(fontSize: 13, color: AppTheme.muted),
      ),
    );
  }
}
