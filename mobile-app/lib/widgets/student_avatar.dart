import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class StudentAvatar extends StatelessWidget {
  final String? photoUrl;
  final String fullName;
  final double size;
  final Color borderColor;

  const StudentAvatar({
    super.key,
    required this.photoUrl,
    required this.fullName,
    this.size = 52,
    this.borderColor = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    final initials = _initials(fullName);
    final cleanUrl = (photoUrl ?? '').trim();
    final hasUrl = cleanUrl.isNotEmpty && cleanUrl != '#VALUE!' && cleanUrl != 'N/A';

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: borderColor, width: 2.2),
        color: AppTheme.tileBlue,
      ),
      clipBehavior: Clip.antiAlias,
      child: hasUrl
          ? Image.network(
              cleanUrl,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              errorBuilder: (_, _, _) => _defaultPasfoto(initials),
            )
          : _defaultPasfoto(initials),
    );
  }

  Widget _defaultPasfoto(String initials) {
    return Image.asset(
      'assets/images/pasfoto_default.jpg',
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      errorBuilder: (_, _, _) => _fallback(initials),
    );
  }

  Widget _fallback(String initials) {
    return Center(
      child: Text(
        initials,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: size * 0.34,
        ),
      ),
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return 'S';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }
}
