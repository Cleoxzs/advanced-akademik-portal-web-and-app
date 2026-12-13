import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';

/// Kalibrasi selisih jam perangkat lokal terhadap jam server Supabase UTC
/// menggunakan HTTP `Date` header agar token QR 3 detik tetap tepat waktu
/// meskipun jam HP/emulator/PC meleset beberapa detik atau menit.
class ServerClockSync {
  ServerClockSync._();

  static String _baseUrl = 'https://rmdgqiyysumitteomhye.supabase.co';
  static String _anonKey = 'sb_publishable_w-sAMjuvE5-LjqsPTQ8bZw_PhBbLLux';
  static Duration _offset = Duration.zero;
  static DateTime? _lastSyncedAtUtc;
  static Future<void>? _inFlight;

  static Duration get currentOffset => _offset;
  static bool get isCalibrated => _lastSyncedAtUtc != null;

  static void configure({required String url, required String anonKey}) {
    if (url.trim().isNotEmpty) _baseUrl = url.trim();
    if (anonKey.trim().isNotEmpty) _anonKey = anonKey.trim();
  }

  /// Mengembalikan waktu UTC yang sudah disinkronkan dengan server Supabase.
  /// Jika [overrideNow] diisi (pengujian unit), waktu tersebut dipakai langsung.
  static DateTime nowUtc([DateTime? overrideNow]) {
    if (overrideNow != null) return overrideNow.toUtc();
    return DateTime.now().toUtc().add(_offset);
  }

  /// Menyelaraskan offset jam dari header `Date` server Supabase.
  static Future<void> ensureSynced({bool force = false}) {
    if (kIsWeb) return Future<void>.value();
    final last = _lastSyncedAtUtc;
    if (!force &&
        last != null &&
        DateTime.now().toUtc().difference(last) < const Duration(seconds: 45)) {
      return Future<void>.value();
    }
    return _inFlight ??= _runCalibration().whenComplete(() {
      _inFlight = null;
    });
  }

  static Future<void> _runCalibration() async {
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
      final uri = Uri.parse('$_baseUrl/rest/v1/school_settings?select=id');
      final t0 = DateTime.now().toUtc();
      final req = await client.headUrl(uri);
      req.headers.set('apikey', _anonKey);
      req.headers.set('Authorization', 'Bearer $_anonKey');
      final resp = await req.close().timeout(const Duration(seconds: 3));
      final t1 = DateTime.now().toUtc();
      await resp.drain<void>();

      final dateHeader = resp.headers.value(HttpHeaders.dateHeader);
      if (dateHeader != null && dateHeader.isNotEmpty) {
        // HTTP Date berpresisi 1 detik penuh; +500ms menengahkan kuantisasi detik
        final parsedSecond = HttpDate.parse(dateHeader).toUtc();
        final halfRtt = (t1.difference(t0)) ~/ 2;
        final estimatedServerNow = parsedSecond
            .add(const Duration(milliseconds: 500))
            .add(halfRtt);
        _offset = estimatedServerNow.difference(t1);
        _lastSyncedAtUtc = t1;
      }
    } catch (_) {
      // Abaikan jika offline sementara; pertahankan offset terakhir
    } finally {
      client?.close(force: true);
    }
  }

  @visibleForTesting
  static void setOffsetForTest(Duration offset) {
    _offset = offset;
    _lastSyncedAtUtc = offset == Duration.zero ? null : DateTime.now().toUtc();
  }
}
