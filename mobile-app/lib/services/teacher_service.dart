import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/teacher_models.dart';
import 'hardware_scanner_helper.dart';
import 'resilient_http_overrides.dart';
import 'server_clock_sync.dart';

class TeacherService extends ChangeNotifier {
  static const _sessionTeacherIdKey = 'portal_guru_teacher_id';

  bool isInitialized = false;
  bool isConfigured = false;
  bool isLoading = false;
  String schoolName = 'Sekolahin.Remington';
  int yellowThreshold = 3;
  int redThreshold = 6;
  bool isHolidayToday = false;
  String? errorMessage;

  TeacherProfile? teacher;
  List<SchoolClass> classes = [];
  List<ClassStudent> students = [];
  List<TeacherAssignment> assignments = [];
  List<SubmissionItem> submissions = [];
  List<TeacherScheduleItem> schedules = [];
  List<GradeRecord> grades = [];
  List<AttendanceLogItem> attendanceLogs = [];
  List<TeacherAttendanceRecord> teacherAttendanceLogs = [];
  List<TeacherNote> notes = [];

  bool hasTeacherAttendedOn(DateTime date) {
    return teacherAttendanceLogs.any((r) =>
        r.scannedAt.year == date.year &&
        r.scannedAt.month == date.month &&
        r.scannedAt.day == date.day);
  }

  bool get hasTeacherAttendedToday => hasTeacherAttendedOn(DateTime.now());

  TeacherAttendanceRecord? get todayTeacherAttendance {
    final now = DateTime.now();
    for (final r in teacherAttendanceLogs) {
      if (r.scannedAt.year == now.year &&
          r.scannedAt.month == now.month &&
          r.scannedAt.day == now.day) {
        return r;
      }
    }
    return null;
  }

  /// Menghasilkan payload QR dinamis guru (3 detik) untuk di-scan di Kantor Guru.
  /// Format: `t1|<teacher_id>|<nip>|<bucket_3s>|<hmac_sha256_hex>`
  String generateTeacherQrPayload({DateTime? now}) {
    final t = teacher!;
    final utcNow = ServerClockSync.nowUtc(now);
    final bucket = utcNow.millisecondsSinceEpoch ~/ 3000;
    final msg = '${t.id}|${t.nip}|$bucket';
    final sig = Hmac(sha256, utf8.encode(t.qrSecret))
        .convert(utf8.encode(msg))
        .toString();
    return 't1|${t.id}|${t.nip}|$bucket|$sig';
  }

  Timer? _autoRefreshTimer;
  RealtimeChannel? _teacherAttendanceChannel;
  SupabaseClient get _client => Supabase.instance.client;

  void startTeacherAttendanceWatcher() {
    final t = teacher;
    if (!isConfigured || t == null || _teacherAttendanceChannel != null) return;
    try {
      _teacherAttendanceChannel = _client
          .channel('teacher_att_${t.id}')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'teacher_attendance_records',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'teacher_id',
              value: t.id,
            ),
            callback: (_) => unawaited(refreshTeacherAttendanceQuick()),
          )
          .subscribe();
    } catch (_) {}
  }

  void stopTeacherAttendanceWatcher() {
    final ch = _teacherAttendanceChannel;
    _teacherAttendanceChannel = null;
    if (ch != null) {
      try {
        unawaited(_client.removeChannel(ch));
      } catch (_) {}
    }
  }

  static const _defaultSupabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://rmdgqiyysumitteomhye.supabase.co',
  );
  static const _defaultSupabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_w-sAMjuvE5-LjqsPTQ8bZw_PhBbLLux',
  );
  static const _defaultSchoolName = String.fromEnvironment(
    'SCHOOL_NAME',
    defaultValue: 'Sekolahin.Remington',
  );

  Future<void> initialize() async {
    String customSchool = '';
    String envUrl = '';
    String envKey = '';

    try {
      await dotenv.load(fileName: '.env').timeout(const Duration(seconds: 2));
      if (dotenv.isInitialized) {
        customSchool = dotenv.env['SCHOOL_NAME']?.trim() ?? '';
        envUrl = dotenv.env['SUPABASE_URL']?.trim() ?? '';
        envKey = dotenv.env['SUPABASE_ANON_KEY']?.trim() ?? '';
      }
    } catch (_) {}

    schoolName = customSchool.isNotEmpty ? customSchool : _defaultSchoolName;
    final url = envUrl.isNotEmpty ? envUrl : _defaultSupabaseUrl;
    final anonKey = envKey.isNotEmpty ? envKey : _defaultSupabaseAnonKey;

    isConfigured = url.isNotEmpty &&
        anonKey.isNotEmpty &&
        !url.contains('YOUR_PROJECT_ID') &&
        !anonKey.contains('YOUR_SUPABASE_ANON_KEY');

    if (isConfigured) {
      try {
        ServerClockSync.configure(url: url, anonKey: anonKey);
        await Supabase.initialize(
          url: url,
          publishableKey: anonKey,
        ).timeout(const Duration(seconds: 4));
        unawaited(ServerClockSync.ensureSynced(force: true));
        await restoreSession().timeout(const Duration(seconds: 4));
      } catch (e) {
        errorMessage = 'Gagal inisialisasi Supabase: $e';
      }
    }

    isInitialized = true;
    notifyListeners();
  }

  Future<void> restoreSession() async {
    if (!isConfigured) return;
    final prefs = await SharedPreferences.getInstance();
    final savedId = prefs.getString(_sessionTeacherIdKey);
    if (savedId == null || savedId.isEmpty) return;

    isLoading = true;
    notifyListeners();

    try {
      await _loadTeacherAndData(savedId);
      _startAutoRefresh();
    } catch (e) {
      errorMessage = 'Gagal memuat sesi: $e';
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> activateWithToken({
    required String nip,
    required String token,
    required String newPassword,
  }) async {
    if (!isConfigured) {
      errorMessage = 'Supabase belum dikonfigurasi.';
      notifyListeners();
      return false;
    }

    isLoading = true;
    errorMessage = null;
    notifyListeners();

    try {
      final res = await ResilientHttpOverrides.runWithRetry(
        () => _client.rpc(
          'web_teacher_activate',
          params: {
            'p_nip': nip.trim(),
            'p_token': token.trim().toUpperCase(),
            'p_password': newPassword.trim(),
          },
        ),
      );
      final map = Map<String, dynamic>.from(res as Map);
      if (map['ok'] != true) {
        errorMessage = (map['message'] ?? 'Aktivasi gagal.') as String;
        isLoading = false;
        notifyListeners();
        return false;
      }

      return await loginWithNipAndPin(nip: nip, pin: newPassword);
    } catch (e) {
      errorMessage = 'Gagal aktivasi akun guru: $e';
      isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> loginWithNipAndPin({
    required String nip,
    required String pin,
  }) async {
    if (!isConfigured) {
      errorMessage = 'Supabase belum dikonfigurasi.';
      notifyListeners();
      return false;
    }

    isLoading = true;
    errorMessage = null;
    notifyListeners();

    try {
      unawaited(ServerClockSync.ensureSynced());
      final res = await ResilientHttpOverrides.runWithRetry(
        () => _client.rpc(
          'verify_teacher_login',
          params: {'p_nip': nip.trim(), 'p_pin': pin.trim()},
        ),
      );

      final map = Map<String, dynamic>.from(res as Map);
      if (map['ok'] != true) {
        errorMessage = (map['message'] ?? 'NIP/NIY atau PIN salah.') as String;
        isLoading = false;
        notifyListeners();
        return false;
      }

      final teacherMap = Map<String, dynamic>.from(map['teacher'] as Map);
      teacher = TeacherProfile.fromJson(teacherMap);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sessionTeacherIdKey, teacher!.id);

      await ResilientHttpOverrides.runWithRetry(
        () => _loadAllData(teacher!.id),
        maxAttempts: 2,
      );
      _startAutoRefresh();

      isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      errorMessage = ResilientHttpOverrides.isTransientNetworkError(e)
          ? 'Koneksi ke server Supabase terganggu ($e). Pastikan internet/Wi-Fi aktif lalu coba lagi.'
          : 'Gagal login ke Supabase: $e';
      isLoading = false;
      notifyListeners();
      return false;
    }
  }

  bool _checkingTeacherAttendance = false;

  Future<void> refreshAll() async {
    final t = teacher;
    if (!isConfigured || t == null) return;
    try {
      unawaited(ServerClockSync.ensureSynced());
      await _loadTeacherAndData(t.id);
      notifyListeners();
    } catch (_) {}
  }

  String _todayWibStartUtcIso() {
    final wibNow = DateTime.now().toUtc().add(const Duration(hours: 7));
    final wibMidnightAsUtc = DateTime.utc(wibNow.year, wibNow.month, wibNow.day);
    return wibMidnightAsUtc.subtract(const Duration(hours: 7)).toIso8601String();
  }

  /// Polling ringan khusus QR guru (hanya 1 baris hari ini).
  Future<void> refreshTeacherAttendanceQuick() async {
    final t = teacher;
    if (!isConfigured || t == null || _checkingTeacherAttendance) return;
    _checkingTeacherAttendance = true;
    try {
      final rows = await _client
          .from('teacher_attendance_records')
          .select('id, status, scanned_at')
          .eq('teacher_id', t.id)
          .gte('scanned_at', _todayWibStartUtcIso())
          .order('scanned_at', ascending: false)
          .limit(1);

      final list = rows as List;
      if (list.isNotEmpty) {
        final rec = TeacherAttendanceRecord.fromJson(
          Map<String, dynamic>.from(list.first as Map),
        );
        if (!teacherAttendanceLogs.any((a) => a.id == rec.id)) {
          teacherAttendanceLogs = [rec, ...teacherAttendanceLogs];
          notifyListeners();
        }
      }
    } catch (_) {
    } finally {
      _checkingTeacherAttendance = false;
    }
  }

  Future<void> _loadTeacherAndData(String teacherId) async {
    Map<String, dynamic>? tRow;
    try {
      final row = await _client
          .from('teachers')
          .select('id, nip, full_name, subject, phone, photo_url, qr_secret, today_status')
          .eq('id', teacherId)
          .maybeSingle();
      if (row != null) tRow = Map<String, dynamic>.from(row);
    } on PostgrestException {
      final row = await _client
          .from('teachers')
          .select('id, nip, full_name, subject, phone, photo_url, today_status')
          .eq('id', teacherId)
          .maybeSingle();
      if (row != null) {
        tRow = Map<String, dynamic>.from(row);
        if ((teacher?.qrSecret ?? '').isNotEmpty) {
          tRow['qr_secret'] = teacher!.qrSecret;
        }
      }
    }

    if (tRow == null) {
      await logout();
      return;
    }

    final cRow = await _client
        .from('classes')
        .select('id, name')
        .eq('homeroom_teacher_id', teacherId)
        .maybeSingle();

    final merged = Map<String, dynamic>.from(tRow);
    if (cRow != null) {
      merged['homeroom_class_id'] = cRow['id'];
      merged['homeroom_class_name'] = cRow['name'];
    }
    teacher = TeacherProfile.fromJson(merged);
    await _loadAllData(teacherId);
  }

  Future<void> _safe(Future<void> Function() task) async {
    try {
      await task();
    } catch (_) {}
  }

  Future<void> _loadAllData(String teacherId) async {
    await Future.wait([
      _safe(_loadSettingsAndHoliday),
      _safe(_loadClasses),
      _safe(_loadStudents),
      _safe(() => _loadAssignments(teacherId)),
      _safe(_loadSubmissions),
      _safe(() => _loadSchedules(teacherId)),
      _safe(() => _loadGrades(teacherId)),
      _safe(_loadAttendance),
      _safe(() => _loadTeacherAttendance(teacherId)),
      _safe(() => _loadNotes(teacherId)),
    ]);
  }

  Future<void> _loadSettingsAndHoliday() async {
    try {
      final sRow = await _client
          .from('school_settings')
          .select('yellow_threshold, red_threshold')
          .eq('id', 1)
          .maybeSingle();
      if (sRow != null) {
        yellowThreshold = (sRow['yellow_threshold'] as num?)?.toInt() ?? 3;
        redThreshold = (sRow['red_threshold'] as num?)?.toInt() ?? 6;
      }
      final now = DateTime.now();
      final today =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final hRow = await _client
          .from('holidays')
          .select('id')
          .eq('holiday_date', today)
          .maybeSingle();
      isHolidayToday = hRow != null;
    } catch (_) {}
  }

  Future<void> _loadClasses() async {
    final rows = await _client
        .from('classes')
        .select('id, name, grade_level, homeroom_teacher_id')
        .order('name', ascending: true);
    classes = (rows as List)
        .map((e) => SchoolClass.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<List<Map<String, dynamic>>> _fetchPaged(
    dynamic Function(int from, int to) fetchPage, {
    int pageSize = 1000,
    int maxRows = 20000,
  }) async {
    final result = <Map<String, dynamic>>[];
    for (var from = 0; from < maxRows; from += pageSize) {
      final rows = await fetchPage(from, from + pageSize - 1) as List;
      for (final item in rows) {
        result.add(Map<String, dynamic>.from(item as Map));
      }
      if (rows.length < pageSize) break;
    }
    return result;
  }

  Future<void> _loadStudents() async {
    final rows = await _fetchPaged(
      (from, to) => _client
          .from('students')
          .select('id, nisn, full_name, class_id, photo_url, classes(name)')
          .eq('is_active', true)
          .order('full_name', ascending: true)
          .range(from, to),
    );
    students = rows.map(ClassStudent.fromJson).toList();
  }

  Future<void> _loadAssignments(String teacherId) async {
    dynamic rows;
    try {
      rows = await _client
          .from('assignments')
          .select('id, class_id, subject, title, description, attachment_url, release_at, due_at, allow_late, classes(name)')
          .eq('teacher_id', teacherId)
          .order('due_at', ascending: false);
    } on PostgrestException {
      rows = await _client
          .from('assignments')
          .select('id, class_id, subject, title, description, due_at, classes(name)')
          .eq('teacher_id', teacherId)
          .order('due_at', ascending: false);
    }
    assignments = (rows as List)
        .map((e) => TeacherAssignment.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> _loadSubmissions() async {
    final rows = await _client
        .from('assignment_submissions')
        .select(
          'id, assignment_id, student_id, answer_text, attachment_url, score, feedback, submitted_at, '
          'assignments(title), students(full_name, nisn, photo_url, classes(name))',
        )
        .order('submitted_at', ascending: false);
    submissions = (rows as List)
        .map((e) => SubmissionItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> _loadSchedules(String teacherId) async {
    final rows = await _client
        .from('schedules')
        .select('id, class_id, subject, day_of_week, start_time, end_time, room, classes(name)')
        .eq('teacher_id', teacherId)
        .order('day_of_week', ascending: true)
        .order('start_time', ascending: true);
    schedules = (rows as List)
        .map((e) => TeacherScheduleItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> _loadGrades(String teacherId) async {
    final rows = await _client
        .from('grades')
        .select('id, student_id, subject, title, score, semester, is_released')
        .eq('teacher_id', teacherId)
        .order('graded_at', ascending: false);
    grades = (rows as List)
        .map((e) => GradeRecord.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> _loadAttendance() async {
    final cutoff = DateTime.now()
        .toUtc()
        .subtract(const Duration(days: 60))
        .toIso8601String();
    final rows = await _fetchPaged(
      (from, to) => _client
          .from('attendance_records')
          .select('id, student_id, status, notes, scanned_at, students(full_name, nisn, class_id)')
          .gte('scanned_at', cutoff)
          .order('scanned_at', ascending: false)
          .range(from, to),
    );
    attendanceLogs = rows.map(AttendanceLogItem.fromJson).toList();
  }

  Future<void> _loadTeacherAttendance(String teacherId) async {
    final rows = await _client
        .from('teacher_attendance_records')
        .select('id, status, scanned_at')
        .eq('teacher_id', teacherId)
        .order('scanned_at', ascending: false)
        .limit(30);
    teacherAttendanceLogs = (rows as List)
        .map((e) => TeacherAttendanceRecord.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> _loadNotes(String teacherId) async {
    final rows = await _client
        .from('teacher_notes')
        .select('id, note_date, title, content')
        .eq('teacher_id', teacherId)
        .order('note_date', ascending: true);
    notes = (rows as List)
        .map((e) => TeacherNote.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  // =========================================================================
  // AKSI GURU
  // =========================================================================

  Future<String?> uploadAssignmentAttachment({
    required String fileName,
    required String localPath,
  }) async {
    final t = teacher;
    if (t == null) return null;
    try {
      final bytes = await File(localPath).readAsBytes();
      final safeName = '${t.id}/${DateTime.now().millisecondsSinceEpoch}_$fileName';
      await _client.storage.from('assignments').uploadBinary(
            safeName,
            bytes,
            fileOptions: const FileOptions(upsert: true),
          );
      return _client.storage.from('assignments').getPublicUrl(safeName);
    } catch (_) {
      // Jika storage bucket belum dibuat di Supabase, simpan nama file lokal
      return fileName;
    }
  }

  Future<void> createAssignmentsForClasses({
    required List<String> classIds,
    required String title,
    required String description,
    String? attachmentUrl,
    required DateTime releaseAt,
    required DateTime dueAt,
    required bool allowLate,
  }) async {
    final t = teacher;
    if (t == null) return;
    for (final cid in classIds) {
      await _client.from('assignments').insert({
        'class_id': cid,
        'teacher_id': t.id,
        'subject': t.subject,
        'title': title.trim(),
        'description': description.trim(),
        'attachment_url': attachmentUrl,
        'release_at': releaseAt.toUtc().toIso8601String(),
        'due_at': dueAt.toUtc().toIso8601String(),
        'allow_late': allowLate,
      });
    }
    await refreshAll();
  }

  Future<void> gradeSubmission({
    required String submissionId,
    required double score,
    required String feedback,
  }) async {
    await _client.from('assignment_submissions').update({
      'score': score,
      'feedback': feedback.trim().isEmpty ? null : feedback.trim(),
      'graded_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', submissionId);
    await refreshAll();
  }

  /// Download seluruh jawaban murid menjadi 1 file ZIP berisi folder per kelas
  Future<String> exportSubmissionsPerClass() async {
    final baseDir = await getApplicationDocumentsDirectory();
    final byClass = <String, List<SubmissionItem>>{};
    for (final s in submissions) {
      byClass.putIfAbsent(s.className, () => []).add(s);
    }

    if (byClass.isEmpty) {
      throw Exception('Belum ada jawaban murid untuk diunduh.');
    }

    final archive = Archive();
    for (final entry in byClass.entries) {
      final safeClass = entry.key.replaceAll(RegExp(r'[^\w\-]+'), '_');
      final buf = StringBuffer();
      buf.writeln('NISN,Nama Murid,Tugas,Jawaban,Nilai,Feedback,Waktu Kumpul');
      for (final item in entry.value) {
        final ans = item.answerText.replaceAll('"', '""').replaceAll('\n', ' ');
        final fb = (item.feedback ?? '').replaceAll('"', '""').replaceAll('\n', ' ');
        buf.writeln(
          '"${item.studentNisn}","${item.studentName}","${item.assignmentTitle}","$ans","${item.score ?? ''}","$fb","${item.submittedAt.toIso8601String()}"',
        );
      }
      final bytes = utf8.encode(buf.toString());
      archive.addFile(ArchiveFile('$safeClass/rekap_jawaban_$safeClass.csv', bytes.length, bytes));
    }

    final zipBytes = ZipEncoder().encode(archive);
    final zipFile = File('${baseDir.path}/jawaban_murid_per_kelas.zip');
    await zipFile.writeAsBytes(zipBytes);
    return zipFile.path;
  }

  Future<String> exportAttendanceCsv({
    required DateTime start,
    required DateTime end,
    String? classId,
  }) async {
    final baseDir = await getApplicationDocumentsDirectory();
    final list = classId == null
        ? students
        : students.where((s) => s.classId == classId).toList();
    final buf = StringBuffer();
    buf.writeln('NISN,Nama Murid,Hadir,Sakit,Izin,Alpa');
    for (final st in list) {
      final logs = attendanceLogs.where((l) {
        return l.studentId == st.id &&
            !l.scannedAt.isBefore(start) &&
            !l.scannedAt.isAfter(end);
      }).toList();
      final hadir = logs.where((l) => l.status == 'hadir').length;
      final sakit = logs.where((l) => l.status == 'sakit').length;
      final izin = logs.where((l) => l.status == 'izin').length;
      final alpa = logs.where((l) => l.status == 'alpa').length;
      buf.writeln('"${st.nisn}","${st.fullName}",$hadir,$sakit,$izin,$alpa');
    }
    final file = File('${baseDir.path}/rekap_absensi.csv');
    await file.writeAsString(buf.toString());
    return file.path;
  }

  /// Input nilai 1 kelas penuh + Release Nilai
  Future<void> saveAndReleaseClassGrades({
    required String assessmentTitle,
    required Map<String, double> scoresByStudentId,
    required bool release,
  }) async {
    final t = teacher;
    if (t == null) return;

    if (scoresByStudentId.isEmpty) return;
    final payloads = scoresByStudentId.entries
        .map(
          (entry) => {
            'student_id': entry.key,
            'teacher_id': t.id,
            'subject': t.subject,
            'title': assessmentTitle.trim(),
            'score': entry.value,
            'is_released': release,
          },
        )
        .toList();
    await _client.from('grades').insert(payloads);
    await refreshAll();
  }

  /// Scan QR/Barcode Absensi via kamera atau scanner USB-HID Cashcow HC-P10:
  /// Mendukung `k1|...` (layar PC), `t1|...` (QR guru), `v1|...` (QR murid),
  /// serta barcode 1D/2D kartu NISN/NIP fisik (`verify_scanner_attendance`).
  Future<Map<String, dynamic>> verifyQrScan(
    String qrPayload, {
    String scannerSource = 'hc_p10_flutter',
  }) async {
    final trimmed = HardwareScannerHelper.normalizePayload(qrPayload);
    if (trimmed.isEmpty) {
      return {'ok': false, 'message': 'Kode QR atau barcode kosong.'};
    }

    final t = teacher;
    if (trimmed.startsWith('k1|')) {
      if (t == null) return {'ok': false, 'message': 'Belum login.'};
      final res = await _client.rpc('verify_kiosk_qr_scan', params: {
        'p_payload': trimmed,
        'p_actor_type': 'teacher',
        'p_actor_id': t.id,
      });
      await refreshAll();
      return Map<String, dynamic>.from(res as Map);
    }

    try {
      final res = await _client.rpc(
        'verify_scanner_attendance',
        params: {
          'p_payload': trimmed,
          'p_scanned_by_teacher_id': t?.id,
          'p_scanner_source': scannerSource,
        },
      );
      final mapped = Map<String, dynamic>.from(res as Map);
      unawaited(refreshTeacherAttendanceQuick());
      unawaited(_safe(_loadAttendance));
      return mapped;
    } on PostgrestException catch (e) {
      // Fallback jika RPC verify_scanner_attendance belum dijalankan di Supabase
      if (e.code == 'PGRST202' || e.message.contains('verify_scanner_attendance')) {
        if (trimmed.startsWith('t1|')) {
          final res = await _client.rpc(
            'verify_teacher_qr_attendance',
            params: {'p_payload': trimmed},
          );
          final mapped = Map<String, dynamic>.from(res as Map);
          unawaited(refreshTeacherAttendanceQuick());
          return mapped;
        }
        final res = await _client.rpc(
          'verify_qr_attendance',
          params: {
            'p_payload': trimmed,
            'p_teacher_id': t?.id,
            'p_status': 'hadir',
          },
        );
        final mapped = Map<String, dynamic>.from(res as Map);
        if (mapped['ok'] == false &&
            (mapped['message']?.toString().contains('5 detik') ?? false)) {
          mapped['message'] =
              'Server Supabase masih memakai fungsi 5 detik lama. Jalankan supabase/schema.sql di SQL Editor Supabase.';
        }
        unawaited(_safe(_loadAttendance));
        return mapped;
      }
      rethrow;
    }
  }

  /// Koreksi absensi khusus Wali Kelas (maks 7 hari terakhir, alasan wajib diisi)
  Future<void> correctAttendance({
    required AttendanceLogItem record,
    required String newStatus,
    required String reason,
  }) async {
    if (record.isLockedAfter7Days) {
      throw Exception('Absensi lebih dari 7 hari otomatis terkunci.');
    }
    if (reason.trim().isEmpty) {
      throw Exception('Alasan koreksi wajib diisi.');
    }
    await _client.from('attendance_records').update({
      'status': newStatus,
      'notes': reason.trim(),
    }).eq('id', record.id);
    await refreshAll();
  }

  Future<void> addNote({
    required DateTime date,
    String? timeStr,
    required String title,
    required String content,
    bool isExamAgenda = false,
    String? classId,
  }) async {
    final t = teacher;
    if (t == null) return;
    final dateStr =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    await _client.from('teacher_notes').insert({
      'teacher_id': t.id,
      'class_id': classId,
      'note_date': dateStr,
      'note_time': timeStr,
      'title': title.trim(),
      'content': content.trim(),
      'is_exam_agenda': isExamAgenda,
    });
    await refreshAll();
  }

  Future<void> sendClassAnnouncement({
    required String classId,
    required String title,
    required String body,
  }) async {
    final t = teacher;
    if (t == null) return;
    await _client.from('announcements').insert({
      'title': title.trim(),
      'body': body.trim(),
      'author_teacher_id': t.id,
      'target_class_id': classId,
    });
    await refreshAll();
  }

  Future<void> deleteNote(String noteId) async {
    await _client.from('teacher_notes').delete().eq('id', noteId);
    await refreshAll();
  }

  void _startAutoRefresh() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      if (teacher != null) {
        refreshAll();
      }
    });
  }

  Future<void> logout() async {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;
    stopTeacherAttendanceWatcher();
    teacher = null;
    classes = [];
    students = [];
    assignments = [];
    submissions = [];
    schedules = [];
    grades = [];
    attendanceLogs = [];
    teacherAttendanceLogs = [];
    notes = [];

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionTeacherIdKey);
    notifyListeners();
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    stopTeacherAttendanceWatcher();
    super.dispose();
  }
}
