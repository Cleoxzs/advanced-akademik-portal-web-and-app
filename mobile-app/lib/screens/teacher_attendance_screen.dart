import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../models/teacher_models.dart';
import '../services/device_attendance_bridge.dart';
import '../services/hardware_scanner_helper.dart';
import '../services/server_clock_sync.dart';
import '../services/teacher_service.dart';
import '../theme/app_theme.dart';

class TeacherAttendanceScreen extends StatefulWidget {
  final TeacherService service;
  final bool isActive;

  const TeacherAttendanceScreen({
    super.key,
    required this.service,
    this.isActive = true,
  });

  @override
  State<TeacherAttendanceScreen> createState() =>
      _TeacherAttendanceScreenState();
}

class _TeacherAttendanceScreenState extends State<TeacherAttendanceScreen> {
  int _tab = 0; // 0: Scan QR, 1: Koreksi Wali Kelas, 2: Rekap Tanggal
  bool _scannerActive = false;
  bool _processingScan = false;
  Map<String, dynamic>? _lastScanResult;
  final _manualPayloadCtrl = TextEditingController();
  final _scannerFocusNode = FocusNode();
  final _scannerBuffer = HardwareScannerBuffer();

  DateTimeRange _dateRange = DateTimeRange(
    start: DateTime.now().subtract(const Duration(days: 7)),
    end: DateTime.now(),
  );
  String? _rekapClassId;

  Timer? _qrTimer;
  int _lastBucket = 0;
  String _lastDayKey = '';
  bool _wasAttendedToday = false;
  bool _brightnessBoosted = false;
  int _pollTicks = 0;
  int _nextPollTick = 2;
  final _rng = Random();
  final List<String> _scanQueue = [];

  void _syncBrightness({bool forceOff = false}) {
    final shouldMax =
        !forceOff &&
        widget.isActive &&
        _tab == 0 &&
        !widget.service.hasTeacherAttendedToday;
    if (_brightnessBoosted == shouldMax) return;
    _brightnessBoosted = shouldMax;
    unawaited(DeviceAttendanceBridge.setMaxBrightness(shouldMax));
  }

  @override
  void initState() {
    super.initState();
    _wasAttendedToday = widget.service.hasTeacherAttendedToday;
    unawaited(DeviceAttendanceBridge.enableAntiScreenshot());
    _syncBrightness();
    widget.service.addListener(_onServiceUpdate);
    widget.service.startTeacherAttendanceWatcher();
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    _syncClock();
    unawaited(
      ServerClockSync.ensureSynced(force: true).then((_) {
        if (mounted) _syncClock(updateState: true);
      }),
    );
    _qrTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      _pollTicks++;
      if (!widget.service.hasTeacherAttendedToday && _pollTicks >= _nextPollTick) {
        _pollTicks = 0;
        _nextPollTick = 2 + _rng.nextInt(2);
        unawaited(widget.service.refreshTeacherAttendanceQuick());
      }
      _syncClock(updateState: true);
    });
  }

  @override
  void didUpdateWidget(covariant TeacherAttendanceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive) {
      _syncBrightness();
    }
  }

  void _onServiceUpdate() {
    if (!mounted) return;
    final nowAttended = widget.service.hasTeacherAttendedToday;
    final t = widget.service.teacher;
    if (!_wasAttendedToday && nowAttended && t != null) {
      unawaited(DeviceAttendanceBridge.announceAttendance(t.fullName));
    }
    _wasAttendedToday = nowAttended;
    _syncBrightness();
    setState(() {});
  }

  void _syncClock({bool updateState = false}) {
    final localNow = DateTime.now();
    final dayKey = '${localNow.year}-${localNow.month}-${localNow.day}';
    final b = ServerClockSync.nowUtc().millisecondsSinceEpoch ~/ 3000;
    if (!updateState) {
      _lastBucket = b;
      _lastDayKey = dayKey;
    } else if (b != _lastBucket || dayKey != _lastDayKey) {
      setState(() {
        _lastBucket = b;
        _lastDayKey = dayKey;
      });
    }
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (!mounted || _tab != 0 || _scannerFocusNode.hasFocus) {
      return false;
    }
    final scanned = _scannerBuffer.handleKeyEvent(event);
    if (scanned != null) {
      unawaited(_processQrPayload(scanned));
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    _syncBrightness(forceOff: true);
    widget.service.removeListener(_onServiceUpdate);
    widget.service.stopTeacherAttendanceWatcher();
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    _qrTimer?.cancel();
    _manualPayloadCtrl.dispose();
    _scannerFocusNode.dispose();
    super.dispose();
  }

  Future<void> _processQrPayload(String raw) async {
    final trimmed = HardwareScannerHelper.normalizePayload(raw);
    if (trimmed.isEmpty) return;
    if (_scannerBuffer.isDuplicateWithinCooldown(trimmed)) {
      _manualPayloadCtrl.clear();
      return;
    }
    if (_processingScan) {
      if (!_scanQueue.contains(trimmed) && _scanQueue.length < 50) {
        _scanQueue.add(trimmed);
      }
      _manualPayloadCtrl.clear();
      return;
    }
    _scannerBuffer.markConsumed(trimmed);
    _manualPayloadCtrl.clear();

    setState(() {
      _processingScan = true;
      _scannerActive = false;
    });
    try {
      final t = widget.service.teacher;
      // Jika barcode/QR yang di-scan adalah NIP guru pemilik perangkat, verifikasi QR guru ke Kantor Guru
      final payloadToVerify = (t != null && (trimmed == t.nip || trimmed == 'teacher|${t.id}'))
          ? widget.service.generateTeacherQrPayload()
          : trimmed;
      final res = await widget.service.verifyQrScan(payloadToVerify);
      if (mounted) {
        setState(() {
          _lastScanResult = res;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _lastScanResult = {
              'ok': false,
              'message': 'Gagal memverifikasi scan: $e',
            });
      }
    } finally {
      if (mounted) {
        setState(() => _processingScan = false);
        _scannerFocusNode.requestFocus();
        if (_scanQueue.isNotEmpty) {
          final next = _scanQueue.removeAt(0);
          unawaited(_processQrPayload(next));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.service;

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
          decoration: const BoxDecoration(
            color: AppTheme.royalBlue,
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
          ),
          child: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Absensi & Rekap',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppTheme.tileBlue,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      _TabBtn(
                        label: 'Scan QR',
                        selected: _tab == 0,
                        onTap: () {
                          setState(() => _tab = 0);
                          _syncBrightness();
                        },
                      ),
                      if (service.teacher!.isWaliKelas)
                        _TabBtn(
                          label: 'Koreksi Wali',
                          selected: _tab == 1,
                          onTap: () {
                            setState(() {
                              _tab = 1;
                              _scannerActive = false;
                            });
                            _syncBrightness();
                          },
                        ),
                      _TabBtn(
                        label: 'Rekap',
                        selected: _tab == 2,
                        onTap: () {
                          setState(() {
                            _tab = 2;
                            _scannerActive = false;
                          });
                          _syncBrightness();
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: service.refreshAll,
            color: AppTheme.royalBlue,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
              children: [
                if (_tab == 0) _buildScannerTab(),
                if (_tab == 1) _buildWaliKelasTab(service),
                if (_tab == 2) _buildRekapTab(service),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildScannerTab() {
    final service = widget.service;
    final teacher = service.teacher!;
    final attendedToday = service.hasTeacherAttendedToday;
    final todayRec = service.todayTeacherAttendance;
    final qrSize = (MediaQuery.sizeOf(context).width - 68).clamp(260.0, 340.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (attendedToday)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Image.asset(
                  'icon-app/Student-Gif Icon/approved.gif',
                  width: 150,
                  height: 150,
                ),
                const SizedBox(height: 16),
                Text(
                  DeviceAttendanceBridge.buildLockedStatusText(teacher.fullName),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.ink,
                  ),
                ),
                if (todayRec != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Tercatat pukul ${DateFormat('HH:mm:ss').format(todayRec.scannedAt)}',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.emerald,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                const Text(
                  'QR absensi terkunci dan dapat dibuka kembali besok.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.muted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          )
        else
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              children: [
                Text(
                  teacher.fullName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'NIP/NIY ${teacher.nip}',
                  style: const TextStyle(fontSize: 13, color: AppTheme.muted),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: QrImageView(
                    data: service.generateTeacherQrPayload(),
                    version: QrVersions.auto,
                    size: qrSize,
                    padding: const EdgeInsets.all(10),
                    backgroundColor: Colors.white,
                    errorCorrectionLevel: QrErrorCorrectLevel.L,
                    gapless: true,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square,
                      color: Colors.black,
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: Colors.black,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Arahkan QR ini ke scanner absensi',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.muted,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Scan Absensi (HC-P10 / Kamera)',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'HC-P10 USB-HID Siap',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.emerald,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_scannerActive) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    height: 240,
                    width: double.infinity,
                    child: MobileScanner(
                      onDetect: (capture) {
                        final code = capture.barcodes.firstOrNull?.rawValue;
                        if (code != null && code.isNotEmpty) {
                          _processQrPayload(code);
                        }
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              ElevatedButton.icon(
                onPressed: _processingScan
                    ? null
                    : () => setState(() => _scannerActive = !_scannerActive),
                icon: Icon(_scannerActive ? Icons.stop : Icons.qr_code_scanner),
                label: Text(
                  _scannerActive ? 'Tutup Kamera' : 'Buka Kamera Scan QR',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _manualPayloadCtrl,
                focusNode: _scannerFocusNode,
                textInputAction: TextInputAction.done,
                onSubmitted: _processQrPayload,
                decoration: InputDecoration(
                  hintText: 'Siap scan HC-P10 (v1|... / t1|... / k1|... / NISN / NIP)',
                  prefixIcon: const Icon(Icons.qr_code),
                  suffixIcon: IconButton(
                    onPressed: _processingScan
                        ? null
                        : () => _processQrPayload(_manualPayloadCtrl.text),
                    icon: const Icon(Icons.send),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_lastScanResult != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _lastScanResult!['ok'] == true
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: _lastScanResult!['ok'] == true
                    ? AppTheme.emerald
                    : AppTheme.crimson,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  _lastScanResult!['ok'] == true
                      ? Icons.check_circle
                      : Icons.error_outline,
                  color: _lastScanResult!['ok'] == true
                      ? AppTheme.emerald
                      : AppTheme.crimson,
                  size: 30,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _lastScanResult!['ok'] == true
                            ? 'Absensi Tercatat: ${_lastScanResult!['student_name'] ?? _lastScanResult!['teacher_name'] ?? _lastScanResult!['nisn'] ?? _lastScanResult!['nip'] ?? 'Berhasil'}'
                            : 'Scan Ditolak',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _buildScanResultSubtitle(_lastScanResult!),
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  String _buildScanResultSubtitle(Map<String, dynamic> res) {
    if (res['ok'] != true) {
      return (res['message'] ?? 'QR/Barcode tidak valid').toString();
    }
    final parts = <String>[];
    if (res['nisn'] != null) parts.add('NISN ${res['nisn']}');
    if (res['nip'] != null) parts.add('NIP ${res['nip']}');
    if (res['class_name'] != null) parts.add('${res['class_name']}');
    if (res['subject'] != null) parts.add('${res['subject']}');
    if (res['status'] != null) parts.add('Status: ${res['status']}');
    if (parts.isEmpty) {
      return (res['message'] ?? 'Absensi berhasil tercatat.').toString();
    }
    return parts.join(' • ');
  }

  Widget _buildWaliKelasTab(TeacherService service) {
    final teacher = service.teacher!;
    if (!teacher.isWaliKelas) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppTheme.border),
        ),
        child: const Text(
          'Fitur Koreksi Absensi hanya tersedia khusus untuk Wali Kelas.',
          style: TextStyle(fontSize: 13.5, color: AppTheme.muted),
        ),
      );
    }

    final homeroomLogs = service.attendanceLogs
        .where((l) => l.classId == teacher.homeroomClassId)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Koreksi Absensi • ${teacher.homeroomClassName}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        const Text(
          'Ubah status Sakit/Izin ke Hadir maksimal 7 hari terakhir (auto-lock setelah 1 minggu).',
          style: TextStyle(fontSize: 12.5, color: AppTheme.muted),
        ),
        const SizedBox(height: 12),
        if (homeroomLogs.isEmpty)
          const Text('Belum ada data absensi di kelas perwalian Anda.')
        else
          ...homeroomLogs.map((log) {
            final locked = log.isLockedAfter7Days;
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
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
                          log.studentName,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          '${DateFormat('dd MMM yyyy, HH:mm').format(log.scannedAt)} • Status: ${log.status.toUpperCase()}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.muted,
                          ),
                        ),
                        if (log.notes != null && log.notes!.isNotEmpty)
                          Text(
                            'Alasan: ${log.notes}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.royalBlue,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (locked)
                    const Chip(
                      avatar: Icon(Icons.lock, size: 15, color: AppTheme.muted),
                      label: Text('Terkunci (>7h)', style: TextStyle(fontSize: 11)),
                    )
                  else
                    ElevatedButton(
                      onPressed: () => _openCorrectionDialog(context, service, log),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      child: const Text('Koreksi', style: TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildRekapTab(TeacherService service) {
    final effectiveClassId = _rekapClassId ??
        service.teacher?.homeroomClassId ??
        (service.classes.isNotEmpty ? service.classes.first.id : null);

    final classStudents = effectiveClassId == null
        ? service.students
        : service.students.where((s) => s.classId == effectiveClassId).toList();

    final start = DateTime(
      _dateRange.start.year,
      _dateRange.start.month,
      _dateRange.start.day,
    );
    final end = DateTime(
      _dateRange.end.year,
      _dateRange.end.month,
      _dateRange.end.day,
      23,
      59,
      59,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Rekap Absensi per Rentang Tanggal',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        if (service.classes.isNotEmpty)
          DropdownButtonFormField<String>(
            initialValue: effectiveClassId,
            decoration: const InputDecoration(labelText: 'Pilih Kelas'),
            items: service.classes
                .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                .toList(),
            onChanged: (v) => setState(() => _rekapClassId = v),
          ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () async {
            final picked = await showDateRangePicker(
              context: context,
              initialDateRange: _dateRange,
              firstDate: DateTime(2024),
              lastDate: DateTime.now().add(const Duration(days: 30)),
            );
            if (picked != null) {
              setState(() => _dateRange = picked);
            }
          },
          icon: const Icon(Icons.date_range),
          label: Text(
            '${DateFormat('dd MMM yyyy').format(_dateRange.start)} - ${DateFormat('dd MMM yyyy').format(_dateRange.end)}',
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                _LegendDot(color: AppTheme.emerald, label: 'Aman (<${service.yellowThreshold})'),
                const SizedBox(width: 8),
                _LegendDot(color: AppTheme.amber, label: 'Sering (${service.yellowThreshold}+)'),
                const SizedBox(width: 8),
                _LegendDot(color: AppTheme.crimson, label: 'Merah (≥${service.redThreshold})'),
              ],
            ),
            TextButton.icon(
              onPressed: () async {
                final path = await service.exportAttendanceCsv(
                  start: start,
                  end: end,
                  classId: effectiveClassId,
                );
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('CSV diekspor ke: $path')),
                  );
                }
              },
              icon: const Icon(Icons.download, size: 17),
              label: const Text('Ekspor CSV', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ...classStudents.map((st) {
          final logs = service.attendanceLogs.where((l) {
            return l.studentId == st.id &&
                !l.scannedAt.isBefore(start) &&
                !l.scannedAt.isAfter(end);
          }).toList();

          final hadir = logs.where((l) => l.status == 'hadir').length;
          final sakit = logs.where((l) => l.status == 'sakit').length;
          final izin = logs.where((l) => l.status == 'izin').length;
          final alpa = logs.where((l) => l.status == 'alpa').length;
          final absenceTotal = sakit + izin + alpa;

          Color indicatorColor = AppTheme.emerald;
          String indicatorLabel = 'Aman';
          if (absenceTotal >= service.redThreshold) {
            indicatorColor = AppTheme.crimson;
            indicatorLabel = 'Kelewatan';
          } else if (absenceTotal >= service.yellowThreshold) {
            indicatorColor = AppTheme.amber;
            indicatorLabel = 'Perhatian';
          }

          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: absenceTotal >= 3
                    ? indicatorColor.withValues(alpha: 0.6)
                    : AppTheme.border,
                width: absenceTotal >= 3 ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 12,
                  height: 44,
                  decoration: BoxDecoration(
                    color: indicatorColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        st.fullName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Hadir: $hadir  •  Sakit: $sakit  •  Izin: $izin  •  Alpa: $alpa',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: indicatorColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    indicatorLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: indicatorColor,
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Future<void> _openCorrectionDialog(
    BuildContext context,
    TeacherService service,
    AttendanceLogItem log,
  ) async {
    String selectedStatus = log.status;
    final reasonCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text('Koreksi • ${log.studentName}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: selectedStatus,
                decoration: const InputDecoration(labelText: 'Status Baru'),
                items: const [
                  DropdownMenuItem(value: 'hadir', child: Text('Hadir')),
                  DropdownMenuItem(value: 'sakit', child: Text('Sakit')),
                  DropdownMenuItem(value: 'izin', child: Text('Izin')),
                ],
                onChanged: (v) {
                  if (v != null) setModalState(() => selectedStatus = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Alasan Koreksi (Wajib) *',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            ElevatedButton(
              onPressed: () async {
                if (reasonCtrl.text.trim().isEmpty) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('Alasan wajib diisi.')),
                  );
                  return;
                }
                await service.correctAttendance(
                  record: log,
                  newStatus: selectedStatus,
                  reason: reasonCtrl.text,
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
}

class _TabBtn extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TabBtn({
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

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CircleAvatar(radius: 5, backgroundColor: color),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 11.5, color: AppTheme.muted)),
      ],
    );
  }
}
