import 'package:supabase_flutter/supabase_flutter.dart';

class ChatService {
  static final SupabaseClient _client = Supabase.instance.client;

  static Stream<List> streamOrderMessages({
    int? orderId,
    required String roomType,
  }) {
    final userId = _client.auth.currentUser?.id ?? '';

    if (orderId != null) {
      return _client
          .from('chat_messages')
          .stream(primaryKey: ['id'])
          .eq('order_id', orderId)
          .order('created_at', ascending: true)
          .map((rows) {
            return rows
                .where((r) => (r['room_type'] ?? '').toString().trim() == roomType)
                .map((r) => Map<String, dynamic>.from(r))
                .toList();
          });
    }

    // Mode chat umum Admin untuk user baru yang belum memiliki pesanan
    return _client
        .from('chat_messages')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: true)
        .map((rows) {
          return rows.where((r) {
            final isAdminRoom =
                (r['room_type'] ?? '').toString().trim() == roomType;
            final noOrder = r['order_id'] == null;
            final belongsToUser =
                (r['sender_id'] ?? '').toString() == userId ||
                (r['courier_user_id'] ?? '').toString() == userId;
            return isAdminRoom && noOrder && belongsToUser;
          }).map((r) => Map<String, dynamic>.from(r)).toList();
        });
  }

  static Future<String> _getCurrentSenderName(User user) async {
    try {
      final res = await _client
          .from('users')
          .select('name')
          .eq('id', user.id)
          .maybeSingle();
      final name = (res?['name'] ?? '').toString().trim();
      if (name.isNotEmpty) return name;
    } catch (_) {}
    return user.userMetadata?['name']?.toString() ??
        user.email?.split('@').first ??
        'Pelanggan Kube';
  }

  
  static Future<String> _resolveFallbackUserId(String currentUserId) async {
    try {
      final adminRes = await _client
          .from('users')
          .select('id, roles!inner(name)')
          .ilike('roles.name', '%admin%')
          .limit(1)
          .maybeSingle();
      if (adminRes != null && adminRes['id'] != null) {
        return adminRes['id'].toString();
      }
    } catch (_) {}

    try {
      final anyUser = await _client
          .from('users')
          .select('id')
          .neq('id', currentUserId)
          .limit(1)
          .maybeSingle();
      if (anyUser != null && anyUser['id'] != null) {
        return anyUser['id'].toString();
      }
    } catch (_) {}

    return currentUserId;
  }

  
  static Future<void> sendMessage({
    int? orderId,
    required String roomType,
    required String message,
    String? assignedCourierUserId,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) throw Exception('Sesi pengguna tidak ditemukan.');

    final trimmed = message.trim();
    if (trimmed.isEmpty) return;

    final senderName = await _getCurrentSenderName(user);
    final courierUuid = (assignedCourierUserId != null &&
            assignedCourierUserId.trim().isNotEmpty)
        ? assignedCourierUserId.trim()
        : await _resolveFallbackUserId(user.id);

    final payload = <String, dynamic>{
      'room_type': roomType,
      'courier_user_id': courierUuid,
      'sender_id': user.id,
      'sender_role': 'consumer',
      'sender_name': senderName,
      'message': trimmed,
      'is_read': false,
    };

    if (orderId != null) {
      payload['order_id'] = orderId;
    }

    await _client.from('chat_messages').insert(payload);
  }

  
  static Future<void> markIncomingAsRead({
    int? orderId,
    required String roomType,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) return;

    try {
      if (orderId != null) {
        await _client
            .from('chat_messages')
            .update({'is_read': true})
            .eq('order_id', orderId)
            .eq('room_type', roomType)
            .neq('sender_id', user.id)
            .eq('is_read', false);
      } else {
        await _client
            .from('chat_messages')
            .update({'is_read': true})
            .isFilter('order_id', null)
            .eq('room_type', roomType)
            .eq('courier_user_id', user.id)
            .neq('sender_id', user.id)
            .eq('is_read', false);
      }
    } catch (_) {}
  }
}