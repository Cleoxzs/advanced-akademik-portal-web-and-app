import 'package:flutter/material.dart';
import '../services/teacher_service.dart';
import '../theme/app_theme.dart';

class LoginScreen extends StatefulWidget {
  final TeacherService service;
  final VoidCallback? onBackToRole;

  const LoginScreen({
    super.key,
    required this.service,
    this.onBackToRole,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nipController = TextEditingController();
  final _tokenController = TextEditingController();
  final _pinController = TextEditingController();
  bool _obscurePin = true;
  bool _isActivationMode = false;

  @override
  void dispose() {
    _nipController.dispose();
    _tokenController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_isActivationMode) {
      await widget.service.activateWithToken(
        nip: _nipController.text,
        token: _tokenController.text,
        newPassword: _pinController.text,
      );
    } else {
      await widget.service.loginWithNipAndPin(
        nip: _nipController.text,
        pin: _pinController.text,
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
              padding: const EdgeInsets.fromLTRB(16, 14, 24, 34),
              decoration: const BoxDecoration(
                color: AppTheme.royalBlue,
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(32),
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.onBackToRole != null) ...[
                      TextButton.icon(
                        onPressed: widget.onBackToRole,
                        icon: const Icon(Icons.arrow_back, color: Colors.white, size: 18),
                        label: const Text(
                          'Ganti Peran',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.tileBlue,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Image.asset('icon-app/staff.png', color: Colors.white),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                service.schoolName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Text(
                                'Portal Guru • Absensi, Tugas & Nilai',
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
                        _isActivationMode ? 'Aktivasi Akun Guru' : 'Masuk Akun Guru',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _isActivationMode
                            ? 'Masukkan Nomor Karyawan (NIY/NIP) + Kode Aktivasi 6 karakter dari sekolah, lalu buat PIN/Password baru.'
                            : 'Gunakan NIY / NUPTK / NIP dan PIN/Password guru Anda.',
                        style: const TextStyle(fontSize: 13, color: AppTheme.muted),
                      ),
                      const SizedBox(height: 20),
                      TextFormField(
                        controller: _nipController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Nomor Karyawan (NIY / NUPTK / NIP)',
                          hintText: 'Masukkan NIY / NUPTK / NIP',
                          prefixIcon: Icon(Icons.badge_outlined),
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return 'NIP/NIY/NUPTK wajib diisi';
                          }
                          return null;
                        },
                      ),
                      if (_isActivationMode) ...[
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _tokenController,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'Kode Aktivasi (6 Karakter)',
                            hintText: 'Misal: A7B3C9',
                            prefixIcon: Icon(Icons.vpn_key_outlined),
                          ),
                          validator: (v) {
                            if (v == null || v.trim().length < 6) {
                              return 'Kode aktivasi 6 karakter wajib diisi';
                            }
                            return null;
                          },
                        ),
                      ],
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _pinController,
                        obscureText: _obscurePin,
                        decoration: InputDecoration(
                          labelText: _isActivationMode ? 'Buat PIN / Password Baru (min. 6)' : 'PIN / Password Guru',
                          hintText: _isActivationMode ? 'Minimal 6 karakter' : 'Masukkan PIN / Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            onPressed: () {
                              setState(() => _obscurePin = !_obscurePin);
                            },
                            icon: Icon(
                              _obscurePin
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return 'PIN / Password wajib diisi';
                          }
                          if (_isActivationMode && v.trim().length < 6) {
                            return 'Minimal 6 karakter';
                          }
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
                            : Text(_isActivationMode ? 'Aktifkan Akun & Masuk' : 'Masuk ke Portal Guru'),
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
