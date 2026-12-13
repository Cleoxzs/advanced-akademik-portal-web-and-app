class StudentProfile {
  final String id;
  final String nisn;
  final String fullName;
  final String? classId;
  final String className;
  final String gradeLevel;
  final String? photoUrl;
  final String qrSecret;
  final bool isActive;
  final String? homeroomTeacherName;

  const StudentProfile({
    required this.id,
    required this.nisn,
    required this.fullName,
    this.classId,
    required this.className,
    required this.gradeLevel,
    this.photoUrl,
    required this.qrSecret,
    required this.isActive,
    this.homeroomTeacherName,
  });

  factory StudentProfile.fromJson(Map<String, dynamic> json) {
    final cls = json['classes'] as Map<String, dynamic>?;
    final teacher = cls?['teachers'] as Map<String, dynamic>?;
    return StudentProfile(
      id: json['id'] as String,
      nisn: (json['nisn'] ?? '') as String,
      fullName: (json['full_name'] ?? '') as String,
      classId: json['class_id'] as String?,
      className: (json['class_name'] ?? cls?['name'] ?? '-') as String,
      gradeLevel: (json['grade_level'] ?? cls?['grade_level'] ?? '-') as String,
      photoUrl: json['photo_url'] as String?,
      qrSecret: (json['qr_secret'] ?? '') as String,
      isActive: (json['is_active'] ?? true) as bool,
      homeroomTeacherName:
          (json['homeroom_teacher_name'] ?? teacher?['full_name']) as String?,
    );
  }
}

class StudentAssignment {
  final String id;
  final String subject;
  final String title;
  final String description;
  final String? attachmentUrl;
  final DateTime releaseAt;
  final DateTime dueAt;
  final bool allowLate;
  final String teacherName;
  final String? myAnswer;
  final String? myAttachmentUrl;
  final bool myIsLate;
  final double? myScore;
  final String? myFeedback;

  const StudentAssignment({
    required this.id,
    required this.subject,
    required this.title,
    required this.description,
    this.attachmentUrl,
    required this.releaseAt,
    required this.dueAt,
    required this.allowLate,
    required this.teacherName,
    this.myAnswer,
    this.myAttachmentUrl,
    this.myIsLate = false,
    this.myScore,
    this.myFeedback,
  });

  bool get isSubmitted =>
      (myAnswer != null && myAnswer!.isNotEmpty) ||
      (myAttachmentUrl != null && myAttachmentUrl!.isNotEmpty);
  bool get isPastDeadline => DateTime.now().isAfter(dueAt);
  bool get isLocked => (isPastDeadline && !allowLate) || myScore != null;
}

class StudentGrade {
  final String id;
  final String subject;
  final String title;
  final double score;
  final String semester;
  final String teacherName;

  const StudentGrade({
    required this.id,
    required this.subject,
    required this.title,
    required this.score,
    required this.semester,
    required this.teacherName,
  });

  factory StudentGrade.fromJson(Map<String, dynamic> json) {
    final teacher = json['teachers'] as Map<String, dynamic>?;
    return StudentGrade(
      id: json['id'] as String,
      subject: (json['subject'] ?? '') as String,
      title: (json['title'] ?? '') as String,
      score: (json['score'] as num).toDouble(),
      semester: (json['semester'] ?? '') as String,
      teacherName: (teacher?['full_name'] ?? 'Guru') as String,
    );
  }
}

class StudentSchedule {
  final String id;
  final String subject;
  final int dayOfWeek;
  final String startTime;
  final String endTime;
  final String room;
  final String teacherName;

  const StudentSchedule({
    required this.id,
    required this.subject,
    required this.dayOfWeek,
    required this.startTime,
    required this.endTime,
    required this.room,
    required this.teacherName,
  });

  factory StudentSchedule.fromJson(Map<String, dynamic> json) {
    final teacher = json['teachers'] as Map<String, dynamic>?;
    String trim(String t) {
      final p = t.split(':');
      return p.length >= 2 ? '${p[0]}:${p[1]}' : t;
    }

    return StudentSchedule(
      id: json['id'] as String,
      subject: (json['subject'] ?? '') as String,
      dayOfWeek: (json['day_of_week'] as num).toInt(),
      startTime: trim((json['start_time'] ?? '00:00').toString()),
      endTime: trim((json['end_time'] ?? '00:00').toString()),
      room: (json['room'] ?? '-') as String,
      teacherName: (teacher?['full_name'] ?? 'Guru') as String,
    );
  }
}

class StudentAnnouncement {
  final String id;
  final String title;
  final String body;
  final String authorName;
  final DateTime publishedAt;

  const StudentAnnouncement({
    required this.id,
    required this.title,
    required this.body,
    required this.authorName,
    required this.publishedAt,
  });

  factory StudentAnnouncement.fromJson(Map<String, dynamic> json) {
    final teacher = json['teachers'] as Map<String, dynamic>?;
    return StudentAnnouncement(
      id: json['id'] as String,
      title: (json['title'] ?? '') as String,
      body: (json['body'] ?? '') as String,
      authorName: (teacher?['full_name'] ?? 'Sekolah') as String,
      publishedAt: DateTime.parse(json['published_at'].toString()).toLocal(),
    );
  }
}

class StudentAttendance {
  final String id;
  final String status;
  final String? notes;
  final DateTime scannedAt;

  const StudentAttendance({
    required this.id,
    required this.status,
    this.notes,
    required this.scannedAt,
  });

  factory StudentAttendance.fromJson(Map<String, dynamic> json) {
    return StudentAttendance(
      id: json['id'] as String,
      status: (json['status'] ?? 'hadir') as String,
      notes: json['notes'] as String?,
      scannedAt: DateTime.parse(json['scanned_at'].toString()).toLocal(),
    );
  }
}
