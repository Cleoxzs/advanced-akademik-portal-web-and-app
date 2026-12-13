import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:portal_siswa/models/student_models.dart';
import 'package:portal_siswa/models/teacher_models.dart';
import 'package:portal_siswa/screens/student/student_pages.dart';
import 'package:portal_siswa/screens/teacher_attendance_screen.dart';
import 'package:portal_siswa/services/device_attendance_bridge.dart';
import 'package:portal_siswa/services/hardware_scanner_helper.dart';
import 'package:portal_siswa/services/resilient_http_overrides.dart';
import 'package:portal_siswa/services/server_clock_sync.dart';
import 'package:portal_siswa/services/student_service.dart';
import 'package:portal_siswa/services/teacher_service.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  group('Teacher business rules', () {
    test('TeacherAssignment auto-locks after dueAt', () {
      final past = TeacherAssignment(
        id: '1',
        classId: 'c1',
        className: 'XI IPA 1',
        subject: 'Matematika',
        title: 'Limit',
        description: '',
        releaseAt: DateTime.now().subtract(const Duration(days: 1)),
        dueAt: DateTime.now().subtract(const Duration(minutes: 5)),
      );
      final future = TeacherAssignment(
        id: '2',
        classId: 'c1',
        className: 'XI IPA 1',
        subject: 'Matematika',
        title: 'Matriks',
        description: '',
        releaseAt: DateTime.now().subtract(const Duration(hours: 1)),
        dueAt: DateTime.now().add(const Duration(hours: 5)),
      );

      expect(past.isLocked, true);
      expect(future.isLocked, false);
    });

    test('AttendanceLogItem locks correction after 7 days', () {
      final within7Days = AttendanceLogItem(
        id: 'a1',
        studentId: 's1',
        studentName: 'Nadia',
        studentNisn: '0081234567',
        status: 'sakit',
        scannedAt: DateTime.now().subtract(const Duration(days: 3)),
      );
      final over7Days = AttendanceLogItem(
        id: 'a2',
        studentId: 's1',
        studentName: 'Nadia',
        studentNisn: '0081234567',
        status: 'izin',
        scannedAt: DateTime.now().subtract(const Duration(days: 8)),
      );

      expect(within7Days.isLockedAfter7Days, false);
      expect(within7Days.canCorrect, true);
      expect(over7Days.isLockedAfter7Days, true);
      expect(over7Days.canCorrect, false);
    });
  });

  group('Cashcow HC-P10 Hardware Scanner Integration', () {
    test('normalizePayload strips control chars, fixes Caps Lock & backslash', () {
      const sample = '  V1|11111111-1111-1111-1111-111111111111|0081112223|359000|ABCDEF1234\r\n';
      expect(
        HardwareScannerHelper.normalizePayload(sample),
        'v1|11111111-1111-1111-1111-111111111111|0081112223|359000|abcdef1234',
      );

      const backslashSample = r'T1\22222222-2222-2222-2222-222222222222\198504122010011001\359000\CAFEBABE';
      expect(
        HardwareScannerHelper.normalizePayload(backslashSample),
        't1|22222222-2222-2222-2222-222222222222|198504122010011001|359000|cafebabe',
      );

      expect(
        HardwareScannerHelper.normalizePayload('STUDENT|0081112223\r\n'),
        'student|0081112223',
      );
    });

    test('detectKind classifies dynamic QRs and 1D/2D card barcodes accurately', () {
      expect(
        HardwareScannerHelper.detectKind('v1|uuid|0081112223|12345|abcd'),
        ScannedPayloadKind.studentDynamicQr,
      );
      expect(
        HardwareScannerHelper.detectKind('t1|uuid|198504122010011001|12345|abcd'),
        ScannedPayloadKind.teacherDynamicQr,
      );
      expect(
        HardwareScannerHelper.detectKind('k1|uuid|12345|abcd'),
        ScannedPayloadKind.kioskDynamicQr,
      );
      expect(
        HardwareScannerHelper.detectKind('0081112223'),
        ScannedPayloadKind.studentCardBarcode,
      );
      expect(
        HardwareScannerHelper.detectKind('student|0081112223'),
        ScannedPayloadKind.studentCardBarcode,
      );
      expect(
        HardwareScannerHelper.detectKind('198504122010011001'),
        ScannedPayloadKind.teacherCardBarcode,
      );
      expect(
        HardwareScannerHelper.detectKind('12345678'),
        ScannedPayloadKind.genericCardCode,
      );
      expect(
        HardwareScannerHelper.detectKind('invalid'),
        ScannedPayloadKind.unknown,
      );
    });

    test('HardwareScannerBuffer accumulates fast HID burst & suppresses 3s duplicates', () {
      final buffer = HardwareScannerBuffer();
      var t = DateTime(2026, 11, 28, 10, 0, 0);
      const code = '0081112223';

      // Stale slow key before real scan gets discarded when gap > 120ms
      expect(buffer.pushChar(character: 'X', now: t), isNull);
      t = t.add(const Duration(milliseconds: 250));

      for (final ch in code.split('')) {
        expect(buffer.pushChar(character: ch, now: t), isNull);
        t = t.add(const Duration(milliseconds: 12));
      }
      final firstResult = buffer.pushChar(isTerminator: true, now: t);
      expect(firstResult, code);

      // Immediate auto-sensing repeat within 3 seconds is suppressed
      t = t.add(const Duration(milliseconds: 500));
      for (final ch in code.split('')) {
        buffer.pushChar(character: ch, now: t);
        t = t.add(const Duration(milliseconds: 10));
      }
      expect(buffer.pushChar(isTerminator: true, now: t), isNull);

      // After 3-second cooldown elapses, re-scan is accepted again
      t = t.add(const Duration(seconds: 4));
      for (final ch in code.split('')) {
        buffer.pushChar(character: ch, now: t);
        t = t.add(const Duration(milliseconds: 10));
      }
      expect(buffer.pushChar(isTerminator: true, now: t), code);
    });

    test('StudentService & TeacherService dynamic QR payloads survive HID Caps Lock', () {
      final studentService = StudentService();
      studentService.student = const StudentProfile(
        id: '11111111-1111-1111-1111-111111111111',
        nisn: '0081112223',
        fullName: 'Nadia Putri',
        className: 'XI IPA 1',
        gradeLevel: 'XI',
        qrSecret: 'secret-student',
        isActive: true,
      );
      final studentQr = studentService.generateStudentQrPayload(
        now: DateTime.utc(2026, 11, 28, 3, 0, 0),
      );
      expect(
        HardwareScannerHelper.detectKind('${studentQr.toUpperCase()}\r\n'),
        ScannedPayloadKind.studentDynamicQr,
      );

      final teacherService = TeacherService();
      teacherService.teacher = const TeacherProfile(
        id: '22222222-2222-2222-2222-222222222222',
        nip: '198504122010011001',
        fullName: 'Budi Santoso, S.Pd.',
        subject: 'Matematika',
        qrSecret: 'secret-teacher',
        todayStatus: 'belum_absen',
      );
      final teacherQr = teacherService.generateTeacherQrPayload(
        now: DateTime.utc(2026, 11, 28, 3, 0, 0),
      );
      expect(
        HardwareScannerHelper.detectKind('${teacherQr.toUpperCase()}\n'),
        ScannedPayloadKind.teacherDynamicQr,
      );
    });

    test('3-second QR regeneration changes payload every 3s for Student & Teacher', () {
      final studentService = StudentService();
      studentService.student = const StudentProfile(
        id: '11111111-1111-1111-1111-111111111111',
        nisn: '0081112223',
        fullName: 'Nadia Putri Pratama',
        className: 'XI IPA 1',
        gradeLevel: 'XI',
        qrSecret: 'secret-student',
        isActive: true,
      );

      final t0 = DateTime.utc(2026, 11, 28, 3, 0, 0);
      final tSameSlot = DateTime.utc(2026, 11, 28, 3, 0, 2);
      final tNextSlot = DateTime.utc(2026, 11, 28, 3, 0, 3);

      expect(
        studentService.generateStudentQrPayload(now: t0),
        studentService.generateStudentQrPayload(now: tSameSlot),
      );
      expect(
        studentService.generateStudentQrPayload(now: t0),
        isNot(studentService.generateStudentQrPayload(now: tNextSlot)),
      );

      final teacherService = TeacherService();
      teacherService.teacher = const TeacherProfile(
        id: '22222222-2222-2222-2222-222222222222',
        nip: '199205152019031005',
        fullName: 'Ratna Dewi, S.Pd.',
        subject: 'Fisika',
        qrSecret: 'secret-teacher',
        todayStatus: 'belum_absen',
      );

      expect(
        teacherService.generateTeacherQrPayload(now: t0),
        teacherService.generateTeacherQrPayload(now: tSameSlot),
      );
      expect(
        teacherService.generateTeacherQrPayload(now: t0),
        isNot(teacherService.generateTeacherQrPayload(now: tNextSlot)),
      );

      expect(
        DeviceAttendanceBridge.buildAnnouncementText('Nadia Putri Pratama'),
        'Nadia Putri Pratama telah terabsensi',
      );
      expect(
        DeviceAttendanceBridge.buildLockedStatusText('Ratna Dewi, S.Pd.'),
        'Ratna Dewi, S.Pd. telah terabsensi hari ini',
      );

      // Verify ServerClockSync adjusts generated bucket accurately for skewed clocks
      ServerClockSync.setOffsetForTest(const Duration(seconds: 9));
      addTearDown(() => ServerClockSync.setOffsetForTest(Duration.zero));
      final baseQr = studentService.generateStudentQrPayload(now: t0);
      final shiftedQr = studentService.generateStudentQrPayload();
      expect(baseQr.split('|')[3], isNot(shiftedQr.split('|')[3]));
      expect(ServerClockSync.currentOffset, const Duration(seconds: 9));
    });
  });

  group('Anti-Screenshot QR Screen Lock & Audio Feedback UI', () {
    testWidgets(
      'StudentQrPage renders large silent QR -> switches to approved.gif + TTS + locks until tomorrow',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final channelCalls = <MethodCall>[];
        const channel = MethodChannel('portal_siswa/device_features');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
          channelCalls.add(call);
          return true;
        });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final service = StudentService();
        service.student = const StudentProfile(
          id: '11111111-1111-1111-1111-111111111111',
          nisn: '0081112223',
          fullName: 'Nadia Putri Pratama',
          className: 'XI IPA 1',
          gradeLevel: 'XI',
          qrSecret: 'secret-student',
          isActive: true,
        );
        // Catatan absensi kemarin TIDAK mengunci QR hari ini
        service.attendance = [
          StudentAttendance(
            id: 'att_yesterday',
            status: 'hadir',
            scannedAt: DateTime.now().subtract(const Duration(days: 1)),
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(home: StudentQrPage(service: service)),
        );
        await tester.pump(const Duration(milliseconds: 50));

        // 1. Kunci anti-rekam layar dimatikan sementara, brightness maksimal aktif, QR besar tampil tanpa teks/bar dinamis
        expect(
          channelCalls.any(
            (c) =>
                c.method == 'setSecureScreen' &&
                (c.arguments as Map)['enabled'] == false,
          ),
          isTrue,
        );
        expect(
          channelCalls.any(
            (c) =>
                c.method == 'setMaxBrightness' &&
                (c.arguments as Map)['enabled'] == true,
          ),
          isTrue,
        );
        final qrFinder = find.byType(QrImageView);
        expect(qrFinder, findsOneWidget);
        final qrWidget = tester.widget<QrImageView>(qrFinder);
        expect(qrWidget.size, greaterThanOrEqualTo(240));
        expect(find.textContaining('dinamis', findRichText: true), findsNothing);
        expect(find.textContaining('Ganti dalam'), findsNothing);
        expect(find.textContaining('detik'), findsNothing);
        expect(find.textContaining('Scan QR Layar Kiosk'), findsNothing);
        expect(find.textContaining('Buka Kamera Scan Layar QR'), findsNothing);
        expect(find.byType(TextField), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Image &&
                w.image is AssetImage &&
                (w.image as AssetImage).assetName ==
                    'icon-app/Student-Gif Icon/approved.gif',
          ),
          findsNothing,
        );

        // 2. Saat scan berhasil hari ini, langsung pindah ke approved.gif + suara + terkunci
        service.attendance = [
          StudentAttendance(
            id: 'att_today',
            status: 'hadir',
            scannedAt: DateTime.now(),
          ),
        ];
        service.notifyListeners();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byType(QrImageView), findsNothing);
        expect(
          find.text('Nadia Putri Pratama telah terabsensi hari ini'),
          findsOneWidget,
        );
        expect(
          find.text('QR absensi terkunci dan dapat dibuka kembali besok.'),
          findsOneWidget,
        );
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Image &&
                w.image is AssetImage &&
                (w.image as AssetImage).assetName ==
                    'icon-app/Student-Gif Icon/approved.gif',
          ),
          findsOneWidget,
        );

        final speakCall = channelCalls.lastWhere(
          (c) => c.method == 'speakAttendance',
        );
        expect(
          (speakCall.arguments as Map)['text'],
          'Nadia Putri Pratama telah terabsensi',
        );
        expect((speakCall.arguments as Map)['minVolumeFraction'], 0.5);
        expect(
          (channelCalls
                  .lastWhere((c) => c.method == 'setMaxBrightness')
                  .arguments as Map)['enabled'],
          isFalse,
        );
      },
    );

    testWidgets(
      'TeacherAttendanceScreen renders large silent QR -> switches to approved.gif + TTS + locks until tomorrow',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final channelCalls = <MethodCall>[];
        const channel = MethodChannel('portal_siswa/device_features');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
          channelCalls.add(call);
          return true;
        });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final service = TeacherService();
        service.teacher = const TeacherProfile(
          id: '22222222-2222-2222-2222-222222222222',
          nip: '199205152019031005',
          fullName: 'Ratna Dewi, S.Pd.',
          subject: 'Fisika',
          qrSecret: 'secret-teacher',
          todayStatus: 'belum_absen',
        );
        // Absensi kemarin harus tetap membuka QR hari ini
        service.teacherAttendanceLogs = [
          TeacherAttendanceRecord(
            id: 't_yesterday',
            status: 'masuk',
            scannedAt: DateTime.now().subtract(const Duration(days: 1)),
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: TeacherAttendanceScreen(service: service)),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          channelCalls.any(
            (c) =>
                c.method == 'setSecureScreen' &&
                (c.arguments as Map)['enabled'] == false,
          ),
          isTrue,
        );
        expect(
          channelCalls.any(
            (c) =>
                c.method == 'setMaxBrightness' &&
                (c.arguments as Map)['enabled'] == true,
          ),
          isTrue,
        );
        final qrFinder = find.byType(QrImageView);
        expect(qrFinder, findsOneWidget);
        final qrWidget = tester.widget<QrImageView>(qrFinder);
        expect(qrWidget.size, greaterThanOrEqualTo(240));
        expect(find.textContaining('Dinamis'), findsNothing);
        expect(find.textContaining('Ganti dalam'), findsNothing);
        expect(find.textContaining('detik'), findsNothing);

        // Saat guru berhasil di-scan hari ini -> approved.gif + suara + QR hilang sampai besok
        service.teacherAttendanceLogs = [
          TeacherAttendanceRecord(
            id: 't_today',
            status: 'masuk',
            scannedAt: DateTime.now(),
          ),
        ];
        service.notifyListeners();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byType(QrImageView), findsNothing);
        expect(
          find.text('Ratna Dewi, S.Pd. telah terabsensi hari ini'),
          findsOneWidget,
        );
        expect(
          find.text('QR absensi terkunci dan dapat dibuka kembali besok.'),
          findsOneWidget,
        );
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Image &&
                w.image is AssetImage &&
                (w.image as AssetImage).assetName ==
                    'icon-app/Student-Gif Icon/approved.gif',
          ),
          findsOneWidget,
        );

        final speakCall = channelCalls.lastWhere(
          (c) => c.method == 'speakAttendance',
        );
        expect(
          (speakCall.arguments as Map)['text'],
          'Ratna Dewi, S.Pd. telah terabsensi',
        );
        expect((speakCall.arguments as Map)['minVolumeFraction'], 0.5);
        expect(
          (channelCalls
                  .lastWhere((c) => c.method == 'setMaxBrightness')
                  .arguments as Map)['enabled'],
          isFalse,
        );
      },
    );
  });

  group('Resilient Supabase Networking', () {
    test('orderAddressesIpv4First prioritizes IPv4 and deduplicates addresses', () {
      final ordered = ResilientHttpOverrides.orderAddressesIpv4First([
        InternetAddress('2606:4700::6812:260a'),
        InternetAddress('104.18.38.10'),
        InternetAddress('2606:4700::6812:260a'),
        InternetAddress('172.64.149.246'),
      ]);

      expect(ordered.map((a) => a.address).toList(), [
        '104.18.38.10',
        '172.64.149.246',
        '2606:4700::6812:260a',
      ]);
    });

    test('runWithRetry recovers from transient SocketException', () async {
      var attempts = 0;
      final res = await ResilientHttpOverrides.runWithRetry(() async {
        attempts++;
        if (attempts < 2) {
          throw const SocketException('No route to host');
        }
        return 'ok';
      });

      expect(res, 'ok');
      expect(attempts, 2);
    });
  });
}
