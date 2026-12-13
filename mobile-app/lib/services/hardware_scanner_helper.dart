import 'package:flutter/services.dart';

/// Jenis payload yang dapat dipindai oleh scanner 2D/1D seperti Cashcow HC-P10.
enum ScannedPayloadKind {
  studentDynamicQr, // v1|<student_id>|<nisn>|<bucket>|<hmac>
  teacherDynamicQr, // t1|<teacher_id>|<nip>|<bucket>|<hmac>
  kioskDynamicQr, // k1|<kiosk_id>|<bucket>|<hmac>
  studentCardBarcode, // student|<nisn> atau NISN 10 digit
  teacherCardBarcode, // teacher|<nip> atau NIP 16-20 digit
  genericCardCode, // barcode kartu angka 6-22 digit
  unknown,
}

/// Helper normalisasi & deteksi payload untuk USB-HID / USB-COM Barcode Scanner
/// (Cashcow HC-P10 2D Desktop Scanner & scanner kompatibel lainnya).
class HardwareScannerHelper {
  HardwareScannerHelper._();

  /// Membersihkan karakter kontrol (CR/LF/Tab/NUL) dan memperbaiki dampak
  /// Caps Lock aktif saat scanner USB-HID mengetik payload `v1|`, `t1|`, `k1|`.
  static String normalizePayload(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
        .trim();
    if (cleaned.isEmpty) return '';

    final parts = cleaned.split('|');
    if (parts.length >= 2) {
      final prefix = parts.first.toLowerCase();
      if (prefix == 'v1' || prefix == 't1' || prefix == 'k1') {
        // UUID, prefix, dan HMAC hex dinormalisasi ke lowercase agar tahan Caps Lock
        return parts.map((p) => p.trim().toLowerCase()).join('|');
      }
      if (prefix == 'student' || prefix == 'teacher') {
        return '$prefix|${parts.sublist(1).join('|').trim()}';
      }
    }

    // Beberapa scanner dengan layout keyboard tertentu mengganti '|' jadi '\'
    if (cleaned.contains(r'\')) {
      final altParts = cleaned.split(r'\');
      if (altParts.length >= 4) {
        final prefix = altParts.first.toLowerCase();
        if (prefix == 'v1' || prefix == 't1' || prefix == 'k1') {
          return altParts.map((p) => p.trim().toLowerCase()).join('|');
        }
      }
      if (altParts.length == 2) {
        final prefix = altParts.first.toLowerCase();
        if (prefix == 'student' || prefix == 'teacher') {
          return '$prefix|${altParts[1].trim()}';
        }
      }
    }

    return cleaned;
  }

  /// Mendeteksi tipe payload setelah dinormalisasi.
  static ScannedPayloadKind detectKind(String raw) {
    final normalized = normalizePayload(raw);
    if (normalized.isEmpty) return ScannedPayloadKind.unknown;

    final parts = normalized.split('|');
    if (parts.length == 5 && parts[0] == 'v1') {
      return ScannedPayloadKind.studentDynamicQr;
    }
    if (parts.length == 5 && parts[0] == 't1') {
      return ScannedPayloadKind.teacherDynamicQr;
    }
    if (parts.length == 4 && parts[0] == 'k1') {
      return ScannedPayloadKind.kioskDynamicQr;
    }
    if (parts.length == 2 && parts[0] == 'student' && parts[1].isNotEmpty) {
      return ScannedPayloadKind.studentCardBarcode;
    }
    if (parts.length == 2 && parts[0] == 'teacher' && parts[1].isNotEmpty) {
      return ScannedPayloadKind.teacherCardBarcode;
    }
    if (RegExp(r'^\d{10}$').hasMatch(normalized)) {
      return ScannedPayloadKind.studentCardBarcode;
    }
    if (RegExp(r'^\d{16,20}$').hasMatch(normalized)) {
      return ScannedPayloadKind.teacherCardBarcode;
    }
    if (RegExp(r'^\d{6,22}$').hasMatch(normalized)) {
      return ScannedPayloadKind.genericCardCode;
    }
    return ScannedPayloadKind.unknown;
  }

  /// Mengembalikan label singkat untuk UI.
  static String describeKind(ScannedPayloadKind kind) {
    switch (kind) {
      case ScannedPayloadKind.studentDynamicQr:
        return 'QR Dinamis Siswa';
      case ScannedPayloadKind.teacherDynamicQr:
        return 'QR Dinamis Guru';
      case ScannedPayloadKind.kioskDynamicQr:
        return 'QR Layar Kiosk';
      case ScannedPayloadKind.studentCardBarcode:
        return 'Kartu Barcode Siswa (NISN)';
      case ScannedPayloadKind.teacherCardBarcode:
        return 'Kartu Barcode Guru (NIP)';
      case ScannedPayloadKind.genericCardCode:
        return 'Kartu Barcode';
      case ScannedPayloadKind.unknown:
        return 'Kode Tidak Dikenal';
    }
  }
}

/// Buffer input keyboard USB-HID untuk Cashcow HC-P10 (USB-OTG Android / PC).
/// - Mengakumulasi karakter cepat dari scanner sampai `Enter` / `Tab`.
/// - Mengabaikan jeda ketik lambat agar tidak bentrok dengan pengetikan normal.
/// - Mencegah spam scan ganda dari fitur auto-sensing hands-free HC-P10.
class HardwareScannerBuffer {
  HardwareScannerBuffer({
    this.maxInterKeyGap = const Duration(milliseconds: 120),
    this.duplicateCooldown = const Duration(seconds: 3),
    this.minLength = 6,
  });

  final Duration maxInterKeyGap;
  final Duration duplicateCooldown;
  final int minLength;

  final StringBuffer _buffer = StringBuffer();
  DateTime? _lastCharAt;
  String? _lastEmittedPayload;
  DateTime? _lastEmittedAt;

  /// Memproses satu karakter / tombol dari [KeyEvent] atau pengujian unit.
  /// Mengembalikan payload bersih jika scan selesai (Enter/Tab), atau `null`.
  String? pushChar({
    String? character,
    bool isTerminator = false,
    DateTime? now,
  }) {
    final ts = now ?? DateTime.now();

    if (isTerminator) {
      final raw = _buffer.toString();
      _buffer.clear();
      _lastCharAt = null;
      return _finalize(raw, ts);
    }

    if (character == null || character.isEmpty) return null;

    if (character == '\n' || character == '\r' || character == '\t') {
      final raw = _buffer.toString();
      _buffer.clear();
      _lastCharAt = null;
      return _finalize(raw, ts);
    }

    // Jika jeda antar tombol terlalu lama, mulai buffer baru
    if (_lastCharAt != null && ts.difference(_lastCharAt!) > maxInterKeyGap) {
      _buffer.clear();
    }

    final codeUnit = character.codeUnitAt(0);
    if (codeUnit >= 32 && codeUnit != 127) {
      _buffer.write(character);
      _lastCharAt = ts;
    }
    return null;
  }

  /// Wrapper langsung untuk Flutter [KeyEvent] dari `HardwareKeyboard.instance`.
  String? handleKeyEvent(KeyEvent event, {DateTime? now}) {
    if (event is! KeyDownEvent) return null;
    final key = event.logicalKey;
    final isEnterOrTab = key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.tab;
    return pushChar(
      character: event.character,
      isTerminator: isEnterOrTab,
      now: now,
    );
  }

  /// Cek apakah payload sama baru saja dipindai dalam masa cooldown (3 detik).
  bool isDuplicateWithinCooldown(String rawPayload, {DateTime? now}) {
    final normalized = HardwareScannerHelper.normalizePayload(rawPayload);
    if (normalized.isEmpty) return true;
    final ts = now ?? DateTime.now();
    if (_lastEmittedPayload == normalized &&
        _lastEmittedAt != null &&
        ts.difference(_lastEmittedAt!) < duplicateCooldown) {
      return true;
    }
    return false;
  }

  void markConsumed(String rawPayload, {DateTime? now}) {
    final normalized = HardwareScannerHelper.normalizePayload(rawPayload);
    if (normalized.isEmpty) return;
    _lastEmittedPayload = normalized;
    _lastEmittedAt = now ?? DateTime.now();
  }

  void clear() {
    _buffer.clear();
    _lastCharAt = null;
  }

  String? _finalize(String raw, DateTime ts) {
    final normalized = HardwareScannerHelper.normalizePayload(raw);
    if (normalized.length < minLength) return null;
    if (isDuplicateWithinCooldown(normalized, now: ts)) {
      return null;
    }
    _lastEmittedPayload = normalized;
    _lastEmittedAt = ts;
    return normalized;
  }
}
