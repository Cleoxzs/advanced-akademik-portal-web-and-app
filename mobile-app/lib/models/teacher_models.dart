class TeacherProfile {
  final String id;
  final String nip;
  final String fullName;
  final String subject;
  final String? phone;
  final String? photoUrl;
  final String qrSecret;
  final String todayStatus; // 'masuk' | 'belum_absen' | 'libur'
  final String? homeroomClassId;
  final String? homeroomClassName;

  const TeacherProfile({
    required this.id,
    required this.nip,
    required this.fullName,
    required this.subject,
    this.phone,
    this.photoUrl,
    required this.qrSecret,
    required this.todayStatus,
    this.homeroomClassId,
    this.homeroomClassName,
  });

  bool get isWaliKelas => homeroomClassId != null && homeroomClassId!.isNotEmpty;
  bool get isMasuk => todayStatus.toLowerCase() == 'masuk';

  factory TeacherProfile.fromJson(Map<String, dynamic> json) {
    return TeacherProfile(
      id: json['id'] as String,
      nip: (json['nip'] ?? '') as String,
      fullName: (json['full_name'] ?? '') as String,
      subject: (json['subject'] ?? '') as String,
      phone: json['phone'] as String?,
      photoUrl: json['photo_url'] as String?,
      qrSecret: (json['qr_secret'] ?? '') as String,
      todayStatus: (json['today_status'] ?? 'belum_absen') as String,
      homeroomClassId: json['homeroom_class_id'] as String?,
      homeroomClassName: json['homeroom_class_name'] as String?,
    );
  }
}

class SchoolClass {
  final String id;
  final String name;
  final String gradeLevel;
  final String? homeroomTeacherId;

  const SchoolClass({
    required this.id,
    required this.name,
    required this.gradeLevel,
    this.homeroomTeacherId,
  });

  factory SchoolClass.fromJson(Map<String, dynamic> json) {
    return SchoolClass(
      id: json['id'] as String,
      name: (json['name'] ?? '') as String,
      gradeLevel: (json['grade_level'] ?? '') as String,
      homeroomTeacherId: json['homeroom_teacher_id'] as String?,
    );
  }
}

class ClassStudent {
  final String id;
  final String nisn;
  final String fullName;
  final String? classId;
  final String className;
  final String? photoUrl;

  const ClassStudent({
    required this.id,
    required this.nisn,
    required this.fullName,
    this.classId,
    required this.className,
    this.photoUrl,
  });

  factory ClassStudent.fromJson(Map<String, dynamic> json) {
    final cls = json['classes'] as Map<String, dynamic>?;
    return ClassStudent(
      id: json['id'] as String,
      nisn: (json['nisn'] ?? '') as String,
      fullName: (json['full_name'] ?? '') as String,
      classId: json['class_id'] as String?,
      className: (cls?['name'] ?? '-') as String,
      photoUrl: json['photo_url'] as String?,
    );
  }
}

class TeacherAssignment {
  final String id;
  final String classId;
  final String className;
  final String subject;
  final String title;
  final String description;
  final String? attachmentUrl;
  final DateTime releaseAt;
  final DateTime dueAt;
  final bool allowLate;

  const TeacherAssignment({
    required this.id,
    required this.classId,
    required this.className,
    required this.subject,
    required this.title,
    required this.description,
    this.attachmentUrl,
    required this.releaseAt,
    required this.dueAt,
    this.allowLate = false,
  });

  bool get isReleasedToStudents => !DateTime.now().isBefore(releaseAt);

  /// Auto-lock pengumpulan lewat batas waktu jika allowLate == false
  bool get isLocked => !allowLate && DateTime.now().isAfter(dueAt);

  factory TeacherAssignment.fromJson(Map<String, dynamic> json) {
    final cls = json['classes'] as Map<String, dynamic>?;
    return TeacherAssignment(
      id: json['id'] as String,
      classId: (json['class_id'] ?? '') as String,
      className: (cls?['name'] ?? '-') as String,
      subject: (json['subject'] ?? '') as String,
      title: (json['title'] ?? '') as String,
      description: (json['description'] ?? '') as String,
      attachmentUrl: json['attachment_url'] as String?,
      releaseAt: json['release_at'] != null
          ? DateTime.parse(json['release_at'].toString()).toLocal()
          : DateTime.now(),
      dueAt: DateTime.parse(json['due_at'].toString()).toLocal(),
      allowLate: (json['allow_late'] ?? false) as bool,
    );
  }
}

class TeacherAttendanceRecord {
  final String id;
  final String status;
  final DateTime scannedAt;

  const TeacherAttendanceRecord({
    required this.id,
    required this.status,
    required this.scannedAt,
  });

  factory TeacherAttendanceRecord.fromJson(Map<String, dynamic> json) {
    return TeacherAttendanceRecord(
      id: json['id'] as String,
      status: (json['status'] ?? 'masuk') as String,
      scannedAt: DateTime.parse(json['scanned_at'].toString()).toLocal(),
    );
  }
}

class SubmissionItem {
  final String id;
  final String assignmentId;
  final String assignmentTitle;
  final String className;
  final String studentId;
  final String studentName;
  final String studentNisn;
  final String? studentPhoto;
  final String answerText;
  final String? attachmentUrl;
  final double? score;
  final String? feedback;
  final DateTime submittedAt;

  const SubmissionItem({
    required this.id,
    required this.assignmentId,
    required this.assignmentTitle,
    required this.className,
    required this.studentId,
    required this.studentName,
    required this.studentNisn,
    this.studentPhoto,
    required this.answerText,
    this.attachmentUrl,
    this.score,
    this.feedback,
    required this.submittedAt,
  });

  factory SubmissionItem.fromJson(Map<String, dynamic> json) {
    final st = json['students'] as Map<String, dynamic>?;
    final cls = st?['classes'] as Map<String, dynamic>?;
    final asg = json['assignments'] as Map<String, dynamic>?;
    return SubmissionItem(
      id: json['id'] as String,
      assignmentId: (json['assignment_id'] ?? '') as String,
      assignmentTitle: (asg?['title'] ?? 'Tugas') as String,
      className: (cls?['name'] ?? 'Tanpa Kelas') as String,
      studentId: (json['student_id'] ?? '') as String,
      studentName: (st?['full_name'] ?? 'Siswa') as String,
      studentNisn: (st?['nisn'] ?? '') as String,
      studentPhoto: st?['photo_url'] as String?,
      answerText: (json['answer_text'] ?? '') as String,
      attachmentUrl: json['attachment_url'] as String?,
      score: json['score'] != null ? (json['score'] as num).toDouble() : null,
      feedback: json['feedback'] as String?,
      submittedAt: DateTime.parse(json['submitted_at'].toString()).toLocal(),
    );
  }
}

class TeacherScheduleItem {
  final String id;
  final String classId;
  final String className;
  final String subject;
  final int dayOfWeek;
  final String startTime;
  final String endTime;
  final String room;

  const TeacherScheduleItem({
    required this.id,
    required this.classId,
    required this.className,
    required this.subject,
    required this.dayOfWeek,
    required this.startTime,
    required this.endTime,
    required this.room,
  });

  factory TeacherScheduleItem.fromJson(Map<String, dynamic> json) {
    final cls = json['classes'] as Map<String, dynamic>?;
    return TeacherScheduleItem(
      id: json['id'] as String,
      classId: (json['class_id'] ?? '') as String,
      className: (cls?['name'] ?? '-') as String,
      subject: (json['subject'] ?? '') as String,
      dayOfWeek: (json['day_of_week'] as num).toInt(),
      startTime: _trim((json['start_time'] ?? '00:00').toString()),
      endTime: _trim((json['end_time'] ?? '00:00').toString()),
      room: (json['room'] ?? '-') as String,
    );
  }

  static String _trim(String t) {
    final p = t.split(':');
    return p.length >= 2 ? '${p[0]}:${p[1]}' : t;
  }
}

class GradeRecord {
  final String id;
  final String studentId;
  final String subject;
  final String title;
  final double score;
  final String semester;
  final bool isReleased;

  const GradeRecord({
    required this.id,
    required this.studentId,
    required this.subject,
    required this.title,
    required this.score,
    required this.semester,
    required this.isReleased,
  });

  factory GradeRecord.fromJson(Map<String, dynamic> json) {
    return GradeRecord(
      id: json['id'] as String,
      studentId: (json['student_id'] ?? '') as String,
      subject: (json['subject'] ?? '') as String,
      title: (json['title'] ?? '') as String,
      score: (json['score'] as num).toDouble(),
      semester: (json['semester'] ?? '') as String,
      isReleased: (json['is_released'] ?? false) as bool,
    );
  }
}

class AttendanceLogItem {
  final String id;
  final String studentId;
  final String studentName;
  final String studentNisn;
  final String? classId;
  final String status;
  final String? notes;
  final DateTime scannedAt;

  const AttendanceLogItem({
    required this.id,
    required this.studentId,
    required this.studentName,
    required this.studentNisn,
    this.classId,
    required this.status,
    this.notes,
    required this.scannedAt,
  });

  /// Auto-lock setelah 1 minggu (7 hari)
  bool get isLockedAfter7Days =>
      DateTime.now().difference(scannedAt).inDays > 7;

  bool get canCorrect => !isLockedAfter7Days;

  factory AttendanceLogItem.fromJson(Map<String, dynamic> json) {
    final st = json['students'] as Map<String, dynamic>?;
    return AttendanceLogItem(
      id: json['id'] as String,
      studentId: (json['student_id'] ?? '') as String,
      studentName: (st?['full_name'] ?? 'Siswa') as String,
      studentNisn: (st?['nisn'] ?? '') as String,
      classId: st?['class_id'] as String?,
      status: (json['status'] ?? 'hadir') as String,
      notes: json['notes'] as String?,
      scannedAt: DateTime.parse(json['scanned_at'].toString()).toLocal(),
    );
  }
}

class TeacherNote {
  final String id;
  final DateTime noteDate;
  final String title;
  final String content;

  const TeacherNote({
    required this.id,
    required this.noteDate,
    required this.title,
    required this.content,
  });

  factory TeacherNote.fromJson(Map<String, dynamic> json) {
    return TeacherNote(
      id: json['id'] as String,
      noteDate: DateTime.parse(json['note_date'].toString()),
      title: (json['title'] ?? '') as String,
      content: (json['content'] ?? '') as String,
    );
  }
}
