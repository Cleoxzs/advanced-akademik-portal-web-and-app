import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Mengatasi error `SocketException: No route to host` (errno 113) pada Android/Emulator
/// yang sering muncul ketika IPv6 SLAAC/RA lokal gagal routing, DNS router bermasalah,
/// atau soket keep-alive lama terputus setelah perpindahan Wi-Fi/seluler.
class ResilientHttpOverrides extends HttpOverrides {
  static const List<String> _supabaseFallbackIpv4 = [
    '104.18.38.10',
    '172.64.149.246',
  ];

  static final Map<String, ({List<InternetAddress> addresses, DateTime expiresAt})>
      _dnsCache = {};

  static void install() {
    if (kIsWeb) return;
    HttpOverrides.global = ResilientHttpOverrides();
  }

  /// Mengurutkan alamat IPv4 lebih dulu daripada IPv6 sambil menghapus duplikat.
  static List<InternetAddress> orderAddressesIpv4First(
    Iterable<InternetAddress> addresses,
  ) {
    final v4 = <InternetAddress>[];
    final v6 = <InternetAddress>[];
    final seen = <String>{};
    for (final addr in addresses) {
      if (!seen.add(addr.address)) continue;
      if (addr.type == InternetAddressType.IPv4) {
        v4.add(addr);
      } else {
        v6.add(addr);
      }
    }
    return [...v4, ...v6];
  }

  static bool isTransientNetworkError(Object error) {
    final msg = error.toString().toLowerCase();
    return error is SocketException ||
        error is TimeoutException ||
        error is HandshakeException ||
        msg.contains('no route to host') ||
        msg.contains('socketexception') ||
        msg.contains('clientexception') ||
        msg.contains('connection reset') ||
        msg.contains('connection closed') ||
        msg.contains('failed host lookup');
  }

  /// Menjalankan panggilan jaringan dengan 1-2x retry otomatis bila terjadi glitch soket/rute.
  static Future<T> runWithRetry<T>(
    Future<T> Function() action, {
    int maxAttempts = 3,
  }) async {
    Object? lastError;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        return await action();
      } catch (e) {
        lastError = e;
        if (!isTransientNetworkError(e) || attempt >= maxAttempts) rethrow;
        // Hapus cache DNS agar percobaan ulang bisa memakai jalur IP sehat berikutnya.
        _dnsCache.clear();
        await Future<void>.delayed(Duration(milliseconds: 250 * attempt));
      }
    }
    throw lastError!;
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.idleTimeout = const Duration(seconds: 10);
    client.connectionTimeout = const Duration(seconds: 8);
    client.connectionFactory = (Uri uri, String? proxyHost, int? proxyPort) async {
      if (proxyHost != null && proxyPort != null) {
        return Socket.startConnect(proxyHost, proxyPort);
      }

      var cancelled = false;
      Socket? activeSocket;
      final port = uri.hasPort
          ? uri.port
          : ((uri.scheme == 'https' || uri.scheme == 'wss') ? 443 : 80);
      final useTls = uri.scheme == 'https' || uri.scheme == 'wss';

      final socketFuture = () async {
        final candidates = await _resolveCandidates(uri.host);
        Object? lastErr;
        for (final addr in candidates) {
          if (cancelled) throw const SocketException('Connection cancelled');
          try {
            final raw = await Socket.connect(
              addr,
              port,
              timeout: const Duration(seconds: 4),
            );
            if (cancelled) {
              raw.destroy();
              throw const SocketException('Connection cancelled');
            }
            if (!useTls) {
              activeSocket = raw;
              return raw;
            }
            final secured = await SecureSocket.secure(
              raw,
              host: uri.host,
              context: context,
            );
            if (cancelled) {
              secured.destroy();
              throw const SocketException('Connection cancelled');
            }
            activeSocket = secured;
            return secured;
          } catch (e) {
            lastErr = e;
          }
        }
        throw lastErr ?? SocketException('No reachable host for ${uri.host}');
      }();

      return ConnectionTask.fromSocket(socketFuture, () {
        cancelled = true;
        activeSocket?.destroy();
      });
    };
    return client;
  }

  static Future<List<InternetAddress>> _resolveCandidates(String host) async {
    final literal = InternetAddress.tryParse(host);
    if (literal != null) return [literal];

    final now = DateTime.now();
    final cached = _dnsCache[host];
    if (cached != null && now.isBefore(cached.expiresAt)) {
      return cached.addresses;
    }

    final collected = <InternetAddress>[];
    try {
      final v4 = await InternetAddress.lookup(
        host,
        type: InternetAddressType.IPv4,
      ).timeout(const Duration(seconds: 2));
      collected.addAll(v4);
    } catch (_) {}

    if (collected.isEmpty) {
      try {
        final doh = await _lookupViaCloudflareDoh(host);
        collected.addAll(doh);
      } catch (_) {}
    }

    if (collected.isEmpty) {
      try {
        final any = await InternetAddress.lookup(
          host,
          type: InternetAddressType.any,
        ).timeout(const Duration(seconds: 2));
        collected.addAll(any);
      } catch (_) {}
    }

    if (host.endsWith('.supabase.co')) {
      for (final ip in _supabaseFallbackIpv4) {
        final parsed = InternetAddress.tryParse(ip);
        if (parsed != null) collected.add(parsed);
      }
    }

    final ordered = orderAddressesIpv4First(collected);
    if (ordered.isNotEmpty) {
      _dnsCache[host] = (
        addresses: ordered,
        expiresAt: now.add(const Duration(minutes: 2)),
      );
    }
    return ordered;
  }

  /// Fallback DNS-over-HTTPS langsung ke IPv4 1.1.1.1 apabila DNS router/emulator macet.
  static Future<List<InternetAddress>> _lookupViaCloudflareDoh(
    String host,
  ) async {
    Socket? raw;
    SecureSocket? tls;
    try {
      raw = await Socket.connect(
        InternetAddress('1.1.1.1'),
        443,
        timeout: const Duration(seconds: 2),
      );
      tls = await SecureSocket.secure(raw, host: 'cloudflare-dns.com');
      final encoded = Uri.encodeQueryComponent(host);
      tls.write(
        'GET /dns-query?name=$encoded&type=A HTTP/1.1\r\n'
        'Host: cloudflare-dns.com\r\n'
        'Accept: application/dns-json\r\n'
        'Connection: close\r\n\r\n',
      );
      await tls.flush();
      final responseText = await utf8.decoder
          .bind(tls)
          .join()
          .timeout(const Duration(seconds: 3));
      final sep = responseText.indexOf('\r\n\r\n');
      if (sep < 0) return const [];
      final decoded = jsonDecode(responseText.substring(sep + 4));
      if (decoded is! Map<String, dynamic>) return const [];
      final answers = decoded['Answer'];
      if (answers is! List) return const [];

      final out = <InternetAddress>[];
      for (final ans in answers) {
        if (ans is Map && ans['type'] == 1) {
          final ip = InternetAddress.tryParse(ans['data']?.toString() ?? '');
          if (ip != null) out.add(ip);
        }
      }
      return out;
    } catch (_) {
      return const [];
    } finally {
      tls?.destroy();
      raw?.destroy();
    }
  }
}
