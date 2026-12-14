(() => {
  const cfg = window.PORTAL_CONFIG || {};
  const sb = window.supabase
    ? window.supabase.createClient(cfg.SUPABASE_URL, cfg.SUPABASE_ANON_KEY)
    : null;

  const $ = (id) => document.getElementById(id);
  const esc = (val) =>
    String(val ?? '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');

  const queue = [];
  let processing = false;
  let successCount = 0;
  const recentScans = new Map();
  let html5Qr = null;
  let cameraActive = false;

  function beep(ok = true) {
    try {
      const ctx = new (window.AudioContext || window.webkitAudioContext)();
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.type = 'sine';
      osc.frequency.value = ok ? 920 : 320;
      gain.gain.value = 0.14;
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start();
      setTimeout(() => {
        osc.stop();
        ctx.close();
      }, ok ? 130 : 260);
    } catch (_) {}
  }

  function focusInput() {
    const input = $('scanInput');
    if (input && document.activeElement !== input) {
      input.focus({ preventScroll: true });
    }
  }

  function normalizePayload(raw) {
    let cleaned = String(raw ?? '')
      .replace(/[\x00-\x1F\x7F]/g, '')
      .replace(/¦/g, '|')
      .trim();
    if (!cleaned) return '';

    const embedded = cleaned.match(/((?:v1|t1|k1|student|teacher)[|\\].+)$/i);
    if (embedded) {
      cleaned = embedded[1];
    }

    const sep = cleaned.includes('|') ? '|' : (cleaned.includes('\\') ? '\\' : null);
    if (sep) {
      const parts = cleaned.split(sep);
      const prefix = (parts[0] || '').trim().toLowerCase();
      if (['v1', 't1', 'k1'].includes(prefix)) {
        return parts.map((p) => p.trim().toLowerCase()).join('|');
      }
      if (['student', 'teacher'].includes(prefix)) {
        return `${prefix}|${parts.slice(1).join('|').trim()}`;
      }
    }
    return cleaned;
  }

  function isCompleteDynamicQrPayload(raw) {
    const norm = normalizePayload(raw);
    return (
      /^(v1|t1)\|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\|[^|]+\|\d+\|[0-9a-f]{64}$/i.test(norm) ||
      /^k1\|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\|\d+\|[0-9a-f]{64}$/i.test(norm)
    );
  }

  function renderResult(ok, title, detail) {
    const box = $('scanResult');
    box.className = `kiosk-result ${ok ? 'is-ok' : 'is-err'}`;
    box.innerHTML = `
      <strong style="font-size:18px; color:${ok ? '#34D399' : '#F87171'};">${esc(title)}</strong>
      <span style="color:#E2E8F0; font-size:14px; margin-top:4px;">${esc(detail)}</span>
    `;
  }

  function prependHistory(ok, name, info) {
    const list = $('scanHistory');
    if (successCount === 0 && list.children.length === 1 && list.children[0].textContent.includes('Belum ada scan')) {
      list.innerHTML = '';
    }
    if (ok) {
      successCount += 1;
      $('scanCounter').textContent = `${successCount} Berhasil`;
    }
    const timeStr = new Intl.DateTimeFormat('id-ID', { hour: '2-digit', minute: '2-digit', second: '2-digit' }).format(new Date());
    const li = document.createElement('li');
    li.innerHTML = `
      <div>
        <strong style="color:${ok ? '#34D399' : '#F87171'};">${esc(name)}</strong>
        <div style="color:#94A3B8; font-size:12px;">${esc(info)}</div>
      </div>
      <span style="color:#CBD5E1; font-size:12px;">${esc(timeStr)}</span>
    `;
    list.prepend(li);
    while (list.children.length > 40) list.removeChild(list.lastChild);
  }

  function enqueueScan(raw) {
    const clean = normalizePayload(raw);
    if (!clean) return;
    const now = Date.now();
    if (recentScans.has(clean) && now - recentScans.get(clean) < 2500) return;
    recentScans.set(clean, now);
    queue.push(clean);
    processQueue();
  }

  async function processQueue() {
    if (processing || queue.length === 0) return;
    processing = true;
    while (queue.length > 0) {
      const payload = queue.shift();
      await runSingleScan(payload);
    }
    processing = false;
    focusInput();
  }

  async function runSingleScan(payload) {
    if (!sb) {
      beep(false);
      renderResult(false, 'Koneksi Tidak Tersedia', 'SDK Supabase belum termuat.');
      return;
    }
    try {
      const { data, error } = await sb.rpc('verify_scanner_attendance', {
        p_payload: payload,
        p_scanned_by_teacher_id: null,
        p_scanner_source: 'web_kiosk_standby',
      });
      if (error) throw error;

      const ok = Boolean(data?.ok);
      const name = data?.full_name || data?.student_name || data?.teacher_name || 'Pengguna';
      const detail = data?.message || (ok ? 'Absensi berhasil tercatat.' : 'Scan ditolak.');
      beep(ok);
      renderResult(ok, ok ? `Berhasil: ${name}` : 'Scan Ditolak', detail);
      prependHistory(ok, name, detail);
    } catch (err) {
      beep(false);
      const msg = err?.message || 'Gagal memverifikasi scan ke Supabase.';
      renderResult(false, 'Gagal Verifikasi', msg);
      prependHistory(false, 'Error Scan', msg);
    }
  }

  async function toggleCamera() {
    const btn = $('toggleCamBtn');
    const readerEl = $('cameraReader');
    if (!window.Html5Qrcode) {
      renderResult(false, 'Kamera Tidak Tersedia', 'Library kamera QR belum termuat.');
      return;
    }
    if (cameraActive && html5Qr) {
      await html5Qr.stop().catch(() => {});
      cameraActive = false;
      readerEl.classList.add('hidden');
      btn.textContent = 'Aktifkan Kamera QR';
      focusInput();
      return;
    }
    readerEl.classList.remove('hidden');
    html5Qr = new window.Html5Qrcode('cameraReader', {
      experimentalFeatures: { useBarCodeDetectorIfSupported: true },
    });
    try {
      await html5Qr.start(
        { facingMode: 'environment' },
        { fps: 15, qrbox: { width: 280, height: 280 }, disableFlip: false },
        (decodedText) => enqueueScan(decodedText),
        () => {}
      );
      cameraActive = true;
      btn.textContent = 'Matikan Kamera QR';
    } catch (err) {
      readerEl.classList.add('hidden');
      const isHttpRemote = location.protocol === 'http:' && location.hostname !== 'localhost' && location.hostname !== '127.0.0.1';
      renderResult(
        false,
        'Kamera Gagal Dibuka',
        isHttpRemote
          ? 'Browser memblokir akses kamera pada HTTP (non-HTTPS). Gunakan scanner USB-HID di halaman ini, atau buka /scanner.html melalui HTTPS (Vercel).'
          : (err?.message || 'Pastikan izin kamera diberikan.')
      );
    }
  }

  async function connectSerial() {
    if (!('serial' in navigator)) {
      renderResult(false, 'USB-COM Tidak Didukung', 'Gunakan Chrome/Edge terbaru atau mode USB-HID (langsung ketik).');
      return;
    }
    try {
      const port = await navigator.serial.requestPort();
      await port.open({ baudRate: 9600 });
      $('scannerStatusPill').textContent = 'USB-HID + USB-COM Terhubung';
      const decoder = new TextDecoderStream();
      port.readable.pipeTo(decoder.writable);
      const reader = decoder.readable.getReader();
      let buf = '';
      while (true) {
        const { value, done } = await reader.read();
        if (done) break;
        buf += value || '';
        const lines = buf.split(/[\r\n]+/);
        buf = lines.pop() || '';
        lines.forEach((line) => enqueueScan(line));
      }
    } catch (_) {}
  }

  document.addEventListener('DOMContentLoaded', () => {
    const input = $('scanInput');
    focusInput();

    // Auto-refocus agar alat scanner USB-HID selalu siap menerima scan berikutnya
    document.addEventListener('click', (e) => {
      if (e.target.tagName !== 'BUTTON' && e.target.tagName !== 'A') {
        focusInput();
      }
    });
    setInterval(focusInput, 1500);

    let inputDebounce = null;
    input.addEventListener('input', () => {
      clearTimeout(inputDebounce);
      const val = input.value;
      const norm = normalizePayload(val);
      if (!norm) return;

      if (isCompleteDynamicQrPayload(val)) {
        input.value = '';
        enqueueScan(val);
        focusInput();
        return;
      }

      // Jangan potong QR v1|/t1| yang masih setengah diketik alat scanner USB
      const looksLikePartialQr = /^(v1|t1|k1)[|\\]/i.test(norm);
      if (looksLikePartialQr) {
        inputDebounce = setTimeout(() => {
          const latest = input.value;
          if (isCompleteDynamicQrPayload(latest)) {
            input.value = '';
            enqueueScan(latest);
            focusInput();
          }
        }, 700);
        return;
      }

      // Barcode 1D kartu fisik (NISN/NIP) tanpa Enter
      if (norm.length >= 3) {
        inputDebounce = setTimeout(() => {
          const v = input.value;
          if (normalizePayload(v).length >= 3) {
            input.value = '';
            enqueueScan(v);
            focusInput();
          }
        }, 450);
      }
    });

    $('scanForm').addEventListener('submit', (e) => {
      e.preventDefault();
      clearTimeout(inputDebounce);
      const val = input.value;
      input.value = '';
      enqueueScan(val);
      focusInput();
    });

    $('toggleCamBtn').addEventListener('click', toggleCamera);
    $('serialBtn').addEventListener('click', connectSerial);
  });
})();
