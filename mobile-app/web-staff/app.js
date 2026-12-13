const SUPABASE_URL = 'https://rmdgqiyysumitteomhye.supabase.co';
const SUPABASE_KEY = 'sb_publishable_w-sAMjuvE5-LjqsPTQ8bZw_PhBbLLux';
const sb = window.supabase.createClient(SUPABASE_URL, SUPABASE_KEY);

let state = {
  role: null, // 'admin' | 'kiosk'
  user: null,
  needsFirstAdmin: false,
  classes: [],
  subjects: [],
  students: [],
  teachers: [],
  holidays: [],
  kiosks: [],
  announcements: [],
  parsedRows: [],
  todayAttendanceMap: new Map(),
  attStatusFilter: 'all', // 'all' | 'present' | 'absent'
  realtimeChannel: null,
  realtimeRefreshTimer: null,
};

let kioskTimer = null;
let lastKioskBucket = 0;
let kioskServerOffsetMs = 0;

async function syncKioskServerOffset() {
  try {
    const t0 = Date.now();
    const res = await fetch('/api/server-time');
    const t1 = Date.now();
    if (res.ok) {
      const json = await res.json();
      if (json && typeof json.serverUtcMs === 'number') {
        kioskServerOffsetMs = json.serverUtcMs + ((t1 - t0) / 2) - t1;
      }
    }
  } catch (_) {}
}

// =========================================================================
// CASHCOW HC-P10 SCANNER ENGINE (USB-HID KEYBOARD WEDGE + USB-COM SERIAL)
// =========================================================================
const scannerState = {
  muted: false,
  inFlightCount: 0,
  maxConcurrent: 32,
  pendingQueue: [],
  inFlightActors: new Set(),
  recentSuccessActors: new Map(),
  recentPayloads: new Map(),
  lastScanAt: 0,
  hidBuffer: '',
  hidLastKeyAt: 0,
  serialConnections: [],
  kioskMode: 'both',
  kioskHistory: [],
  adminHistory: [],
  sessionSuccessCount: 0,
};

function normalizeScannerPayload(raw) {
  let cleaned = String(raw ?? '')
    .replace(/[\x00-\x1F\x7F]/g, '')
    .replace(/¦/g, '|')
    .trim();
  if (!cleaned) return '';

  // Ekstrak payload QR jika ada awalan karakter sisa / prefix scanner sebelum v1|, t1|, atau k1|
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
  const norm = normalizeScannerPayload(raw);
  return (
    /^(v1|t1)\|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\|[^|]+\|\d+\|[0-9a-f]{64}$/i.test(norm) ||
    /^k1\|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\|\d+\|[0-9a-f]{64}$/i.test(norm)
  );
}

function playScannerTone(type) {
  if (scannerState.muted) return;
  try {
    const AudioCtx = window.AudioContext || window.webkitAudioContext;
    if (!AudioCtx) return;
    if (!scannerState.audioCtx) scannerState.audioCtx = new AudioCtx();
    const ctx = scannerState.audioCtx;
    if (ctx.state === 'suspended') ctx.resume();

    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.connect(gain);
    gain.connect(ctx.destination);

    const now = ctx.currentTime;
    if (type === 'ok') {
      osc.type = 'sine';
      osc.frequency.setValueAtTime(880, now);
      osc.frequency.setValueAtTime(1175, now + 0.08);
      gain.gain.setValueAtTime(0.16, now);
      gain.gain.exponentialRampToValueAtTime(0.001, now + 0.22);
      osc.start(now);
      osc.stop(now + 0.22);
    } else if (type === 'warn') {
      osc.type = 'triangle';
      osc.frequency.setValueAtTime(520, now);
      gain.gain.setValueAtTime(0.14, now);
      gain.gain.exponentialRampToValueAtTime(0.001, now + 0.25);
      osc.start(now);
      osc.stop(now + 0.25);
    } else {
      osc.type = 'sawtooth';
      osc.frequency.setValueAtTime(240, now);
      gain.gain.setValueAtTime(0.12, now);
      gain.gain.exponentialRampToValueAtTime(0.001, now + 0.3);
      osc.start(now);
      osc.stop(now + 0.3);
    }
  } catch (_) {}
}

function activeScannerStation() {
  const kioskVisible = !document.getElementById('kioskView').classList.contains('hidden');
  if (kioskVisible && scannerState.kioskMode !== 'qr') return 'kiosk';
  const adminVisible = !document.getElementById('adminView').classList.contains('hidden');
  const scannerTabActive = document.getElementById('tab-scanner')?.classList.contains('active');
  if (adminVisible && scannerTabActive) return 'admin';
  return null;
}

function postScanLog(event, detail = '') {
  try {
    const payload = JSON.stringify({ event, detail: String(detail).slice(0, 140) });
    if (navigator.sendBeacon) {
      navigator.sendBeacon('/api/scan-log', payload);
    } else {
      fetch('/api/scan-log', { method: 'POST', body: payload, keepalive: true }).catch(() => {});
    }
  } catch (_) {}
}

window.addEventListener('error', (e) => {
  postScanLog('js_error', e?.message || 'unknown');
});

function updateHidFocusBadges() {
  if (scannerState.serialConnections.length > 0) return;
  const hasFocus = document.hasFocus();
  ['kioskHidBadge', 'adminHidBadge'].forEach((id) => {
    const el = document.getElementById(id);
    if (!el) return;
    el.className = hasFocus ? 'scanner-pill pill-ready' : 'scanner-pill pill-warn';
    el.innerHTML = hasFocus
      ? '<span class="status-dot"></span> USB-HID Siap'
      : '<span class="status-dot"></span> Klik Browser Ini untuk Scan';
  });
}

let scannerWakeLock = null;

async function ensureScannerWakeLock() {
  if (!('wakeLock' in navigator) || document.visibilityState !== 'visible') return;
  if (scannerWakeLock && !scannerWakeLock.released) return;
  try {
    scannerWakeLock = await navigator.wakeLock.request('screen');
  } catch (_) {}
}

function focusActiveScannerInput() {
  updateHidFocusBadges();
  const station = activeScannerStation();
  if (station === 'kiosk') {
    document.getElementById('kioskScanInput')?.focus();
    ensureScannerWakeLock();
  } else if (station === 'admin') {
    document.getElementById('adminScanInput')?.focus();
    ensureScannerWakeLock();
  }
}

function withRpcTimeout(promise, ms = 8000) {
  let timerId = null;
  const timeoutPromise = new Promise((_, reject) => {
    timerId = setTimeout(() => {
      reject(new Error('Koneksi ke server lambat (>8 detik). Scanner siap, silakan tempelkan QR lagi.'));
    }, ms);
  });
  return Promise.race([promise, timeoutPromise]).finally(() => {
    if (timerId) clearTimeout(timerId);
  });
}

function formatNowTime() {
  return new Date().toLocaleTimeString('id-ID', { hour12: false });
}

function extractActorFromScan(res, fallbackCode) {
  const actorType = res.actor_type || (res.teacher_name ? 'teacher' : (res.student_name ? 'student' : ''));
  const roleLabel = actorType === 'teacher' ? 'Guru' : (actorType === 'student' ? 'Murid' : '-');
  const name = res.student_name || res.teacher_name || fallbackCode || '-';
  const identity = res.nisn
    ? `NISN ${res.nisn}${res.class_name ? ` • ${res.class_name}` : ''}`
    : (res.nip ? `NIP ${res.nip}${res.subject ? ` • ${res.subject}` : ''}` : fallbackCode);
  return { roleLabel, name, identity };
}

function renderScannerFeedback(station, rawCode, res, sourceLabel) {
  const boxId = station === 'kiosk' ? 'kioskScanResult' : 'adminScanResult';
  const box = document.getElementById(boxId);
  if (!box) return;

  const isOk = res?.ok === true;
  const isDup = res?.reason === 'ALREADY_ATTENDED';
  const cssClass = isOk ? 'is-ok' : (isDup ? 'is-warn' : 'is-err');
  const { roleLabel, name, identity } = extractActorFromScan(res || {}, rawCode);
  const title = isOk
    ? `Berhasil • ${name}`
    : (isDup ? `Sudah Tercatat • ${name}` : 'Scan Ditolak');
  const statusText = res?.status || (isDup ? 'Sudah Absen' : 'Gagal');
  const displayMsg = String(rawCode || '').trim().toUpperCase() === 'HC-P10'
    ? 'Scanner mengirim teks literal "HC-P10" (bukan isi QR siswa/guru). Jangan scan label "HC-P10" atau mengetiknya — arahkan sinar scanner langsung ke kotak QR di layar HP/Emulator (isi diawali v1|... atau t1|...).'
    : (res?.message || 'Terjadi kesalahan verifikasi.');

  box.className = `scan-result-box ${cssClass}`;
  box.innerHTML = `
    <strong>${esc(title)}</strong>
    <p>${esc(displayMsg)}</p>
    <div class="scan-meta-row">
      <span class="scan-tag">Peran: ${esc(roleLabel)}</span>
      <span class="scan-tag">${esc(identity)}</span>
      <span class="scan-tag">Status: ${esc(statusText)}</span>
      <span class="scan-tag">${esc(sourceLabel)} • ${esc(formatNowTime())}</span>
    </div>
  `;

  const entry = {
    time: formatNowTime(),
    roleLabel,
    name,
    identity,
    statusText,
    sourceLabel,
    ok: isOk,
    isDup,
  };

  if (station === 'kiosk') {
    scannerState.kioskHistory = [entry, ...scannerState.kioskHistory].slice(0, 12);
    const list = document.getElementById('kioskScanHistory');
    if (list) {
      list.innerHTML = scannerState.kioskHistory.map((h) => `
        <li class="scan-history-item">
          <div>
            <strong>${esc(h.name)}</strong> <span class="subtitle">(${esc(h.roleLabel)} • ${esc(h.identity)})</span>
          </div>
          <span class="badge">${esc(h.statusText)} • ${esc(h.time)}</span>
        </li>
      `).join('');
    }
  } else {
    scannerState.adminHistory = [entry, ...scannerState.adminHistory].slice(0, 12);
    const tbody = document.getElementById('adminScanHistory');
    if (tbody) {
      tbody.innerHTML = scannerState.adminHistory.map((h) => `
        <tr>
          <td><code>${esc(h.time)}</code></td>
          <td>${esc(h.roleLabel)}</td>
          <td><strong>${esc(h.name)}</strong></td>
          <td>${esc(h.identity)}</td>
          <td><span class="badge">${esc(h.statusText)}</span></td>
          <td>${esc(h.sourceLabel)}</td>
        </tr>
      `).join('');
    }
  }
}

function extractActorKeyFromPayload(clean) {
  const parts = String(clean || '').split('|');
  if (parts.length >= 3 && ['v1', 't1'].includes(parts[0])) {
    return `${parts[0]}:${parts[1]}`;
  }
  if (parts.length >= 2 && ['student', 'teacher'].includes(parts[0])) {
    return `${parts[0]}:${parts[1].toLowerCase()}`;
  }
  return clean.toLowerCase();
}

function isTruncatedQrFragment(clean) {
  return (
    !/^(v1|t1|k1)\|/.test(clean) &&
    /^[0-9a-f-]{2,36}\|[^|]*\|\d+\|[0-9a-f]{40,64}$/i.test(clean)
  );
}

function clearScannerInputIfUnchanged(station, expectedRaw) {
  const input = document.getElementById(station === 'kiosk' ? 'kioskScanInput' : 'adminScanInput');
  if (!input) return;
  if (expectedRaw == null || normalizeScannerPayload(input.value) === normalizeScannerPayload(expectedRaw)) {
    input.value = '';
  }
  input.focus();
}

function pruneRecentMaps(nowMs) {
  if (scannerState.recentSuccessActors.size > 250) {
    for (const [k, ts] of scannerState.recentSuccessActors) {
      if (nowMs - ts >= 6000) scannerState.recentSuccessActors.delete(k);
    }
  }
  if (scannerState.recentPayloads.size > 250) {
    for (const [k, ts] of scannerState.recentPayloads) {
      if (nowMs - ts >= 3000) scannerState.recentPayloads.delete(k);
    }
  }
}

function splitScanBurst(raw) {
  const txt = String(raw ?? '').trim();
  if (!txt) return [];
  const lineParts = txt.split(/[\r\n]+/).map((s) => s.trim()).filter(Boolean);
  const out = [];
  for (const part of lineParts) {
    // Jika beberapa QR dinamis masuk berurutan tanpa jeda baris, pecah per prefix v1| / t1| / k1|
    const matches = part.match(/(?:v1|t1|k1|student|teacher)[|\\][^\s]+?(?=(?:v1|t1|k1|student|teacher)[|\\]|$)/gi);
    if (matches && matches.length > 1) {
      out.push(...matches);
    } else {
      out.push(part);
    }
  }
  return out;
}

async function submitHardwareScan(rawPayload, station, sourceLabel = 'HC-P10 USB-HID') {
  const parts = splitScanBurst(rawPayload);
  if (parts.length > 1) {
    clearScannerInputIfUnchanged(station, rawPayload);
    return Promise.all(parts.map((p) => dispatchSingleScan(p, station, sourceLabel)));
  }
  return dispatchSingleScan(rawPayload, station, sourceLabel);
}

async function dispatchSingleScan(rawPayload, station, sourceLabel = 'HC-P10 USB-HID') {
  const clean = normalizeScannerPayload(rawPayload);
  if (!clean) return;

  const nowMs = Date.now();
  pruneRecentMaps(nowMs);
  const actorKey = extractActorKeyFromPayload(clean);

  // Abaikan sisa potongan fragmen tepat setelah scan sukses / duplikat auto-sensing dalam 6 detik
  if (isTruncatedQrFragment(clean) && (nowMs - scannerState.lastScanAt) < 6000) {
    clearScannerInputIfUnchanged(station, rawPayload);
    return;
  }
  const prevPayloadAt = scannerState.recentPayloads.get(clean) || 0;
  if (nowMs - prevPayloadAt < 1200) {
    clearScannerInputIfUnchanged(station, rawPayload);
    return;
  }
  const prevSuccessAt = actorKey ? (scannerState.recentSuccessActors.get(actorKey) || 0) : 0;
  if (actorKey && (nowMs - prevSuccessAt) < 6000) {
    clearScannerInputIfUnchanged(station, rawPayload);
    return;
  }
  if (actorKey && scannerState.inFlightActors.has(actorKey)) {
    clearScannerInputIfUnchanged(station, rawPayload);
    return;
  }

  // Bersihkan kotak input SEBELUM await agar tidak memotong ketikan murid berikutnya
  clearScannerInputIfUnchanged(station, rawPayload);
  scannerState.recentPayloads.set(clean, nowMs);
  scannerState.lastScanAt = nowMs;

  if (scannerState.inFlightCount >= scannerState.maxConcurrent) {
    return new Promise((resolve) => {
      scannerState.pendingQueue.push({ clean, actorKey, station, sourceLabel, resolve });
    });
  }

  await runSingleScanRpc({ clean, actorKey, station, sourceLabel });
}

async function runSingleScanRpc({ clean, actorKey, station, sourceLabel }) {
  scannerState.inFlightCount++;
  if (actorKey) scannerState.inFlightActors.add(actorKey);
  postScanLog('scan_start', `${station}:${sourceLabel}:inFlight=${scannerState.inFlightCount}:${clean.slice(0, 24)}`);

  try {
    let data = null;
    let rpcErr = null;

    const unified = await withRpcTimeout(
      sb.rpc('verify_scanner_attendance', {
        p_payload: clean,
        p_scanned_by_teacher_id: null,
        p_scanner_source: sourceLabel.toLowerCase().includes('serial') ? 'hc_p10_serial' : 'hc_p10_hid',
      })
    );

    if (!unified.error) {
      data = unified.data;
    } else if (/404|PGRST202|could not find the function|does not exist/i.test(`${unified.error.code || ''} ${unified.error.message || ''}`)) {
      // Fallback jika schema SQL terbaru belum dijalankan di Supabase
      if (clean.startsWith('v1|')) {
        const res = await withRpcTimeout(sb.rpc('verify_qr_attendance', { p_payload: clean, p_teacher_id: null, p_status: 'hadir' }));
        data = res.data;
        rpcErr = res.error;
        if (data && data.ok === false && String(data.message || '').includes('5 detik')) {
          data.message = 'Server Supabase masih memakai fungsi 5 detik lama (aplikasi sudah 3 detik). Jalankan supabase/schema.sql di Supabase Dashboard → SQL Editor.';
        }
      } else if (clean.startsWith('t1|')) {
        const res = await withRpcTimeout(sb.rpc('verify_teacher_qr_attendance', { p_payload: clean }));
        data = res.data;
        rpcErr = res.error;
      } else {
        rpcErr = new Error('RPC verify_scanner_attendance belum aktif di Supabase. Jalankan supabase/schema.sql di SQL Editor.');
      }
    } else {
      rpcErr = unified.error;
    }

    if (rpcErr) throw rpcErr;

    const ok = data?.ok === true;
    const isDup = data?.reason === 'ALREADY_ATTENDED';
    postScanLog('scan_done', `ok=${ok} reason=${data?.reason || ''} msg=${data?.message || ''}`);
    // PC hanya membunyikan nada beep scanner; ucapan suara hanya dari perangkat HP/emulator murid & guru
    playScannerTone(ok ? 'ok' : (isDup ? 'warn' : 'err'));
    if (ok) {
      scannerState.sessionSuccessCount++;
      if (actorKey) scannerState.recentSuccessActors.set(actorKey, Date.now());
      applyAttendanceSuccessToUi(data);
    } else {
      if (isDup) applyAttendanceSuccessToUi(data);
      scannerState.recentPayloads.delete(clean);
    }
    renderScannerFeedback(station, clean, data, sourceLabel);
  } catch (err) {
    scannerState.recentPayloads.delete(clean);
    postScanLog('scan_error', err?.message || 'error');
    playScannerTone('err');
    renderScannerFeedback(station, clean, { ok: false, message: err.message }, sourceLabel);
  } finally {
    if (actorKey) scannerState.inFlightActors.delete(actorKey);
    scannerState.inFlightCount = Math.max(0, scannerState.inFlightCount - 1);
    document.getElementById(station === 'kiosk' ? 'kioskScanInput' : 'adminScanInput')?.focus();
    const nextJob = scannerState.pendingQueue.shift();
    if (nextJob) {
      runSingleScanRpc(nextJob).finally(nextJob.resolve);
    }
  }
}

async function toggleSerialScanner(station) {
  if (!('serial' in navigator)) {
    showToast('Browser ini belum mendukung Web Serial USB-COM. Gunakan Chrome/Edge atau mode USB-HID (langsung scan tanpa tombol ini).', true);
    return;
  }

  if (scannerState.serialConnections.length > 0 && !confirmSerialAdd()) {
    await disconnectAllSerialScanners();
    return;
  }

  try {
    const baudEl = document.getElementById(station === 'kiosk' ? 'kioskBaud' : 'adminBaud');
    const baudRate = Number(baudEl?.value || 9600);
    const port = await navigator.serial.requestPort();
    await port.open({ baudRate });

    const conn = { port, reader: null, keepReading: true, baudRate };
    scannerState.serialConnections.push(conn);
    updateSerialButtons();
    showToast(`Scanner USB-COM #${scannerState.serialConnections.length} terhubung (${baudRate} bps).`);

    const decoder = new TextDecoderStream();
    const pipeClosed = port.readable.pipeTo(decoder.writable).catch(() => {});
    const reader = decoder.readable.getReader();
    conn.reader = reader;

    let partial = '';
    while (conn.keepReading) {
      const { value, done } = await reader.read();
      if (done) break;
      if (value) {
        partial += value;
        const lines = partial.split(/[\r\n]+/);
        partial = lines.pop() || '';
        for (const line of lines) {
          const target = activeScannerStation() || station;
          if (line.trim()) {
            submitHardwareScan(line, target, `HC-P10 USB-COM #${scannerState.serialConnections.indexOf(conn) + 1}`);
          }
        }
      }
    }
    reader.releaseLock();
    await pipeClosed;
  } catch (err) {
    if (err.name === 'NotFoundError') {
      showToast('Scanner USB-HID terbaca sebagai HID Keyboard Device dan langsung aktif tanpa pilih port COM.');
    } else {
      showToast(`Gagal koneksi USB-COM: ${err.message}`, true);
    }
    updateSerialButtons();
  }
}

function confirmSerialAdd() {
  // Jika sudah ada koneksi USB-COM aktif, klik tombol memutuskan semua; user bisa tambah port lewat prompt
  return false;
}

async function disconnectAllSerialScanners() {
  for (const conn of scannerState.serialConnections) {
    conn.keepReading = false;
    try { await conn.reader?.cancel(); } catch (_) {}
    try { await conn.port?.close(); } catch (_) {}
  }
  scannerState.serialConnections = [];
  updateSerialButtons();
  showToast('Koneksi USB-COM HC-P10 diputuskan.');
}

function updateSerialButtons() {
  const count = scannerState.serialConnections.length;
  const connected = count > 0;
  ['kioskSerialBtn', 'adminSerialBtn'].forEach((id) => {
    const btn = document.getElementById(id);
    if (btn) btn.textContent = connected ? `Putuskan USB-COM (${count})` : 'Hubungkan USB-COM';
  });
  ['kioskHidBadge', 'adminHidBadge'].forEach((id) => {
    const el = document.getElementById(id);
    if (!el) return;
    if (connected) {
      el.className = 'scanner-pill pill-serial';
      el.innerHTML = `<span class="status-dot"></span> ${count} USB-COM + HID Aktif`;
    } else {
      updateHidFocusBadges();
    }
  });
}

function toggleScannerMute() {
  scannerState.muted = !scannerState.muted;
  const label = scannerState.muted ? 'Suara: Bisu' : 'Suara: Aktif';
  ['kioskMuteBtn', 'adminMuteBtn'].forEach((id) => {
    const btn = document.getElementById(id);
    if (btn) btn.textContent = label;
  });
}

function setKioskMode(mode) {
  scannerState.kioskMode = mode;
  document.querySelectorAll('[data-kiosk-mode]').forEach((b) => {
    b.classList.toggle('active', b.dataset.kioskMode === mode);
  });
  const grid = document.getElementById('kioskGrid');
  const scannerCard = document.getElementById('kioskScannerCard');
  const qrCard = document.getElementById('kioskQrCard');
  if (!grid || !scannerCard || !qrCard) return;

  scannerCard.classList.toggle('hidden', mode === 'qr');
  qrCard.classList.toggle('hidden', mode === 'scanner');
  grid.classList.toggle('single-col', mode !== 'both');
  if (mode !== 'qr') {
    setTimeout(() => document.getElementById('kioskScanInput')?.focus(), 50);
  }
}

function showToast(msg, isError = false) {
  const el = document.getElementById('toast');
  if (!el) return;
  el.textContent = msg;
  el.className = isError ? 'toast error' : 'toast';
  setTimeout(() => el.classList.add('hidden'), 4500);
}

function validateAndLockForm(form) {
  const requiredFields = form.querySelectorAll('[required]');
  let valid = true;
  requiredFields.forEach((f) => {
    f.classList.remove('invalid');
    if (!String(f.value || '').trim()) {
      f.classList.add('invalid');
      valid = false;
    }
  });
  if (!valid) {
    form.classList.remove('shake');
    void form.offsetWidth;
    form.classList.add('shake');
    showToast('Mohon lengkapi semua field yang wajib diisi.', true);
    return null;
  }
  const btn = form.querySelector('button[type="submit"]');
  if (btn) {
    if (btn.disabled) return null;
    btn.disabled = true;
  }
  return () => {
    if (btn) btn.disabled = false;
  };
}

// =========================================================================
// AUTH & KIOSK QR
// =========================================================================
async function initAuth() {
  const saved = localStorage.getItem('portal_web_session');
  if (saved) {
    try {
      const parsed = JSON.parse(saved);
      state.role = parsed.role;
      state.user = parsed.user;
      return enterRoleView();
    } catch (_) {}
  }

  try {
    const { data } = await sb.rpc('needs_first_admin');
    state.needsFirstAdmin = Boolean(data);
    if (state.needsFirstAdmin) {
      document.getElementById('authSubtitle').textContent = 'Buat akun Admin pertama';
      document.getElementById('firstAdminNameWrap').classList.remove('hidden');
      document.getElementById('authFullName').required = true;
      document.getElementById('authSubmitBtn').textContent = 'Buat Admin Pertama';
    }
  } catch (_) {}
}

document.getElementById('authForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;

  const alertBox = document.getElementById('authAlert');
  alertBox.classList.add('hidden');

  try {
    const username = document.getElementById('authUsername').value.trim();
    const pin = document.getElementById('authPin').value.trim();

    if (state.needsFirstAdmin) {
      const fullName = document.getElementById('authFullName').value.trim();
      const { data, error } = await sb.rpc('create_first_admin', {
        p_username: username,
        p_full_name: fullName,
        p_pin: pin,
      });
      if (error) throw error;
      if (!data.ok) throw new Error(data.message);
      state.role = 'admin';
      state.user = data.admin;
    } else {
      const { data, error } = await sb.rpc('verify_admin_or_kiosk_login', {
        p_username: username,
        p_pin: pin,
      });
      if (error) throw error;
      if (!data.ok) throw new Error(data.message);
      state.role = data.role;
      state.user = data.user;
    }

    localStorage.setItem('portal_web_session', JSON.stringify({
      role: state.role,
      user: state.user,
    }));
    await enterRoleView();
  } catch (err) {
    alertBox.textContent = err.message;
    alertBox.classList.remove('hidden');
  } finally {
    unlock();
  }
});

async function enterRoleView() {
  document.getElementById('authView').classList.add('hidden');
  if (state.role === 'kiosk') {
    document.getElementById('adminView').classList.add('hidden');
    document.getElementById('kioskView').classList.remove('hidden');
    document.getElementById('kioskLabel').textContent = state.user.label || 'Layar QR & Scanner HC-P10';
    startKioskQrLoop();
    setKioskMode(scannerState.kioskMode);
  } else {
    document.getElementById('kioskView').classList.add('hidden');
    document.getElementById('adminView').classList.remove('hidden');
    document.getElementById('adminNameDisplay').textContent = state.user.full_name || state.user.username;
    document.querySelector('.nav-btn[data-tab="scanner"]')?.click();
    await loadAllData();
    startAdminAttendanceRealtime();
    focusActiveScannerInput();
  }
  postScanLog('auth_ready', `${state.role}:${state.user?.username || ''}`);
}

function logoutWeb() {
  if (kioskTimer) clearInterval(kioskTimer);
  if (state.realtimeRefreshTimer) clearTimeout(state.realtimeRefreshTimer);
  if (state.realtimeChannel) {
    try { sb.removeChannel(state.realtimeChannel); } catch (_) {}
    state.realtimeChannel = null;
  }
  localStorage.removeItem('portal_web_session');
  location.reload();
}

document.getElementById('adminLogoutBtn').addEventListener('click', logoutWeb);
document.getElementById('kioskLogoutBtn').addEventListener('click', logoutWeb);

async function hmacSha256Hex(secret, message) {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey(
    'raw',
    enc.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign']
  );
  const sig = await crypto.subtle.sign('HMAC', key, enc.encode(message));
  return Array.from(new Uint8Array(sig))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

async function renderKioskQr(bucket) {
  const kioskId = state.user.id;
  const secret = state.user.qr_secret;
  const sig = await hmacSha256Hex(secret, `${kioskId}|${bucket}`);
  const payload = `k1|${kioskId}|${bucket}|${sig}`;

  const box = document.getElementById('kioskQrBox');
  box.innerHTML = '';
  new QRCode(box, {
    text: payload,
    width: 280,
    height: 280,
    colorDark: '#111827',
    colorLight: '#ffffff',
  });
}

function startKioskQrLoop() {
  if (kioskTimer) clearInterval(kioskTimer);
  syncKioskServerOffset().then(() => {
    const syncedBucket = Math.floor((Date.now() + kioskServerOffsetMs) / 3000);
    if (syncedBucket !== lastKioskBucket) {
      lastKioskBucket = syncedBucket;
      renderKioskQr(syncedBucket);
    }
  });
  const tick = () => {
    const b = Math.floor((Date.now() + kioskServerOffsetMs) / 3000);
    if (b !== lastKioskBucket) {
      lastKioskBucket = b;
      renderKioskQr(b);
    }
  };
  tick();
  kioskTimer = setInterval(tick, 400);
}

// =========================================================================
// ADMIN TABS & DATA LOADING
// =========================================================================
const TAB_TITLES = {
  pengaturan: 'Pengaturan Sekolah & Hari Libur',
  mapel: 'Kelola Mata Pelajaran',
  guru: 'Kelola Akun Guru',
  kelas: 'Kelola Kelas & Jadwal',
  siswa: 'Kelola Akun Murid',
  layar: 'Kelola Akun Layar QR',
  scanner: 'Scanner Absensi HC-P10',
  excel: 'Upload Data Excel',
  pengumuman: 'Pengumuman Sekolah',
};

document.querySelectorAll('.nav-btn').forEach((btn) => {
  btn.addEventListener('click', () => {
    document.querySelectorAll('.nav-btn').forEach((b) => b.classList.remove('active'));
    document.querySelectorAll('.tab-panel').forEach((p) => p.classList.remove('active'));
    btn.classList.add('active');
    const tab = btn.dataset.tab;
    document.getElementById(`tab-${tab}`).classList.add('active');
    document.getElementById('pageTitle').textContent = TAB_TITLES[tab] || 'Dashboard';
    if (tab === 'scanner') {
      setTimeout(() => document.getElementById('adminScanInput')?.focus(), 50);
    }
  });
});

async function fetchAllPages(buildQuery, pageSize = 1000, maxRows = 20000) {
  const all = [];
  for (let from = 0; from < maxRows; from += pageSize) {
    const { data, error } = await buildQuery().range(from, from + pageSize - 1);
    if (error) throw error;
    const chunk = data || [];
    all.push(...chunk);
    if (chunk.length < pageSize) break;
  }
  return all;
}

function getWibTodayRangeIso() {
  const wibNow = new Date(Date.now() + 7 * 3600 * 1000);
  const startUtcMs = Date.UTC(wibNow.getUTCFullYear(), wibNow.getUTCMonth(), wibNow.getUTCDate()) - 7 * 3600 * 1000;
  return {
    startIso: new Date(startUtcMs).toISOString(),
    endIso: new Date(startUtcMs + 24 * 3600 * 1000).toISOString(),
  };
}

function formatWibClock(isoString) {
  if (!isoString) return '-';
  const d = new Date(isoString);
  if (Number.isNaN(d.getTime())) return '-';
  return d.toLocaleTimeString('id-ID', { timeZone: 'Asia/Jakarta', hour12: false });
}

function getStudentAttendanceDisplay(student) {
  const rec = state.todayAttendanceMap.get(student.id);
  const rawStatus = String(rec?.status || '').toLowerCase();
  if (rec && (rawStatus === 'hadir' || rawStatus === 'terlambat')) {
    return {
      isPresent: true,
      rowClass: 'row-present',
      badgeClass: 'badge-green',
      label: rawStatus === 'terlambat' ? 'TERLAMBAT' : 'HADIR',
      timeText: formatWibClock(rec.scanned_at),
    };
  }
  if (rec && ['izin', 'sakit', 'alpa'].includes(rawStatus)) {
    return {
      isPresent: false,
      rowClass: 'row-absent',
      badgeClass: 'badge-red',
      label: rawStatus.toUpperCase(),
      timeText: formatWibClock(rec.scanned_at),
    };
  }
  return {
    isPresent: false,
    rowClass: 'row-absent',
    badgeClass: 'badge-red',
    label: 'BELUM ABSEN',
    timeText: '-',
  };
}

function buildTodayAttendanceMap(rows) {
  const map = new Map();
  for (const row of rows || []) {
    if (row?.student_id && !map.has(row.student_id)) {
      map.set(row.student_id, row);
    }
  }
  return map;
}

function applyAttendanceSuccessToUi(data) {
  if (!data) return;
  if (data.actor_type === 'student' && data.student_id) {
    const existing = state.todayAttendanceMap.get(data.student_id);
    if (data.ok === true || !existing) {
      state.todayAttendanceMap.set(data.student_id, {
        id: data.record_id || existing?.id || `local-${data.student_id}`,
        student_id: data.student_id,
        status: String(data.status || existing?.status || 'hadir').toLowerCase(),
        scanned_at: data.scanned_at || existing?.scanned_at || new Date().toISOString(),
      });
    }
    renderScannerStudentList();
    renderStudents();
  } else if (data.actor_type === 'teacher' && data.teacher_id) {
    const target = state.teachers.find((t) => t.id === data.teacher_id);
    if (target) {
      target.today_status = 'masuk';
      renderTeachers();
    }
  }
}

async function refreshTodayAttendanceOnly() {
  try {
    const { startIso, endIso } = getWibTodayRangeIso();
    const todayRows = await fetchAllPages(() =>
      sb.from('attendance_records')
        .select('id, student_id, status, scanned_at')
        .gte('scanned_at', startIso)
        .lt('scanned_at', endIso)
        .order('scanned_at', { ascending: false })
    );
    state.todayAttendanceMap = buildTodayAttendanceMap(todayRows);
    renderScannerStudentList();
    renderStudents();
  } catch (_) {}
}

function scheduleRealtimeRefresh() {
  if (state.realtimeRefreshTimer) clearTimeout(state.realtimeRefreshTimer);
  state.realtimeRefreshTimer = setTimeout(() => {
    refreshTodayAttendanceOnly();
  }, 200);
}

function startAdminAttendanceRealtime() {
  if (state.realtimeChannel) return;
  try {
    state.realtimeChannel = sb
      .channel('admin_live_attendance')
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'attendance_records' },
        (payload) => {
          if (payload.eventType === 'INSERT' || payload.eventType === 'UPDATE') {
            const row = payload.new;
            const { startIso, endIso } = getWibTodayRangeIso();
            const scannedMs = Date.parse(row?.scanned_at || '');
            if (row?.student_id && scannedMs >= Date.parse(startIso) && scannedMs < Date.parse(endIso)) {
              state.todayAttendanceMap.set(row.student_id, row);
              renderScannerStudentList();
              renderStudents();
              return;
            }
          }
          scheduleRealtimeRefresh();
        }
      )
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'teacher_attendance_records' },
        () => {
          fetchAllPages(() =>
            sb.from('teachers').select('id, nip, full_name, subject, today_status, is_active').order('full_name')
          )
            .then((rows) => {
              state.teachers = rows;
              renderTeachers();
            })
            .catch(() => {});
        }
      )
      .subscribe();
  } catch (_) {}
}

async function loadAllData() {
  try {
    const { startIso, endIso } = getWibTodayRangeIso();
    const [setRes, holRes, subRes, classesAll, studentsAll, teachersAll, todayAttAll, ksRes, anRes] = await Promise.all([
      sb.from('school_settings').select('*').eq('id', 1).maybeSingle(),
      sb.from('holidays').select('*').order('holiday_date', { ascending: false }),
      sb.from('subjects').select('*').order('name'),
      fetchAllPages(() => sb.from('classes').select('id, name, grade_level, homeroom_teacher_id, teachers(full_name)').order('name')),
      fetchAllPages(() => sb.from('students').select('id, nisn, full_name, is_active, classes(name)').order('full_name')),
      fetchAllPages(() => sb.from('teachers').select('id, nip, full_name, subject, today_status, is_active').order('full_name')),
      fetchAllPages(() =>
        sb.from('attendance_records')
          .select('id, student_id, status, scanned_at')
          .gte('scanned_at', startIso)
          .lt('scanned_at', endIso)
          .order('scanned_at', { ascending: false })
      ),
      sb.from('kiosk_screens').select('id, username, label, is_active').order('username'),
      sb.from('announcements').select('id, title, body, published_at, classes(name)').order('published_at', { ascending: false }).limit(20),
    ]);

    if (setRes.data) {
      document.getElementById('setOpen').value = String(setRes.data.attendance_open_time || '00:00').slice(0, 5);
      document.getElementById('setClose').value = String(setRes.data.attendance_close_time || '23:59').slice(0, 5);
      document.getElementById('setYellow').value = setRes.data.yellow_threshold ?? 3;
      document.getElementById('setRed').value = setRes.data.red_threshold ?? 6;
      const days = setRes.data.active_days || [];
      document.querySelectorAll('input[name="activeDay"]').forEach((c) => {
        c.checked = days.includes(Number(c.value));
      });
    }

    state.holidays = holRes.data || [];
    state.subjects = subRes.data || [];
    state.classes = classesAll;
    state.students = studentsAll;
    state.teachers = teachersAll;
    state.todayAttendanceMap = buildTodayAttendanceMap(todayAttAll);
    state.kiosks = ksRes.data || [];
    state.announcements = anRes.data || [];

    renderDropdowns();
    renderHolidays();
    renderSubjects();
    renderScannerStudentList();
    renderStudents();
    renderTeachers();
    renderClasses();
    renderKiosks();
    renderAnnouncements();
  } catch (err) {
    showToast(`Gagal memuat data: ${err.message}`, true);
  }
}

function renderDropdowns() {
  document.getElementById('classListOptions').innerHTML = state.classes
    .map((c) => `<option value="${esc(c.name)}"></option>`).join('');
  document.getElementById('subjectListOptions').innerHTML = state.subjects
    .map((s) => `<option value="${esc(s.name)}"></option>`).join('');

  const teacherOpts = `<option value="">-- Tanpa Wali --</option>` +
    state.teachers.map((t) => `<option value="${t.id}">${esc(t.full_name)}</option>`).join('');
  document.getElementById('clTeacher').innerHTML = teacherOpts;
  document.getElementById('scTeacher').innerHTML = state.teachers
    .map((t) => `<option value="${t.id}">${esc(t.full_name)}</option>`).join('');

  const classOpts = state.classes.map((c) => `<option value="${c.id}">${esc(c.name)}</option>`).join('');
  document.getElementById('scClass').innerHTML = classOpts;
  document.getElementById('anClass').innerHTML = `<option value="">Semua Kelas</option>${classOpts}`;

  const classFilterEl = document.getElementById('scannerClassFilter');
  if (classFilterEl) {
    const prev = classFilterEl.value;
    const classNames = state.classes.map((c) => c.name);
    classFilterEl.innerHTML = `<option value="">Semua Kelas</option>` +
      classNames.map((name) => `<option value="${esc(name)}">${esc(name)}</option>`).join('');
    if (prev && classNames.includes(prev)) {
      classFilterEl.value = prev;
    }
  }
}

function renderHolidays() {
  document.getElementById('holidayTableBody').innerHTML = state.holidays.map((h) => `
    <tr>
      <td><code>${esc(h.holiday_date)}</code></td>
      <td>${esc(h.description)}</td>
      <td><button class="btn btn-danger" onclick="delRow('holidays','${h.id}')">Hapus</button></td>
    </tr>
  `).join('');
}

function renderSubjects() {
  document.getElementById('subjectTableBody').innerHTML = state.subjects.map((s) => `
    <tr>
      <td><strong>${esc(s.name)}</strong></td>
      <td><button class="btn btn-danger" onclick="delRow('subjects','${s.id}')">Hapus</button></td>
    </tr>
  `).join('');
}

function renderScannerStudentList() {
  const tbody = document.getElementById('scannerStudentListBody');
  if (!tbody) return;

  const activeStudents = state.students.filter((s) => s.is_active !== false);
  const selectedClass = document.getElementById('scannerClassFilter')?.value || '';
  const q = (document.getElementById('scannerStudentSearch')?.value || '').toLowerCase().trim();

  let presentTotal = 0;
  let absentTotal = 0;
  const enriched = [];

  for (const s of activeStudents) {
    const att = getStudentAttendanceDisplay(s);
    if (att.isPresent) presentTotal++;
    else absentTotal++;

    if (selectedClass && (s.classes?.name || '') !== selectedClass) continue;
    if (state.attStatusFilter === 'present' && !att.isPresent) continue;
    if (state.attStatusFilter === 'absent' && att.isPresent) continue;
    if (
      q &&
      !s.nisn.toLowerCase().includes(q) &&
      !s.full_name.toLowerCase().includes(q) &&
      !(s.classes?.name || '').toLowerCase().includes(q)
    ) {
      continue;
    }
    enriched.push({ s, att });
  }

  const totalEl = document.getElementById('attStatTotal');
  const presentEl = document.getElementById('attStatPresent');
  const absentEl = document.getElementById('attStatAbsent');
  const ratioEl = document.getElementById('scannerListRatio');
  if (totalEl) totalEl.textContent = String(activeStudents.length);
  if (presentEl) presentEl.textContent = String(presentTotal);
  if (absentEl) absentEl.textContent = String(absentTotal);
  if (ratioEl) {
    ratioEl.textContent = enriched.length > 150
      ? `tampil 150/${enriched.length} (total ${activeStudents.length})`
      : `${presentTotal}/${activeStudents.length} hadir`;
  }

  const visible = enriched.slice(0, 150);
  if (!visible.length) {
    tbody.innerHTML = '<tr><td colspan="5" class="subtitle">Tidak ada data murid sesuai saringan.</td></tr>';
    return;
  }

  tbody.innerHTML = visible.map(({ s, att }) => `
    <tr class="${att.rowClass}">
      <td><code>${esc(s.nisn)}</code></td>
      <td><strong>${esc(s.full_name)}</strong></td>
      <td>${esc(s.classes?.name || '-')}</td>
      <td><code>${esc(att.timeText)}</code></td>
      <td><span class="badge ${att.badgeClass}">${esc(att.label)}</span></td>
    </tr>
  `).join('');
}

function renderStudents() {
  const q = (document.getElementById('studentSearch').value || '').toLowerCase().trim();
  const filtered = q
    ? state.students.filter((s) =>
        s.nisn.toLowerCase().includes(q) ||
        s.full_name.toLowerCase().includes(q) ||
        (s.classes?.name || '').toLowerCase().includes(q)
      )
    : state.students;
  const visible = filtered.slice(0, 150);
  const countLabel = filtered.length > 150
    ? `${state.students.length} (tampil 150 dari ${filtered.length} cocok)`
    : `${state.students.length}`;
  document.getElementById('studentCount').textContent = countLabel;
  document.getElementById('studentTableBody').innerHTML = visible.map((s) => {
    const att = getStudentAttendanceDisplay(s);
    const attLabel = att.isPresent && att.timeText !== '-' ? `${att.label} • ${att.timeText}` : att.label;
    return `
      <tr class="${s.is_active ? att.rowClass : ''}">
        <td><code>${esc(s.nisn)}</code></td>
        <td>${esc(s.full_name)}</td>
        <td>${esc(s.classes?.name || '-')}</td>
        <td><span class="badge ${s.is_active ? 'badge-green' : 'badge-red'}">${s.is_active ? 'Aktif' : 'Nonaktif'}</span></td>
        <td><span class="badge ${att.badgeClass}">${esc(attLabel)}</span></td>
        <td class="btn-group">
          <button class="btn btn-outline btn-sm" onclick="toggleStudentActive('${s.id}', ${!s.is_active})">${s.is_active ? 'Nonaktifkan' : 'Aktifkan'}</button>
          <button class="btn btn-outline btn-sm" onclick="resetPin('student','${s.id}')">Reset PIN</button>
          <button class="btn btn-danger" onclick="delRow('students','${s.id}')">Hapus</button>
        </td>
      </tr>
    `;
  }).join('');
}

function renderTeachers() {
  const visible = state.teachers.slice(0, 200);
  document.getElementById('teacherCount').textContent = state.teachers.length > 200
    ? `${state.teachers.length} (tampil 200)`
    : state.teachers.length;
  document.getElementById('teacherTableBody').innerHTML = visible.map((t) => {
    const status = String(t.today_status || 'belum_absen').toLowerCase();
    const isPresent = status === 'masuk';
    return `
      <tr class="${isPresent ? 'row-present' : 'row-absent'}">
        <td><code>${esc(t.nip)}</code></td>
        <td>${esc(t.full_name)}</td>
        <td>${esc(t.subject)}</td>
        <td><span class="badge ${isPresent ? 'badge-green' : 'badge-red'}">${esc(status.toUpperCase())}</span></td>
        <td class="btn-group">
          <button class="btn btn-outline btn-sm" onclick="resetPin('teacher','${t.id}')">Reset PIN</button>
          <button class="btn btn-danger" onclick="delRow('teachers','${t.id}')">Hapus</button>
        </td>
      </tr>
    `;
  }).join('');
}

function renderClasses() {
  document.getElementById('classTableBody').innerHTML = state.classes.map((c) => `
    <tr>
      <td><strong>${esc(c.name)}</strong></td>
      <td>${esc(c.grade_level)}</td>
      <td>${esc(c.teachers?.full_name || '-')}</td>
      <td><button class="btn btn-danger" onclick="delRow('classes','${c.id}')">Hapus</button></td>
    </tr>
  `).join('');
}

function renderKiosks() {
  document.getElementById('kioskTableBody').innerHTML = state.kiosks.map((k) => `
    <tr>
      <td><code>${esc(k.username)}</code></td>
      <td>${esc(k.label)}</td>
      <td><span class="badge">${k.is_active ? 'Aktif' : 'Nonaktif'}</span></td>
      <td><button class="btn btn-danger" onclick="delRow('kiosk_screens','${k.id}')">Hapus</button></td>
    </tr>
  `).join('');
}

function renderAnnouncements() {
  const list = document.getElementById('announcementList');
  list.innerHTML = state.announcements.map((a) => `
    <div class="announcement-item">
      <h4>${esc(a.title)} (${esc(a.classes?.name || 'Semua Kelas')})</h4>
      <p>${esc(a.body)}</p>
    </div>
  `).join('') || '<p class="subtitle">Belum ada pengumuman.</p>';
}

// =========================================================================
// FORM SUBMISSIONS
// =========================================================================
document.getElementById('settingsForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    const days = Array.from(document.querySelectorAll('input[name="activeDay"]:checked')).map((c) => Number(c.value));
    const { error } = await sb.from('school_settings').upsert({
      id: 1,
      attendance_open_time: document.getElementById('setOpen').value,
      attendance_close_time: document.getElementById('setClose').value,
      yellow_threshold: Number(document.getElementById('setYellow').value),
      red_threshold: Number(document.getElementById('setRed').value),
      active_days: days,
    });
    if (error) throw error;
    showToast('Pengaturan absensi disimpan.');
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

document.getElementById('holidayForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    const { error } = await sb.from('holidays').upsert({
      holiday_date: document.getElementById('holDate').value,
      description: document.getElementById('holDesc').value.trim(),
    }, { onConflict: 'holiday_date' });
    if (error) throw error;
    e.target.reset();
    showToast('Hari libur ditambahkan.');
    await loadAllData();
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

document.getElementById('subjectForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    const { error } = await sb.from('subjects').upsert({
      name: document.getElementById('subName').value.trim(),
    }, { onConflict: 'name' });
    if (error) throw error;
    e.target.reset();
    showToast('Mata pelajaran disimpan.');
    await loadAllData();
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

document.getElementById('teacherForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    let photoUrl = document.getElementById('tcPhoto').value.trim() || null;
    const file = document.getElementById('tcPhotoFile').files[0];
    if (file) {
      const ext = file.name.split('.').pop();
      const path = `teachers/${Date.now()}.${ext}`;
      const { error: upErr } = await sb.storage.from('foto').upload(path, file, { upsert: true });
      if (!upErr) {
        photoUrl = sb.storage.from('foto').getPublicUrl(path).data.publicUrl;
      }
    }
    const { error } = await sb.rpc('staff_upsert_teacher', {
      p_nip: document.getElementById('tcNip').value.trim(),
      p_full_name: document.getElementById('tcName').value.trim(),
      p_subject: document.getElementById('tcSubject').value.trim(),
      p_phone: null,
      p_pin: document.getElementById('tcPin').value.trim(),
      p_photo_url: photoUrl,
      p_homeroom_class_name: document.getElementById('tcHomeroom').value.trim() || null,
    });
    if (error) throw error;
    e.target.reset();
    document.getElementById('tcPin').value = '123456';
    showToast('Guru berhasil disimpan.');
    await loadAllData();
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

document.getElementById('classForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    const { error } = await sb.from('classes').upsert({
      name: document.getElementById('clName').value.trim(),
      grade_level: document.getElementById('clGrade').value.trim(),
      homeroom_teacher_id: document.getElementById('clTeacher').value || null,
    }, { onConflict: 'name' });
    if (error) throw error;
    e.target.reset();
    showToast('Kelas berhasil disimpan.');
    await loadAllData();
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

document.getElementById('scheduleForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    const { error } = await sb.from('schedules').insert({
      class_id: document.getElementById('scClass').value,
      teacher_id: document.getElementById('scTeacher').value,
      subject: document.getElementById('scSubject').value.trim(),
      day_of_week: Number(document.getElementById('scDay').value),
      start_time: document.getElementById('scStart').value,
      end_time: document.getElementById('scEnd').value,
      room: document.getElementById('scRoom').value.trim() || '-',
    });
    if (error) throw error;
    e.target.reset();
    showToast('Jadwal berhasil ditambahkan.');
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

document.getElementById('studentForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    const { error } = await sb.rpc('staff_upsert_student', {
      p_nisn: document.getElementById('stNisn').value.trim(),
      p_full_name: document.getElementById('stName').value.trim(),
      p_class_name: document.getElementById('stClass').value.trim(),
      p_pin: document.getElementById('stPin').value.trim(),
      p_photo_url: null,
    });
    if (error) throw error;
    e.target.reset();
    document.getElementById('stPin').value = '123456';
    showToast('Murid berhasil disimpan.');
    await loadAllData();
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

document.getElementById('kioskForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    const { error } = await sb.rpc('admin_create_kiosk', {
      p_username: document.getElementById('ksUser').value.trim(),
      p_label: document.getElementById('ksLabel').value.trim(),
      p_pin: document.getElementById('ksPin').value.trim(),
    });
    if (error) throw error;
    e.target.reset();
    document.getElementById('ksPin').value = '123456';
    showToast('Akun Layar QR disimpan.');
    await loadAllData();
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

document.getElementById('announcementForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    const { error } = await sb.from('announcements').insert({
      title: document.getElementById('anTitle').value.trim(),
      body: document.getElementById('anBody').value.trim(),
      target_class_id: document.getElementById('anClass').value || null,
    });
    if (error) throw error;
    e.target.reset();
    showToast('Pengumuman berhasil dikirim.');
    await loadAllData();
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

// Excel Handlers
function parseMultiBlockSchoolSheet(ws, target) {
  const matrix = XLSX.utils.sheet_to_json(ws, { header: 1, defval: '' });
  if (matrix.length < 4) return null;
  const row1 = matrix[0].map((v) => String(v || '').trim());
  const row2 = matrix[1].map((v) => String(v || '').trim());
  const isMultiBlock = row1.includes('Data Siswa') || row2.includes('SD') || row2.includes('Pegawai dan Pengajar');
  if (!isMultiBlock) return null;

  const cleanVal = (v) => {
    const s = String(v ?? '').trim();
    return (!s || s === '#VALUE!' || s.toUpperCase() === 'N/A') ? '' : s;
  };

  const results = [];
  if (target === 'students') {
    const blocks = [
      { jenjang: 'SD', col: 0 },
      { jenjang: 'SMP', col: 8 },
      { jenjang: 'SMA', col: 16 },
    ];
    for (let r = 3; r < matrix.length; r++) {
      const row = matrix[r] || [];
      for (const b of blocks) {
        const nisn = cleanVal(row[b.col]);
        const full_name = cleanVal(row[b.col + 1]);
        if (!nisn || !full_name) continue;
        const photo_url = cleanVal(row[b.col + 2]) || null;
        const tingkat = cleanVal(row[b.col + 3]);
        const class_name = cleanVal(row[b.col + 4]) || `${b.jenjang}-${tingkat || 'Umum'}`;
        const jurusan = cleanVal(row[b.col + 5]);
        const statusStr = cleanVal(row[b.col + 6]).toLowerCase();
        results.push({
          nisn,
          full_name,
          photo_url,
          jenjang: b.jenjang,
          tingkat,
          class_name,
          jurusan,
          is_active: statusStr !== 'nonaktif' && statusStr !== 'tidak aktif',
          pin: '123456',
        });
      }
    }
  } else {
    const col = 24;
    for (let r = 3; r < matrix.length; r++) {
      const row = matrix[r] || [];
      const nip = cleanVal(row[col]);
      const full_name = cleanVal(row[col + 1]);
      if (!nip || !full_name) continue;
      const photo_url = cleanVal(row[col + 2]) || null;
      const subject = cleanVal(row[col + 3]) || 'Umum';
      const waliFlag = cleanVal(row[col + 4]);
      const kelas = cleanVal(row[col + 5]);
      results.push({
        nip,
        full_name,
        photo_url,
        subject,
        homeroom_class_name: waliFlag && kelas ? kelas : (kelas || null),
        pin: '123456',
      });
    }
  }
  return results;
}

document.getElementById('excelFile').addEventListener('change', async (e) => {
  const file = e.target.files[0];
  if (!file) return;
  const buffer = await file.arrayBuffer();
  const wb = XLSX.read(buffer, { type: 'array' });
  const ws = wb.Sheets[wb.SheetNames[0]];
  const target = document.getElementById('excelTarget').value;
  const multi = parseMultiBlockSchoolSheet(ws, target);
  const rows = multi !== null ? multi : XLSX.utils.sheet_to_json(ws, { defval: '' });
  state.parsedRows = rows;
  const wrap = document.getElementById('excelPreviewWrap');
  if (!rows.length) { wrap.classList.add('hidden'); return; }
  wrap.classList.remove('hidden');
  document.getElementById('excelCountText').textContent = `${rows.length} baris siap diimport`;
  const cols = Object.keys(rows[0]);
  document.getElementById('excelPreviewTable').innerHTML =
    `<thead><tr>${cols.map((c) => `<th>${esc(c)}</th>`).join('')}</tr></thead>` +
    `<tbody>${rows.slice(0, 50).map((r) => `<tr>${cols.map((c) => `<td>${esc(r[c])}</td>`).join('')}</tr>`).join('')}</tbody>`;
});

document.getElementById('importExcelBtn').addEventListener('click', async () => {
  const btn = document.getElementById('importExcelBtn');
  const target = document.getElementById('excelTarget').value;
  const rows = target === 'students'
    ? state.parsedRows.map((r) => ({
        nisn: String(r.nisn || r.NISN || '').trim(),
        full_name: String(r.full_name || r.nama || '').trim(),
        class_name: String(r.class_name || r.kelas || '').trim(),
        pin: String(r.pin || r.PIN || '123456').trim(),
      })).filter((r) => r.nisn && r.full_name)
    : state.parsedRows.map((r) => ({
        nip: String(r.nip || r.NIP || '').trim(),
        full_name: String(r.full_name || r.nama || '').trim(),
        subject: String(r.subject || r.mapel || 'Umum').trim(),
        pin: String(r.pin || r.PIN || '123456').trim(),
        homeroom_class_name: String(r.homeroom_class_name || r.wali_kelas || '').trim() || null,
      })).filter((r) => r.nip && r.full_name);

  if (!rows.length) {
    showToast('Tidak ada baris valid untuk diimport.', true);
    return;
  }

  if (btn) btn.disabled = true;
  let ok = 0;
  try {
    const bulkRpc = target === 'students' ? 'staff_bulk_upsert_students' : 'staff_bulk_upsert_teachers';
    for (let i = 0; i < rows.length; i += 200) {
      const chunk = rows.slice(i, i + 200);
      const { data, error } = await sb.rpc(bulkRpc, { p_rows: chunk });
      if (!error && data?.ok) {
        ok += Number(data.saved || chunk.length);
      } else if (error && /404|PGRST202|could not find the function|does not exist/i.test(`${error.code || ''} ${error.message || ''}`)) {
        // Fallback paralel 20 per gelombang bila RPC batch belum diaktifkan
        for (let j = 0; j < chunk.length; j += 20) {
          const wave = chunk.slice(j, j + 20);
          const settled = await Promise.all(
            wave.map((item) =>
              target === 'students'
                ? sb.rpc('staff_upsert_student', {
                    p_nisn: item.nisn,
                    p_full_name: item.full_name,
                    p_class_name: item.class_name,
                    p_pin: item.pin,
                  })
                : sb.rpc('staff_upsert_teacher', {
                    p_nip: item.nip,
                    p_full_name: item.full_name,
                    p_subject: item.subject,
                    p_pin: item.pin,
                    p_homeroom_class_name: item.homeroom_class_name,
                  })
            )
          );
          ok += settled.filter((r) => !r.error).length;
        }
      } else if (error) {
        throw error;
      }
      if (btn) btn.textContent = `Mengimport ${Math.min(i + chunk.length, rows.length)}/${rows.length}...`;
    }
    showToast(`Import massal selesai: ${ok} data tersimpan.`);
    await loadAllData();
  } catch (err) {
    showToast(`Gagal import massal: ${err.message}`, true);
  } finally {
    if (btn) {
      btn.disabled = false;
      btn.textContent = 'Import ke Supabase';
    }
  }
});

document.getElementById('dlStudentTplBtn').addEventListener('click', () => {
  const ws = XLSX.utils.json_to_sheet([{ nisn: '0081112223', full_name: 'Nama Murid', class_name: 'X-A', pin: '123456' }]);
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, ws, 'Siswa');
  XLSX.writeFile(wb, 'template_siswa.xlsx');
});

document.getElementById('dlTeacherTplBtn').addEventListener('click', () => {
  const ws = XLSX.utils.json_to_sheet([{ nip: '198501012010011001', full_name: 'Nama Guru', subject: 'Matematika', pin: '123456', homeroom_class_name: 'X-A' }]);
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, ws, 'Guru');
  XLSX.writeFile(wb, 'template_guru.xlsx');
});

window.toggleStudentActive = async (id, nextActive) => {
  const { error } = await sb.from('students').update({ is_active: nextActive }).eq('id', id);
  if (error) return showToast(error.message, true);
  showToast(nextActive ? 'Murid diaktifkan.' : 'Murid dinonaktifkan.');
  await loadAllData();
};

window.resetPin = async (role, id) => {
  const newPin = prompt('Masukkan PIN/Password baru:');
  if (!newPin || !newPin.trim()) return;
  const { error } = await sb.rpc('staff_reset_pin', { p_role: role, p_id: id, p_new_pin: newPin.trim() });
  if (error) return showToast(error.message, true);
  showToast('PIN/Password berhasil direset.');
};

window.delRow = async (table, id) => {
  const { error } = await sb.from(table).delete().eq('id', id);
  if (error) return showToast(error.message, true);
  showToast('Data dihapus.');
  await loadAllData();
};

document.getElementById('studentSearch').addEventListener('input', renderStudents);
document.getElementById('scannerStudentSearch')?.addEventListener('input', renderScannerStudentList);
document.getElementById('scannerClassFilter')?.addEventListener('change', () => {
  renderScannerStudentList();
  focusActiveScannerInput();
});
document.querySelectorAll('[data-att-filter]').forEach((btn) => {
  btn.addEventListener('click', () => {
    state.attStatusFilter = btn.dataset.attFilter || 'all';
    document.querySelectorAll('[data-att-filter]').forEach((b) => {
      b.classList.toggle('active', b === btn);
    });
    renderScannerStudentList();
    focusActiveScannerInput();
  });
});
document.getElementById('refreshBtn').addEventListener('click', loadAllData);

// Wiring form & tombol Cashcow HC-P10
[
  { formId: 'kioskScanForm', inputId: 'kioskScanInput', station: 'kiosk' },
  { formId: 'adminScanForm', inputId: 'adminScanInput', station: 'admin' },
].forEach(({ formId, inputId, station }) => {
  const inputEl = document.getElementById(inputId);
  document.getElementById(formId)?.addEventListener('submit', (e) => {
    e.preventDefault();
    const val = inputEl?.value || '';
    if (val.trim()) submitHardwareScan(val, station, 'HC-P10 USB-HID');
  });
  inputEl?.addEventListener('input', () => {
    const val = inputEl.value || '';
    if (isCompleteDynamicQrPayload(val)) {
      submitHardwareScan(val, station, 'HC-P10 USB-HID');
    }
  });
  inputEl?.addEventListener('keydown', (e) => {
    if (e.key === 'Tab') {
      const val = e.currentTarget.value || '';
      if (val.trim().length >= 6) {
        e.preventDefault();
        submitHardwareScan(val, station, 'HC-P10 USB-HID');
      }
    } else if (e.ctrlKey && !e.metaKey && !e.altKey && e.key.toLowerCase() === 'j') {
      const val = e.currentTarget.value || '';
      if (val.trim().length >= 6) {
        e.preventDefault();
        submitHardwareScan(val, station, 'HC-P10 USB-HID');
      }
    }
  });
});

window.addEventListener('focus', focusActiveScannerInput);
window.addEventListener('blur', updateHidFocusBadges);
document.addEventListener('visibilitychange', () => {
  if (!document.hidden) focusActiveScannerInput();
});

['tab-scanner', 'kioskScannerCard'].forEach((id) => {
  document.getElementById(id)?.addEventListener('click', (e) => {
    if (!e.target.closest('button, select, input, a')) {
      focusActiveScannerInput();
    }
  });
});

document.getElementById('kioskSerialBtn')?.addEventListener('click', () => toggleSerialScanner('kiosk'));
document.getElementById('adminSerialBtn')?.addEventListener('click', () => toggleSerialScanner('admin'));
document.getElementById('kioskMuteBtn')?.addEventListener('click', toggleScannerMute);
document.getElementById('adminMuteBtn')?.addEventListener('click', toggleScannerMute);
document.querySelectorAll('[data-kiosk-mode]').forEach((btn) => {
  btn.addEventListener('click', () => setKioskMode(btn.dataset.kioskMode));
});

// Listener USB-HID global agar tetap terbaca walau fokus keluar dari kotak input
window.addEventListener('keydown', (e) => {
  const station = activeScannerStation();
  if (!station) return;

  const activeEl = document.activeElement;
  const isScannerInput = activeEl && (activeEl.id === 'kioskScanInput' || activeEl.id === 'adminScanInput');
  const isOtherTextInput = activeEl && (
    activeEl.tagName === 'TEXTAREA' ||
    (activeEl.tagName === 'INPUT' && !isScannerInput && !['button', 'submit', 'checkbox', 'radio'].includes(activeEl.type))
  );
  if (isOtherTextInput) return;
  if (isScannerInput) return; // ditangani langsung oleh input/form di atas

  const now = Date.now();
  if (e.key === 'Enter' || e.key === 'Tab' || (e.ctrlKey && !e.metaKey && !e.altKey && e.key.toLowerCase() === 'j')) {
    if (scannerState.hidBuffer.length >= 6) {
      e.preventDefault();
      const captured = scannerState.hidBuffer;
      scannerState.hidBuffer = '';
      scannerState.hidLastKeyAt = 0;
      submitHardwareScan(captured, station, 'HC-P10 USB-HID');
    } else {
      scannerState.hidBuffer = '';
    }
    return;
  }

  if (e.key && e.key.length === 1 && !e.ctrlKey && !e.metaKey && !e.altKey) {
    if (now - scannerState.hidLastKeyAt > 600) {
      scannerState.hidBuffer = '';
    }
    scannerState.hidBuffer += e.key;
    scannerState.hidLastKeyAt = now;
    if (isCompleteDynamicQrPayload(scannerState.hidBuffer)) {
      const captured = scannerState.hidBuffer;
      scannerState.hidBuffer = '';
      scannerState.hidLastKeyAt = 0;
      submitHardwareScan(captured, station, 'HC-P10 USB-HID');
    }
  }
});

function esc(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

initAuth();
