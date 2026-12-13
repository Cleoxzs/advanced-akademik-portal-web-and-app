import 'package:flutter/services.dart';

/// Bridge ke fitur native perangkat untuk mencegah screenshot (`FLAG_SECURE`)
/// serta membunyikan pengumuman suara absensi minimal pada 50% volume media.
class DeviceAttendanceBridge {
  DeviceAttendanceBridge._();

  static const MethodChannel _channel = MethodChannel(
    'portal_siswa/device_features',
  );

  static String buildAnnouncementText(String fullName) =>
      '${fullName.trim()} telah terabsensi';

  static String buildLockedStatusText(String fullName) =>
      '${fullName.trim()} telah terabsensi hari ini';

  /// Memastikan FLAG_SECURE dimatikan sementara agar screen recording tetap bisa berjalan.
  static Future<void> enableAntiScreenshot() async {
    try {
      await _channel.invokeMethod<void>('setSecureScreen', {'enabled': false});
    } on MissingPluginException {
      // Aman diabaikan pada unit test / platform tanpa implementasi plugin.
    } on PlatformException {
      // Aman diabaikan jika OS tidak mendukung flag secure.
    }
  }

  /// Memaksimalkan brightness jendela saat QR tampil, dan mengembalikannya saat keluar/selesai.
  static Future<void> setMaxBrightness(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setMaxBrightness', {
        'enabled': enabled,
      });
    } on MissingPluginException {
      // Aman diabaikan pada unit test / platform tanpa implementasi plugin.
    } on PlatformException {
      // Aman diabaikan jika OS tidak mendukung pengaturan brightness jendela.
    }
  }

  /// Mengumumkan suara ``"<nama> telah terabsensi"`` sambil memastikan volume media
  /// minimal berada di 50% (`minVolumeFraction = 0.5`) meski sebelumnya kecil.
  static Future<void> announceAttendance(
    String fullName, {
    double minVolumeFraction = 0.5,
  }) async {
    final cleanName = fullName.trim();
    if (cleanName.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('speakAttendance', {
        'text': buildAnnouncementText(cleanName),
        'minVolumeFraction': minVolumeFraction,
      });
    } on MissingPluginException {
      // Aman diabaikan pada unit test / platform web.
    } on PlatformException {
      // Aman diabaikan jika TTS belum tersedia.
    }
  }
}
