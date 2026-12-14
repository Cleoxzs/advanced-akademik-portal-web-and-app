-- ============================================================================
-- PORTAL WEB AKADEMIK & MOBILE - OPSI 2 (KODE AKTIVASI 6 KARAKTER + RATE LIMIT)
-- Jalankan di Supabase Dashboard -> SQL Editor (setelah schema.sql utama).
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 0. Tambahan kolom dari Format data murid.xlsx (Jenjang SD/SMP/SMA, Tingkat, Jurusan)
ALTER TABLE public.students ADD COLUMN IF NOT EXISTS jenjang TEXT;
ALTER TABLE public.students ADD COLUMN IF NOT EXISTS tingkat TEXT;
ALTER TABLE public.students ADD COLUMN IF NOT EXISTS jurusan TEXT;

-- 1. Tabel Kode Aktivasi 6-Karakter Sekali Pakai (Siswa & Pengajar)
CREATE TABLE IF NOT EXISTS public.activation_tokens (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_type TEXT NOT NULL CHECK (actor_type IN ('student', 'teacher')),
  identifier TEXT NOT NULL, -- NISN untuk student, NIP/NIY untuk teacher
  token_code TEXT NOT NULL, -- 6 karakter acak huruf+angka, misal X9K2M4
  used BOOLEAN NOT NULL DEFAULT false,
  used_at TIMESTAMPTZ,
  created_by TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_activation_tokens_lookup
  ON public.activation_tokens (actor_type, identifier, used, created_at DESC);

-- 2. Tabel Rate Limiting (Maks 5 percobaan gagal per identifier dalam 15 menit)
CREATE TABLE IF NOT EXISTS public.auth_rate_limits (
  key TEXT PRIMARY KEY,
  fail_count INTEGER NOT NULL DEFAULT 0,
  window_start TIMESTAMPTZ NOT NULL DEFAULT now(),
  locked_until TIMESTAMPTZ
);

-- 3. Akun Web Siswa (Terikat 1-to-1 dengan public.students via NISN)
CREATE TABLE IF NOT EXISTS public.student_web_accounts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id UUID UNIQUE NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  nisn TEXT UNIQUE NOT NULL,
  email TEXT UNIQUE,
  password_hash TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE public.student_web_accounts ALTER COLUMN email DROP NOT NULL;

-- 4. Akun Web Pengajar / Guru (Terikat 1-to-1 dengan public.teachers via NIP/NIY)
CREATE TABLE IF NOT EXISTS public.teacher_web_accounts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  teacher_id UUID UNIQUE NOT NULL REFERENCES public.teachers(id) ON DELETE CASCADE,
  nip TEXT UNIQUE NOT NULL,
  email TEXT UNIQUE,
  password_hash TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 5. Daftar Email Staff yang Diizinkan (Allowlist)
CREATE TABLE IF NOT EXISTS public.staff_allowed_emails (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email TEXT UNIQUE NOT NULL,
  full_name TEXT,
  role_label TEXT NOT NULL DEFAULT 'Staff Sekolah',
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO public.staff_allowed_emails (email, full_name, role_label)
VALUES
  ('admin@sman1nusantara.sch.id', 'Admin Utama Sekolah', 'Administrator'),
  ('staff.akademik@sman1nusantara.sch.id', 'Staff Kurikulum & Akademik', 'Staff Akademik')
ON CONFLICT (email) DO NOTHING;

-- 6. Akun Web Staff Sekolah
CREATE TABLE IF NOT EXISTS public.staff_web_accounts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email TEXT UNIQUE NOT NULL,
  full_name TEXT NOT NULL,
  password_hash TEXT NOT NULL,
  role_label TEXT NOT NULL DEFAULT 'Staff Sekolah',
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 7. Form Pertanyaan / Inkuiri Pengunjung Web
CREATE TABLE IF NOT EXISTS public.web_inquiries (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  full_name TEXT NOT NULL,
  email TEXT NOT NULL,
  message TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ============================================================================
-- HELPER INTERNAL: RATE LIMITING (MAKS 5 GAGAL / 15 MENIT)
-- ============================================================================
CREATE OR REPLACE FUNCTION public._check_rate_limit(p_key TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rec RECORD;
  v_mins INTEGER;
BEGIN
  SELECT * INTO v_rec FROM public.auth_rate_limits WHERE key = p_key;
  IF v_rec.key IS NULL THEN
    RETURN jsonb_build_object('blocked', false);
  END IF;

  IF v_rec.locked_until IS NOT NULL AND v_rec.locked_until > now() THEN
    v_mins := GREATEST(1, CEIL(EXTRACT(EPOCH FROM (v_rec.locked_until - now())) / 60.0)::INTEGER);
    RETURN jsonb_build_object(
      'blocked', true,
      'message', format('Terlalu banyak percobaan gagal. Coba lagi dalam %s menit.', v_mins)
    );
  END IF;

  IF v_rec.window_start < now() - INTERVAL '15 minutes' THEN
    DELETE FROM public.auth_rate_limits WHERE key = p_key;
  END IF;

  RETURN jsonb_build_object('blocked', false);
END;
$$;

CREATE OR REPLACE FUNCTION public._record_auth_fail(p_key TEXT)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_count INTEGER;
BEGIN
  INSERT INTO public.auth_rate_limits (key, fail_count, window_start, locked_until)
  VALUES (p_key, 1, now(), NULL)
  ON CONFLICT (key) DO UPDATE SET
    fail_count = CASE
      WHEN public.auth_rate_limits.window_start < now() - INTERVAL '15 minutes' THEN 1
      ELSE public.auth_rate_limits.fail_count + 1
    END,
    window_start = CASE
      WHEN public.auth_rate_limits.window_start < now() - INTERVAL '15 minutes' THEN now()
      ELSE public.auth_rate_limits.window_start
    END,
    locked_until = CASE
      WHEN (CASE WHEN public.auth_rate_limits.window_start < now() - INTERVAL '15 minutes' THEN 1 ELSE public.auth_rate_limits.fail_count + 1 END) >= 5
      THEN now() + INTERVAL '15 minutes'
      ELSE NULL
    END
  RETURNING fail_count INTO v_count;
  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION public._clear_auth_fail(p_key TEXT)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  DELETE FROM public.auth_rate_limits WHERE key = p_key;
$$;

-- ============================================================================
-- RPC: STAFF GENERATE KODE AKTIVASI 6 KARAKTER (SISWA / PENGAJAR)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.staff_generate_activation_token(
  p_actor_email TEXT,
  p_actor_type TEXT,
  p_identifier TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_ident TEXT := trim(p_identifier);
  v_chars TEXT := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_code TEXT := '';
  v_i INTEGER;
  v_name TEXT;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.staff_allowed_emails WHERE lower(email) = lower(trim(p_actor_email)) AND is_active = true
  ) THEN
    RETURN jsonb_build_object('ok', false, 'message', 'Akses ditolak: hanya staff terdaftar yang dapat membuat kode aktivasi.');
  END IF;

  IF p_actor_type = 'student' THEN
    SELECT full_name INTO v_name FROM public.students WHERE nisn = v_ident AND is_active = true LIMIT 1;
    IF v_name IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'message', 'NISN tidak ditemukan atau siswa tidak aktif.');
    END IF;
  ELSIF p_actor_type = 'teacher' THEN
    SELECT full_name INTO v_name FROM public.teachers WHERE nip = v_ident AND is_active = true LIMIT 1;
    IF v_name IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'message', 'Nomor Karyawan (NIP/NIY) tidak ditemukan atau guru tidak aktif.');
    END IF;
  ELSE
    RETURN jsonb_build_object('ok', false, 'message', 'Tipe akun tidak valid.');
  END IF;

  -- Nonaktifkan token lama yang belum terpakai
  UPDATE public.activation_tokens
  SET used = true, used_at = now()
  WHERE actor_type = p_actor_type AND identifier = v_ident AND used = false;

  FOR v_i IN 1..6 LOOP
    v_code := v_code || substr(v_chars, 1 + floor(random() * length(v_chars))::INTEGER, 1);
  END LOOP;

  INSERT INTO public.activation_tokens (actor_type, identifier, token_code, created_by)
  VALUES (p_actor_type, v_ident, v_code, lower(trim(p_actor_email)));

  RETURN jsonb_build_object(
    'ok', true,
    'actor_type', p_actor_type,
    'identifier', v_ident,
    'full_name', v_name,
    'token_code', v_code
  );
END;
$$;

-- ============================================================================
-- RPC: VERIFIKASI NISN + KODE AKTIVASI 6 KARAKTER (SISWA)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.web_student_verify_token(
  p_nisn TEXT,
  p_token TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_nisn TEXT := trim(p_nisn);
  v_token TEXT := upper(trim(p_token));
  v_rl_key TEXT := 'stu_act:' || v_nisn;
  v_rl JSONB;
  v_student RECORD;
  v_tok RECORD;
BEGIN
  v_rl := public._check_rate_limit(v_rl_key);
  IF (v_rl->>'blocked')::BOOLEAN THEN
    RETURN jsonb_build_object('ok', false, 'message', v_rl->>'message');
  END IF;

  SELECT s.id, s.nisn, s.full_name, s.is_active, c.name AS class_name
  INTO v_student
  FROM public.students s
  LEFT JOIN public.classes c ON c.id = s.class_id
  WHERE s.nisn = v_nisn
  LIMIT 1;

  IF v_student.id IS NULL OR v_student.is_active IS NOT TRUE THEN
    PERFORM public._record_auth_fail(v_rl_key);
    RETURN jsonb_build_object('ok', false, 'message', 'NISN atau Kode Aktivasi tidak valid.');
  END IF;

  SELECT * INTO v_tok
  FROM public.activation_tokens
  WHERE actor_type = 'student'
    AND identifier = v_nisn
    AND upper(token_code) = v_token
    AND used = false
  ORDER BY created_at DESC
  LIMIT 1;

  IF v_tok.id IS NULL THEN
    PERFORM public._record_auth_fail(v_rl_key);
    RETURN jsonb_build_object('ok', false, 'message', 'Kode Aktivasi salah atau sudah hangus terpakai.');
  END IF;

  PERFORM public._clear_auth_fail(v_rl_key);

  RETURN jsonb_build_object(
    'ok', true,
    'student', jsonb_build_object(
      'id', v_student.id,
      'nisn', v_student.nisn,
      'full_name', v_student.full_name,
      'class_name', COALESCE(v_student.class_name, '-')
    )
  );
END;
$$;

-- ============================================================================
-- RPC: AKTIVASI / BUAT PASSWORD SISWA (HANGUSKAN TOKEN + SINKRON PIN MOBILE)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.web_student_activate(
  p_nisn TEXT,
  p_token TEXT,
  p_password TEXT,
  p_email TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_nisn TEXT := trim(p_nisn);
  v_token TEXT := upper(trim(p_token));
  v_email TEXT := NULLIF(lower(trim(COALESCE(p_email, ''))), '');
  v_rl_key TEXT := 'stu_act:' || v_nisn;
  v_rl JSONB;
  v_student RECORD;
  v_tok RECORD;
  v_hash TEXT;
BEGIN
  v_rl := public._check_rate_limit(v_rl_key);
  IF (v_rl->>'blocked')::BOOLEAN THEN
    RETURN jsonb_build_object('ok', false, 'message', v_rl->>'message');
  END IF;

  IF length(trim(COALESCE(p_password, ''))) < 6 THEN
    RETURN jsonb_build_object('ok', false, 'message', 'Password minimal 6 karakter.');
  END IF;

  SELECT s.id, s.nisn, s.full_name, s.class_id, s.photo_url, s.is_active,
         c.name AS class_name, c.grade_level, t.full_name AS homeroom_teacher_name
  INTO v_student
  FROM public.students s
  LEFT JOIN public.classes c ON c.id = s.class_id
  LEFT JOIN public.teachers t ON t.id = c.homeroom_teacher_id
  WHERE s.nisn = v_nisn
  LIMIT 1;

  IF v_student.id IS NULL OR v_student.is_active IS NOT TRUE THEN
    PERFORM public._record_auth_fail(v_rl_key);
    RETURN jsonb_build_object('ok', false, 'message', 'NISN tidak valid atau tidak aktif.');
  END IF;

  SELECT * INTO v_tok
  FROM public.activation_tokens
  WHERE actor_type = 'student'
    AND identifier = v_nisn
    AND upper(token_code) = v_token
    AND used = false
  ORDER BY created_at DESC
  LIMIT 1;

  IF v_tok.id IS NULL THEN
    PERFORM public._record_auth_fail(v_rl_key);
    RETURN jsonb_build_object('ok', false, 'message', 'Kode Aktivasi salah atau sudah hangus.');
  END IF;

  v_hash := crypt(p_password, gen_salt('bf'));

  -- Hanguskan kode aktivasi (used = true)
  UPDATE public.activation_tokens SET used = true, used_at = now() WHERE id = v_tok.id;

  -- Simpan / perbarui akun web siswa & sinkronkan ke pin_hash aplikasi mobile
  INSERT INTO public.student_web_accounts (student_id, nisn, email, password_hash)
  VALUES (v_student.id, v_student.nisn, v_email, v_hash)
  ON CONFLICT (student_id) DO UPDATE SET
    email = COALESCE(EXCLUDED.email, public.student_web_accounts.email),
    password_hash = EXCLUDED.password_hash;

  UPDATE public.students SET pin_hash = v_hash, updated_at = now() WHERE id = v_student.id;

  PERFORM public._clear_auth_fail(v_rl_key);

  RETURN jsonb_build_object(
    'ok', true,
    'message', 'Aktivasi berhasil! Kode aktivasi telah hangus dan password baru aktif.',
    'student', jsonb_build_object(
      'id', v_student.id,
      'nisn', v_student.nisn,
      'email', v_email,
      'full_name', v_student.full_name,
      'class_id', v_student.class_id,
      'class_name', COALESCE(v_student.class_name, '-'),
      'grade_level', COALESCE(v_student.grade_level, '-'),
      'homeroom_teacher_name', v_student.homeroom_teacher_name,
      'photo_url', v_student.photo_url
    )
  );
END;
$$;

-- ============================================================================
-- RPC: LOGIN SISWA (RATE LIMITED 5X GAGAL / 15 MENIT)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.web_student_login(
  p_identifier TEXT,
  p_password TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_ident TEXT := trim(p_identifier);
  v_rl_key TEXT := 'stu_login:' || lower(v_ident);
  v_rl JSONB;
  v_acc RECORD;
  v_student RECORD;
BEGIN
  v_rl := public._check_rate_limit(v_rl_key);
  IF (v_rl->>'blocked')::BOOLEAN THEN
    RETURN jsonb_build_object('ok', false, 'message', v_rl->>'message');
  END IF;

  SELECT * INTO v_acc
  FROM public.student_web_accounts
  WHERE lower(email) = lower(v_ident) OR nisn = v_ident
  LIMIT 1;

  IF v_acc.id IS NULL OR v_acc.password_hash <> crypt(p_password, v_acc.password_hash) THEN
    PERFORM public._record_auth_fail(v_rl_key);
    RETURN jsonb_build_object('ok', false, 'message', 'NISN/Email atau Password salah. Jika belum aktivasi, gunakan Kode Aktivasi dari sekolah.');
  END IF;

  SELECT s.id, s.nisn, s.full_name, s.class_id, s.photo_url, s.is_active,
         c.name AS class_name, c.grade_level, t.full_name AS homeroom_teacher_name
  INTO v_student
  FROM public.students s
  LEFT JOIN public.classes c ON c.id = s.class_id
  LEFT JOIN public.teachers t ON t.id = c.homeroom_teacher_id
  WHERE s.id = v_acc.student_id
  LIMIT 1;

  IF v_student.id IS NULL OR v_student.is_active IS NOT TRUE THEN
    RETURN jsonb_build_object('ok', false, 'message', 'Akun siswa tidak aktif.');
  END IF;

  PERFORM public._clear_auth_fail(v_rl_key);

  RETURN jsonb_build_object(
    'ok', true,
    'student', jsonb_build_object(
      'id', v_student.id,
      'nisn', v_student.nisn,
      'email', v_acc.email,
      'full_name', v_student.full_name,
      'class_id', v_student.class_id,
      'class_name', COALESCE(v_student.class_name, '-'),
      'grade_level', COALESCE(v_student.grade_level, '-'),
      'homeroom_teacher_name', v_student.homeroom_teacher_name,
      'photo_url', v_student.photo_url
    )
  );
END;
$$;

-- ============================================================================
-- RPC: VERIFIKASI & AKTIVASI PENGAJAR / GURU (NOMOR KARYAWAN + KODE AKTIVASI)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.web_teacher_verify_token(
  p_nip TEXT,
  p_token TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_nip TEXT := trim(p_nip);
  v_token TEXT := upper(trim(p_token));
  v_rl_key TEXT := 'tch_act:' || v_nip;
  v_rl JSONB;
  v_teacher RECORD;
  v_tok RECORD;
BEGIN
  v_rl := public._check_rate_limit(v_rl_key);
  IF (v_rl->>'blocked')::BOOLEAN THEN
    RETURN jsonb_build_object('ok', false, 'message', v_rl->>'message');
  END IF;

  SELECT id, nip, full_name, subject, is_active
  INTO v_teacher
  FROM public.teachers
  WHERE nip = v_nip
  LIMIT 1;

  IF v_teacher.id IS NULL OR v_teacher.is_active IS NOT TRUE THEN
    PERFORM public._record_auth_fail(v_rl_key);
    RETURN jsonb_build_object('ok', false, 'message', 'Nomor Karyawan (NIP/NIY) atau Kode Aktivasi tidak valid.');
  END IF;

  SELECT * INTO v_tok
  FROM public.activation_tokens
  WHERE actor_type = 'teacher'
    AND identifier = v_nip
    AND upper(token_code) = v_token
    AND used = false
  ORDER BY created_at DESC
  LIMIT 1;

  IF v_tok.id IS NULL THEN
    PERFORM public._record_auth_fail(v_rl_key);
    RETURN jsonb_build_object('ok', false, 'message', 'Kode Aktivasi salah atau sudah hangus terpakai.');
  END IF;

  PERFORM public._clear_auth_fail(v_rl_key);

  RETURN jsonb_build_object(
    'ok', true,
    'teacher', jsonb_build_object(
      'id', v_teacher.id,
      'nip', v_teacher.nip,
      'full_name', v_teacher.full_name,
      'subject', v_teacher.subject
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.web_teacher_activate(
  p_nip TEXT,
  p_token TEXT,
  p_password TEXT,
  p_email TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_nip TEXT := trim(p_nip);
  v_token TEXT := upper(trim(p_token));
  v_email TEXT := NULLIF(lower(trim(COALESCE(p_email, ''))), '');
  v_rl_key TEXT := 'tch_act:' || v_nip;
  v_rl JSONB;
  v_teacher RECORD;
  v_tok RECORD;
  v_hash TEXT;
BEGIN
  v_rl := public._check_rate_limit(v_rl_key);
  IF (v_rl->>'blocked')::BOOLEAN THEN
    RETURN jsonb_build_object('ok', false, 'message', v_rl->>'message');
  END IF;

  IF length(trim(COALESCE(p_password, ''))) < 6 THEN
    RETURN jsonb_build_object('ok', false, 'message', 'Password minimal 6 karakter.');
  END IF;

  SELECT t.id, t.nip, t.full_name, t.subject, t.photo_url, t.is_active,
         c.id AS homeroom_class_id, c.name AS homeroom_class_name
  INTO v_teacher
  FROM public.teachers t
  LEFT JOIN public.classes c ON c.homeroom_teacher_id = t.id
  WHERE t.nip = v_nip
  LIMIT 1;

  IF v_teacher.id IS NULL OR v_teacher.is_active IS NOT TRUE THEN
    PERFORM public._record_auth_fail(v_rl_key);
    RETURN jsonb_build_object('ok', false, 'message', 'Nomor Karyawan tidak valid.');
  END IF;

  SELECT * INTO v_tok
  FROM public.activation_tokens
  WHERE actor_type = 'teacher'
    AND identifier = v_nip
    AND upper(token_code) = v_token
    AND used = false
  ORDER BY created_at DESC
  LIMIT 1;

  IF v_tok.id IS NULL THEN
    PERFORM public._record_auth_fail(v_rl_key);
    RETURN jsonb_build_object('ok', false, 'message', 'Kode Aktivasi salah atau sudah hangus.');
  END IF;

  v_hash := crypt(p_password, gen_salt('bf'));
  UPDATE public.activation_tokens SET used = true, used_at = now() WHERE id = v_tok.id;

  INSERT INTO public.teacher_web_accounts (teacher_id, nip, email, password_hash)
  VALUES (v_teacher.id, v_teacher.nip, v_email, v_hash)
  ON CONFLICT (teacher_id) DO UPDATE SET
    email = COALESCE(EXCLUDED.email, public.teacher_web_accounts.email),
    password_hash = EXCLUDED.password_hash;

  UPDATE public.teachers SET pin_hash = v_hash, updated_at = now() WHERE id = v_teacher.id;
  PERFORM public._clear_auth_fail(v_rl_key);

  RETURN jsonb_build_object(
    'ok', true,
    'message', 'Aktivasi Pengajar berhasil! Kode aktivasi telah hangus.',
    'teacher', jsonb_build_object(
      'id', v_teacher.id,
      'nip', v_teacher.nip,
      'email', v_email,
      'full_name', v_teacher.full_name,
      'subject', v_teacher.subject,
      'homeroom_class_id', v_teacher.homeroom_class_id,
      'homeroom_class_name', v_teacher.homeroom_class_name,
      'photo_url', v_teacher.photo_url
    )
  );
END;
$$;

-- ============================================================================
-- RPC: LOGIN PENGAJAR / GURU (RATE LIMITED 5X GAGAL / 15 MENIT)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.web_teacher_login(
  p_identifier TEXT,
  p_password TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_ident TEXT := trim(p_identifier);
  v_rl_key TEXT := 'tch_login:' || lower(v_ident);
  v_rl JSONB;
  v_acc RECORD;
  v_teacher RECORD;
BEGIN
  v_rl := public._check_rate_limit(v_rl_key);
  IF (v_rl->>'blocked')::BOOLEAN THEN
    RETURN jsonb_build_object('ok', false, 'message', v_rl->>'message');
  END IF;

  SELECT * INTO v_acc
  FROM public.teacher_web_accounts
  WHERE lower(email) = lower(v_ident) OR nip = v_ident
  LIMIT 1;

  IF v_acc.id IS NULL OR v_acc.password_hash <> crypt(p_password, v_acc.password_hash) THEN
    PERFORM public._record_auth_fail(v_rl_key);
    RETURN jsonb_build_object('ok', false, 'message', 'Nomor Karyawan atau Password salah.');
  END IF;

  SELECT t.id, t.nip, t.full_name, t.subject, t.photo_url, t.is_active,
         c.id AS homeroom_class_id, c.name AS homeroom_class_name
  INTO v_teacher
  FROM public.teachers t
  LEFT JOIN public.classes c ON c.homeroom_teacher_id = t.id
  WHERE t.id = v_acc.teacher_id
  LIMIT 1;

  IF v_teacher.id IS NULL OR v_teacher.is_active IS NOT TRUE THEN
    RETURN jsonb_build_object('ok', false, 'message', 'Akun pengajar tidak aktif.');
  END IF;

  PERFORM public._clear_auth_fail(v_rl_key);

  RETURN jsonb_build_object(
    'ok', true,
    'teacher', jsonb_build_object(
      'id', v_teacher.id,
      'nip', v_teacher.nip,
      'email', v_acc.email,
      'full_name', v_teacher.full_name,
      'subject', v_teacher.subject,
      'homeroom_class_id', v_teacher.homeroom_class_id,
      'homeroom_class_name', v_teacher.homeroom_class_name,
      'photo_url', v_teacher.photo_url
    )
  );
END;
$$;

-- ============================================================================
-- RPC: STAFF SIGN UP & SIGN IN (EMAIL ALLOWLIST + RATE LIMIT)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.web_staff_signup(
  p_email TEXT,
  p_full_name TEXT,
  p_password TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_email TEXT := lower(trim(p_email));
  v_rl_key TEXT := 'stf_act:' || v_email;
  v_rl JSONB;
  v_allowed RECORD;
  v_acc_id UUID;
BEGIN
  v_rl := public._check_rate_limit(v_rl_key);
  IF (v_rl->>'blocked')::BOOLEAN THEN
    RETURN jsonb_build_object('ok', false, 'message', v_rl->>'message');
  END IF;

  IF length(trim(COALESCE(p_password, ''))) < 6 THEN
    RETURN jsonb_build_object('ok', false, 'message', 'Password minimal 6 karakter.');
  END IF;

  SELECT * INTO v_allowed
  FROM public.staff_allowed_emails
  WHERE lower(email) = v_email AND is_active = true
  LIMIT 1;

  IF v_allowed.id IS NULL THEN
    PERFORM public._record_auth_fail(v_rl_key);
    RETURN jsonb_build_object('ok', false, 'message', 'Akses ditolak: Email tidak terdaftar dalam daftar izin Staff Sekolah.');
  END IF;

  IF EXISTS (SELECT 1 FROM public.staff_web_accounts WHERE lower(email) = v_email) THEN
    RETURN jsonb_build_object('ok', false, 'message', 'Email staff ini sudah terdaftar. Silakan Sign In.');
  END IF;

  INSERT INTO public.staff_web_accounts (email, full_name, password_hash, role_label)
  VALUES (
    v_email,
    COALESCE(NULLIF(trim(p_full_name), ''), v_allowed.full_name, 'Staff Sekolah'),
    crypt(p_password, gen_salt('bf')),
    v_allowed.role_label
  )
  RETURNING id INTO v_acc_id;

  PERFORM public._clear_auth_fail(v_rl_key);

  RETURN jsonb_build_object(
    'ok', true,
    'message', 'Akun Staff berhasil didaftarkan.',
    'staff', jsonb_build_object(
      'id', v_acc_id,
      'email', v_email,
      'full_name', COALESCE(NULLIF(trim(p_full_name), ''), v_allowed.full_name, 'Staff Sekolah'),
      'role_label', v_allowed.role_label
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.web_staff_login(
  p_email TEXT,
  p_password TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_email TEXT := lower(trim(p_email));
  v_rl_key TEXT := 'stf_login:' || v_email;
  v_rl JSONB;
  v_allowed RECORD;
  v_acc RECORD;
BEGIN
  v_rl := public._check_rate_limit(v_rl_key);
  IF (v_rl->>'blocked')::BOOLEAN THEN
    RETURN jsonb_build_object('ok', false, 'message', v_rl->>'message');
  END IF;

  SELECT * INTO v_allowed
  FROM public.staff_allowed_emails
  WHERE lower(email) = v_email AND is_active = true
  LIMIT 1;

  IF v_allowed.id IS NULL THEN
    PERFORM public._record_auth_fail(v_rl_key);
    RETURN jsonb_build_object('ok', false, 'message', 'Akses ditolak: Email tidak memiliki izin akses Server Staff.');
  END IF;

  SELECT * INTO v_acc
  FROM public.staff_web_accounts
  WHERE lower(email) = v_email AND is_active = true
  LIMIT 1;

  IF v_acc.id IS NULL OR v_acc.password_hash <> crypt(p_password, v_acc.password_hash) THEN
    PERFORM public._record_auth_fail(v_rl_key);
    RETURN jsonb_build_object('ok', false, 'message', 'Email atau Password salah.');
  END IF;

  PERFORM public._clear_auth_fail(v_rl_key);

  RETURN jsonb_build_object(
    'ok', true,
    'staff', jsonb_build_object(
      'id', v_acc.id,
      'email', v_acc.email,
      'full_name', v_acc.full_name,
      'role_label', v_allowed.role_label
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.web_staff_manage_allowed_email(
  p_actor_email TEXT,
  p_target_email TEXT,
  p_full_name TEXT DEFAULT NULL,
  p_role_label TEXT DEFAULT 'Staff Sekolah',
  p_action TEXT DEFAULT 'add'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_actor TEXT := lower(trim(p_actor_email));
  v_target TEXT := lower(trim(p_target_email));
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.staff_allowed_emails WHERE lower(email) = v_actor AND is_active = true
  ) THEN
    RETURN jsonb_build_object('ok', false, 'message', 'Aktor tidak memiliki hak akses staff.');
  END IF;

  IF p_action = 'remove' THEN
    UPDATE public.staff_allowed_emails SET is_active = false WHERE lower(email) = v_target;
    RETURN jsonb_build_object('ok', true, 'message', 'Email dinonaktifkan dari daftar akses staff.');
  ELSE
    INSERT INTO public.staff_allowed_emails (email, full_name, role_label, is_active)
    VALUES (v_target, p_full_name, COALESCE(NULLIF(trim(p_role_label), ''), 'Staff Sekolah'), true)
    ON CONFLICT (email) DO UPDATE SET
      full_name = COALESCE(EXCLUDED.full_name, public.staff_allowed_emails.full_name),
      role_label = EXCLUDED.role_label,
      is_active = true;
    RETURN jsonb_build_object('ok', true, 'message', 'Email berhasil ditambahkan ke daftar akses staff.');
  END IF;
END;
$$;

-- ============================================================================
-- SEED AKUN DEMO SIAP LOGIN (PASSWORD: demo123)
-- ============================================================================
DO $$
DECLARE
  v_class_id UUID;
  v_stu_id UUID;
  v_tch_id UUID;
  v_hash TEXT;
BEGIN
  PERFORM set_config('search_path', 'public, extensions', true);
  v_hash := crypt('demo123', gen_salt('bf'));
  -- Pastikan kelas demo ada
  INSERT INTO public.classes (name, grade_level)
  VALUES ('X-A', '10')
  ON CONFLICT (name) DO NOTHING;
  SELECT id INTO v_class_id FROM public.classes WHERE name = 'X-A' LIMIT 1;

  -- 1. Akun Demo Pengajar (NIP: 123 | Password/PIN: demo123)
  INSERT INTO public.teachers (nip, pin_hash, full_name, subject, is_active)
  VALUES ('123', v_hash, 'User-Demo-STAFF', 'PPKN', true)
  ON CONFLICT (nip) DO UPDATE SET pin_hash = v_hash, is_active = true
  RETURNING id INTO v_tch_id;

  INSERT INTO public.teacher_web_accounts (teacher_id, nip, email, password_hash)
  VALUES (v_tch_id, '123', 'guru.demo@sekolahin.remington', v_hash)
  ON CONFLICT (teacher_id) DO UPDATE SET password_hash = v_hash;

  -- 2. Akun Demo Siswa (NISN: 1234567890 | Password/PIN: demo123)
  INSERT INTO public.students (nisn, pin_hash, full_name, class_id, jenjang, tingkat, jurusan, is_active)
  VALUES ('1234567890', v_hash, 'User-Demo-Siswa', v_class_id, 'SMA', '10', 'IPA', true)
  ON CONFLICT (nisn) DO UPDATE SET pin_hash = v_hash, is_active = true
  RETURNING id INTO v_stu_id;

  INSERT INTO public.student_web_accounts (student_id, nisn, email, password_hash)
  VALUES (v_stu_id, '1234567890', 'siswa.demo@sekolahin.remington', v_hash)
  ON CONFLICT (student_id) DO UPDATE SET password_hash = v_hash;

  -- 3. Akun Demo Staff Web (Email: admin@sman1nusantara.sch.id | Password: demo123)
  INSERT INTO public.staff_web_accounts (email, full_name, password_hash, role_label, is_active)
  VALUES ('admin@sman1nusantara.sch.id', 'Admin Utama Sekolah', v_hash, 'Administrator', true)
  ON CONFLICT (email) DO UPDATE SET password_hash = v_hash, is_active = true;

  -- 4. Akun Demo Admin Dashboard (/admin/index.html) -> Username: admin | PIN: 123456
  INSERT INTO public.admins (username, pin_hash, full_name)
  VALUES ('admin', crypt('123456', gen_salt('bf')), 'Admin Demo Sekolah')
  ON CONFLICT (username) DO UPDATE SET pin_hash = crypt('123456', gen_salt('bf'));

  -- 5. Akun Demo Layar QR Kiosk -> Username: kiosk1 | PIN: 123456
  INSERT INTO public.kiosk_screens (username, pin_hash, label, is_active)
  VALUES ('kiosk1', crypt('123456', gen_salt('bf')), 'Gerbang Utama (Demo)', true)
  ON CONFLICT (username) DO UPDATE SET pin_hash = crypt('123456', gen_salt('bf')), is_active = true;
END $$;

NOTIFY pgrst, 'reload schema';

-- Pastikan role anon & authenticated bisa memanggil RPC via PostgREST
GRANT EXECUTE ON FUNCTION public.staff_generate_activation_token(TEXT, TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.web_student_verify_token(TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.web_student_activate(TEXT, TEXT, TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.web_student_login(TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.web_teacher_verify_token(TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.web_teacher_activate(TEXT, TEXT, TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.web_teacher_login(TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.web_staff_signup(TEXT, TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.web_staff_login(TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.web_staff_manage_allowed_email(TEXT, TEXT, TEXT, TEXT, TEXT) TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
