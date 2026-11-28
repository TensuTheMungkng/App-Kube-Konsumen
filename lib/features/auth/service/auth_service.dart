import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthService {
  static final SupabaseClient _client = Supabase.instance.client;

  static User? get currentUser => _client.auth.currentUser;
  static Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;

  /// Mendaftarkan akun baru baik sebagai Konsumen Umum ('consumer' / role_id 2)
  /// maupun Mitra UMKM ('umkm' / role_id 6) beserta koordinat lokasi peta.
  static Future<AuthResponse> registerAccount({
    required bool isUmkm,
    required String name,
    required String email,
    required String phone,
    required String address,
    double? latitude,
    double? longitude,
    required String password,
  }) async {
    final cleanName = name.trim();
    final cleanEmail = email.trim();
    final cleanPhone = phone.trim();
    final cleanAddress = address.trim();
    final roleName = isUmkm ? 'umkm' : 'consumer';
    final int targetRoleId = isUmkm ? 6 : 2;

    final response = await _client.auth.signUp(
      email: cleanEmail,
      password: password,
      data: {
        'full_name': cleanName,
        'name': cleanName,
        'phone': cleanPhone,
        'address': cleanAddress,
        'latitude': latitude,
        'longitude': longitude,
        'cafe_name': isUmkm ? cleanName : null,
        'role': roleName,
        'role_id': targetRoleId,
      },
    );

    final userId = response.user?.id;
    if (userId != null) {
      int resolvedRoleId = targetRoleId;
      try {
        final roleRow = await _client
            .from('roles')
            .select('id')
            .eq('name', roleName)
            .maybeSingle();

        if (roleRow != null && roleRow['id'] != null) {
          resolvedRoleId = int.tryParse(roleRow['id'].toString()) ?? targetRoleId;
        }
      } catch (_) {}

      await _client.from('users').upsert({
        'id': userId,
        'role_id': resolvedRoleId,
        'name': cleanName,
        'email': cleanEmail,
        'phone': cleanPhone,
        'account_status': isUmkm ? 'pending' : 'active',
        'must_change_password': false,
        'updated_at': DateTime.now().toIso8601String(),
      }, onConflict: 'id');

      await _client.from('consumer_profiles').upsert({
        'user_id': userId,
        'cafe_name': isUmkm ? cleanName : null,
        'address': cleanAddress,
        'latitude': latitude,
        'longitude': longitude,
      }, onConflict: 'user_id');
    }

    return response;
  }

  /// Login dan kembalikan info status akun serta role pengguna
  static Future login({
    required String email,
    required String password,
  }) async {
    final authRes = await _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );

    final userId = authRes.user?.id;
    String accountStatus = 'active';
    String roleName = 'consumer';

    if (userId != null) {
      final userRow = await _client
          .from('users')
          .select('account_status, role_id, roles(name)')
          .eq('id', userId)
          .maybeSingle();

      if (userRow != null) {
        accountStatus =
            (userRow['account_status'] ?? 'active').toString().toLowerCase();
        final roleData = userRow['roles'];
        if (roleData is Map && roleData['name'] != null) {
          roleName = roleData['name'].toString().toLowerCase();
        } else if (userRow['role_id'] == 6) {
          roleName = 'umkm';
        }
      }

      if (accountStatus == 'suspended' ||
          accountStatus == 'banned' ||
          accountStatus == 'rejected') {
        await _client.auth.signOut();
        throw const AuthException(
          'Akun Anda dinonaktifkan oleh admin. Hubungi layanan pelanggan Kube.',
        );
      }
    }

    return {
      'auth': authRes,
      'account_status': accountStatus,
      'role': roleName,
    };
  }

  static Future<void> sendPasswordResetEmail(String email) async {
    final redirectUrl = kIsWeb
        ? Uri.base.origin
        : 'io.supabase.kube://reset-callback/';

    await _client.auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: redirectUrl,
    );
  }

  static Future<void> updateNewPassword(String newPassword) async {
    await _client.auth.updateUser(
      UserAttributes(password: newPassword.trim()),
    );
  }

  static Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final email = _client.auth.currentUser?.email;
    if (email == null || email.isEmpty) {
      throw Exception('Sesi akun tidak ditemukan. Silakan login ulang.');
    }

    await _client.auth.signInWithPassword(
      email: email,
      password: currentPassword.trim(),
    );

    await _client.auth.updateUser(
      UserAttributes(password: newPassword.trim()),
    );
  }

  static Future<void> logout() async {
    await _client.auth.signOut();
  }
}