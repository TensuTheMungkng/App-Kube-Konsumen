import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../service/auth_service.dart';
import '../ui/login_screen.dart';

class AuthLogic {
  static Future<void> handleRegister({
    required BuildContext context,
    required bool isUmkm,
    required String fullName,
    required String email,
    required String phone,
    required String address,
    double? latitude,
    double? longitude,
    required String password,
    required String confirmPassword,
    required VoidCallback onStartLoading,
    required VoidCallback onStopLoading,
  }) async {
    if (fullName.trim().isEmpty ||
        email.trim().isEmpty ||
        phone.trim().isEmpty ||
        address.trim().isEmpty ||
        password.isEmpty) {
      _showSnackBar(context, 'Semua kolom wajib diisi!', isError: true);
      return;
    }

    if (phone.trim().length < 9) {
      _showSnackBar(context, 'Masukkan nomor HP / WhatsApp yang valid.',
          isError: true);
      return;
    }

    if (password.length < 6) {
      _showSnackBar(context, 'Kata sandi minimal 6 karakter.', isError: true);
      return;
    }

    if (password != confirmPassword) {
      _showSnackBar(context, 'Konfirmasi kata sandi tidak cocok.',
          isError: true);
      return;
    }

    onStartLoading();

    try {
      await AuthService.registerAccount(
        isUmkm: isUmkm,
        name: fullName,
        email: email,
        phone: phone,
        address: address,
        latitude: latitude,
        longitude: longitude,
        password: password,
      );

      await AuthService.logout();

      if (!context.mounted) return;
      _showSnackBar(
        context,
        isUmkm
            ? 'Pendaftaran Mitra UMKM berhasil! Akun menunggu verifikasi admin untuk tarif khusus.'
            : 'Akun berhasil dibuat! Silakan masuk.',
      );

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => const LoginScreen()),
      );
    } on AuthException catch (e) {
      if (!context.mounted) return;
      _showSnackBar(context, e.message, isError: true);
    } catch (e) {
      if (!context.mounted) return;
      _showSnackBar(
        context,
        'Gagal mendaftarkan akun: $e',
        isError: true,
      );
    } finally {
      onStopLoading();
    }
  }

  static Future<void> handleLogin({
    required BuildContext context,
    required String email,
    required String password,
    required Widget targetScreen,
    required VoidCallback onStartLoading,
    required VoidCallback onStopLoading,
  }) async {
    if (email.isEmpty || password.isEmpty) {
      _showSnackBar(context, 'Email dan kata sandi wajib diisi!', isError: true);
      return;
    }

    onStartLoading();

    try {
      final res = await AuthService.login(email: email, password: password);
      final role = res['role'] ?? 'consumer';
      final status = res['account_status'] ?? 'active';

      if (!context.mounted) return;
      if (role == 'umkm' && status == 'pending') {
        _showSnackBar(
          context,
          'Selamat datang! Akun UMKM Anda masih menunggu verifikasi admin (tarif umum berlaku sementara).',
        );
      } else {
        _showSnackBar(context, 'Selamat datang kembali!');
      }

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => targetScreen),
        (route) => false,
      );
    } on AuthException catch (e) {
      if (!context.mounted) return;
      _showSnackBar(context, 'Gagal masuk: ${e.message}', isError: true);
    } catch (e) {
      if (!context.mounted) return;
      _showSnackBar(context, 'Gagal terhubung ke server.', isError: true);
    } finally {
      onStopLoading();
    }
  }

  static void _showSnackBar(BuildContext context, String message,
      {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor:
            isError ? Colors.red.shade600 : const Color(0xFF10B981),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}