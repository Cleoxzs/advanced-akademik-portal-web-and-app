-- ============================================================================
-- PORTAL SEKOLAH - FULL PRODUCTION SCHEMA (ADMIN, LAYAR QR, GURU, MURID)
-- Jalankan di Supabase Dashboard -> SQL Editor.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 1. Pengaturan Sekolah (Jam Absen, Hari Aktif, Ambang Rekap)
CREATE TABLE IF NOT EXISTS public.school_settings (
  id INTEGER PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  school_name TEXT NOT NULL DEFAULT 'SMA Negeri 1 Nusantara',
  attendance_open_time TIME NOT NULL DEFAULT '00:00',
  attendance_close_time TIME NOT NULL DEFAULT '23:59',
  active_days SMALLINT[] NOT NULL DEFAULT ARRAY[1,2,3,4,5,6,7]::SMALLINT[],
  yellow_threshold INTEGER NOT NULL DEFAULT 3,
  red_threshold INTEGER NOT NULL DEFAULT 6,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
INSERT INTO public.school_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;

-- 2. Hari Libur
CREATE TABLE IF NOT EXISTS public.holidays (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  holiday_date DATE UNIQUE NOT NULL,
  description TEXT NOT NULL DEFAULT 'Hari Libur',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 3. Akun Admin
CREATE TABLE IF NOT EXISTS public.admins (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  username TEXT UNIQUE NOT NULL,
  pin_hash TEXT NOT NULL,
  full_name TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 4. Akun Layar QR (Kiosk PC)
CREATE TABLE IF NOT EXISTS public.kiosk_screens (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  username TEXT UNIQUE NOT NULL,
  pin_hash TEXT NOT NULL,
  label TEXT NOT NULL DEFAULT 'Layar Utama',
  qr_secret TEXT NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex'),
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 5. Mata Pelajaran
CREATE TABLE IF NOT EXISTS public.subjects (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT UNIQUE NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 6. Tabel Guru
CREATE TABLE IF NOT EXISTS public.teachers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nip TEXT UNIQUE NOT NULL,
  pin_hash TEXT NOT NULL DEFAULT crypt('123456', gen_salt('bf')),
  full_name TEXT NOT NULL,
  subject TEXT NOT NULL,
  phone TEXT,
  photo_url TEXT,
  qr_secret TEXT NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex'),
  today_status TEXT NOT NULL DEFAULT 'belum_absen',
  is_active BOOLEAN NOT NULL DEFAULT true,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE public.teachers ADD COLUMN IF NOT EXISTS pin_hash TEXT NOT NULL DEFAULT crypt('123456', gen_salt('bf'));
ALTER TABLE public.teachers ADD COLUMN IF NOT EXISTS qr_secret TEXT NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex');
ALTER TABLE public.teachers ADD COLUMN IF NOT EXISTS today_status TEXT NOT NULL DEFAULT 'belum_absen';
ALTER TABLE public.teachers ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT true;

-- 7. Tabel Kelas
CREATE TABLE IF NOT EXISTS public.classes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT UNIQUE NOT NULL,
  grade_level TEXT NOT NULL,
  homeroom_teacher_id UUID REFERENCES public.teachers(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 8. Tabel Siswa
CREATE TABLE IF NOT EXISTS public.students (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nisn TEXT UNIQUE NOT NULL,
  pin_hash TEXT NOT NULL,
  full_name TEXT NOT NULL,
  class_id UUID REFERENCES public.classes(id) ON DELETE SET NULL,
  photo_url TEXT,
  qr_secret TEXT NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex'),
  is_active BOOLEAN NOT NULL DEFAULT true,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE public.students ADD COLUMN IF NOT EXISTS qr_secret TEXT NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex');
ALTER TABLE public.students ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT true;

-- 9. Tabel Riwayat Absensi Siswa
CREATE TABLE IF NOT EXISTS public.attendance_records (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id UUID NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  scanned_by_teacher_id UUID REFERENCES public.teachers(id) ON DELETE SET NULL,
  qr_bucket BIGINT NOT NULL,
  qr_token TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'hadir' CHECK (status IN ('hadir', 'terlambat', 'izin', 'sakit', 'alpa')),
  notes TEXT,
  scanned_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (student_id, qr_bucket)
);

-- 10. Tabel Absensi Harian Guru
CREATE TABLE IF NOT EXISTS public.teacher_attendance_records (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  teacher_id UUID NOT NULL REFERENCES public.teachers(id) ON DELETE CASCADE,
  qr_bucket BIGINT NOT NULL,
  qr_token TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'masuk',
  scanned_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (teacher_id, qr_bucket)
);

-- 11. Tabel Jadwal Pelajaran
CREATE TABLE IF NOT EXISTS public.schedules (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  class_id UUID NOT NULL REFERENCES public.classes(id) ON DELETE CASCADE,
  teacher_id UUID REFERENCES public.teachers(id) ON DELETE SET NULL,
  subject TEXT NOT NULL,
  day_of_week SMALLINT NOT NULL CHECK (day_of_week BETWEEN 1 AND 7),
  start_time TIME NOT NULL,
  end_time TIME NOT NULL,
  room TEXT,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 12. Tabel Tugas (allow_late: false = kunci otomatis, true = terima terlambat)
CREATE TABLE IF NOT EXISTS public.assignments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  class_id UUID NOT NULL REFERENCES public.classes(id) ON DELETE CASCADE,
  teacher_id UUID REFERENCES public.teachers(id) ON DELETE SET NULL,
  subject TEXT NOT NULL,
  title TEXT NOT NULL,
  description TEXT,
  attachment_url TEXT,
  release_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  due_at TIMESTAMPTZ NOT NULL,
  allow_late BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE public.assignments ADD COLUMN IF NOT EXISTS attachment_url TEXT;
ALTER TABLE public.assignments ADD COLUMN IF NOT EXISTS release_at TIMESTAMPTZ NOT NULL DEFAULT now();
ALTER TABLE public.assignments ADD COLUMN IF NOT EXISTS allow_late BOOLEAN NOT NULL DEFAULT false;

-- 13. Tabel Pengumpulan Jawaban Murid
CREATE TABLE IF NOT EXISTS public.assignment_submissions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  assignment_id UUID NOT NULL REFERENCES public.assignments(id) ON DELETE CASCADE,
  student_id UUID NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  answer_text TEXT,
  attachment_url TEXT,
  is_late BOOLEAN NOT NULL DEFAULT false,
  score NUMERIC(5,2) CHECK (score >= 0 AND score <= 100),
  feedback TEXT,
  submitted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  graded_at TIMESTAMPTZ,
  UNIQUE (assignment_id, student_id)
);
ALTER TABLE public.assignment_submissions ADD COLUMN IF NOT EXISTS is_late BOOLEAN NOT NULL DEFAULT false;

-- 14. Tabel Nilai
CREATE TABLE IF NOT EXISTS public.grades (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id UUID NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  teacher_id UUID REFERENCES public.teachers(id) ON DELETE SET NULL,
  subject TEXT NOT NULL,
  title TEXT NOT NULL,
  score NUMERIC(5,2) NOT NULL CHECK (score >= 0 AND score <= 100),
  semester TEXT NOT NULL DEFAULT 'Ganjil 2026/2027',
  is_released BOOLEAN NOT NULL DEFAULT false,
  graded_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE public.grades ADD COLUMN IF NOT EXISTS is_released BOOLEAN NOT NULL DEFAULT false;

-- 15. Tabel Pengumuman
CREATE TABLE IF NOT EXISTS public.announcements (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  author_teacher_id UUID REFERENCES public.teachers(id) ON DELETE SET NULL,
  target_class_id UUID REFERENCES public.classes(id) ON DELETE CASCADE,
  published_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 16. Catatan Pribadi & Agenda Ujian
CREATE TABLE IF NOT EXISTS public.teacher_notes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  teacher_id UUID REFERENCES public.teachers(id) ON DELETE CASCADE,
  student_id UUID REFERENCES public.students(id) ON DELETE CASCADE,
  class_id UUID REFERENCES public.classes(id) ON DELETE CASCADE,
  note_date DATE NOT NULL,
  note_time TIME,
  title TEXT NOT NULL,
  content TEXT,
  is_exam_agenda BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE public.teacher_notes ADD COLUMN IF NOT EXISTS student_id UUID REFERENCES public.students(id) ON DELETE CASCADE;
ALTER TABLE public.teacher_notes ADD COLUMN IF NOT EXISTS class_id UUID REFERENCES public.classes(id) ON DELETE CASCADE;
ALTER TABLE public.teacher_notes ADD COLUMN IF NOT EXISTS note_time TIME;
ALTER TABLE public.teacher_notes ADD COLUMN IF NOT EXISTS is_exam_agenda BOOLEAN NOT NULL DEFAULT false;

-- Index skala ribuan siswa & scan serentak (O(log N) lookup harian & dashboard)
CREATE INDEX IF NOT EXISTS idx_students_class_active ON public.students (class_id, is_active);
CREATE INDEX IF NOT EXISTS idx_students_active_name ON public.students (is_active, full_name);
CREATE INDEX IF NOT EXISTS idx_teachers_active ON public.teachers (is_active);
CREATE INDEX IF NOT EXISTS idx_attendance_student_scanned ON public.attendance_records (student_id, scanned_at DESC);
CREATE INDEX IF NOT EXISTS idx_attendance_scanned_desc ON public.attendance_records (scanned_at DESC);
CREATE INDEX IF NOT EXISTS idx_teacher_att_teacher_scanned ON public.teacher_attendance_records (teacher_id, scanned_at DESC);
CREATE INDEX IF NOT EXISTS idx_teacher_att_scanned_desc ON public.teacher_attendance_records (scanned_at DESC);
CREATE INDEX IF NOT EXISTS idx_assignments_class_release ON public.assignments (class_id, release_at, due_at);
CREATE INDEX IF NOT EXISTS idx_schedules_class_day ON public.schedules (class_id, day_of_week, start_time);
CREATE INDEX IF NOT EXISTS idx_grades_student_released ON public.grades (student_id, is_released, graded_at DESC);

-- ============================================================================
-- RPCs: ADMIN & LAYAR QR
-- ============================================================================
CREATE OR REPLACE FUNCTION public.needs_first_admin()
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT NOT EXISTS (SELECT 1 FROM public.admins);
$$;

CREATE OR REPLACE FUNCTION public.create_first_admin(
  p_username TEXT,
  p_full_name TEXT,
  p_pin TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_id UUID;
BEGIN
  IF EXISTS (SELECT 1 FROM public.admins) THEN
    RETURN jsonb_build_object('ok', false, 'message', 'Admin sudah ada. Silakan login.');
  END IF;
  INSERT INTO public.admins (username, full_name, pin_hash)
  VALUES (trim(p_username), trim(p_full_name), crypt(p_pin, gen_salt('bf')))
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('ok', true, 'admin', jsonb_build_object('id', v_id, 'username', trim(p_username), 'full_name', trim(p_full_name)));
END;
$$;

CREATE OR REPLACE FUNCTION public.verify_admin_or_kiosk_login(p_username TEXT, p_pin TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_admin RECORD;
  v_kiosk RECORD;
BEGIN
  SELECT id, username, full_name INTO v_admin
  FROM public.admins
  WHERE username = trim(p_username) AND pin_hash = crypt(p_pin, pin_hash);

  IF FOUND THEN
    RETURN jsonb_build_object('ok', true, 'role', 'admin', 'user', to_jsonb(v_admin));
  END IF;

  SELECT id, username, label, qr_secret, is_active INTO v_kiosk
  FROM public.kiosk_screens
  WHERE username = trim(p_username) AND is_active = true AND pin_hash = crypt(p_pin, pin_hash);

  IF FOUND THEN
    RETURN jsonb_build_object('ok', true, 'role', 'kiosk', 'user', to_jsonb(v_kiosk));
  END IF;

  RETURN jsonb_build_object('ok', false, 'message', 'Username atau PIN salah.');
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_create_kiosk(
  p_username TEXT,
  p_label TEXT,
  p_pin TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_id UUID;
BEGIN
  INSERT INTO public.kiosk_screens (username, label, pin_hash)
  VALUES (trim(p_username), trim(p_label), crypt(p_pin, gen_salt('bf')))
  ON CONFLICT (username) DO UPDATE SET
    label = EXCLUDED.label,
    pin_hash = crypt(p_pin, gen_salt('bf')),
    is_active = true
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_reset_pin(
  p_role TEXT,
  p_id UUID,
  p_new_pin TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  IF p_role = 'student' THEN
    UPDATE public.students SET pin_hash = crypt(p_new_pin, gen_salt('bf')) WHERE id = p_id;
  ELSIF p_role = 'teacher' THEN
    UPDATE public.teachers SET pin_hash = crypt(p_new_pin, gen_salt('bf')) WHERE id = p_id;
  ELSE
    RETURN jsonb_build_object('ok', false, 'message', 'Role tidak dikenal.');
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$$;

-- ============================================================================
-- RPCs: LOGIN GURU & SISWA
-- ============================================================================
CREATE OR REPLACE FUNCTION public.verify_teacher_login(p_nip TEXT, p_pin TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_teacher RECORD;
  v_homeroom_class_id UUID;
  v_homeroom_class_name TEXT;
BEGIN
  SELECT
    t.id, t.nip, t.full_name, t.subject, t.phone, t.photo_url,
    t.qr_secret, t.today_status, t.is_active, t.updated_at
  INTO v_teacher
  FROM public.teachers t
  WHERE t.nip = trim(p_nip)
    AND t.is_active = true
    AND t.pin_hash = crypt(p_pin, t.pin_hash);

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'message', 'NIP/NIY/NUPTK atau PIN salah, atau akun nonaktif.');
  END IF;

  SELECT c.id, c.name INTO v_homeroom_class_id, v_homeroom_class_name
  FROM public.classes c WHERE c.homeroom_teacher_id = v_teacher.id LIMIT 1;

  RETURN jsonb_build_object(
    'ok', true,
    'teacher', to_jsonb(v_teacher) || jsonb_build_object(
      'homeroom_class_id', v_homeroom_class_id,
      'homeroom_class_name', v_homeroom_class_name
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.verify_student_login(p_nisn TEXT, p_pin TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_student RECORD;
BEGIN
  SELECT
    s.id, s.nisn, s.full_name, s.class_id, s.photo_url, s.qr_secret,
    s.is_active, s.updated_at, c.name AS class_name, c.grade_level,
    t.id AS homeroom_teacher_id, t.full_name AS homeroom_teacher_name,
    t.photo_url AS homeroom_teacher_photo
  INTO v_student
  FROM public.students s
  LEFT JOIN public.classes c ON c.id = s.class_id
  LEFT JOIN public.teachers t ON t.id = c.homeroom_teacher_id
  WHERE s.nisn = trim(p_nisn)
    AND s.is_active = true
    AND s.pin_hash = crypt(p_pin, s.pin_hash);

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'message', 'NISN atau PIN salah, atau akun dinonaktifkan.');
  END IF;

  RETURN jsonb_build_object('ok', true, 'student', to_jsonb(v_student));
END;
$$;

-- ============================================================================
-- RPC: SCAN QR LAYAR PC OLEH HP MURID / GURU
-- Format QR Layar PC: k1|<kiosk_id>|<bucket_5s>|<hmac_sha256_hex>
-- ============================================================================
DROP FUNCTION IF EXISTS public.verify_kiosk_qr_scan(TEXT, TEXT, UUID);
CREATE OR REPLACE FUNCTION public.verify_kiosk_qr_scan(
  p_payload TEXT,
  p_actor_type TEXT, -- 'student' | 'teacher'
  p_actor_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_parts TEXT[];
  v_kiosk_id UUID;
  v_bucket BIGINT;
  v_sig TEXT;
  v_now_bucket BIGINT;
  v_secret TEXT;
  v_expected_sig TEXT;
  v_settings RECORD;
  v_local_now TIMESTAMPTZ;
  v_local_date DATE;
  v_local_time TIME;
  v_day_start TIMESTAMPTZ;
  v_day_end TIMESTAMPTZ;
  v_dow SMALLINT;
  v_record_id UUID;
BEGIN
  v_local_now := clock_timestamp() AT TIME ZONE 'Asia/Jakarta';
  v_local_date := v_local_now::DATE;
  v_local_time := v_local_now::TIME;
  v_day_start := (v_local_date::TIMESTAMP AT TIME ZONE 'Asia/Jakarta');
  v_day_end := ((v_local_date + 1)::TIMESTAMP AT TIME ZONE 'Asia/Jakarta');
  v_dow := EXTRACT(ISODOW FROM v_local_now)::SMALLINT;

  -- 1. Cek hari libur
  IF EXISTS (SELECT 1 FROM public.holidays WHERE holiday_date = v_local_date) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'HOLIDAY', 'message', 'Hari ini Libur. Absensi QR ditutup.');
  END IF;

  -- 2. Cek pengaturan jam buka/tutup & hari aktif
  SELECT * INTO v_settings FROM public.school_settings WHERE id = 1;
  IF FOUND THEN
    IF NOT (v_dow = ANY(v_settings.active_days)) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'INACTIVE_DAY', 'message', 'Hari ini bukan hari aktif absensi.');
    END IF;
    IF v_local_time < v_settings.attendance_open_time OR v_local_time > v_settings.attendance_close_time THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'OUTSIDE_HOURS', 'message', 'Di luar jam buka/tutup absensi.');
    END IF;
  END IF;

  -- 3. Validasi format & waktu 3 detik (toleransi +-1 bucket, tahan Caps Lock & CR/LF)
  p_payload := regexp_replace(trim(coalesce(p_payload, '')), '[\x00-\x1F\x7F]', '', 'g');
  IF position('\' IN p_payload) > 0 AND lower(p_payload) ~ '^k1\\' THEN
    p_payload := replace(p_payload, '\', '|');
  END IF;
  v_parts := string_to_array(p_payload, '|');
  IF array_length(v_parts, 1) <> 4 OR lower(v_parts[1]) <> 'k1' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORMAT_INVALID', 'message', 'Format QR layar tidak dikenali.');
  END IF;

  BEGIN
    v_kiosk_id := trim(v_parts[2])::UUID;
    v_bucket := trim(v_parts[3])::BIGINT;
    v_sig := lower(trim(v_parts[4]));
  EXCEPTION WHEN OTHERS THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORMAT_INVALID', 'message', 'Data QR layar tidak valid.');
  END;

  v_now_bucket := floor(extract(epoch FROM clock_timestamp()) * 1000 / 3000)::BIGINT;
  IF abs(v_now_bucket - v_bucket) > 1 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'QR_EXPIRED', 'message', 'QR kedaluwarsa (>3 detik). Scan QR terbaru di layar.');
  END IF;

  SELECT qr_secret INTO v_secret FROM public.kiosk_screens WHERE id = v_kiosk_id AND is_active = true;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'KIOSK_NOT_FOUND', 'message', 'Layar QR tidak aktif.');
  END IF;

  v_expected_sig := encode(hmac(v_kiosk_id::TEXT || '|' || v_bucket::TEXT, v_secret, 'sha256'), 'hex');
  IF v_sig <> v_expected_sig THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'SIGNATURE_MISMATCH', 'message', 'Tanda tangan QR tidak valid.');
  END IF;

  -- 4. Catat absensi & cegah dobel di hari yang sama secara atomik per akun
  IF p_actor_type = 'student' THEN
    PERFORM pg_advisory_xact_lock(hashtext('att_s:' || p_actor_id::TEXT || ':' || v_local_date::TEXT));
    IF EXISTS (
      SELECT 1 FROM public.attendance_records
      WHERE student_id = p_actor_id
        AND scanned_at >= v_day_start
        AND scanned_at < v_day_end
    ) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'ALREADY_ATTENDED', 'message', 'Anda sudah absen hari ini.');
    END IF;

    INSERT INTO public.attendance_records (student_id, qr_bucket, qr_token, status)
    VALUES (p_actor_id, v_bucket, v_sig, 'hadir')
    ON CONFLICT (student_id, qr_bucket) DO NOTHING
    RETURNING id INTO v_record_id;

    IF v_record_id IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'ALREADY_ATTENDED', 'message', 'Anda sudah absen hari ini.');
    END IF;

    RETURN jsonb_build_object('ok', true, 'record_id', v_record_id, 'status', 'Hadir', 'message', 'Absensi berhasil: Hadir');
  ELSIF p_actor_type = 'teacher' THEN
    PERFORM pg_advisory_xact_lock(hashtext('att_t:' || p_actor_id::TEXT || ':' || v_local_date::TEXT));
    IF EXISTS (
      SELECT 1 FROM public.teacher_attendance_records
      WHERE teacher_id = p_actor_id
        AND scanned_at >= v_day_start
        AND scanned_at < v_day_end
    ) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'ALREADY_ATTENDED', 'message', 'Guru sudah absen hari ini.');
    END IF;

    INSERT INTO public.teacher_attendance_records (teacher_id, qr_bucket, qr_token, status)
    VALUES (p_actor_id, v_bucket, v_sig, 'masuk')
    ON CONFLICT (teacher_id, qr_bucket) DO NOTHING
    RETURNING id INTO v_record_id;

    IF v_record_id IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'ALREADY_ATTENDED', 'message', 'Guru sudah absen hari ini.');
    END IF;

    UPDATE public.teachers SET today_status = 'masuk' WHERE id = p_actor_id;
    RETURN jsonb_build_object('ok', true, 'record_id', v_record_id, 'status', 'Masuk', 'message', 'Absensi guru berhasil: Masuk');
  END IF;

  RETURN jsonb_build_object('ok', false, 'message', 'Peran tidak valid.');
END;
$$;

-- ============================================================================
-- RPC: SCAN QR DINAMIS MURID & GURU + BARCODE KARTU (CASHCOW HC-P10 READY)
-- ============================================================================
DROP FUNCTION IF EXISTS public.verify_qr_attendance(TEXT, UUID, TEXT);
CREATE OR REPLACE FUNCTION public.verify_qr_attendance(
  p_payload TEXT,
  p_teacher_id UUID DEFAULT NULL,
  p_status TEXT DEFAULT 'hadir'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_clean TEXT;
  v_parts TEXT[];
  v_student_id UUID;
  v_nisn TEXT;
  v_bucket BIGINT;
  v_sig TEXT;
  v_now_bucket BIGINT;
  v_student RECORD;
  v_expected_sig TEXT;
  v_settings RECORD;
  v_local_now TIMESTAMPTZ;
  v_local_date DATE;
  v_local_time TIME;
  v_day_start TIMESTAMPTZ;
  v_day_end TIMESTAMPTZ;
  v_dow SMALLINT;
  v_safe_status TEXT;
  v_record_id UUID;
  v_scanned_at TIMESTAMPTZ;
BEGIN
  v_local_now := clock_timestamp() AT TIME ZONE 'Asia/Jakarta';
  v_local_date := v_local_now::DATE;
  v_local_time := v_local_now::TIME;
  v_day_start := (v_local_date::TIMESTAMP AT TIME ZONE 'Asia/Jakarta');
  v_day_end := ((v_local_date + 1)::TIMESTAMP AT TIME ZONE 'Asia/Jakarta');
  v_dow := EXTRACT(ISODOW FROM v_local_now)::SMALLINT;

  IF EXISTS (SELECT 1 FROM public.holidays WHERE holiday_date = v_local_date) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'HOLIDAY', 'message', 'Hari ini Libur. Absensi QR ditutup.');
  END IF;

  SELECT * INTO v_settings FROM public.school_settings WHERE id = 1;
  IF FOUND THEN
    IF NOT (v_dow = ANY(v_settings.active_days)) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'INACTIVE_DAY', 'message', 'Hari ini bukan hari aktif absensi.');
    END IF;
    IF v_local_time < v_settings.attendance_open_time OR v_local_time > v_settings.attendance_close_time THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'OUTSIDE_HOURS', 'message', 'Di luar jam buka/tutup absensi.');
    END IF;
  END IF;

  v_clean := regexp_replace(trim(coalesce(p_payload, '')), '[\x00-\x1F\x7F]', '', 'g');
  IF position('\' IN v_clean) > 0 AND lower(v_clean) ~ '^v1\\' THEN
    v_clean := replace(v_clean, '\', '|');
  END IF;

  v_parts := string_to_array(v_clean, '|');
  IF array_length(v_parts, 1) <> 5 OR lower(v_parts[1]) <> 'v1' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORMAT_INVALID', 'message', 'Format QR murid tidak dikenali.');
  END IF;

  BEGIN
    v_student_id := trim(v_parts[2])::UUID;
    v_nisn := trim(v_parts[3]);
    v_bucket := trim(v_parts[4])::BIGINT;
    v_sig := lower(trim(v_parts[5]));
  EXCEPTION WHEN OTHERS THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORMAT_INVALID', 'message', 'Struktur payload QR murid tidak valid.');
  END;

  v_now_bucket := floor(extract(epoch FROM clock_timestamp()) * 1000 / 3000)::BIGINT;
  IF abs(v_now_bucket - v_bucket) > 1 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'QR_EXPIRED', 'message', 'QR kedaluwarsa (>3 detik). Minta murid tunjukkan QR terbaru.');
  END IF;

  SELECT
    s.id, s.nisn, s.full_name, s.photo_url, s.qr_secret,
    c.name AS class_name
  INTO v_student
  FROM public.students s
  LEFT JOIN public.classes c ON c.id = s.class_id
  WHERE s.id = v_student_id
    AND s.nisn = v_nisn
    AND s.is_active = true;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'STUDENT_NOT_FOUND', 'message', 'Data murid tidak ditemukan atau akun nonaktif.');
  END IF;

  v_expected_sig := encode(
    hmac(v_student_id::TEXT || '|' || v_nisn || '|' || v_bucket::TEXT, v_student.qr_secret, 'sha256'),
    'hex'
  );
  IF v_sig <> v_expected_sig THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'SIGNATURE_MISMATCH', 'message', 'Tanda tangan QR murid tidak valid.');
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('att_s:' || v_student.id::TEXT || ':' || v_local_date::TEXT));

  IF EXISTS (
    SELECT 1 FROM public.attendance_records
    WHERE student_id = v_student.id
      AND scanned_at >= v_day_start
      AND scanned_at < v_day_end
  ) THEN
    RETURN jsonb_build_object(
      'ok', false,
      'reason', 'ALREADY_ATTENDED',
      'actor_type', 'student',
      'student_id', v_student.id,
      'student_name', v_student.full_name,
      'nisn', v_student.nisn,
      'class_name', coalesce(v_student.class_name, '-'),
      'photo_url', v_student.photo_url,
      'message', v_student.full_name || ' sudah tercatat hadir hari ini.'
    );
  END IF;

  v_safe_status := CASE
    WHEN lower(coalesce(p_status, 'hadir')) IN ('hadir', 'terlambat', 'izin', 'sakit', 'alpa')
      THEN lower(p_status)
    ELSE 'hadir'
  END;

  INSERT INTO public.attendance_records (
    student_id, scanned_by_teacher_id, qr_bucket, qr_token, status
  )
  VALUES (v_student.id, p_teacher_id, v_bucket, v_sig, v_safe_status)
  ON CONFLICT (student_id, qr_bucket) DO NOTHING
  RETURNING id, scanned_at INTO v_record_id, v_scanned_at;

  IF v_record_id IS NULL THEN
    RETURN jsonb_build_object(
      'ok', false,
      'reason', 'ALREADY_ATTENDED',
      'actor_type', 'student',
      'student_id', v_student.id,
      'student_name', v_student.full_name,
      'nisn', v_student.nisn,
      'class_name', coalesce(v_student.class_name, '-'),
      'photo_url', v_student.photo_url,
      'message', v_student.full_name || ' sudah tercatat hadir hari ini.'
    );
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'actor_type', 'student',
    'record_id', v_record_id,
    'student_id', v_student.id,
    'student_name', v_student.full_name,
    'nisn', v_student.nisn,
    'class_name', coalesce(v_student.class_name, '-'),
    'photo_url', v_student.photo_url,
    'status', initcap(v_safe_status),
    'scanned_at', v_scanned_at,
    'message', 'Absensi ' || v_student.full_name || ' berhasil tercatat.'
  );
END;
$$;

DROP FUNCTION IF EXISTS public.verify_teacher_qr_attendance(TEXT);
CREATE OR REPLACE FUNCTION public.verify_teacher_qr_attendance(p_payload TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_clean TEXT;
  v_parts TEXT[];
  v_teacher_id UUID;
  v_nip TEXT;
  v_bucket BIGINT;
  v_sig TEXT;
  v_now_bucket BIGINT;
  v_teacher RECORD;
  v_expected_sig TEXT;
  v_settings RECORD;
  v_local_now TIMESTAMPTZ;
  v_local_date DATE;
  v_local_time TIME;
  v_day_start TIMESTAMPTZ;
  v_day_end TIMESTAMPTZ;
  v_dow SMALLINT;
  v_record_id UUID;
  v_scanned_at TIMESTAMPTZ;
BEGIN
  v_local_now := clock_timestamp() AT TIME ZONE 'Asia/Jakarta';
  v_local_date := v_local_now::DATE;
  v_local_time := v_local_now::TIME;
  v_day_start := (v_local_date::TIMESTAMP AT TIME ZONE 'Asia/Jakarta');
  v_day_end := ((v_local_date + 1)::TIMESTAMP AT TIME ZONE 'Asia/Jakarta');
  v_dow := EXTRACT(ISODOW FROM v_local_now)::SMALLINT;

  IF EXISTS (SELECT 1 FROM public.holidays WHERE holiday_date = v_local_date) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'HOLIDAY', 'message', 'Hari ini Libur. Absensi QR ditutup.');
  END IF;

  SELECT * INTO v_settings FROM public.school_settings WHERE id = 1;
  IF FOUND THEN
    IF NOT (v_dow = ANY(v_settings.active_days)) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'INACTIVE_DAY', 'message', 'Hari ini bukan hari aktif absensi.');
    END IF;
    IF v_local_time < v_settings.attendance_open_time OR v_local_time > v_settings.attendance_close_time THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'OUTSIDE_HOURS', 'message', 'Di luar jam buka/tutup absensi.');
    END IF;
  END IF;

  v_clean := regexp_replace(trim(coalesce(p_payload, '')), '[\x00-\x1F\x7F]', '', 'g');
  IF position('\' IN v_clean) > 0 AND lower(v_clean) ~ '^t1\\' THEN
    v_clean := replace(v_clean, '\', '|');
  END IF;

  v_parts := string_to_array(v_clean, '|');
  IF array_length(v_parts, 1) <> 5 OR lower(v_parts[1]) <> 't1' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORMAT_INVALID', 'message', 'Format QR guru tidak dikenali.');
  END IF;

  BEGIN
    v_teacher_id := trim(v_parts[2])::UUID;
    v_nip := trim(v_parts[3]);
    v_bucket := trim(v_parts[4])::BIGINT;
    v_sig := lower(trim(v_parts[5]));
  EXCEPTION WHEN OTHERS THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORMAT_INVALID', 'message', 'Struktur payload QR guru tidak valid.');
  END;

  v_now_bucket := floor(extract(epoch FROM clock_timestamp()) * 1000 / 3000)::BIGINT;
  IF abs(v_now_bucket - v_bucket) > 1 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'QR_EXPIRED', 'message', 'QR guru kedaluwarsa (>3 detik). Minta guru tunjukkan QR terbaru.');
  END IF;

  SELECT id, nip, full_name, subject, photo_url, qr_secret
  INTO v_teacher
  FROM public.teachers
  WHERE id = v_teacher_id
    AND nip = v_nip
    AND is_active = true;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'TEACHER_NOT_FOUND', 'message', 'Data guru tidak ditemukan atau akun nonaktif.');
  END IF;

  v_expected_sig := encode(
    hmac(v_teacher_id::TEXT || '|' || v_nip || '|' || v_bucket::TEXT, v_teacher.qr_secret, 'sha256'),
    'hex'
  );
  IF v_sig <> v_expected_sig THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'SIGNATURE_MISMATCH', 'message', 'Tanda tangan QR guru tidak valid.');
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('att_t:' || v_teacher.id::TEXT || ':' || v_local_date::TEXT));

  IF EXISTS (
    SELECT 1 FROM public.teacher_attendance_records
    WHERE teacher_id = v_teacher.id
      AND scanned_at >= v_day_start
      AND scanned_at < v_day_end
  ) THEN
    RETURN jsonb_build_object(
      'ok', false,
      'reason', 'ALREADY_ATTENDED',
      'actor_type', 'teacher',
      'teacher_id', v_teacher.id,
      'teacher_name', v_teacher.full_name,
      'nip', v_teacher.nip,
      'subject', v_teacher.subject,
      'photo_url', v_teacher.photo_url,
      'message', v_teacher.full_name || ' sudah tercatat masuk hari ini.'
    );
  END IF;

  INSERT INTO public.teacher_attendance_records (teacher_id, qr_bucket, qr_token, status)
  VALUES (v_teacher.id, v_bucket, v_sig, 'masuk')
  ON CONFLICT (teacher_id, qr_bucket) DO NOTHING
  RETURNING id, scanned_at INTO v_record_id, v_scanned_at;

  IF v_record_id IS NULL THEN
    RETURN jsonb_build_object(
      'ok', false,
      'reason', 'ALREADY_ATTENDED',
      'actor_type', 'teacher',
      'teacher_id', v_teacher.id,
      'teacher_name', v_teacher.full_name,
      'nip', v_teacher.nip,
      'subject', v_teacher.subject,
      'photo_url', v_teacher.photo_url,
      'message', v_teacher.full_name || ' sudah tercatat masuk hari ini.'
    );
  END IF;

  UPDATE public.teachers SET today_status = 'masuk' WHERE id = v_teacher.id;

  RETURN jsonb_build_object(
    'ok', true,
    'actor_type', 'teacher',
    'record_id', v_record_id,
    'teacher_id', v_teacher.id,
    'teacher_name', v_teacher.full_name,
    'nip', v_teacher.nip,
    'subject', v_teacher.subject,
    'photo_url', v_teacher.photo_url,
    'status', 'Masuk',
    'scanned_at', v_scanned_at,
    'message', 'Absensi guru berhasil: Masuk'
  );
END;
$$;

DROP FUNCTION IF EXISTS public.verify_scanner_attendance(TEXT, UUID, TEXT);
CREATE OR REPLACE FUNCTION public.verify_scanner_attendance(
  p_payload TEXT,
  p_scanned_by_teacher_id UUID DEFAULT NULL,
  p_scanner_source TEXT DEFAULT 'hc_p10'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_clean TEXT;
  v_lookup TEXT;
  v_role_hint TEXT := '';
  v_settings RECORD;
  v_local_now TIMESTAMPTZ;
  v_local_date DATE;
  v_local_time TIME;
  v_day_start TIMESTAMPTZ;
  v_day_end TIMESTAMPTZ;
  v_dow SMALLINT;
  v_now_bucket BIGINT;
  v_token TEXT;
  v_student RECORD;
  v_teacher RECORD;
  v_record_id UUID;
  v_scanned_at TIMESTAMPTZ;
BEGIN
  v_clean := regexp_replace(trim(coalesce(p_payload, '')), '[\x00-\x1F\x7F]', '', 'g');
  IF v_clean = '' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'EMPTY_PAYLOAD', 'message', 'Hasil scan kosong.');
  END IF;

  IF position('\' IN v_clean) > 0 AND lower(v_clean) ~ '^(v1|t1|k1|student|teacher)\\' THEN
    v_clean := replace(v_clean, '\', '|');
  END IF;

  IF lower(v_clean) LIKE 'v1|%' THEN
    RETURN public.verify_qr_attendance(v_clean, p_scanned_by_teacher_id, 'hadir');
  ELSIF lower(v_clean) LIKE 't1|%' THEN
    RETURN public.verify_teacher_qr_attendance(v_clean);
  ELSIF lower(v_clean) LIKE 'k1|%' THEN
    RETURN jsonb_build_object(
      'ok', false,
      'reason', 'KIOSK_QR_SCANNED',
      'message', 'QR ini adalah QR Layar Kiosk untuk dipindai HP siswa/guru, bukan ke scanner HC-P10.'
    );
  END IF;

  -- Dukungan barcode kartu fisik 1D/2D (student|<nisn>, teacher|<nip>, atau NISN/NIP langsung)
  v_local_now := clock_timestamp() AT TIME ZONE 'Asia/Jakarta';
  v_local_date := v_local_now::DATE;
  v_local_time := v_local_now::TIME;
  v_day_start := (v_local_date::TIMESTAMP AT TIME ZONE 'Asia/Jakarta');
  v_day_end := ((v_local_date + 1)::TIMESTAMP AT TIME ZONE 'Asia/Jakarta');
  v_dow := EXTRACT(ISODOW FROM v_local_now)::SMALLINT;

  IF EXISTS (SELECT 1 FROM public.holidays WHERE holiday_date = v_local_date) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'HOLIDAY', 'message', 'Hari ini Libur. Absensi ditutup.');
  END IF;

  SELECT * INTO v_settings FROM public.school_settings WHERE id = 1;
  IF FOUND THEN
    IF NOT (v_dow = ANY(v_settings.active_days)) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'INACTIVE_DAY', 'message', 'Hari ini bukan hari aktif absensi.');
    END IF;
    IF v_local_time < v_settings.attendance_open_time OR v_local_time > v_settings.attendance_close_time THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'OUTSIDE_HOURS', 'message', 'Di luar jam buka/tutup absensi.');
    END IF;
  END IF;

  IF lower(v_clean) LIKE 'student|%' THEN
    v_role_hint := 'student';
    v_lookup := trim(substr(v_clean, 9));
  ELSIF lower(v_clean) LIKE 'teacher|%' THEN
    v_role_hint := 'teacher';
    v_lookup := trim(substr(v_clean, 9));
  ELSE
    v_lookup := v_clean;
  END IF;

  v_now_bucket := floor(extract(epoch FROM clock_timestamp()) * 1000 / 3000)::BIGINT;
  v_token := coalesce(nullif(trim(p_scanner_source), ''), 'hc_p10') || ':' || left(v_lookup, 64);

  IF v_role_hint IN ('', 'student') THEN
    SELECT
      s.id, s.nisn, s.full_name, s.photo_url,
      c.name AS class_name
    INTO v_student
    FROM public.students s
    LEFT JOIN public.classes c ON c.id = s.class_id
    WHERE s.is_active = true
      AND (s.nisn = v_lookup OR s.id::TEXT = lower(v_lookup))
    LIMIT 1;

    IF FOUND THEN
      PERFORM pg_advisory_xact_lock(hashtext('att_s:' || v_student.id::TEXT || ':' || v_local_date::TEXT));
      IF EXISTS (
        SELECT 1 FROM public.attendance_records
        WHERE student_id = v_student.id
          AND scanned_at >= v_day_start
          AND scanned_at < v_day_end
      ) THEN
        RETURN jsonb_build_object(
          'ok', false,
          'reason', 'ALREADY_ATTENDED',
          'actor_type', 'student',
          'student_id', v_student.id,
          'student_name', v_student.full_name,
          'nisn', v_student.nisn,
          'class_name', coalesce(v_student.class_name, '-'),
          'photo_url', v_student.photo_url,
          'message', v_student.full_name || ' sudah tercatat hadir hari ini.'
        );
      END IF;

      INSERT INTO public.attendance_records (
        student_id, scanned_by_teacher_id, qr_bucket, qr_token, status
      )
      VALUES (v_student.id, p_scanned_by_teacher_id, v_now_bucket, v_token, 'hadir')
      ON CONFLICT (student_id, qr_bucket) DO NOTHING
      RETURNING id, scanned_at INTO v_record_id, v_scanned_at;

      IF v_record_id IS NULL THEN
        RETURN jsonb_build_object(
          'ok', false,
          'reason', 'ALREADY_ATTENDED',
          'actor_type', 'student',
          'student_id', v_student.id,
          'student_name', v_student.full_name,
          'nisn', v_student.nisn,
          'class_name', coalesce(v_student.class_name, '-'),
          'photo_url', v_student.photo_url,
          'message', v_student.full_name || ' sudah tercatat hadir hari ini.'
        );
      END IF;

      RETURN jsonb_build_object(
        'ok', true,
        'actor_type', 'student',
        'record_id', v_record_id,
        'student_id', v_student.id,
        'student_name', v_student.full_name,
        'nisn', v_student.nisn,
        'class_name', coalesce(v_student.class_name, '-'),
        'photo_url', v_student.photo_url,
        'status', 'Hadir',
        'scanned_at', v_scanned_at,
        'message', 'Absensi kartu siswa berhasil: ' || v_student.full_name
      );
    END IF;
  END IF;

  IF v_role_hint IN ('', 'teacher') THEN
    SELECT id, nip, full_name, subject, photo_url
    INTO v_teacher
    FROM public.teachers
    WHERE is_active = true
      AND (nip = v_lookup OR id::TEXT = lower(v_lookup))
    LIMIT 1;

    IF FOUND THEN
      PERFORM pg_advisory_xact_lock(hashtext('att_t:' || v_teacher.id::TEXT || ':' || v_local_date::TEXT));
      IF EXISTS (
        SELECT 1 FROM public.teacher_attendance_records
        WHERE teacher_id = v_teacher.id
          AND scanned_at >= v_day_start
          AND scanned_at < v_day_end
      ) THEN
        RETURN jsonb_build_object(
          'ok', false,
          'reason', 'ALREADY_ATTENDED',
          'actor_type', 'teacher',
          'teacher_id', v_teacher.id,
          'teacher_name', v_teacher.full_name,
          'nip', v_teacher.nip,
          'subject', v_teacher.subject,
          'photo_url', v_teacher.photo_url,
          'message', v_teacher.full_name || ' sudah tercatat masuk hari ini.'
        );
      END IF;

      INSERT INTO public.teacher_attendance_records (teacher_id, qr_bucket, qr_token, status)
      VALUES (v_teacher.id, v_now_bucket, v_token, 'masuk')
      ON CONFLICT (teacher_id, qr_bucket) DO NOTHING
      RETURNING id, scanned_at INTO v_record_id, v_scanned_at;

      IF v_record_id IS NULL THEN
        RETURN jsonb_build_object(
          'ok', false,
          'reason', 'ALREADY_ATTENDED',
          'actor_type', 'teacher',
          'teacher_id', v_teacher.id,
          'teacher_name', v_teacher.full_name,
          'nip', v_teacher.nip,
          'subject', v_teacher.subject,
          'photo_url', v_teacher.photo_url,
          'message', v_teacher.full_name || ' sudah tercatat masuk hari ini.'
        );
      END IF;

      UPDATE public.teachers SET today_status = 'masuk' WHERE id = v_teacher.id;

      RETURN jsonb_build_object(
        'ok', true,
        'actor_type', 'teacher',
        'record_id', v_record_id,
        'teacher_id', v_teacher.id,
        'teacher_name', v_teacher.full_name,
        'nip', v_teacher.nip,
        'subject', v_teacher.subject,
        'photo_url', v_teacher.photo_url,
        'status', 'Masuk',
        'scanned_at', v_scanned_at,
        'message', 'Absensi kartu guru berhasil: ' || v_teacher.full_name
      );
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'ok', false,
    'reason', 'FORMAT_INVALID',
    'message', 'QR atau barcode kartu (' || left(v_lookup, 32) || ') tidak terdaftar atau tidak aktif.'
  );
END;
$$;

-- ============================================================================
-- RPC: STAFF UPSERT SISWA & GURU
-- ============================================================================
CREATE OR REPLACE FUNCTION public.staff_upsert_student(
  p_nisn TEXT,
  p_full_name TEXT,
  p_class_name TEXT,
  p_pin TEXT DEFAULT '123456',
  p_photo_url TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_class_id UUID;
  v_grade TEXT;
  v_student_id UUID;
  v_clean_class TEXT;
BEGIN
  v_clean_class := trim(coalesce(p_class_name, ''));
  IF v_clean_class <> '' THEN
    SELECT id INTO v_class_id FROM public.classes WHERE lower(name) = lower(v_clean_class) LIMIT 1;
    IF v_class_id IS NULL THEN
      v_grade := split_part(v_clean_class, '-', 1);
      IF v_grade = '' THEN v_grade := '-'; END IF;
      INSERT INTO public.classes (name, grade_level) VALUES (v_clean_class, v_grade) RETURNING id INTO v_class_id;
    END IF;
  END IF;

  INSERT INTO public.students (nisn, pin_hash, full_name, class_id, photo_url, is_active)
  VALUES (
    trim(p_nisn),
    crypt(coalesce(nullif(trim(p_pin), ''), '123456'), gen_salt('bf')),
    trim(p_full_name),
    v_class_id,
    nullif(trim(coalesce(p_photo_url, '')), ''),
    true
  )
  ON CONFLICT (nisn) DO UPDATE SET
    full_name = EXCLUDED.full_name,
    class_id = COALESCE(EXCLUDED.class_id, public.students.class_id),
    photo_url = COALESCE(EXCLUDED.photo_url, public.students.photo_url),
    pin_hash = CASE WHEN nullif(trim(coalesce(p_pin, '')), '') IS NOT NULL THEN crypt(trim(p_pin), gen_salt('bf')) ELSE public.students.pin_hash END,
    is_active = true
  RETURNING id INTO v_student_id;

  RETURN jsonb_build_object('ok', true, 'student_id', v_student_id, 'class_id', v_class_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_upsert_teacher(
  p_nip TEXT,
  p_full_name TEXT,
  p_subject TEXT,
  p_phone TEXT DEFAULT NULL,
  p_pin TEXT DEFAULT '123456',
  p_photo_url TEXT DEFAULT NULL,
  p_homeroom_class_name TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_teacher_id UUID;
  v_class_id UUID;
  v_clean_class TEXT;
  v_grade TEXT;
BEGIN
  INSERT INTO public.teachers (nip, pin_hash, full_name, subject, phone, photo_url)
  VALUES (
    trim(p_nip),
    crypt(coalesce(nullif(trim(p_pin), ''), '123456'), gen_salt('bf')),
    trim(p_full_name),
    trim(coalesce(nullif(p_subject, ''), 'Umum')),
    nullif(trim(coalesce(p_phone, '')), ''),
    nullif(trim(coalesce(p_photo_url, '')), '')
  )
  ON CONFLICT (nip) DO UPDATE SET
    full_name = EXCLUDED.full_name,
    subject = EXCLUDED.subject,
    phone = COALESCE(EXCLUDED.phone, public.teachers.phone),
    photo_url = COALESCE(EXCLUDED.photo_url, public.teachers.photo_url),
    pin_hash = CASE WHEN nullif(trim(coalesce(p_pin, '')), '') IS NOT NULL THEN crypt(trim(p_pin), gen_salt('bf')) ELSE public.teachers.pin_hash END
  RETURNING id INTO v_teacher_id;

  v_clean_class := trim(coalesce(p_homeroom_class_name, ''));
  IF v_clean_class <> '' THEN
    SELECT id INTO v_class_id FROM public.classes WHERE lower(name) = lower(v_clean_class) LIMIT 1;
    IF v_class_id IS NULL THEN
      v_grade := split_part(v_clean_class, '-', 1);
      IF v_grade = '' THEN v_grade := '-'; END IF;
      INSERT INTO public.classes (name, grade_level, homeroom_teacher_id) VALUES (v_clean_class, v_grade, v_teacher_id) RETURNING id INTO v_class_id;
    ELSE
      UPDATE public.classes SET homeroom_teacher_id = v_teacher_id WHERE id = v_class_id;
    END IF;
  END IF;

  RETURN jsonb_build_object('ok', true, 'teacher_id', v_teacher_id);
END;
$$;

-- Batch RPC untuk scan QR serentak dan import ribuan siswa/guru cepat
DROP FUNCTION IF EXISTS public.verify_scanner_attendance_batch(JSONB, UUID, TEXT);
CREATE OR REPLACE FUNCTION public.verify_scanner_attendance_batch(
  p_payloads JSONB,
  p_scanned_by_teacher_id UUID DEFAULT NULL,
  p_scanner_source TEXT DEFAULT 'hc_p10'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_item TEXT;
  v_results JSONB := '[]'::JSONB;
  v_res JSONB;
BEGIN
  IF p_payloads IS NULL OR jsonb_typeof(p_payloads) <> 'array' THEN
    RETURN jsonb_build_object('ok', false, 'results', '[]'::JSONB, 'message', 'Payload batch harus array.');
  END IF;

  FOR v_item IN SELECT jsonb_array_elements_text(p_payloads)
  LOOP
    v_res := public.verify_scanner_attendance(v_item, p_scanned_by_teacher_id, p_scanner_source);
    v_results := v_results || jsonb_build_array(v_res);
  END LOOP;

  RETURN jsonb_build_object('ok', true, 'count', jsonb_array_length(v_results), 'results', v_results);
END;
$$;

DROP FUNCTION IF EXISTS public.staff_bulk_upsert_students(JSONB);
CREATE OR REPLACE FUNCTION public.staff_bulk_upsert_students(p_rows JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_item JSONB;
  v_saved INTEGER := 0;
  v_nisn TEXT;
  v_name TEXT;
BEGIN
  IF p_rows IS NULL OR jsonb_typeof(p_rows) <> 'array' THEN
    RETURN jsonb_build_object('ok', false, 'saved', 0, 'message', 'Data siswa harus array.');
  END IF;

  FOR v_item IN SELECT jsonb_array_elements(p_rows)
  LOOP
    v_nisn := trim(coalesce(v_item->>'nisn', ''));
    v_name := trim(coalesce(v_item->>'full_name', ''));
    IF v_nisn = '' OR v_name = '' THEN CONTINUE; END IF;
    PERFORM public.staff_upsert_student(
      v_nisn,
      v_name,
      coalesce(v_item->>'class_name', ''),
      coalesce(nullif(trim(coalesce(v_item->>'pin', '')), ''), '123456'),
      nullif(trim(coalesce(v_item->>'photo_url', '')), '')
    );
    v_saved := v_saved + 1;
  END LOOP;

  RETURN jsonb_build_object('ok', true, 'saved', v_saved);
END;
$$;

DROP FUNCTION IF EXISTS public.staff_bulk_upsert_teachers(JSONB);
CREATE OR REPLACE FUNCTION public.staff_bulk_upsert_teachers(p_rows JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_item JSONB;
  v_saved INTEGER := 0;
  v_nip TEXT;
  v_name TEXT;
BEGIN
  IF p_rows IS NULL OR jsonb_typeof(p_rows) <> 'array' THEN
    RETURN jsonb_build_object('ok', false, 'saved', 0, 'message', 'Data guru harus array.');
  END IF;

  FOR v_item IN SELECT jsonb_array_elements(p_rows)
  LOOP
    v_nip := trim(coalesce(v_item->>'nip', ''));
    v_name := trim(coalesce(v_item->>'full_name', ''));
    IF v_nip = '' OR v_name = '' THEN CONTINUE; END IF;
    PERFORM public.staff_upsert_teacher(
      v_nip,
      v_name,
      coalesce(nullif(trim(coalesce(v_item->>'subject', '')), ''), 'Umum'),
      nullif(trim(coalesce(v_item->>'phone', '')), ''),
      coalesce(nullif(trim(coalesce(v_item->>'pin', '')), ''), '123456'),
      nullif(trim(coalesce(v_item->>'photo_url', '')), ''),
      nullif(trim(coalesce(v_item->>'homeroom_class_name', '')), '')
    );
    v_saved := v_saved + 1;
  END LOOP;

  RETURN jsonb_build_object('ok', true, 'saved', v_saved);
END;
$$;

-- ============================================================================
-- GRANTS & RLS POLICIES
-- ============================================================================
GRANT USAGE ON SCHEMA public TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.school_settings, public.holidays,
  public.admins, public.kiosk_screens, public.subjects, public.teachers,
  public.classes, public.students, public.attendance_records,
  public.teacher_attendance_records, public.schedules, public.assignments,
  public.assignment_submissions, public.grades, public.announcements,
  public.teacher_notes TO anon, authenticated;

ALTER TABLE public.school_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.holidays ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.admins ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.kiosk_screens ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subjects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teachers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.classes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.students ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teacher_attendance_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.schedules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assignment_submissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.grades ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.announcements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teacher_notes ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE
  t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'school_settings', 'holidays', 'admins', 'kiosk_screens', 'subjects',
    'teachers', 'classes', 'students', 'attendance_records',
    'teacher_attendance_records', 'schedules', 'assignments',
    'assignment_submissions', 'grades', 'announcements', 'teacher_notes'
  ] LOOP
    EXECUTE format('DROP POLICY IF EXISTS "Allow all %I" ON public.%I', t, t);
    EXECUTE format('CREATE POLICY "Allow all %I" ON public.%I FOR ALL USING (true) WITH CHECK (true)', t, t);
  END LOOP;
END;
$$;

GRANT EXECUTE ON FUNCTION public.needs_first_admin() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_first_admin(TEXT, TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_admin_or_kiosk_login(TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_create_kiosk(TEXT, TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.staff_reset_pin(TEXT, UUID, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_teacher_login(TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_student_login(TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_kiosk_qr_scan(TEXT, TEXT, UUID) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_qr_attendance(TEXT, UUID, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_teacher_qr_attendance(TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_scanner_attendance(TEXT, UUID, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_scanner_attendance_batch(JSONB, UUID, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.staff_upsert_student(TEXT, TEXT, TEXT, TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.staff_bulk_upsert_students(JSONB) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.staff_upsert_teacher(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.staff_bulk_upsert_teachers(JSONB) TO anon, authenticated;

-- Aktifkan Realtime agar HP Murid & Guru langsung berubah ke approved.gif saat discan
DO $$
BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.attendance_records;
EXCEPTION WHEN duplicate_object OR undefined_object THEN NULL;
END $$;
DO $$
BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.teacher_attendance_records;
EXCEPTION WHEN duplicate_object OR undefined_object THEN NULL;
END $$;
