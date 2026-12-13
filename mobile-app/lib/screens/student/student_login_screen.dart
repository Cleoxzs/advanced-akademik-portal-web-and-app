import 'package:flutter/material.dart';
import '../../services/student_service.dart';
import '../../theme/app_theme.dart';

class StudentLoginScreen extends StatefulWidget {
  final String schoolName;
  final StudentService service;
  final VoidCallback onBackToRole;

  const StudentLoginScreen({
    super.key,
    required this.schoolName,
    required this.service,
    required this.onBackToRole,
  });

  @override
  State<StudentLoginScreen> createState() => _StudentLoginScreenState();
}

class _StudentLoginScreenState extends State<StudentLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nisnCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  bool _obscurePin = true;
  bool _isActivationMode = false;

  @override
  void dispose() {
    _nisnCtrl.dispose();
    _tokenCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_isActivationMode) {
      await widget.service.activateWithToken(
        nisn: _nisnCtrl.text,
        token: _tokenCtrl.text,
        newPassword: _pinCtrl.text,
      );
    } else {
      await widget.service.loginWithNisnAndPin(
        nisn: _nisnCtrl.text,
        pin: _pinCtrl.text,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.service;

    return Scaffold(
      backgroundColor: AppTheme.canvas,
      body: SingleChildScrollView(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 14, 24, 32),
              decoration: const BoxDecoration(
                color: AppTheme.royalBlue,
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
              ),
              child: SafeArea(
                bottom: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextButton.icon(
                      onPressed: widget.onBackToRole,
                      icon: const Icon(Icons.arrow_back, color: Colors.white, size: 18),
                      label: const Text(
                        'Ganti Peran',
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppTheme.tileBlue,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Image.asset('icon-app/students.png', color: Colors.white),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.schoolName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const Text(
                                  'Portal Siswa • Absensi QR, Tugas & Nilai',
                                  style: TextStyle(
                                    color: Color(0xFFD6DCFF),
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _isActivationMode ? 'Aktivasi Akun Siswa' : 'Masuk Akun Siswa',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _isActivationMode
                            ? 'Masukkan NISN + Kode Aktivasi 6 karakter dari sekolah, lalu buat PIN/Password baru.'
                            : 'Gunakan NISN dan PIN/Password siswa Anda.',
                        style: const TextStyle(fontSize: 13, color: AppTheme.muted),
                      ),
                      const SizedBox(height: 20),
                      TextFormField(
                        controller: _nisnCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'NISN',
                          hintText: 'Masukkan NISN',
                          prefixIcon: Icon(Icons.badge_outlined),
                        ),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'NISN wajib diisi' : null,
                      ),
                      if (_isActivationMode) ...[
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _tokenCtrl,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'Kode Aktivasi (6 Karakter)',
                            hintText: 'Misal: X9K2M4',
                            prefixIcon: Icon(Icons.vpn_key_outlined),
                          ),
                          validator: (v) => (v == null || v.trim().length < 6)
                              ? 'Kode aktivasi 6 karakter wajib diisi'
                              : null,
                        ),
                      ],
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _pinCtrl,
                        obscureText: _obscurePin,
                        decoration: InputDecoration(
                          labelText: _isActivationMode ? 'Buat PIN / Password Baru (min. 6)' : 'PIN / Password Siswa',
                          hintText: _isActivationMode ? 'Minimal 6 karakter' : 'Masukkan PIN / Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _obscurePin = !_obscurePin),
                            icon: Icon(
                              _obscurePin
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return 'PIN / Password wajib diisi';
                          if (_isActivationMode && v.trim().length < 6) return 'Minimal 6 karakter';
                          return null;
                        },
                      ),
                      if (service.errorMessage != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFFECACA)),
                          ),
                          child: Text(
                            service.errorMessage!,
                            style: const TextStyle(
                              color: AppTheme.crimson,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      ElevatedButton(
                        onPressed: service.isLoading ? null : _submit,
                        child: service.isLoading
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(_isActivationMode ? 'Aktifkan Akun & Masuk' : 'Masuk ke Portal Siswa'),
                      ),
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: () {
                          service.errorMessage = null;
                          setState(() => _isActivationMode = !_isActivationMode);
                        },
                        child: Text(
                          _isActivationMode
                              ? 'Sudah punya PIN / Password? Masuk di sini'
                              : 'Punya Kode Aktivasi 6 Karakter? Aktivasi Akun',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
