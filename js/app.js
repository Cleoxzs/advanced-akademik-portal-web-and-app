(() => {
  const cfg = window.PORTAL_CONFIG || {};
  const sb = window.supabase
    ? window.supabase.createClient(cfg.SUPABASE_URL, cfg.SUPABASE_ANON_KEY)
    : null;

  const SESSION_KEY = 'akademik_portal_web_session_v2';

  const state = {
    schoolName: cfg.SCHOOL_NAME_DEFAULT || 'SMA Negeri 1 Nusantara',
    announcements: [],
    authRole: 'student', // 'student' | 'teacher' | 'staff'
    authMode: 'signin',  // 'signin' | 'signup'
    verifiedStudent: null,
    verifiedTeacher: null,
    session: null,       // { role: 'student'|'teacher'|'staff', user: {...} }
    activeWsTab: 'overview',
    studentData: {
      announcements: [],
      schedules: [],
      assignments: [],
      grades: [],
      attendance: [],
      examAgendas: [],
    },
    teacherData: {
      classes: [],
      students: [],
      assignments: [],
      submissions: [],
      schedules: [],
      grades: [],
      attendanceLogs: [],
      notes: [],
    },
    staffData: {
      settings: null,
      holidays: [],
      subjects: [],
      classes: [],
      students: [],
      teachers: [],
      allowedEmails: [],
      inquiries: [],
      announcements: [],
      recentTokens: [],
      parsedExcelRows: [],
      excelTarget: 'students',
    },
  };

  const $ = (id) => document.getElementById(id);
  const esc = (val) =>
    String(val ?? '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');

  const formatDate = (iso) => {
    if (!iso) return '-';
    try {
      return new Intl.DateTimeFormat('id-ID', {
        day: '2-digit',
        month: 'short',
        year: 'numeric',
        hour: '2-digit',
        minute: '2-digit',
      }).format(new Date(iso));
    } catch (_) {
      return iso;
    }
  };

  const formatShortDate = (iso) => {
    if (!iso) return '-';
    try {
      return new Intl.DateTimeFormat('id-ID', {
        day: '2-digit',
        month: 'short',
        year: 'numeric',
      }).format(new Date(iso));
    } catch (_) {
      return iso;
    }
  };

  const dayNames = { 1: 'Senin', 2: 'Selasa', 3: 'Rabu', 4: 'Kamis', 5: 'Jumat', 6: 'Sabtu', 7: 'Minggu' };

  const isNetworkError = (err) => {
    const msg = String(err?.message || err || '').toLowerCase();
    return msg.includes('failed to fetch') || msg.includes('networkerror') || msg.includes('fetch');
  };

  const DEMO_PUBLIC_ANNOUNCEMENTS = [
    {
      id: 'demo-ann-1',
      title: 'Penerimaan Peserta Didik Baru (PPDB) Tahun Ajaran 2026/2027',
      body: 'Pendaftaran siswa baru Sekolahin.Remington telah dibuka. Silakan hubungi panitia melalui tombol Daftar Sekarang (WhatsApp) untuk informasi jadwal dan berkas.',
      published_at: new Date().toISOString(),
      target_class_id: null,
      teachers: { full_name: 'Panitia PPDB' },
    },
    {
      id: 'demo-ann-2',
      title: 'Jadwal Penilaian Tengah Semester (Khusus Siswa & Pengajar)',
      body: 'Penilaian Tengah Semester dilaksanakan mulai pekan depan. Siswa diwajibkan memeriksa jadwal ujian masing-masing kelas setelah login.',
      published_at: new Date(Date.now() - 86400000).toISOString(),
      target_class_id: 'demo-class-xa',
      classes: { name: 'X-A' },
      teachers: { full_name: 'Wakil Kurikulum' },
    },
  ];

  const isPortalPage = () => Boolean($('portalGuestBox'));

  // =========================================================================
  // INIT & PUBLIC LANDING DATA
  // =========================================================================
  async function init() {
    bindGlobalEvents();
    applyWhatsAppLinks();
    initScrollAnimations();
    runCountUpAnimations();
    restoreSession();

    if (sb) {
      await loadSchoolSettings();
      if ($('announcementsGrid')) {
        await loadPublicAnnouncements();
      }
    } else {
      setConnectionStatus(false, 'SDK Supabase tidak termuat');
      if ($('announcementsGrid')) renderAnnouncements();
    }

    if (isPortalPage()) {
      $('portalLogoutBtn')?.addEventListener('click', logout);
      if (!state.session) {
        $('portalGuestBox')?.classList.remove('hidden');
        $('portalWorkspaceCard')?.classList.add('hidden');
      } else {
        $('portalLogoutBtn')?.classList.remove('hidden');
        await loadWorkspaceData();
        renderWorkspace();
      }
    }
  }

  function applyWhatsAppLinks() {
    const num = (cfg.WHATSAPP_NUMBER || '6281234567890').replace(/\D/g, '');
    const text = encodeURIComponent(cfg.WHATSAPP_TEXT || 'Halo, saya ingin mendaftar.');
    const url = `https://wa.me/${num}?text=${text}`;
    document.querySelectorAll('.wa-register-link').forEach((el) => {
      el.setAttribute('href', url);
    });
  }

  function runCountUpAnimations() {
    const els = document.querySelectorAll('.count-up[data-target]');
    const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    els.forEach((el) => {
      const target = Number(el.dataset.target || 0);
      const suffix = el.dataset.suffix || '';
      if (reduced || !target) {
        el.textContent = `${target}${suffix}`;
        return;
      }
      const duration = 1200;
      const start = performance.now();
      const step = (now) => {
        const t = Math.min(1, (now - start) / duration);
        const eased = 1 - Math.pow(1 - t, 3);
        el.textContent = `${Math.floor(eased * target)}${suffix}`;
        if (t < 1) requestAnimationFrame(step);
        else el.textContent = `${target}${suffix}`;
      };
      requestAnimationFrame(step);
    });
  }

  function initScrollAnimations() {
    const els = document.querySelectorAll('.reveal-on-scroll');
    if (!('IntersectionObserver' in window)) {
      els.forEach((el) => el.classList.add('is-visible'));
      return;
    }
    const observer = new IntersectionObserver(
      (entries) => {
        entries.forEach((entry) => {
          if (entry.isIntersecting) {
            entry.target.classList.add('is-visible');
            observer.unobserve(entry.target);
          }
        });
      },
      { threshold: 0.12 }
    );
    els.forEach((el) => observer.observe(el));
  }

  function setConnectionStatus(online, text) {
    const badge = $('connectionBadge');
    if (!badge) return;
    badge.textContent = text;
    badge.classList.remove('is-online', 'is-offline');
    badge.classList.add(online ? 'is-online' : 'is-offline');
  }

  async function loadSchoolSettings() {
    try {
      const { data, error } = await sb.from('school_settings').select('school_name').eq('id', 1).maybeSingle();
      if (error) throw error;
      if (data?.school_name) {
        state.schoolName = data.school_name;
        if ($('schoolNameNav')) $('schoolNameNav').textContent = state.schoolName;
        if ($('schoolNameFooter')) $('schoolNameFooter').textContent = state.schoolName;
        if ($('heroSchoolLabel')) $('heroSchoolLabel').textContent = state.schoolName.toUpperCase();
      }
      setConnectionStatus(true, 'Terhubung ke Server Sekolah');
    } catch (_) {
      setConnectionStatus(false, 'Mode Offline / Schema Belum Aktif');
    }
  }

  async function loadPublicStats() {
    // Stats strip menggunakan data statis 1000+ Siswa Aktif, 5000+ Alumni, Akreditasi A
  }

  async function loadPublicAnnouncements() {
    try {
      const { data, error } = await sb
        .from('announcements')
        .select('id, title, body, published_at, target_class_id, classes(name), teachers(full_name)')
        .order('published_at', { ascending: false })
        .limit(12);
      if (error) throw error;
      state.announcements = data || [];
    } catch (_) {
      state.announcements = DEMO_PUBLIC_ANNOUNCEMENTS;
    }
    renderAnnouncements();
  }

  function renderAnnouncements() {
    const grid = $('announcementsGrid');
    if (!grid) return;
    const query = ($('announcementSearch')?.value || '').trim().toLowerCase();
    const list = state.announcements.filter((item) => {
      if (!query) return true;
      return (item.title || '').toLowerCase().includes(query) || (item.body || '').toLowerCase().includes(query);
    });

    if (list.length === 0) {
      grid.innerHTML = `
        <div class="ws-panel" style="grid-column: 1 / -1; text-align:center;">
          <h3>Belum ada pengumuman sekolah</h3>
          <p class="muted" style="margin-top:6px;">Pengumuman yang diterbitkan oleh Staff atau Pengajar akan muncul otomatis di sini.</p>
        </div>
      `;
      return;
    }

    const thumbs = cfg.MOCKUP_THUMBS || ['assets/mockups/news-1.svg'];
    grid.innerHTML = list
      .map((item, idx) => {
        const thumb = thumbs[idx % thumbs.length];
        const author = item.teachers?.full_name || 'Tata Usaha / Sekolah';
        const isPublic = !item.target_class_id;
        const canRead = isPublic || Boolean(state.session);
        const badgeText = isPublic
          ? 'Publik'
          : `Internal${item.classes?.name ? ` (${item.classes.name})` : ''} • Wajib Login`;
        const excerpt = canRead
          ? ((item.body || '').length > 130 ? `${item.body.slice(0, 130)}...` : item.body || '')
          : 'Isi pengumuman ini hanya dapat dibaca setelah login sebagai Siswa, Pengajar, atau Staff.';
        const btnLabel = canRead ? 'Baca Selengkapnya' : 'Login untuk Membaca';
        return `
          <article class="news-card">
            <img src="${esc(thumb)}" alt="Ilustrasi pengumuman ${esc(item.title)}" class="news-thumb" />
            <div class="news-card-body">
              <div class="news-meta">${esc(formatShortDate(item.published_at))} &bull; ${esc(author)} &bull; <strong>${esc(badgeText)}</strong></div>
              <h3>${esc(item.title)}</h3>
              <p class="news-excerpt">${esc(excerpt)}</p>
              <button type="button" class="text-link" data-open-news="${esc(item.id)}">${btnLabel} &rarr;</button>
            </div>
          </article>
        `;
      })
      .join('');
  }

  // =========================================================================
  // AUTH MODAL (SISWA, PENGAJAR, STAFF + KODE AKTIVASI 6 KARAKTER + RATE LIMIT)
  // =========================================================================
  function openAuthModal(role = 'student', mode = 'signin') {
    state.authRole = role;
    state.authMode = mode;
    state.verifiedStudent = null;
    state.verifiedTeacher = null;
    $('nisnConfirmBox').classList.add('hidden');
    $('teacherConfirmBox').classList.add('hidden');
    $('stuSignupSubmitBtn').disabled = true;
    $('tchSignupSubmitBtn').disabled = true;
    clearAlert('authFeedback');
    syncAuthModalUi();
    $('authModal').classList.remove('hidden');
  }

  function closeAuthModal() {
    $('authModal').classList.add('hidden');
  }

  function syncAuthModalUi() {
    document.querySelectorAll('[data-auth-role]').forEach((btn) => {
      const active = btn.dataset.authRole === state.authRole;
      btn.classList.toggle('active', active);
      btn.setAttribute('aria-selected', String(active));
    });
    document.querySelectorAll('[data-auth-mode-btn]').forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.authModeBtn === state.authMode);
    });

    $('studentSigninForm').classList.toggle('hidden', !(state.authRole === 'student' && state.authMode === 'signin'));
    $('studentSignupForm').classList.toggle('hidden', !(state.authRole === 'student' && state.authMode === 'signup'));
    $('teacherSigninForm').classList.toggle('hidden', !(state.authRole === 'teacher' && state.authMode === 'signin'));
    $('teacherSignupForm').classList.toggle('hidden', !(state.authRole === 'teacher' && state.authMode === 'signup'));
    $('staffSigninForm').classList.toggle('hidden', !(state.authRole === 'staff' && state.authMode === 'signin'));
    $('staffSignupForm').classList.toggle('hidden', !(state.authRole === 'staff' && state.authMode === 'signup'));

    const titles = {
      student: state.authMode === 'signup' ? 'Aktivasi Akun Siswa (NISN + Kode)' : 'Sign In Portal Akademik Siswa',
      teacher: state.authMode === 'signup' ? 'Aktivasi Akun Pengajar (NIP + Kode)' : 'Sign In Portal Pengajar',
      staff: state.authMode === 'signup' ? 'Registrasi Staff Sekolah' : 'Sign In Server Staff',
    };
    const subs = {
      student: 'Gunakan NISN & Kode Aktivasi 6 karakter dari sekolah (sekali pakai)',
      teacher: 'Gunakan Nomor Karyawan (NIP/NIY) & Kode Aktivasi dari sekolah',
      staff: 'Khusus email staff yang terdaftar dalam daftar izin sekolah',
    };
    $('authModalTitle').textContent = titles[state.authRole];
    $('authModalSubtitle').textContent = subs[state.authRole];
  }

  function showAlert(elId, msg, type = 'error') {
    const el = $(elId);
    if (!el) return;
    el.textContent = msg;
    el.className = `form-alert ${type}`;
  }

  function clearAlert(elId) {
    const el = $(elId);
    if (!el) return;
    el.textContent = '';
    el.className = 'form-alert hidden';
  }

  // -- Student Activation & Login --
  async function handleVerifyStudentToken() {
    clearAlert('authFeedback');
    state.verifiedStudent = null;
    $('nisnConfirmBox').classList.add('hidden');
    $('stuSignupSubmitBtn').disabled = true;

    const nisn = ($('stuRegNisn').value || '').trim();
    const token = ($('stuRegToken').value || '').trim().toUpperCase();
    if (!nisn || !token) {
      showAlert('authFeedback', 'NISN dan Kode Aktivasi 6 karakter wajib diisi.');
      return;
    }

    try {
      const { data, error } = await sb.rpc('web_student_verify_token', { p_nisn: nisn, p_token: token });
      if (error) throw error;
      if (!data?.ok) {
        showAlert('authFeedback', data?.message || 'NISN atau Kode Aktivasi tidak valid.');
        return;
      }
      state.verifiedStudent = { ...data.student, token };
      $('confirmedStudentName').textContent = data.student.full_name;
      $('confirmedStudentClass').textContent = data.student.class_name || '-';
      $('confirmedStudentNisn').textContent = data.student.nisn;
      $('nisnConfirmBox').classList.remove('hidden');
      $('stuSignupSubmitBtn').disabled = false;
      showAlert('authFeedback', 'Kode Aktivasi valid! Silakan buat password baru Anda.', 'success');
    } catch (err) {
      showAlert('authFeedback', `Gagal memverifikasi kode: ${err.message || err}`);
    }
  }

  async function handleStudentActivate(e) {
    e.preventDefault();
    clearAlert('authFeedback');
    if (!state.verifiedStudent) {
      showAlert('authFeedback', 'Klik "Cek Kode" terlebih dahulu.');
      return;
    }
    const password = $('stuRegPass').value || '';
    const email = ($('stuRegEmail').value || '').trim() || null;

    try {
      const { data, error } = await sb.rpc('web_student_activate', {
        p_nisn: state.verifiedStudent.nisn,
        p_token: state.verifiedStudent.token,
        p_password: password,
        p_email: email,
      });
      if (error) throw error;
      if (!data?.ok) {
        showAlert('authFeedback', data?.message || 'Aktivasi gagal.');
        return;
      }
      await setLoggedInSession({ role: 'student', user: data.student });
      closeAuthModal();
    } catch (err) {
      showAlert('authFeedback', err.message || 'Gagal aktivasi.');
    }
  }

  async function handleStudentSignin(e) {
    e.preventDefault();
    clearAlert('authFeedback');
    const identifier = ($('stuLoginIdent').value || '').trim();
    const password = $('stuLoginPass').value || '';
    if (!identifier || !password) {
      showAlert('authFeedback', 'NISN/Email dan password wajib diisi.');
      return;
    }
    try {
      const { data, error } = await sb.rpc('web_student_login', { p_identifier: identifier, p_password: password });
      if (error) throw error;
      if (!data?.ok) {
        showAlert('authFeedback', data?.message || 'Login gagal.');
        return;
      }
      await setLoggedInSession({ role: 'student', user: data.student });
      closeAuthModal();
    } catch (err) {
      if (isNetworkError(err) && (identifier === '1234567890' || identifier === 'siswa.demo@sekolahin.remington') && password === 'demo123') {
        await setLoggedInSession({
          role: 'student',
          isOfflineDemo: true,
          user: {
            id: 'demo-stu-1',
            nisn: '1234567890',
            email: 'siswa.demo@sekolahin.remington',
            full_name: 'User-Demo-Siswa',
            class_id: 'demo-class-xa',
            class_name: 'X-A',
            jenjang: 'SMA',
            jurusan: 'IPA',
            homeroom_teacher_name: 'User-Demo-STAFF',
          },
        });
        closeAuthModal();
        return;
      }
      showAlert(
        'authFeedback',
        isNetworkError(err)
          ? 'Server Supabase belum terhubung. Gunakan akun demo offline: NISN 1234567890 / Password demo123.'
          : (err.message || 'Gagal login siswa.')
      );
    }
  }

  // -- Teacher Activation & Login --
  async function handleVerifyTeacherToken() {
    clearAlert('authFeedback');
    state.verifiedTeacher = null;
    $('teacherConfirmBox').classList.add('hidden');
    $('tchSignupSubmitBtn').disabled = true;

    const nip = ($('tchRegNip').value || '').trim();
    const token = ($('tchRegToken').value || '').trim().toUpperCase();
    if (!nip || !token) {
      showAlert('authFeedback', 'Nomor Karyawan dan Kode Aktivasi 6 karakter wajib diisi.');
      return;
    }

    try {
      const { data, error } = await sb.rpc('web_teacher_verify_token', { p_nip: nip, p_token: token });
      if (error) throw error;
      if (!data?.ok) {
        showAlert('authFeedback', data?.message || 'Nomor Karyawan atau Kode Aktivasi tidak valid.');
        return;
      }
      state.verifiedTeacher = { ...data.teacher, token };
      $('confirmedTeacherName').textContent = data.teacher.full_name;
      $('confirmedTeacherSubject').textContent = data.teacher.subject || '-';
      $('confirmedTeacherNip').textContent = data.teacher.nip;
      $('teacherConfirmBox').classList.remove('hidden');
      $('tchSignupSubmitBtn').disabled = false;
      showAlert('authFeedback', 'Kode Aktivasi Pengajar valid! Silakan buat password baru Anda.', 'success');
    } catch (err) {
      showAlert('authFeedback', `Gagal memverifikasi kode: ${err.message || err}`);
    }
  }

  async function handleTeacherActivate(e) {
    e.preventDefault();
    clearAlert('authFeedback');
    if (!state.verifiedTeacher) {
      showAlert('authFeedback', 'Klik "Cek Kode" terlebih dahulu.');
      return;
    }
    const password = $('tchRegPass').value || '';
    const email = ($('tchRegEmail').value || '').trim() || null;

    try {
      const { data, error } = await sb.rpc('web_teacher_activate', {
        p_nip: state.verifiedTeacher.nip,
        p_token: state.verifiedTeacher.token,
        p_password: password,
        p_email: email,
      });
      if (error) throw error;
      if (!data?.ok) {
        showAlert('authFeedback', data?.message || 'Aktivasi gagal.');
        return;
      }
      await setLoggedInSession({ role: 'teacher', user: data.teacher });
      closeAuthModal();
    } catch (err) {
      showAlert('authFeedback', err.message || 'Gagal aktivasi pengajar.');
    }
  }

  async function handleTeacherSignin(e) {
    e.preventDefault();
    clearAlert('authFeedback');
    const identifier = ($('tchLoginIdent').value || '').trim();
    const password = $('tchLoginPass').value || '';
    if (!identifier || !password) {
      showAlert('authFeedback', 'Nomor Karyawan dan password wajib diisi.');
      return;
    }
    try {
      const { data, error } = await sb.rpc('web_teacher_login', { p_identifier: identifier, p_password: password });
      if (error) throw error;
      if (!data?.ok) {
        showAlert('authFeedback', data?.message || 'Login gagal.');
        return;
      }
      await setLoggedInSession({ role: 'teacher', user: data.teacher });
      closeAuthModal();
    } catch (err) {
      if (isNetworkError(err) && identifier === '123' && password === 'demo123') {
        await setLoggedInSession({
          role: 'teacher',
          isOfflineDemo: true,
          user: {
            id: 'demo-tch-1',
            nip: '123',
            email: 'guru.demo@sekolahin.remington',
            full_name: 'User-Demo-STAFF',
            subject: 'PPKN',
            homeroom_class_id: 'demo-class-xa',
            homeroom_class_name: 'X-A',
          },
        });
        closeAuthModal();
        return;
      }
      showAlert(
        'authFeedback',
        isNetworkError(err)
          ? 'Server Supabase belum terhubung. Gunakan akun demo offline: NIP 123 / Password demo123.'
          : (err.message || 'Gagal login pengajar.')
      );
    }
  }

  // -- Staff Sign Up & Login --
  async function handleStaffSignup(e) {
    e.preventDefault();
    clearAlert('authFeedback');
    const email = ($('staffRegEmail').value || '').trim();
    const fullName = ($('staffRegName').value || '').trim();
    const password = $('staffRegPass').value || '';
    try {
      const { data, error } = await sb.rpc('web_staff_signup', { p_email: email, p_full_name: fullName, p_password: password });
      if (error) throw error;
      if (!data?.ok) {
        showAlert('authFeedback', data?.message || 'Pendaftaran staff ditolak.');
        return;
      }
      await setLoggedInSession({ role: 'staff', user: data.staff });
      closeAuthModal();
    } catch (err) {
      showAlert('authFeedback', err.message || 'Gagal mendaftar staff.');
    }
  }

  async function handleStaffSignin(e) {
    e.preventDefault();
    clearAlert('authFeedback');
    const email = ($('staffLoginEmail').value || '').trim();
    const password = $('staffLoginPass').value || '';
    if (!email || !password) {
      showAlert('authFeedback', 'Email staff dan password wajib diisi.');
      return;
    }
    try {
      const { data, error } = await sb.rpc('web_staff_login', { p_email: email, p_password: password });
      if (error) throw error;
      if (!data?.ok) {
        showAlert('authFeedback', data?.message || 'Akses staff ditolak.');
        return;
      }
      await setLoggedInSession({ role: 'staff', user: data.staff });
      closeAuthModal();
    } catch (err) {
      if (isNetworkError(err) && email.toLowerCase() === 'admin@sman1nusantara.sch.id' && password === 'demo123') {
        await setLoggedInSession({
          role: 'staff',
          isOfflineDemo: true,
          user: {
            id: 'demo-stf-1',
            email: 'admin@sman1nusantara.sch.id',
            full_name: 'Admin Utama Sekolah',
            role_label: 'Administrator (Mode Demo)',
          },
        });
        closeAuthModal();
        return;
      }
      showAlert(
        'authFeedback',
        isNetworkError(err)
          ? 'Server Supabase belum terhubung. Gunakan akun demo offline: admin@sman1nusantara.sch.id / demo123.'
          : (err.message || 'Gagal login staff.')
      );
    }
  }

  // =========================================================================
  // SESSION & WORKSPACE (PORTAL AKADEMIK TANPA ABSENSI + PORTAL PENGAJAR + STAFF)
  // =========================================================================
  function restoreSession() {
    try {
      const raw = localStorage.getItem(SESSION_KEY);
      if (!raw) return;
      state.session = JSON.parse(raw);
      syncHeaderSessionUi();
    } catch (_) {}
  }

  async function setLoggedInSession(sessionObj) {
    state.session = sessionObj;
    state.activeWsTab = 'overview';
    localStorage.setItem(SESSION_KEY, JSON.stringify(sessionObj));
    syncHeaderSessionUi();
    if ($('announcementsGrid')) renderAnnouncements();

    if (isPortalPage()) {
      $('portalGuestBox')?.classList.add('hidden');
      $('portalLogoutBtn')?.classList.remove('hidden');
      await loadWorkspaceData();
      renderWorkspace();
    } else {
      window.open('portal.html', '_blank', 'noopener');
    }
  }

  function logout() {
    state.session = null;
    localStorage.removeItem(SESSION_KEY);
    syncHeaderSessionUi();
    if ($('announcementsGrid')) renderAnnouncements();
    if (isPortalPage()) {
      $('portalWorkspaceCard')?.classList.add('hidden');
      $('portalGuestBox')?.classList.remove('hidden');
      $('portalLogoutBtn')?.classList.add('hidden');
    }
  }

  function syncHeaderSessionUi() {
    const actions = $('navAuthActions');
    const academicTab = $('navAcademicTab');
    if (academicTab) {
      academicTab.classList.toggle('hidden', !state.session);
      if (state.session) {
        academicTab.textContent =
          state.session.role === 'teacher'
            ? 'Portal Pengajar'
            : state.session.role === 'staff'
              ? 'Server Staff'
              : 'Portal Akademik';
      }
    }
    if (!actions) return;
    if (!state.session) {
      actions.innerHTML = `
        <button type="button" class="btn btn-outline btn-sm" data-open-auth="student" data-auth-mode="signin">Masuk</button>
        <a href="https://wa.me/6281234567890" target="_blank" rel="noopener" class="btn btn-primary btn-sm wa-register-link">Daftar Sekarang</a>
      `;
      applyWhatsAppLinks();
      return;
    }
    const label = state.session.role === 'teacher' ? 'Pengajar' : state.session.role === 'staff' ? 'Staff' : 'Akademik';
    actions.innerHTML = `
      <a href="portal.html" target="_blank" rel="noopener" class="btn btn-primary btn-sm">Portal ${esc(label)}</a>
      <button type="button" class="btn btn-outline btn-sm" id="navLogoutBtn">Keluar</button>
    `;
    $('navLogoutBtn')?.addEventListener('click', logout);
  }

  async function loadWorkspaceData() {
    if (!state.session) return;
    if (state.session.isOfflineDemo || !sb) {
      if (state.session.role === 'student') {
        state.studentData = {
          announcements: DEMO_PUBLIC_ANNOUNCEMENTS,
          schedules: [
            { subject: 'PPKN', day_of_week: 1, start_time: '07:30:00', end_time: '09:00:00', room: 'R. X-A', teachers: { full_name: 'User-Demo-STAFF' } },
            { subject: 'Matematika', day_of_week: 2, start_time: '08:00:00', end_time: '09:30:00', room: 'R. X-A', teachers: { full_name: 'Guru Matematika' } },
          ],
          assignments: [
            {
              id: 'demo-ass-1',
              subject: 'PPKN',
              title: 'Tugas Makalah Pancasila (Demo)',
              description: 'Unggah file PDF/DOCX hasil tugas kelompok Anda.',
              due_at: new Date(Date.now() + 3 * 86400000).toISOString(),
              teachers: { full_name: 'User-Demo-STAFF' },
              sub: null,
            },
          ],
          grades: [],
          attendance: [],
          examAgendas: [{ title: 'UTS PPKN', note_date: new Date().toISOString().slice(0, 10), note_time: '08:00' }],
        };
      } else if (state.session.role === 'teacher') {
        state.teacherData = {
          classes: [{ id: 'demo-class-xa', name: 'X-A' }],
          students: [{ id: 'demo-stu-1', nisn: '1234567890', full_name: 'User-Demo-Siswa', class_id: 'demo-class-xa', classes: { name: 'X-A' } }],
          assignments: [{ id: 'demo-ass-1', title: 'Tugas Makalah Pancasila (Demo)', due_at: new Date(Date.now() + 3 * 86400000).toISOString(), classes: { name: 'X-A' } }],
          submissions: [],
          schedules: [{ day_of_week: 1, start_time: '07:30:00', subject: 'PPKN', classes: { name: 'X-A' } }],
          grades: [{ students: { full_name: 'User-Demo-Siswa' }, title: 'Ulangan Harian 1', score: 92 }],
          attendanceLogs: [
            { id: 'att-1', student_id: 'demo-stu-1', status: 'hadir', notes: null, scanned_at: new Date(Date.now() - 86400000).toISOString(), students: { full_name: 'User-Demo-Siswa', nisn: '1234567890', class_id: 'demo-class-xa' } },
            { id: 'att-2', student_id: 'demo-stu-1', status: 'alpa', notes: null, scanned_at: new Date(Date.now() - 2 * 86400000).toISOString(), students: { full_name: 'User-Demo-Siswa', nisn: '1234567890', class_id: 'demo-class-xa' } },
            { id: 'att-3', student_id: 'demo-stu-1', status: 'hadir', notes: 'Data lebih dari 7 hari', scanned_at: new Date(Date.now() - 9 * 86400000).toISOString(), students: { full_name: 'User-Demo-Siswa', nisn: '1234567890', class_id: 'demo-class-xa' } },
          ],
          notes: [],
        };
      } else if (state.session.role === 'staff') {
        state.staffData = {
          ...state.staffData,
          settings: { school_name: state.schoolName, attendance_open_time: '06:00', attendance_close_time: '16:00' },
          holidays: [],
          subjects: [{ id: 'sub-1', name: 'PPKN' }],
          classes: [{ id: 'demo-class-xa', name: 'X-A', grade_level: '10' }],
          students: [{ id: 'demo-stu-1', nisn: '1234567890', full_name: 'User-Demo-Siswa', jurusan: 'IPA', is_active: true, classes: { name: 'X-A' } }],
          teachers: [{ id: 'demo-tch-1', nip: '123', full_name: 'User-Demo-STAFF', subject: 'PPKN', is_active: true }],
          allowedEmails: [{ email: 'admin@sman1nusantara.sch.id', full_name: 'Admin Utama Sekolah', role_label: 'Administrator', is_active: true }],
          inquiries: [],
          announcements: DEMO_PUBLIC_ANNOUNCEMENTS,
          recentTokens: [{ actor_type: 'student', identifier: '1234567890', token_code: 'X9K2M4' }],
          parsedExcelRows: state.staffData.parsedExcelRows || [],
          excelTarget: state.staffData.excelTarget || 'students',
        };
      }
      return;
    }
    try {
    if (state.session.role === 'student') {
      const stu = state.session.user;
      const [annRes, schRes, assRes, subRes, grdRes, attRes, exRes] = await Promise.all([
        sb
          .from('announcements')
          .select('id, title, body, published_at, target_class_id, teachers(full_name)')
          .or(stu.class_id ? `target_class_id.is.null,target_class_id.eq.${stu.class_id}` : 'target_class_id.is.null')
          .order('published_at', { ascending: false })
          .limit(20),
        stu.class_id
          ? sb.from('schedules').select('id, subject, day_of_week, start_time, end_time, room, teachers(full_name)').eq('class_id', stu.class_id).order('day_of_week').order('start_time')
          : Promise.resolve({ data: [] }),
        stu.class_id
          ? sb.from('assignments').select('id, subject, title, description, due_at, allow_late, teachers(full_name)').eq('class_id', stu.class_id).order('due_at')
          : Promise.resolve({ data: [] }),
        sb.from('assignment_submissions').select('assignment_id, answer_text, attachment_url, score, feedback, is_late, submitted_at').eq('student_id', stu.id),
        sb.from('grades').select('id, subject, title, score, semester, graded_at').eq('student_id', stu.id).eq('is_released', true).order('graded_at', { ascending: false }),
        sb.from('attendance_records').select('id, status, notes, scanned_at').eq('student_id', stu.id).order('scanned_at', { ascending: false }).limit(60),
        stu.class_id
          ? sb.from('teacher_notes').select('id, note_date, note_time, title, content').eq('class_id', stu.class_id).eq('is_exam_agenda', true).order('note_date')
          : Promise.resolve({ data: [] }),
      ]);
      const subMap = new Map((subRes.data || []).map((s) => [s.assignment_id, s]));
      state.studentData = {
        announcements: annRes.data || [],
        schedules: schRes.data || [],
        assignments: (assRes.data || []).map((a) => ({ ...a, sub: subMap.get(a.id) || null })),
        grades: grdRes.data || [],
        attendance: attRes.data || [],
        examAgendas: exRes.data || [],
      };
    } else if (state.session.role === 'teacher') {
      const tch = state.session.user;
      const cutoff = new Date(Date.now() - 60 * 86400000).toISOString();
      const [clsRes, stuRes, assRes, subRes, schRes, grdRes, attRes, noteRes] = await Promise.all([
        sb.from('classes').select('id, name').order('name'),
        sb.from('students').select('id, nisn, full_name, class_id, classes(name)').eq('is_active', true).order('full_name'),
        sb.from('assignments').select('id, class_id, subject, title, description, due_at, allow_late, classes(name)').eq('teacher_id', tch.id).order('due_at', { ascending: false }),
        sb.from('assignment_submissions').select('id, assignment_id, student_id, answer_text, attachment_url, score, feedback, submitted_at, assignments(title, teacher_id), students(full_name, nisn, classes(name))').order('submitted_at', { ascending: false }),
        sb.from('schedules').select('id, class_id, subject, day_of_week, start_time, end_time, room, classes(name)').eq('teacher_id', tch.id).order('day_of_week').order('start_time'),
        sb.from('grades').select('id, student_id, subject, title, score, semester, is_released, students(full_name, nisn)').eq('teacher_id', tch.id).order('graded_at', { ascending: false }).limit(50),
        sb.from('attendance_records').select('id, student_id, status, notes, scanned_at, students(full_name, nisn, class_id)').gte('scanned_at', cutoff).order('scanned_at', { ascending: false }).limit(500),
        sb.from('teacher_notes').select('id, note_date, note_time, title, content, is_exam_agenda').eq('teacher_id', tch.id).order('note_date'),
      ]);
      state.teacherData = {
        classes: clsRes.data || [],
        students: stuRes.data || [],
        assignments: assRes.data || [],
        submissions: (subRes.data || []).filter((s) => s.assignments?.teacher_id === tch.id),
        schedules: schRes.data || [],
        grades: grdRes.data || [],
        attendanceLogs: attRes.data || [],
        notes: noteRes.data || [],
      };
    } else if (state.session.role === 'staff') {
      const [setRes, holRes, subRes, clsRes, stuRes, tchRes, allowRes, inqRes, annRes, tokRes] = await Promise.all([
        sb.from('school_settings').select('*').eq('id', 1).maybeSingle(),
        sb.from('holidays').select('*').order('holiday_date', { ascending: false }),
        sb.from('subjects').select('*').order('name'),
        sb.from('classes').select('id, name, grade_level').order('name'),
        sb.from('students').select('id, nisn, full_name, class_id, jenjang, tingkat, jurusan, is_active, classes(name)').order('full_name').limit(200),
        sb.from('teachers').select('id, nip, full_name, subject, is_active').order('full_name').limit(200),
        sb.from('staff_allowed_emails').select('*').order('created_at', { ascending: false }),
        sb.from('web_inquiries').select('*').order('created_at', { ascending: false }).limit(30),
        sb.from('announcements').select('id, title, body, published_at, target_class_id, classes(name)').order('published_at', { ascending: false }).limit(25),
        sb.from('activation_tokens').select('*').eq('used', false).order('created_at', { ascending: false }).limit(30),
      ]);
      state.staffData = {
        ...state.staffData,
        settings: setRes.data || null,
        holidays: holRes.data || [],
        subjects: subRes.data || [],
        classes: clsRes.data || [],
        students: stuRes.data || [],
        teachers: tchRes.data || [],
        allowedEmails: allowRes.data || [],
        inquiries: inqRes.data || [],
        announcements: annRes.data || [],
        recentTokens: tokRes.data || [],
      };
    }
    } catch (_) {}
  }

  function getSubjectsForStudent(u, grades, schedules) {
    const jur = String(u?.jurusan || '').toUpperCase();
    const jen = String(u?.jenjang || '').toUpperCase();
    let base = [];
    if (jur.includes('IPA')) {
      base = ['Bahasa Indonesia', 'Bahasa Inggris', 'Matematika', 'Fisika', 'Kimia', 'Biologi', 'PPKN', 'Informatika'];
    } else if (jur.includes('IPS')) {
      base = ['Bahasa Indonesia', 'Bahasa Inggris', 'Matematika', 'Ekonomi', 'Sosiologi', 'Geografi', 'Sejarah', 'PPKN'];
    } else if (jen === 'SD') {
      base = ['Bahasa Indonesia', 'Matematika', 'IPAS', 'PPKN', 'Seni Budaya', 'PJOK', 'Bahasa Inggris'];
    } else {
      base = ['Bahasa Indonesia', 'Bahasa Inggris', 'Matematika', 'IPA', 'IPS', 'PPKN', 'Informatika', 'PJOK'];
    }
    const set = new Set(base);
    (schedules || []).forEach((s) => s.subject && set.add(s.subject));
    (grades || []).forEach((g) => g.subject && set.add(g.subject));
    return Array.from(set);
  }

  function getGradeLetter(score) {
    const n = Number(score);
    if (!Number.isFinite(n) || n <= 0) return '-';
    if (n >= 90) return 'A+';
    if (n >= 85) return 'A';
    if (n >= 80) return 'B+';
    if (n >= 75) return 'B';
    if (n >= 70) return 'C+';
    if (n >= 60) return 'C';
    return 'D';
  }

  function classifyExamBucket(title) {
    const t = String(title || '').toUpperCase();
    if (t.includes('UH 2') || t.includes('ULANGAN HARIAN 2')) return 'uh2';
    if (t.includes('UH') || t.includes('ULANGAN HARIAN') || t.includes('TUGAS')) return 'uh1';
    if (t.includes('UTS') || t.includes('TENGAH SEMESTER')) return 'uts';
    if (t.includes('UAS') || t.includes('PAS') || t.includes('SEMESTER')) return 'uas';
    return 'uh1';
  }

  function renderMiniCalendar(examAgendas) {
    const now = new Date();
    const year = now.getFullYear();
    const month = now.getMonth();
    const monthLabel = new Intl.DateTimeFormat('id-ID', { month: 'long', year: 'numeric' }).format(now);
    const firstDay = (new Date(year, month, 1).getDay() + 6) % 7; // Mon = 0
    const daysInMonth = new Date(year, month + 1, 0).getDate();
    const eventMap = new Map();
    (examAgendas || []).forEach((e) => {
      const d = new Date(e.note_date);
      if (d.getFullYear() === year && d.getMonth() === month) {
        const dayNum = d.getDate();
        const prev = eventMap.get(dayNum) || [];
        prev.push(e.title);
        eventMap.set(dayNum, prev);
      }
    });

    const heads = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min']
      .map((h) => `<div class="srms-cal-head">${h}</div>`)
      .join('');
    let cells = '';
    for (let i = 0; i < firstDay; i++) cells += '<div></div>';
    for (let day = 1; day <= daysInMonth; day++) {
      const isToday = day === now.getDate();
      const events = eventMap.get(day);
      const cls = isToday ? 'is-today' : events ? 'is-event' : '';
      const tip = events ? `title="${esc(events.join(', '))}"` : '';
      cells += `<div class="srms-cal-day ${cls}" ${tip}>${day}</div>`;
    }
    return `
      <div style="font-weight:700; font-size:13.5px; margin-bottom:10px; text-transform:capitalize;">${esc(monthLabel)}</div>
      <div class="srms-cal-grid">${heads}${cells}</div>
      <div class="muted" style="font-size:11.5px; margin-top:10px; display:flex; gap:12px; flex-wrap:wrap;">
        <span><i class="srms-dot" style="background:#2563EB"></i>Hari Ini</span>
        <span><i class="srms-dot" style="background:#F59E0B"></i>Ditandai Guru (${eventMap.size})</span>
      </div>
    `;
  }

  function renderDonutChart(grades) {
    const total = grades.length;
    const exc = grades.filter((g) => Number(g.score) >= 85).length;
    const good = grades.filter((g) => Number(g.score) >= 75 && Number(g.score) < 85).length;
    const avg = grades.filter((g) => Number(g.score) >= 65 && Number(g.score) < 75).length;
    const low = grades.filter((g) => Number(g.score) < 65).length;
    const pct = (n) => (total ? Math.round((n / total) * 100) : 0);
    const overallPct = total ? Math.round(grades.reduce((a, b) => a + Number(b.score || 0), 0) / total) : 0;

    const r = 48;
    const circ = 2 * Math.PI * r;
    const segs = [
      { count: exc, color: '#10B981' },
      { count: good, color: '#2563EB' },
      { count: avg, color: '#F59E0B' },
      { count: low, color: '#EF4444' },
    ];
    let offset = 0;
    const circles = total
      ? segs
          .map((s) => {
            const len = (s.count / total) * circ;
            const el = `<circle cx="63" cy="63" r="${r}" fill="none" stroke="${s.color}" stroke-width="14" stroke-dasharray="${len} ${circ}" stroke-dashoffset="${-offset}" transform="rotate(-90 63 63)" />`;
            offset += len;
            return el;
          })
          .join('')
      : `<circle cx="63" cy="63" r="${r}" fill="none" stroke="#E2E8F0" stroke-width="14" />`;

    return `
      <div class="srms-perf-wrap">
        <svg class="srms-donut-svg" viewBox="0 0 126 126">
          <circle cx="63" cy="63" r="${r}" fill="none" stroke="#F1F5F9" stroke-width="14" />
          ${circles}
          <text x="63" y="60" text-anchor="middle" font-family="Plus Jakarta Sans, sans-serif" font-size="20" font-weight="800" fill="#0F172A">${overallPct}%</text>
          <text x="63" y="76" text-anchor="middle" font-size="10" fill="#64748B">Rata-rata</text>
        </svg>
        <div class="srms-perf-legend">
          <div class="srms-legend-row"><span><i class="srms-dot" style="background:#10B981"></i>Sangat Baik (&ge;85)</span><strong>${pct(exc)}%</strong></div>
          <div class="srms-legend-row"><span><i class="srms-dot" style="background:#2563EB"></i>Baik (75-84)</span><strong>${pct(good)}%</strong></div>
          <div class="srms-legend-row"><span><i class="srms-dot" style="background:#F59E0B"></i>Cukup (65-74)</span><strong>${pct(avg)}%</strong></div>
          <div class="srms-legend-row"><span><i class="srms-dot" style="background:#EF4444"></i>Perlu Perbaikan</span><strong>${pct(low)}%</strong></div>
        </div>
      </div>
    `;
  }

  let realtimeChannel = null;
  function startPortalRealtime() {
    if (!sb || !state.session || state.session.isOfflineDemo || realtimeChannel) return;
    try {
      realtimeChannel = sb
        .channel('portal_akademik_rt')
        .on('postgres_changes', { event: '*', schema: 'public', table: 'grades' }, () => refreshPortalRealtime())
        .on('postgres_changes', { event: '*', schema: 'public', table: 'assignments' }, () => refreshPortalRealtime())
        .on('postgres_changes', { event: '*', schema: 'public', table: 'assignment_submissions' }, () => refreshPortalRealtime())
        .on('postgres_changes', { event: '*', schema: 'public', table: 'attendance_records' }, () => refreshPortalRealtime())
        .on('postgres_changes', { event: '*', schema: 'public', table: 'announcements' }, () => refreshPortalRealtime())
        .on('postgres_changes', { event: '*', schema: 'public', table: 'teacher_notes' }, () => refreshPortalRealtime())
        .subscribe();
    } catch (_) {}
  }

  async function refreshPortalRealtime() {
    if (!state.session) return;
    await loadWorkspaceData();
    renderWorkspace();
  }

  function renderDashboardShell({ card, roleLabel, userTitle, userSub, tabs, bodyHtml, notifCount = 0 }) {
    const activeTabObj = tabs.find((t) => t.id === state.activeWsTab) || tabs[0];
    const initials = (userTitle || 'U').trim().split(/\s+/).slice(0, 2).map((w) => w[0]?.toUpperCase() || '').join('');
    const iconSvg = (id) => {
      const icons = {
        overview: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="3" width="7" height="7"/><rect x="14" y="3" width="7" height="7"/><rect x="14" y="14" width="7" height="7"/><rect x="3" y="14" width="7" height="7"/></svg>',
        subjects: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/></svg>',
        grades: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><line x1="18" y1="20" x2="18" y2="10"/><line x1="12" y1="20" x2="12" y2="4"/><line x1="6" y1="20" x2="6" y2="14"/></svg>',
        tasks: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><polyline points="14 2 14 8 20 8"/></svg>',
        attendance: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="4" width="18" height="18" rx="2"/><line x1="16" y1="2" x2="16" y2="6"/><line x1="8" y1="2" x2="8" y2="6"/><line x1="3" y1="10" x2="21" y2="10"/></svg>',
        schedules: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="12" cy="12" r="10"/><polyline points="12 6 12 12 16 14"/></svg>',
      };
      return icons[id] || icons.overview;
    };

    card.className = 'srms-shell';
    card.innerHTML = `
      <aside class="srms-sidebar">
        <div class="srms-brand-box">
          <img src="banner/logo-sekolah.jpg" alt="Logo" />
          <strong>${esc(state.schoolName)}</strong>
          <small>Portal Akademik</small>
        </div>
        <nav class="srms-nav" aria-label="Menu Dashboard">
          ${tabs
            .map(
              (t) =>
                `<button type="button" class="srms-nav-btn ${state.activeWsTab === t.id ? 'active' : ''}" data-ws-tab="${esc(t.id)}">${iconSvg(t.id)}<span>${esc(t.label)}</span></button>`
            )
            .join('')}
        </nav>
        <div class="srms-sidebar-footer">
          <a href="index.html" class="btn btn-outline btn-sm">Beranda Sekolah</a>
          <button type="button" class="btn btn-danger btn-sm" id="wsLogoutBtn">Keluar</button>
        </div>
      </aside>
      <div class="dash-main">
        <header class="srms-topbar">
          <div class="srms-topbar-left">
            <h1>${esc(activeTabObj ? activeTabObj.label : 'Dashboard')}</h1>
          </div>
          <div class="srms-topbar-right">
            <span class="status-pill ok">Real-Time Aktif</span>
            <div class="srms-user-chip">
              <div class="srms-avatar">${esc(initials)}</div>
              <div>
                <strong>${esc(userTitle)}</strong>
                <small>${esc(userSub)} ${notifCount ? `&bull; ${notifCount} Info` : ''}</small>
              </div>
            </div>
          </div>
        </header>
        <div class="dash-content">${bodyHtml}</div>
      </div>
    `;
  }

  function renderWorkspace() {
    const card = $('portalWorkspaceCard');
    if (!card) return;
    if (!state.session) {
      card.classList.add('hidden');
      return;
    }
    card.classList.remove('hidden');
    startPortalRealtime();

    if (state.session.role === 'student') renderStudentWorkspace(card);
    else if (state.session.role === 'teacher') renderTeacherWorkspace(card);
    else renderStaffWorkspace(card);
  }

  // -------------------------------------------------------------------------
  // 1. PORTAL AKADEMIK SISWA (SRMS DASHBOARD: UH 1 / UTS / SEMESTER + JURUSAN)
  // -------------------------------------------------------------------------
  function renderStudentWorkspace(card) {
    const u = state.session.user;
    const d = state.studentData;
    const subjects = getSubjectsForStudent(u, d.grades, d.schedules);
    const tabs = [
      { id: 'overview', label: 'Dashboard' },
      { id: 'subjects', label: 'Mata Pelajaran' },
      { id: 'grades', label: 'Nilai (UH / UTS / UAS)' },
      { id: 'tasks', label: 'Tugas (Upload File)' },
      { id: 'attendance', label: 'Pantau Absensi' },
      { id: 'schedules', label: 'Jadwal & Kalender' },
    ];

    const grades = d.grades || [];
    const avgScore = grades.length
      ? (grades.reduce((sum, g) => sum + Number(g.score || 0), 0) / grades.length).toFixed(1)
      : '0';
    const doneTasks = (d.assignments || []).filter((a) => Boolean(a.sub)).length;
    const totalTasks = (d.assignments || []).length;
    const attLogs = d.attendance || [];
    const hadirCount = attLogs.filter((r) => r.status === 'hadir' || r.status === 'terlambat').length;
    const hadirDisplay = attLogs.length ? `${Math.round((hadirCount / attLogs.length) * 100)}%` : '-';
    const hadirSub = attLogs.length ? `Kehadiran (${hadirCount}/${attLogs.length})` : 'Kehadiran (-)';

    let bodyHtml = '';
    if (state.activeWsTab === 'overview') {
      bodyHtml = `
        <div class="srms-welcome">
          <div>
            <h2>Selamat Datang, <span class="accent-name">${esc(u.full_name)}</span>!</h2>
            <p>Kelas ${esc(u.class_name || '-')} ${u.jurusan ? `• Jurusan ${esc(u.jurusan)}` : ''} &bull; Wali Kelas: ${esc(u.homeroom_teacher_name || '-')}</p>
          </div>
          <svg width="110" height="72" viewBox="0 0 110 72" fill="none" aria-hidden="true">
            <rect x="14" y="46" width="82" height="14" rx="4" fill="#1D4ED8"/>
            <rect x="22" y="31" width="70" height="14" rx="4" fill="#F59E0B"/>
            <rect x="18" y="16" width="74" height="14" rx="4" fill="#2563EB"/>
          </svg>
        </div>

        <div class="srms-kpi-row">
          <div class="srms-kpi-card">
            <div class="srms-kpi-icon kpi-blue"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><polyline points="14 2 14 8 20 8"/></svg></div>
            <div><strong>${esc(avgScore)}</strong><span>Rata-rata Nilai</span></div>
          </div>
          <div class="srms-kpi-card">
            <div class="srms-kpi-icon kpi-green"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M22 10v6M2 10l10-5 10 5-10 5z"/><path d="M6 12v5c3 3 9 3 12 0v-5"/></svg></div>
            <div><strong>${subjects.length}</strong><span>Mata Pelajaran</span></div>
          </div>
          <div class="srms-kpi-card">
            <div class="srms-kpi-icon kpi-amber"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><polyline points="9 11 12 14 22 4"/><path d="M21 12v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11"/></svg></div>
            <div><strong>${doneTasks}/${totalTasks}</strong><span>Tugas Selesai</span></div>
          </div>
          <div class="srms-kpi-card">
            <div class="srms-kpi-icon kpi-rose"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="4" width="18" height="18" rx="2"/><line x1="16" y1="2" x2="16" y2="6"/><line x1="8" y1="2" x2="8" y2="6"/></svg></div>
            <div><strong>${esc(hadirDisplay)}</strong><span>${esc(hadirSub)}</span></div>
          </div>
        </div>

        <div class="srms-grid-main">
          <div class="srms-card">
            <div class="srms-card-head">
              <h3>Hasil Nilai Terbaru (UH / UTS / Semester)</h3>
              <button type="button" class="text-link" data-ws-tab="grades">Lihat Semua &rarr;</button>
            </div>
            ${
              grades.length === 0
                ? '<p class="muted">Belum ada nilai yang dirilis (0).</p>'
                : `<table class="data-table">
                    <thead><tr><th>Mata Pelajaran</th><th>Jenis</th><th>Predikat</th><th>Skor</th><th>Tanggal</th></tr></thead>
                    <tbody>
                      ${grades
                        .slice(0, 6)
                        .map((g) => {
                          const letter = getGradeLetter(g.score);
                          return `<tr>
                            <td><strong>${esc(g.subject)}</strong></td>
                            <td>${esc(g.title)}</td>
                            <td><span class="status-pill ok">${esc(letter)}</span></td>
                            <td><strong>${esc(g.score)}/100</strong></td>
                            <td class="muted">${esc(formatShortDate(g.graded_at))}</td>
                          </tr>`;
                        })
                        .join('')}
                    </tbody>
                  </table>`
            }
          </div>

          <div class="srms-card">
            <div class="srms-card-head">
              <h3>Papan Pengumuman</h3>
            </div>
            ${
              d.announcements.length === 0
                ? '<p class="muted">Belum ada pengumuman.</p>'
                : d.announcements
                    .slice(0, 4)
                    .map(
                      (a) => `
                  <div class="srms-notice-item">
                    <div class="srms-notice-icon"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9"/></svg></div>
                    <div>
                      <strong style="font-size:13.5px;">${esc(a.title)}</strong>
                      <p class="muted" style="font-size:12.5px; margin-top:2px;">${esc((a.body || '').slice(0, 85))}${(a.body || '').length > 85 ? '...' : ''}</p>
                      <small style="color:#2563EB; font-weight:600;">${esc(formatShortDate(a.published_at))}</small>
                    </div>
                  </div>
                `
                    )
                    .join('')
            }
          </div>
        </div>

        <div class="srms-grid-bottom">
          <div class="srms-card">
            <div class="srms-card-head"><h3>Kalender Akademik</h3></div>
            ${renderMiniCalendar(d.examAgendas)}
          </div>
          <div class="srms-card">
            <div class="srms-card-head"><h3>Akses Cepat</h3></div>
            <div class="srms-quick-grid">
              <button type="button" class="srms-quick-btn" data-ws-tab="grades"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><line x1="18" y1="20" x2="18" y2="10"/><line x1="12" y1="20" x2="12" y2="4"/><line x1="6" y1="20" x2="6" y2="14"/></svg>Nilai Saya</button>
              <button type="button" class="srms-quick-btn" data-ws-tab="subjects"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/></svg>Mapel</button>
              <button type="button" class="srms-quick-btn" data-ws-tab="tasks"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/></svg>Upload Tugas</button>
              <button type="button" class="srms-quick-btn" data-ws-tab="attendance"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="4" width="18" height="18" rx="2"/><line x1="3" y1="10" x2="21" y2="10"/></svg>Absensi</button>
              <button type="button" class="srms-quick-btn" data-ws-tab="schedules"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="12" cy="12" r="10"/><polyline points="12 6 12 12 16 14"/></svg>Jadwal</button>
              <a href="index.html#pengumuman" class="srms-quick-btn"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9"/></svg>Info Publik</a>
            </div>
          </div>
          <div class="srms-card">
            <div class="srms-card-head"><h3>Ringkasan Performa</h3></div>
            ${renderDonutChart(grades)}
          </div>
        </div>
      `;
    } else if (state.activeWsTab === 'subjects') {
      bodyHtml = `
        <div class="srms-card">
          <div class="srms-card-head">
            <h3>Daftar Mata Pelajaran ${u.jurusan ? `(Jurusan ${esc(u.jurusan)})` : ''}</h3>
            <span class="status-pill ok">${subjects.length} Mata Pelajaran</span>
          </div>
          <table class="data-table">
            <thead><tr><th>No</th><th>Mata Pelajaran</th><th>Guru Pengampu</th><th>Jadwal</th></tr></thead>
            <tbody>
              ${subjects
                .map((subj, idx) => {
                  const sch = d.schedules.find((s) => (s.subject || '').toLowerCase() === subj.toLowerCase());
                  return `<tr>
                    <td>${idx + 1}</td>
                    <td><strong>${esc(subj)}</strong></td>
                    <td>${esc(sch?.teachers?.full_name || 'Guru Mapel')}</td>
                    <td>${sch ? `${esc(dayNames[sch.day_of_week] || '')} ${esc((sch.start_time || '').slice(0, 5))}` : '<span class="muted">Sesuai jadwal kelas</span>'}</td>
                  </tr>`;
                })
                .join('')}
            </tbody>
          </table>
        </div>
      `;
    } else if (state.activeWsTab === 'tasks') {
      bodyHtml = d.assignments.length === 0
        ? '<p class="muted">Belum ada tugas untuk kelas Anda.</p>'
        : `
          <div class="stack-form">
            ${d.assignments
              .map((a) => {
                const isDone = Boolean(a.sub);
                return `
                  <div class="ws-panel">
                    <div style="display:flex; justify-content:space-between; gap:10px; flex-wrap:wrap; margin-bottom:8px;">
                      <div>
                        <span class="ws-badge" style="background:#EFF6FF; color:var(--royal); margin-bottom:4px;">${esc(a.subject)}</span>
                        <h3>${esc(a.title)}</h3>
                        <small class="muted">Deadline: ${esc(formatDate(a.due_at))} &bull; Guru: ${esc(a.teachers?.full_name || '-')}</small>
                      </div>
                      <span class="status-pill ${isDone ? 'ok' : 'warn'}">${isDone ? `Dikumpulkan${a.sub.score != null ? ` • Nilai ${a.sub.score}` : ''}` : 'Belum Dikerjakan'}</span>
                    </div>
                    ${a.description ? `<p style="font-size:14px; margin-bottom:10px;">${esc(a.description)}</p>` : ''}
                    ${a.sub?.attachment_url ? `<p style="font-size:13px; margin-bottom:8px;"><strong>File Terkirim:</strong> ${a.sub.attachment_url.startsWith('http') ? `<a href="${esc(a.sub.attachment_url)}" target="_blank" rel="noopener" class="text-link">Lihat / Unduh File</a>` : esc(a.sub.attachment_url)}</p>` : ''}
                    ${a.sub?.feedback ? `<div class="info-banner" style="margin-bottom:10px;"><strong>Feedback Guru:</strong> ${esc(a.sub.feedback)}</div>` : ''}
                    <form class="student-submit-form" data-ass-id="${esc(a.id)}" data-due-at="${esc(a.due_at)}">
                      <div class="input-with-btn">
                        <input type="file" class="stu-file-input" required />
                        <button type="submit" class="btn btn-primary btn-sm">${isDone ? 'Upload Ulang File' : 'Upload File Tugas'}</button>
                      </div>
                    </form>
                  </div>
                `;
              })
              .join('')}
          </div>
        `;
    } else if (state.activeWsTab === 'grades') {
      const matrixRows = subjects.map((subj) => {
        const sg = grades.filter((g) => (g.subject || '').toLowerCase() === subj.toLowerCase());
        const pick = (bucket) => {
          const found = sg.find((g) => classifyExamBucket(g.title) === bucket);
          return found ? Number(found.score) : 0;
        };
        const uh1 = pick('uh1');
        const uh2 = pick('uh2');
        const uts = pick('uts');
        const uas = pick('uas');
        const nonZero = [uh1, uh2, uts, uas].filter((v) => v > 0);
        const avg = nonZero.length ? (nonZero.reduce((a, b) => a + b, 0) / nonZero.length).toFixed(1) : '0';
        return { subj, uh1, uh2, uts, uas, avg, letter: getGradeLetter(avg) };
      });
      bodyHtml = `
        <div class="srms-card">
          <div class="srms-card-head">
            <h3>Matriks Nilai Akademik (UH 1 • UH 2 • UTS • UAS / Semester)</h3>
            <span class="muted" style="font-size:12.5px;">Nilai kosong tampil 0</span>
          </div>
          <table class="data-table">
            <thead>
              <tr><th>Mata Pelajaran</th><th>UH 1</th><th>UH 2</th><th>UTS</th><th>UAS / Semester</th><th>Rata-rata</th><th>Predikat</th></tr>
            </thead>
            <tbody>
              ${matrixRows
                .map(
                  (r) => `<tr>
                    <td><strong>${esc(r.subj)}</strong></td>
                    <td>${r.uh1}</td>
                    <td>${r.uh2}</td>
                    <td>${r.uts}</td>
                    <td>${r.uas}</td>
                    <td><strong>${r.avg}</strong></td>
                    <td><span class="status-pill ${r.letter === '-' ? '' : 'ok'}">${esc(r.letter)}</span></td>
                  </tr>`
                )
                .join('')}
            </tbody>
          </table>
        </div>
      `;
    } else if (state.activeWsTab === 'schedules') {
      bodyHtml = `
        <div class="ws-grid-2">
          <div class="ws-panel">
            <h3>Jadwal Pelajaran Kelas</h3>
            ${
              d.schedules.length === 0
                ? '<p class="muted">Belum ada jadwal.</p>'
                : `<table class="data-table">
                    <thead><tr><th>Hari</th><th>Jam</th><th>Mapel</th><th>Ruang</th></tr></thead>
                    <tbody>
                      ${d.schedules.map((s) => `<tr><td>${esc(dayNames[s.day_of_week] || s.day_of_week)}</td><td>${esc((s.start_time || '').slice(0, 5))} - ${esc((s.end_time || '').slice(0, 5))}</td><td><strong>${esc(s.subject)}</strong></td><td>${esc(s.room || '-')}</td></tr>`).join('')}
                    </tbody>
                  </table>`
            }
          </div>
          <div class="ws-panel">
            <h3>Agenda Ujian Kelas</h3>
            ${
              d.examAgendas.length === 0
                ? '<p class="muted">Belum ada agenda ujian.</p>'
                : d.examAgendas.map((ex) => `<div style="padding:8px 0; border-bottom:1px solid var(--border);"><strong>${esc(ex.title)}</strong><div class="muted" style="font-size:12.5px;">${esc(ex.note_date)} ${ex.note_time || ''}</div></div>`).join('')
            }
          </div>
        </div>
      `;
    } else if (state.activeWsTab === 'attendance') {
      const logs = d.attendance || [];
      const countStatus = (st) => logs.filter((r) => r.status === st).length;
      const pillClass = (st) => (st === 'hadir' ? 'ok' : st === 'alpa' ? 'danger' : 'warn');
      bodyHtml = `
        <div class="att-summary-grid">
          <div class="att-stat-card"><strong>${countStatus('hadir')}</strong><span>Hadir</span></div>
          <div class="att-stat-card"><strong>${countStatus('terlambat')}</strong><span>Terlambat</span></div>
          <div class="att-stat-card"><strong>${countStatus('izin')}</strong><span>Izin</span></div>
          <div class="att-stat-card"><strong>${countStatus('sakit')}</strong><span>Sakit</span></div>
          <div class="att-stat-card"><strong>${countStatus('alpa')}</strong><span>Alpa / Tidak Hadir</span></div>
        </div>
        <div class="ws-panel">
          <h3>Riwayat Kehadiran Anda</h3>
          ${
            logs.length === 0
              ? '<p class="muted">Belum ada catatan absensi.</p>'
              : `<table class="data-table">
                  <thead><tr><th>Tanggal &amp; Waktu</th><th>Status</th><th>Catatan</th></tr></thead>
                  <tbody>
                    ${logs
                      .map(
                        (r) => `<tr><td>${esc(formatDate(r.scanned_at))}</td><td><span class="status-pill ${pillClass(r.status)}">${esc(String(r.status).toUpperCase())}</span></td><td>${esc(r.notes || '-')}</td></tr>`
                      )
                      .join('')}
                  </tbody>
                </table>`
          }
        </div>
      `;
    }

    renderDashboardShell({
      card,
      roleLabel: 'Portal Akademik Siswa',
      userTitle: u.full_name,
      userSub: `NISN ${u.nisn} • Kelas ${u.class_name || '-'}`,
      tabs,
      bodyHtml,
    });
    bindWorkspaceEvents();
  }

  // -------------------------------------------------------------------------
  // 2. PORTAL PENGAJAR / GURU (AKADEMIK + KOREKSI ABSENSI WALI KELAS 7 HARI)
  // -------------------------------------------------------------------------
  function renderTeacherWorkspace(card) {
    const u = state.session.user;
    const d = state.teacherData;
    const tabs = [
      { id: 'overview', label: 'Buat & Kelola Tugas' },
      { id: 'submissions', label: 'Nilai Jawaban Siswa' },
      { id: 'grades', label: 'Input & Rilis Nilai' },
      { id: 'schedules', label: 'Jadwal & Pengumuman Kelas' },
      { id: 'attendance', label: 'Absensi Wali Kelas' },
    ];

    let bodyHtml = '';
    if (state.activeWsTab === 'overview') {
      bodyHtml = `
        <div class="ws-grid-2">
          <div class="ws-panel">
            <h3>Buat Tugas Baru</h3>
            <form id="teacherCreateTaskForm" class="stack-form">
              <div class="field">
                <label for="tchTaskClass">Kelas Target *</label>
                <select id="tchTaskClass" required>
                  ${d.classes.map((c) => `<option value="${esc(c.id)}">${esc(c.name)}</option>`).join('')}
                </select>
              </div>
              <div class="field">
                <label for="tchTaskTitle">Judul Tugas *</label>
                <input type="text" id="tchTaskTitle" required placeholder="Contoh: Latihan Bab 3" />
              </div>
              <div class="field">
                <label for="tchTaskDue">Batas Waktu (Deadline) *</label>
                <input type="datetime-local" id="tchTaskDue" required />
              </div>
              <div class="field">
                <label for="tchTaskDesc">Instruksi Tugas</label>
                <textarea id="tchTaskDesc" rows="3" placeholder="Instruksi pengerjaan tugas..."></textarea>
              </div>
              <button type="submit" class="btn btn-primary">Terbitkan Tugas</button>
            </form>
          </div>
          <div class="ws-panel">
            <h3>Daftar Tugas Anda (${d.assignments.length})</h3>
            ${
              d.assignments.length === 0
                ? '<p class="muted">Belum ada tugas yang dibuat.</p>'
                : d.assignments
                    .slice(0, 10)
                    .map(
                      (a) => `
                  <div style="padding:8px 0; border-bottom:1px solid var(--border);">
                    <strong>${esc(a.title)}</strong>
                    <div class="muted" style="font-size:12.5px;">Kelas ${esc(a.classes?.name || '-')} &bull; Deadline ${esc(formatDate(a.due_at))}</div>
                  </div>
                `
                    )
                    .join('')
            }
          </div>
        </div>
      `;
    } else if (state.activeWsTab === 'submissions') {
      bodyHtml = d.submissions.length === 0
        ? '<p class="muted">Belum ada pengumpulan jawaban dari siswa.</p>'
        : `
          <div class="stack-form">
            ${d.submissions
              .slice(0, 20)
              .map(
                (s) => `
              <div class="ws-panel">
                <div style="display:flex; justify-content:space-between; gap:10px; flex-wrap:wrap;">
                  <div>
                    <strong>${esc(s.students?.full_name || '-')}</strong> (${esc(s.students?.classes?.name || '-')})
                    <div class="muted" style="font-size:12.5px;">Tugas: ${esc(s.assignments?.title || '-')} &bull; ${esc(formatDate(s.submitted_at))}</div>
                  </div>
                  <span class="status-pill ${s.score != null ? 'ok' : 'warn'}">${s.score != null ? `Nilai: ${s.score}` : 'Belum Dinilai'}</span>
                </div>
                <p style="margin:8px 0; font-size:14px;">
                  <strong>File / Jawaban:</strong>
                  ${s.attachment_url
                    ? (s.attachment_url.startsWith('http')
                        ? `<a href="${esc(s.attachment_url)}" target="_blank" rel="noopener" class="text-link">Unduh File Siswa</a>`
                        : esc(s.attachment_url))
                    : esc(s.answer_text || '-')}
                </p>
                <form class="teacher-grade-sub-form" data-sub-id="${esc(s.id)}">
                  <div class="input-with-btn">
                    <input type="number" min="0" max="100" step="0.5" class="tch-sub-score" value="${esc(s.score ?? '')}" placeholder="Nilai (0-100)" style="max-width:130px;" required />
                    <input type="text" class="tch-sub-fb" value="${esc(s.feedback || '')}" placeholder="Feedback untuk siswa..." />
                    <button type="submit" class="btn btn-primary btn-sm">Simpan Nilai</button>
                  </div>
                </form>
              </div>
            `
              )
              .join('')}
          </div>
        `;
    } else if (state.activeWsTab === 'grades') {
      bodyHtml = `
        <div class="ws-grid-2">
          <div class="ws-panel">
            <h3>Input &amp; Rilis Nilai Siswa</h3>
            <form id="teacherQuickGradeForm" class="stack-form">
              <div class="field">
                <label for="tchGradeStudent">Pilih Siswa *</label>
                <select id="tchGradeStudent" required>
                  ${d.students.map((st) => `<option value="${esc(st.id)}">${esc(st.full_name)} (${esc(st.classes?.name || '-')})</option>`).join('')}
                </select>
              </div>
              <div class="field">
                <label for="tchGradeTitle">Jenis Penilaian *</label>
                <select id="tchGradeTitle" required>
                  <option value="UH 1">UH 1 (Ulangan Harian 1)</option>
                  <option value="UH 2">UH 2 (Ulangan Harian 2)</option>
                  <option value="UTS">UTS (Tengah Semester)</option>
                  <option value="UAS / Semester">UAS / Semester</option>
                </select>
              </div>
              <div class="field">
                <label for="tchGradeScore">Nilai (0 - 100) *</label>
                <input type="number" id="tchGradeScore" min="0" max="100" step="0.5" required placeholder="88" />
              </div>
              <button type="submit" class="btn btn-primary">Simpan &amp; Rilis ke Siswa</button>
            </form>
          </div>
          <div class="ws-panel">
            <h3>Riwayat Nilai yang Anda Input</h3>
            <table class="data-table">
              <thead><tr><th>Siswa</th><th>Penilaian</th><th>Nilai</th></tr></thead>
              <tbody>
                ${d.grades.slice(0, 15).map((g) => `<tr><td>${esc(g.students?.full_name || '-')}</td><td>${esc(g.title)}</td><td><strong>${esc(g.score)}</strong></td></tr>`).join('')}
              </tbody>
            </table>
          </div>
        </div>
      `;
    } else if (state.activeWsTab === 'schedules') {
      bodyHtml = `
        <div class="ws-grid-2">
          <div class="ws-panel">
            <h3>Jadwal Mengajar Anda</h3>
            ${
              d.schedules.length === 0
                ? '<p class="muted">Belum ada jadwal mengajar.</p>'
                : `<table class="data-table">
                    <thead><tr><th>Hari</th><th>Jam</th><th>Kelas</th><th>Mapel</th></tr></thead>
                    <tbody>
                      ${d.schedules.map((s) => `<tr><td>${esc(dayNames[s.day_of_week] || s.day_of_week)}</td><td>${esc((s.start_time || '').slice(0, 5))}</td><td>${esc(s.classes?.name || '-')}</td><td>${esc(s.subject)}</td></tr>`).join('')}
                    </tbody>
                  </table>`
            }
          </div>
          <div class="ws-panel">
            <h3>Tandai Kalender Akademik Murid</h3>
            <form id="teacherMarkCalForm" class="stack-form" style="margin-bottom:18px;">
              <div class="field">
                <label for="tchCalClass">Kelas Murid *</label>
                <select id="tchCalClass" required>
                  ${d.classes.map((c) => `<option value="${esc(c.id)}">${esc(c.name)}</option>`).join('')}
                </select>
              </div>
              <div class="field">
                <label for="tchCalDate">Tanggal *</label>
                <input type="date" id="tchCalDate" required />
              </div>
              <div class="field">
                <label for="tchCalTitle">Judul Agenda / Ujian *</label>
                <input type="text" id="tchCalTitle" required placeholder="Contoh: UTS / Ulangan Harian 1" />
              </div>
              <div class="field">
                <label for="tchCalContent">Catatan (Opsional)</label>
                <input type="text" id="tchCalContent" placeholder="Materi bab 1-3..." />
              </div>
              <button type="submit" class="btn btn-primary">Tandai di Kalender Murid</button>
            </form>

            <h3>Kirim Pengumuman ke Kelas</h3>
            <form id="teacherAnnForm" class="stack-form">
              <div class="field">
                <label for="tchAnnClass">Kelas Tujuan *</label>
                <select id="tchAnnClass" required>
                  ${d.classes.map((c) => `<option value="${esc(c.id)}">${esc(c.name)}</option>`).join('')}
                </select>
              </div>
              <div class="field">
                <label for="tchAnnTitle">Judul Pengumuman *</label>
                <input type="text" id="tchAnnTitle" required placeholder="Pengumuman kelas..." />
              </div>
              <div class="field">
                <label for="tchAnnBody">Isi Pengumuman *</label>
                <textarea id="tchAnnBody" rows="3" required></textarea>
              </div>
              <button type="submit" class="btn btn-primary">Kirim Pengumuman</button>
            </form>
          </div>
        </div>
      `;
    } else if (state.activeWsTab === 'attendance') {
      if (!u.homeroom_class_id) {
        bodyHtml = `
          <div class="ws-panel">
            <h3>Akses Khusus Wali Kelas</h3>
            <p class="muted" style="margin-top:6px;">
              Anda terdaftar sebagai Guru Mapel (${esc(u.subject)}) dan bukan Wali Kelas.
              Data serta koreksi absensi siswa hanya dapat diakses oleh Wali Kelas untuk kelas walinya masing-masing.
            </p>
          </div>
        `;
      } else {
        const classStudents = d.students.filter((st) => st.class_id === u.homeroom_class_id);
        const classLogs = d.attendanceLogs.filter((l) => l.students?.class_id === u.homeroom_class_id);
        const nowMs = Date.now();
        const isLocked = (iso) => nowMs - new Date(iso).getTime() > 7 * 86400000;
        const statuses = ['hadir', 'terlambat', 'izin', 'sakit', 'alpa'];

        bodyHtml = `
          <div class="stack-form">
            <div class="ws-panel">
              <h3>Rekap Absensi Kelas ${esc(u.homeroom_class_name || '')} (60 Hari Terakhir)</h3>
              ${
                classStudents.length === 0
                  ? '<p class="muted">Belum ada siswa di kelas wali Anda.</p>'
                  : `<table class="data-table">
                      <thead><tr><th>Nama Siswa</th><th>NISN</th><th>Hadir</th><th>Terlambat</th><th>Izin</th><th>Sakit</th><th>Alpa</th></tr></thead>
                      <tbody>
                        ${classStudents
                          .map((st) => {
                            const sLogs = classLogs.filter((l) => l.student_id === st.id);
                            const cnt = (s) => sLogs.filter((l) => l.status === s).length;
                            return `<tr>
                              <td><strong>${esc(st.full_name)}</strong></td>
                              <td>${esc(st.nisn)}</td>
                              <td>${cnt('hadir')}</td>
                              <td>${cnt('terlambat')}</td>
                              <td>${cnt('izin')}</td>
                              <td>${cnt('sakit')}</td>
                              <td><strong>${cnt('alpa')}</strong></td>
                            </tr>`;
                          })
                          .join('')}
                      </tbody>
                    </table>`
              }
            </div>

            <div class="ws-panel">
              <h3>Koreksi Absensi Wali Kelas (Maksimal 7 Hari Sebelum Terkunci)</h3>
              <p class="muted" style="margin-bottom:12px;">Hanya menampilkan absensi kelas <strong>${esc(u.homeroom_class_name || '')}</strong>. Data lebih dari 7 hari otomatis terkunci.</p>
              ${
                classLogs.length === 0
                  ? '<p class="muted">Belum ada catatan absensi di kelas ini.</p>'
                  : `<table class="data-table">
                      <thead><tr><th>Waktu</th><th>Siswa</th><th>Status</th><th>Ubah Status &amp; Alasan Wajib</th></tr></thead>
                      <tbody>
                        ${classLogs
                          .slice(0, 40)
                          .map((r) => {
                            const locked = isLocked(r.scanned_at);
                            const pill = r.status === 'hadir' ? 'ok' : r.status === 'alpa' ? 'danger' : 'warn';
                            return `
                              <tr>
                                <td>${esc(formatDate(r.scanned_at))}</td>
                                <td><strong>${esc(r.students?.full_name || '-')}</strong><br><small class="muted">${esc(r.students?.nisn || '')}</small></td>
                                <td><span class="status-pill ${pill}">${esc(String(r.status).toUpperCase())}</span>${r.notes ? `<br><small class="muted">${esc(r.notes)}</small>` : ''}</td>
                                <td>
                                  ${
                                    locked
                                      ? '<span class="status-pill danger">Terkunci (&gt;7 hari)</span>'
                                      : `<form class="teacher-correct-att-form" data-att-id="${esc(r.id)}" style="display:flex; gap:6px; flex-wrap:wrap;">
                                          <select class="att-status-select" style="padding:6px 8px; border:1px solid var(--border); border-radius:6px;">
                                            ${statuses.map((st) => `<option value="${st}" ${r.status === st ? 'selected' : ''}>${st.toUpperCase()}</option>`).join('')}
                                          </select>
                                          <input type="text" class="att-reason-input" value="${esc(r.notes || '')}" placeholder="Alasan koreksi wajib..." required style="padding:6px 8px; border:1px solid var(--border); border-radius:6px; min-width:160px;" />
                                          <button type="submit" class="btn btn-primary btn-sm">Simpan</button>
                                        </form>`
                                  }
                                </td>
                              </tr>
                            `;
                          })
                          .join('')}
                      </tbody>
                    </table>`
              }
            </div>
          </div>
        `;
      }
    }

    renderDashboardShell({
      card,
      roleLabel: `Portal Pengajar • ${u.subject}${u.homeroom_class_name ? ` • Wali ${u.homeroom_class_name}` : ''}`,
      userTitle: u.full_name,
      userSub: `NIP/NIY ${u.nip}`,
      tabs,
      bodyHtml,
    });
    bindWorkspaceEvents();
  }

  // -------------------------------------------------------------------------
  // 3. PORTAL STAFF SEKOLAH (SEMUA FUNGSI ADMIN + UPLOAD EXCEL + UBUNTU SCANNER)
  // -------------------------------------------------------------------------
  function parseStaffExcelSheet(ws, target) {
    if (!window.XLSX) return [];
    const matrix = window.XLSX.utils.sheet_to_json(ws, { header: 1, defval: '' });
    if (matrix.length >= 4) {
      const row1 = (matrix[0] || []).map((v) => String(v || '').trim());
      const row2 = (matrix[1] || []).map((v) => String(v || '').trim());
      const isMulti = row1.includes('Data Siswa') || row2.includes('SD') || row2.includes('Pegawai dan Pengajar');
      if (isMulti) {
        const cleanVal = (v) => {
          const s = String(v ?? '').trim();
          return !s || s === '#VALUE!' || s.toUpperCase() === 'N/A' ? '' : s;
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
              const tingkat = cleanVal(row[b.col + 3]);
              const class_name = cleanVal(row[b.col + 4]) || `${b.jenjang}-${tingkat || 'Umum'}`;
              const jurusan = cleanVal(row[b.col + 5]);
              results.push({
                nisn,
                full_name,
                jenjang: b.jenjang,
                tingkat,
                class_name,
                jurusan,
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
            const subject = cleanVal(row[col + 3]) || 'Umum';
            const waliFlag = cleanVal(row[col + 4]);
            const kelas = cleanVal(row[col + 5]);
            results.push({
              nip,
              full_name,
              subject,
              homeroom_class_name: waliFlag && kelas ? kelas : (kelas || null),
              pin: '123456',
            });
          }
        }
        return results;
      }
    }

    const flat = window.XLSX.utils.sheet_to_json(ws, { defval: '' });
    if (target === 'students') {
      return flat
        .map((r) => ({
          nisn: String(r.nisn || r.NISN || '').trim(),
          full_name: String(r.full_name || r.nama || r.Nama || '').trim(),
          class_name: String(r.class_name || r.kelas || r.Kelas || '').trim(),
          jenjang: String(r.jenjang || r.Jenjang || '').trim(),
          tingkat: String(r.tingkat || r.Tingkat || '').trim(),
          jurusan: String(r.jurusan || r.Jurusan || '').trim(),
          pin: String(r.pin || r.PIN || '123456').trim(),
        }))
        .filter((r) => r.nisn && r.full_name);
    }
    return flat
      .map((r) => ({
        nip: String(r.nip || r.NIP || r['Nomor Pegawai'] || '').trim(),
        full_name: String(r.full_name || r.nama || r.Nama || '').trim(),
        subject: String(r.subject || r.mapel || r['Mata Pelajaran'] || 'Umum').trim(),
        homeroom_class_name: String(r.homeroom_class_name || r.wali_kelas || '').trim() || null,
        pin: String(r.pin || r.PIN || '123456').trim(),
      }))
      .filter((r) => r.nip && r.full_name);
  }

  function renderStaffWorkspace(card) {
    const u = state.session.user;
    const raw = state.staffData || {};
    const d = {
      settings: raw.settings || null,
      holidays: raw.holidays || [],
      subjects: raw.subjects || [],
      classes: raw.classes || [],
      students: raw.students || [],
      teachers: raw.teachers || [],
      allowedEmails: raw.allowedEmails || [],
      inquiries: raw.inquiries || [],
      announcements: raw.announcements || [],
      recentTokens: raw.recentTokens || [],
      parsedExcelRows: raw.parsedExcelRows || [],
      excelTarget: raw.excelTarget || 'students',
    };
    const tabs = [
      { id: 'overview', label: 'Ringkasan & Scanner Ubuntu' },
      { id: 'excel', label: 'Upload Data Excel' },
      { id: 'data', label: 'Data Siswa, Guru & Kelas' },
      { id: 'settings', label: 'Pengaturan & Hari Libur' },
      { id: 'tokens', label: 'Kode Aktivasi (6 Karakter)' },
      { id: 'announcements', label: 'Kelola Pengumuman' },
      { id: 'allowlist', label: 'Email Staff Diizinkan' },
    ];

    let bodyHtml = '';
    if (state.activeWsTab === 'overview') {
      bodyHtml = `
        <div class="srms-kpi-row">
          <div class="srms-kpi-card"><div class="srms-kpi-icon kpi-blue"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/></svg></div><div><strong>${d.students.length}</strong><span>Data Siswa</span></div></div>
          <div class="srms-kpi-card"><div class="srms-kpi-icon kpi-green"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M22 10v6M2 10l10-5 10 5-10 5z"/></svg></div><div><strong>${d.teachers.length}</strong><span>Data Guru</span></div></div>
          <div class="srms-kpi-card"><div class="srms-kpi-icon kpi-amber"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="3" width="18" height="18" rx="2"/></svg></div><div><strong>${d.classes.length}</strong><span>Kelas</span></div></div>
          <div class="srms-kpi-card"><div class="srms-kpi-icon kpi-rose"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9"/></svg></div><div><strong>${d.announcements.length}</strong><span>Pengumuman</span></div></div>
        </div>
        <div class="ws-grid-2">
          <div class="ws-panel">
            <h3>Server Scanner Standby (Ubuntu Linux)</h3>
            <p class="muted" style="margin-bottom:12px;">
              Scanner absensi berjalan standby 24 jam di server Ubuntu Linux Anda agar murid dan guru tinggal scan tanpa perlu membuka tab atau login lagi.
            </p>
            <div style="display:flex; gap:10px; flex-wrap:wrap;">
              <a href="scanner.html" target="_blank" rel="noopener" class="btn btn-primary btn-sm">Buka Scanner Lokal (scanner.html)</a>
              <a href="${esc(cfg.UBUNTU_SCANNER_URL || 'scanner.html')}" target="_blank" rel="noopener" class="btn btn-outline btn-sm">Buka Scanner Server Ubuntu</a>
            </div>
            <p class="field-hint" style="margin-top:10px;">Ganti <code>UBUNTU_SCANNER_URL</code> di <code>js/config.js</code> dengan IP/domain server Ubuntu Anda.</p>
          </div>
          <div class="ws-panel">
            <h3>Status Pengaturan Sekolah</h3>
            <p><strong>Nama Sekolah:</strong> ${esc(d.settings?.school_name || state.schoolName)}</p>
            <p><strong>Jam Absensi:</strong> ${esc((d.settings?.attendance_open_time || '00:00').slice(0, 5))} - ${esc((d.settings?.attendance_close_time || '23:59').slice(0, 5))}</p>
            <p><strong>Kode Aktivasi Belum Terpakai:</strong> ${d.recentTokens.length}</p>
            <p><strong>Email Staff Aktif:</strong> ${d.allowedEmails.filter((e) => e.is_active).length}</p>
          </div>
        </div>
      `;
    } else if (state.activeWsTab === 'excel') {
      const preview = d.parsedExcelRows || [];
      bodyHtml = `
        <div class="srms-card">
          <div class="srms-card-head">
            <h3>Upload Data Murid &amp; Pengajar (Format data murid.xlsx)</h3>
          </div>
          <p class="muted" style="margin-bottom:14px;">
            Mendukung langsung format multi-kolom <strong>Format data murid.xlsx</strong> (SD, SMP, SMA, Pegawai &amp; Pengajar) maupun Excel datar standar.
          </p>
          <div style="display:flex; gap:12px; flex-wrap:wrap; align-items:end; margin-bottom:16px;">
            <div class="field" style="min-width:200px;">
              <label for="staffExcelTarget">Target Import</label>
              <select id="staffExcelTarget">
                <option value="students" ${d.excelTarget === 'students' ? 'selected' : ''}>Data Siswa (SD / SMP / SMA)</option>
                <option value="teachers" ${d.excelTarget === 'teachers' ? 'selected' : ''}>Data Pegawai &amp; Pengajar</option>
              </select>
            </div>
            <div class="field">
              <label for="staffExcelFile">Pilih File Excel (.xlsx / .xls)</label>
              <input type="file" id="staffExcelFile" accept=".xlsx,.xls,.csv" />
            </div>
            <button type="button" id="staffImportExcelBtn" class="btn btn-primary" ${preview.length ? '' : 'disabled'}>Import ${preview.length} Baris ke Supabase</button>
          </div>
          <div id="staffExcelStatus" class="form-alert hidden"></div>
          ${
            preview.length === 0
              ? '<p class="muted">Belum ada file Excel yang dimuat.</p>'
              : `<table class="data-table">
                  <thead><tr>${Object.keys(preview[0]).map((k) => `<th>${esc(k)}</th>`).join('')}</tr></thead>
                  <tbody>${preview.slice(0, 30).map((r) => `<tr>${Object.values(r).map((v) => `<td>${esc(v)}</td>`).join('')}</tr>`).join('')}</tbody>
                </table>`
          }
        </div>
      `;
    } else if (state.activeWsTab === 'data') {
      bodyHtml = `
        <div class="ws-grid-2">
          <div class="ws-panel">
            <h3>Tambah Kelas / Mata Pelajaran</h3>
            <form id="staffAddClassForm" class="stack-form" style="margin-bottom:16px;">
              <div class="input-with-btn">
                <input type="text" id="newClassName" required placeholder="Nama Kelas (misal: X-A)" />
                <input type="text" id="newClassGrade" required placeholder="Tingkat (10)" style="max-width:100px;" />
                <button type="submit" class="btn btn-primary btn-sm">Tambah Kelas</button>
              </div>
            </form>
            <form id="staffAddSubjectForm" class="stack-form" style="margin-bottom:16px;">
              <div class="input-with-btn">
                <input type="text" id="newSubjectName" required placeholder="Nama Mata Pelajaran Baru" />
                <button type="submit" class="btn btn-outline btn-sm">Tambah Mapel</button>
              </div>
            </form>
            <h3>Daftar Siswa (${d.students.length})</h3>
            <table class="data-table">
              <thead><tr><th>NISN</th><th>Nama</th><th>Kelas / Jurusan</th><th>Status</th></tr></thead>
              <tbody>
                ${d.students.slice(0, 25).map((s) => `<tr><td>${esc(s.nisn)}</td><td><strong>${esc(s.full_name)}</strong></td><td>${esc(s.classes?.name || '-')} ${s.jurusan ? `(${esc(s.jurusan)})` : ''}</td><td><span class="status-pill ${s.is_active ? 'ok' : 'warn'}">${s.is_active ? 'Aktif' : 'Nonaktif'}</span></td></tr>`).join('')}
              </tbody>
            </table>
          </div>
          <div class="ws-panel">
            <h3>Daftar Guru &amp; Pengajar (${d.teachers.length})</h3>
            <table class="data-table">
              <thead><tr><th>NIP/NIY</th><th>Nama</th><th>Mapel</th><th>Status</th></tr></thead>
              <tbody>
                ${d.teachers.slice(0, 25).map((t) => `<tr><td>${esc(t.nip)}</td><td><strong>${esc(t.full_name)}</strong></td><td>${esc(t.subject)}</td><td><span class="status-pill ${t.is_active ? 'ok' : 'warn'}">${t.is_active ? 'Aktif' : 'Nonaktif'}</span></td></tr>`).join('')}
              </tbody>
            </table>
          </div>
        </div>
      `;
    } else if (state.activeWsTab === 'settings') {
      bodyHtml = `
        <div class="ws-grid-2">
          <div class="ws-panel">
            <h3>Pengaturan Sekolah</h3>
            <form id="staffSettingsForm" class="stack-form">
              <div class="field">
                <label for="setSchoolName">Nama Sekolah</label>
                <input type="text" id="setSchoolName" value="${esc(d.settings?.school_name || state.schoolName)}" required />
              </div>
              <div class="field">
                <label for="setOpenTime">Jam Buka Absensi</label>
                <input type="time" id="setOpenTime" value="${esc((d.settings?.attendance_open_time || '06:00').slice(0, 5))}" required />
              </div>
              <div class="field">
                <label for="setCloseTime">Jam Tutup Absensi</label>
                <input type="time" id="setCloseTime" value="${esc((d.settings?.attendance_close_time || '16:00').slice(0, 5))}" required />
              </div>
              <button type="submit" class="btn btn-primary">Simpan Pengaturan</button>
            </form>
          </div>
          <div class="ws-panel">
            <h3>Hari Libur Sekolah</h3>
            <form id="staffAddHolidayForm" class="stack-form" style="margin-bottom:14px;">
              <div class="input-with-btn">
                <input type="date" id="holDateInput" required />
                <input type="text" id="holDescInput" required placeholder="Keterangan libur..." />
                <button type="submit" class="btn btn-primary btn-sm">Tambah</button>
              </div>
            </form>
            ${
              d.holidays.length === 0
                ? '<p class="muted">Belum ada hari libur.</p>'
                : d.holidays.map((h) => `<div style="display:flex; justify-content:space-between; padding:8px 0; border-bottom:1px solid var(--border);"><span><strong>${esc(h.holiday_date)}</strong> — ${esc(h.description)}</span><button type="button" class="btn btn-outline btn-sm" data-del-hol="${esc(h.id)}">Hapus</button></div>`).join('')
            }
          </div>
        </div>
      `;
    } else if (state.activeWsTab === 'tokens') {
      bodyHtml = `
        <div class="ws-grid-2">
          <div class="ws-panel">
            <h3>Buat Kode Aktivasi 6 Karakter (Sekali Pakai)</h3>
            <form id="staffGenTokenForm" class="stack-form">
              <div class="field">
                <label for="tokActorType">Jenis Akun *</label>
                <select id="tokActorType">
                  <option value="student">Siswa (Pakai NISN)</option>
                  <option value="teacher">Pengajar / Guru (Pakai NIP/NIY)</option>
                </select>
              </div>
              <div class="field">
                <label for="tokIdentifier">NISN atau Nomor Karyawan (NIP/NIY) *</label>
                <input type="text" id="tokIdentifier" required placeholder="Masukkan NISN siswa atau NIP guru" />
              </div>
              <div id="genTokenResult" class="form-alert hidden"></div>
              <button type="submit" class="btn btn-primary">Generate Kode 6 Karakter</button>
            </form>
          </div>
          <div class="ws-panel">
            <h3>Kode Aktivasi Aktif (Belum Terpakai)</h3>
            ${
              d.recentTokens.length === 0
                ? '<p class="muted">Belum ada kode aktivasi yang belum terpakai.</p>'
                : `<table class="data-table">
                    <thead><tr><th>Tipe</th><th>NISN / NIP</th><th>Kode</th></tr></thead>
                    <tbody>
                      ${d.recentTokens.map((t) => `<tr><td>${esc(t.actor_type === 'teacher' ? 'Pengajar' : 'Siswa')}</td><td>${esc(t.identifier)}</td><td><strong style="letter-spacing:2px; color:var(--royal-bright);">${esc(t.token_code)}</strong></td></tr>`).join('')}
                    </tbody>
                  </table>`
            }
          </div>
        </div>
      `;
    } else if (state.activeWsTab === 'announcements') {
      bodyHtml = `
        <div class="ws-grid-2">
          <div class="ws-panel">
            <h3>Terbitkan Pengumuman Baru</h3>
            <form id="staffAnnouncementForm" class="stack-form">
              <div class="field">
                <label for="stAnnTitle">Judul Pengumuman *</label>
                <input type="text" id="stAnnTitle" required placeholder="Contoh: Jadwal Pembagian Rapor" />
              </div>
              <div class="field">
                <label for="stAnnTarget">Target Penerima</label>
                <select id="stAnnTarget">
                  <option value="">Umum (Semua Siswa &amp; Halaman Depan Web)</option>
                  ${d.classes.map((c) => `<option value="${esc(c.id)}">Khusus Kelas ${esc(c.name)}</option>`).join('')}
                </select>
              </div>
              <div class="field">
                <label for="stAnnBody">Isi Pengumuman *</label>
                <textarea id="stAnnBody" rows="4" required></textarea>
              </div>
              <button type="submit" class="btn btn-primary">Terbitkan Pengumuman</button>
            </form>
          </div>
          <div class="ws-panel">
            <h3>Daftar Pengumuman</h3>
            ${d.announcements
              .map(
                (a) => `
              <div style="padding:10px 0; border-bottom:1px solid var(--border); display:flex; justify-content:space-between; gap:10px; align-items:flex-start;">
                <div>
                  <strong>${esc(a.title)}</strong>
                  <div class="muted" style="font-size:12px;">${esc(formatShortDate(a.published_at))} &bull; ${a.classes?.name ? `Kelas ${esc(a.classes.name)}` : 'Umum Sekolah'}</div>
                </div>
                <button type="button" class="btn btn-outline btn-sm" data-del-ann="${esc(a.id)}">Hapus</button>
              </div>
            `
              )
              .join('')}
          </div>
        </div>
      `;
    } else if (state.activeWsTab === 'allowlist') {
      bodyHtml = `
        <div class="ws-grid-2">
          <div class="ws-panel">
            <h3>Tambah Email Staff yang Diizinkan</h3>
            <form id="staffAllowForm" class="stack-form">
              <div class="field">
                <label for="allowEmailInput">Email Staff *</label>
                <input type="email" id="allowEmailInput" required placeholder="nama@sman1nusantara.sch.id" />
              </div>
              <div class="field">
                <label for="allowNameInput">Nama Lengkap</label>
                <input type="text" id="allowNameInput" placeholder="Nama staff" />
              </div>
              <div class="field">
                <label for="allowRoleInput">Jabatan / Peran</label>
                <input type="text" id="allowRoleInput" value="Staff Sekolah" />
              </div>
              <button type="submit" class="btn btn-primary">Izinkan Email Ini</button>
            </form>
          </div>
          <div class="ws-panel">
            <h3>Daftar Email Staff (Allowlist)</h3>
            <table class="data-table">
              <thead><tr><th>Email</th><th>Status</th><th>Aksi</th></tr></thead>
              <tbody>
                ${d.allowedEmails
                  .map(
                    (em) => `
                  <tr>
                    <td><strong>${esc(em.email)}</strong><br><small class="muted">${esc(em.full_name || em.role_label)}</small></td>
                    <td><span class="status-pill ${em.is_active ? 'ok' : 'warn'}">${em.is_active ? 'Aktif' : 'Nonaktif'}</span></td>
                    <td>${em.is_active && em.email.toLowerCase() !== u.email.toLowerCase() ? `<button type="button" class="btn btn-outline btn-sm" data-disable-email="${esc(em.email)}">Nonaktifkan</button>` : '-'}</td>
                  </tr>
                `
                  )
                  .join('')}
              </tbody>
            </table>
          </div>
        </div>
      `;
    } else if (state.activeWsTab === 'inquiries') {
      bodyHtml = d.inquiries.length === 0
        ? '<p class="muted">Belum ada pesan masuk dari pengunjung.</p>'
        : `
          <table class="data-table">
            <thead><tr><th>Pengirim</th><th>Pesan</th><th>Tanggal</th></tr></thead>
            <tbody>
              ${d.inquiries.map((inq) => `<tr><td><strong>${esc(inq.full_name)}</strong><br><small class="muted">${esc(inq.email)}</small></td><td>${esc(inq.message)}</td><td>${esc(formatDate(inq.created_at))}</td></tr>`).join('')}
            </tbody>
          </table>
        `;
    }

    renderDashboardShell({
      card,
      roleLabel: `Server Staff • ${u.role_label || 'Staff'}`,
      userTitle: u.full_name,
      userSub: u.email,
      tabs,
      bodyHtml,
    });
    bindWorkspaceEvents();
  }

  function bindWorkspaceEvents() {
    $('wsLogoutBtn')?.addEventListener('click', logout);
    document.querySelectorAll('[data-ws-tab]').forEach((btn) => {
      btn.addEventListener('click', () => {
        state.activeWsTab = btn.dataset.wsTab;
        renderWorkspace();
      });
    });

    // Student submit assignment (Upload File)
    document.querySelectorAll('.student-submit-form').forEach((form) => {
      form.addEventListener('submit', async (e) => {
        e.preventDefault();
        const fileInput = form.querySelector('.stu-file-input');
        const file = fileInput?.files?.[0];
        if (!file) return;

        const btn = form.querySelector('button[type="submit"]');
        if (btn) {
          btn.disabled = true;
          btn.textContent = 'Mengunggah...';
        }

        const stuId = state.session.user.id;
        const assId = form.dataset.assId;
        let attachmentUrl = file.name;
        try {
          const safeName = `submissions/${stuId}/${assId}_${Date.now()}_${file.name.replace(/[^\w.\-]+/g, '_')}`;
          const { error: upErr } = await sb.storage.from('assignments').upload(safeName, file, { upsert: true });
          if (!upErr) {
            const { data: urlData } = sb.storage.from('assignments').getPublicUrl(safeName);
            if (urlData?.publicUrl) attachmentUrl = urlData.publicUrl;
          }
        } catch (_) {}

        const isLate = new Date() > new Date(form.dataset.dueAt);
        await sb.from('assignment_submissions').upsert(
          {
            assignment_id: assId,
            student_id: stuId,
            answer_text: file.name,
            attachment_url: attachmentUrl,
            is_late: isLate,
            submitted_at: new Date().toISOString(),
          },
          { onConflict: 'assignment_id,student_id' }
        );
        await loadWorkspaceData();
        renderWorkspace();
      });
    });

    // Teacher actions
    $('teacherCreateTaskForm')?.addEventListener('submit', async (e) => {
      e.preventDefault();
      const class_id = $('tchTaskClass').value;
      const title = $('tchTaskTitle').value.trim();
      const dueRaw = $('tchTaskDue').value;
      const description = $('tchTaskDesc').value.trim();
      if (!class_id || !title || !dueRaw) return;
      await sb.from('assignments').insert({
        class_id,
        teacher_id: state.session.user.id,
        subject: state.session.user.subject,
        title,
        description,
        due_at: new Date(dueRaw).toISOString(),
        allow_late: false,
      });
      await loadWorkspaceData();
      renderWorkspace();
    });

    document.querySelectorAll('.teacher-grade-sub-form').forEach((form) => {
      form.addEventListener('submit', async (e) => {
        e.preventDefault();
        const score = Number(form.querySelector('.tch-sub-score').value);
        const fb = form.querySelector('.tch-sub-fb').value.trim();
        await sb
          .from('assignment_submissions')
          .update({ score, feedback: fb || null, graded_at: new Date().toISOString() })
          .eq('id', form.dataset.subId);
        await loadWorkspaceData();
        renderWorkspace();
      });
    });

    $('teacherQuickGradeForm')?.addEventListener('submit', async (e) => {
      e.preventDefault();
      const student_id = $('tchGradeStudent').value;
      const title = $('tchGradeTitle').value.trim();
      const score = Number($('tchGradeScore').value);
      if (!student_id || !title) return;
      await sb.from('grades').insert({
        student_id,
        teacher_id: state.session.user.id,
        subject: state.session.user.subject,
        title,
        score,
        is_released: true,
      });
      await loadWorkspaceData();
      renderWorkspace();
    });

    $('teacherMarkCalForm')?.addEventListener('submit', async (e) => {
      e.preventDefault();
      const class_id = $('tchCalClass').value;
      const note_date = $('tchCalDate').value;
      const title = $('tchCalTitle').value.trim();
      const content = $('tchCalContent').value.trim();
      if (!class_id || !note_date || !title) return;
      if (state.session?.isOfflineDemo) {
        state.teacherData.notes.push({ id: `note-${Date.now()}`, note_date, title, content, is_exam_agenda: true });
        e.target.reset();
        renderWorkspace();
        return;
      }
      await sb.from('teacher_notes').insert({
        teacher_id: state.session.user.id,
        class_id,
        note_date,
        title,
        content: content || null,
        is_exam_agenda: true,
      });
      await loadWorkspaceData();
      renderWorkspace();
    });

    $('teacherAnnForm')?.addEventListener('submit', async (e) => {
      e.preventDefault();
      await sb.from('announcements').insert({
        title: $('tchAnnTitle').value.trim(),
        body: $('tchAnnBody').value.trim(),
        author_teacher_id: state.session.user.id,
        target_class_id: $('tchAnnClass').value,
      });
      await Promise.all([loadWorkspaceData(), loadPublicStats()]);
      renderWorkspace();
    });

    document.querySelectorAll('.teacher-correct-att-form').forEach((form) => {
      form.addEventListener('submit', async (e) => {
        e.preventDefault();
        const attId = form.dataset.attId;
        const newStatus = form.querySelector('.att-status-select').value;
        const reason = form.querySelector('.att-reason-input').value.trim();
        if (!reason) return;
        if (state.session?.isOfflineDemo) {
          const rec = state.teacherData.attendanceLogs.find((l) => l.id === attId);
          if (rec) {
            rec.status = newStatus;
            rec.notes = reason;
          }
          renderWorkspace();
          return;
        }
        await sb
          .from('attendance_records')
          .update({ status: newStatus, notes: reason })
          .eq('id', attId);
        await loadWorkspaceData();
        renderWorkspace();
      });
    });

    // Staff Excel, Data Induk, Settings & Holidays
    $('staffExcelTarget')?.addEventListener('change', (e) => {
      state.staffData.excelTarget = e.target.value;
      state.staffData.parsedExcelRows = [];
      renderWorkspace();
    });

    $('staffExcelFile')?.addEventListener('change', async (e) => {
      const file = e.target.files?.[0];
      if (!file || !window.XLSX) return;
      const buf = await file.arrayBuffer();
      const wb = window.XLSX.read(buf, { type: 'array' });
      const ws = wb.Sheets[wb.SheetNames[0]];
      state.staffData.parsedExcelRows = parseStaffExcelSheet(ws, state.staffData.excelTarget);
      renderWorkspace();
    });

    $('staffImportExcelBtn')?.addEventListener('click', async () => {
      const rows = state.staffData.parsedExcelRows || [];
      const target = state.staffData.excelTarget;
      const statusEl = $('staffExcelStatus');
      if (!rows.length) return;
      const btn = $('staffImportExcelBtn');
      if (btn) btn.disabled = true;
      try {
        const rpcName = target === 'students' ? 'staff_bulk_upsert_students' : 'staff_bulk_upsert_teachers';
        const { error } = await sb.rpc(rpcName, { p_rows: rows });
        if (error) throw error;
        if (target === 'students') {
          for (const r of rows) {
            if (r.jenjang || r.tingkat || r.jurusan) {
              await sb.from('students').update({ jenjang: r.jenjang || null, tingkat: r.tingkat || null, jurusan: r.jurusan || null }).eq('nisn', r.nisn);
            }
          }
        }
        state.staffData.parsedExcelRows = [];
        await loadWorkspaceData();
        renderWorkspace();
        const newSt = $('staffExcelStatus');
        if (newSt) {
          newSt.textContent = `Berhasil mengimport ${rows.length} data ke Supabase!`;
          newSt.className = 'form-alert success';
        }
      } catch (err) {
        if (statusEl) {
          statusEl.textContent = `Gagal import: ${err.message || err}`;
          statusEl.className = 'form-alert error';
        }
      } finally {
        if (btn) btn.disabled = false;
      }
    });

    $('staffAddClassForm')?.addEventListener('submit', async (e) => {
      e.preventDefault();
      await sb.from('classes').insert({ name: $('newClassName').value.trim(), grade_level: $('newClassGrade').value.trim() });
      await loadWorkspaceData();
      renderWorkspace();
    });

    $('staffAddSubjectForm')?.addEventListener('submit', async (e) => {
      e.preventDefault();
      await sb.from('subjects').insert({ name: $('newSubjectName').value.trim() });
      await loadWorkspaceData();
      renderWorkspace();
    });

    $('staffSettingsForm')?.addEventListener('submit', async (e) => {
      e.preventDefault();
      await sb.from('school_settings').update({
        school_name: $('setSchoolName').value.trim(),
        attendance_open_time: $('setOpenTime').value,
        attendance_close_time: $('setCloseTime').value,
      }).eq('id', 1);
      await Promise.all([loadSchoolSettings(), loadWorkspaceData()]);
      renderWorkspace();
    });

    $('staffAddHolidayForm')?.addEventListener('submit', async (e) => {
      e.preventDefault();
      await sb.from('holidays').insert({ holiday_date: $('holDateInput').value, description: $('holDescInput').value.trim() });
      await loadWorkspaceData();
      renderWorkspace();
    });

    document.querySelectorAll('[data-del-hol]').forEach((btn) => {
      btn.addEventListener('click', async () => {
        await sb.from('holidays').delete().eq('id', btn.dataset.delHol);
        await loadWorkspaceData();
        renderWorkspace();
      });
    });

    // Staff actions
    $('staffGenTokenForm')?.addEventListener('submit', async (e) => {
      e.preventDefault();
      const actorType = $('tokActorType').value;
      const identifier = ($('tokIdentifier').value || '').trim();
      const resBox = $('genTokenResult');
      if (!identifier) return;
      const { data, error } = await sb.rpc('staff_generate_activation_token', {
        p_actor_email: state.session.user.email,
        p_actor_type: actorType,
        p_identifier: identifier,
      });
      if (error || !data?.ok) {
        resBox.textContent = data?.message || error?.message || 'Gagal membuat kode.';
        resBox.className = 'form-alert error';
        return;
      }
      resBox.textContent = `Kode Aktivasi untuk ${data.full_name} (${data.identifier}): ${data.token_code}`;
      resBox.className = 'form-alert success';
      await loadWorkspaceData();
      // Keep result visible after reload:
      const newRes = $('genTokenResult');
      if (newRes) {
        newRes.textContent = resBox.textContent;
        newRes.className = 'form-alert success';
      }
    });

    $('staffAnnouncementForm')?.addEventListener('submit', async (e) => {
      e.preventDefault();
      const title = ($('stAnnTitle').value || '').trim();
      const body = ($('stAnnBody').value || '').trim();
      const target = $('stAnnTarget').value || null;
      if (!title || !body) return;
      await sb.from('announcements').insert({ title, body, target_class_id: target });
      await Promise.all([loadWorkspaceData(), loadPublicAnnouncements(), loadPublicStats()]);
      renderWorkspace();
    });

    document.querySelectorAll('[data-del-ann]').forEach((btn) => {
      btn.addEventListener('click', async () => {
        await sb.from('announcements').delete().eq('id', btn.dataset.delAnn);
        await Promise.all([loadWorkspaceData(), loadPublicAnnouncements(), loadPublicStats()]);
        renderWorkspace();
      });
    });

    $('staffAllowForm')?.addEventListener('submit', async (e) => {
      e.preventDefault();
      const targetEmail = ($('allowEmailInput').value || '').trim();
      const fullName = ($('allowNameInput').value || '').trim();
      const roleLabel = ($('allowRoleInput').value || 'Staff Sekolah').trim();
      if (!targetEmail) return;
      await sb.rpc('web_staff_manage_allowed_email', {
        p_actor_email: state.session.user.email,
        p_target_email: targetEmail,
        p_full_name: fullName || null,
        p_role_label: roleLabel,
        p_action: 'add',
      });
      await loadWorkspaceData();
      renderWorkspace();
    });

    document.querySelectorAll('[data-disable-email]').forEach((btn) => {
      btn.addEventListener('click', async () => {
        await sb.rpc('web_staff_manage_allowed_email', {
          p_actor_email: state.session.user.email,
          p_target_email: btn.dataset.disableEmail,
          p_action: 'remove',
        });
        await loadWorkspaceData();
        renderWorkspace();
      });
    });
  }

  // =========================================================================
  // GLOBAL EVENTS
  // =========================================================================
  function bindGlobalEvents() {
    document.addEventListener('click', (e) => {
      const authTrigger = e.target.closest('[data-open-auth]');
      if (authTrigger) {
        openAuthModal(authTrigger.dataset.openAuth || 'student', authTrigger.dataset.authMode || 'signin');
        return;
      }
      const newsTrigger = e.target.closest('[data-open-news]');
      if (newsTrigger) {
        const item = state.announcements.find((a) => a.id === newsTrigger.dataset.openNews);
        if (item) {
          const isPublic = !item.target_class_id;
          if (!isPublic && !state.session) {
            openAuthModal('student', 'signin');
            showAlert('authFeedback', 'Pengumuman internal ini memerlukan login terlebih dahulu.');
            return;
          }
          $('newsModalBadge').textContent = isPublic ? 'Pengumuman Publik' : 'Pengumuman Internal';
          $('newsModalTitle').textContent = item.title;
          $('newsModalMeta').textContent = `${formatDate(item.published_at)} • ${item.teachers?.full_name || 'Sekolah'}`;
          $('newsModalBody').textContent = item.body || '';
          $('newsModal').classList.remove('hidden');
        }
      }
    });

    $('closeAuthModalBtn')?.addEventListener('click', closeAuthModal);
    $('closeNewsModalBtn')?.addEventListener('click', () => $('newsModal').classList.add('hidden'));

    document.querySelectorAll('[data-auth-role]').forEach((btn) => {
      btn.addEventListener('click', () => {
        state.authRole = btn.dataset.authRole;
        clearAlert('authFeedback');
        syncAuthModalUi();
      });
    });

    document.querySelectorAll('[data-auth-mode-btn]').forEach((btn) => {
      btn.addEventListener('click', () => {
        state.authMode = btn.dataset.authModeBtn;
        clearAlert('authFeedback');
        syncAuthModalUi();
      });
    });

    $('verifyNisnBtn')?.addEventListener('click', handleVerifyStudentToken);
    $('studentSignupForm')?.addEventListener('submit', handleStudentActivate);
    $('studentSigninForm')?.addEventListener('submit', handleStudentSignin);
    $('verifyTeacherTokenBtn')?.addEventListener('click', handleVerifyTeacherToken);
    $('teacherSignupForm')?.addEventListener('submit', handleTeacherActivate);
    $('teacherSigninForm')?.addEventListener('submit', handleTeacherSignin);
    $('staffSignupForm')?.addEventListener('submit', handleStaffSignup);
    $('staffSigninForm')?.addEventListener('submit', handleStaffSignin);

    $('announcementSearch')?.addEventListener('input', renderAnnouncements);
    $('refreshAnnouncementsBtn')?.addEventListener('click', loadPublicAnnouncements);

    $('inquiryForm')?.addEventListener('submit', async (e) => {
      e.preventDefault();
      clearAlert('inquiryFeedback');
      const full_name = ($('inqName').value || '').trim();
      const email = ($('inqEmail').value || '').trim();
      const message = ($('inqMessage').value || '').trim();
      if (!full_name || !email || !message) {
        showAlert('inquiryFeedback', 'Semua kolom bertanda * wajib diisi.');
        return;
      }
      try {
        const { error } = await sb.from('web_inquiries').insert({ full_name, email, message });
        if (error) throw error;
        e.target.reset();
        showAlert('inquiryFeedback', 'Pesan Anda berhasil dikirim ke Staff Sekolah.', 'success');
      } catch (err) {
        showAlert('inquiryFeedback', `Gagal mengirim pesan: ${err.message || err}`);
      }
    });
  }

  document.addEventListener('DOMContentLoaded', init);
})();
