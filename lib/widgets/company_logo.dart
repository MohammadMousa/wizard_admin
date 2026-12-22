import 'package:flutter/material.dart';

import '../config/app_config.dart';
import '../theme/brand.dart';

/// The company's picture on a light tile, or its first letter when it has none
/// (or the picture cannot be loaded). [logoUrl] is the server's relative path.
class CompanyLogo extends StatelessWidget {
  final String? logoUrl;
  final String name;
  final double size;
  const CompanyLogo({super.key, required this.logoUrl, required this.name, required this.size});

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final letter = trimmed.isEmpty ? '' : String.fromCharCode(trimmed.runes.first).toUpperCase();
    final fallback = Center(
      child: Text(letter,
          style: TextStyle(
              fontFamily: Brand.fontDisplay,
              fontWeight: FontWeight.w700,
              fontSize: size * 0.52,
              color: const Color(0xFF2A1646))),
    );
    final url = logoUrl;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      padding: EdgeInsets.all(size * 0.1),
      decoration:
          BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(size * 0.24)),
      child: url == null || url.isEmpty
          ? fallback
          : Image.network('${AppConfig.apiBaseUrl}$url',
              fit: BoxFit.contain, errorBuilder: (_, _, _) => fallback),
    );
  }
}
