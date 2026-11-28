import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RealtimeNotificationService {
  static final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();
  static RealtimeChannel? _orderChannel;
  static RealtimeChannel? _userChannel;
  static bool _isInitialized = false;

  static const String _channelId = 'kube_popup_v3';
  static const String _channelName = 'Update Pesanan & Akun Kube';

  /// Inisialisasi plugin notifikasi lokal, channel pop-up & izin di Android 13+
  static Future<void> initialize() async {
    if (_isInitialized || kIsWeb) return;

    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const initSettings = InitializationSettings(android: androidSettings);

    await _notifications.initialize(initSettings);

    final androidPlugin =
        _notifications.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    await androidPlugin?.requestNotificationsPermission();

    const channel = AndroidNotificationChannel(
      _channelId,
      _channelName,
      description:
          'Notifikasi perubahan status pesanan es batu kristal dan status akun',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
    );
    await androidPlugin?.createNotificationChannel(channel);

    _isInitialized = true;
  }

  /// Menampilkan pop-up notifikasi di layar & status bar HP
  static Future<void> showNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    if (kIsWeb) return;
    if (!_isInitialized) await initialize();

    const androidDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription:
          'Notifikasi perubahan status pesanan es batu kristal dan status akun',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      fullScreenIntent: true,
      ticker: 'Kube',
    );

    await _notifications.show(
      id,
      title,
      body,
      const NotificationDetails(android: androidDetails),
    );
  }

  /// Mulai dengarkan perubahan status order & status akun user yang sedang login
  static void startListeningForUser(String userId) {
    if (kIsWeb) return;
    stopListening();

    final client = Supabase.instance.client;

    // 1. Listener perubahan status pesanan (orders) -> pakai order_status & order_code
    _orderChannel = client
        .channel('public:orders:user_$userId')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'orders',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'consumer_id',
            value: userId,
          ),
          callback: (payload) {
            final newRecord = payload.newRecord;
            final oldRecord = payload.oldRecord;

            final newStatus = (newRecord['order_status'] ?? '')
                .toString()
                .toLowerCase();
            final oldStatus = (oldRecord['order_status'] ?? '')
                .toString()
                .toLowerCase();

            final newPay = (newRecord['payment_status'] ?? '')
                .toString()
                .toLowerCase();
            final oldPay = (oldRecord['payment_status'] ?? '')
                .toString()
                .toLowerCase();

            final orderCode =
                (newRecord['order_code'] ?? newRecord['id'] ?? '')
                    .toString();

            if (newPay.isNotEmpty && newPay != oldPay) {
              if (newPay == 'paid') {
                showNotification(
                  id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
                  title: 'Pembayaran Terverifikasi',
                  body: 'Pembayaran pesanan #$orderCode telah dikonfirmasi admin.',
                );
              } else if (newPay == 'rejected' || newPay == 'failed') {
                showNotification(
                  id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
                  title: 'Pembayaran Ditolak',
                  body:
                      'Bukti pembayaran #$orderCode ditolak. Silakan cek kembali.',
                );
              }
            }

            if (newStatus.isNotEmpty && newStatus != oldStatus) {
              final message = _mapOrderStatusMessage(newStatus, orderCode);
              showNotification(
                id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
                title: message['title']!,
                body: message['body']!,
              );
            }
          },
        )
        .subscribe();

    // 2. Listener verifikasi akun Mitra UMKM (users)
    _userChannel = client
        .channel('public:users:user_$userId')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'users',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: userId,
          ),
          callback: (payload) {
            final newStatus = (payload.newRecord['account_status'] ?? '')
                .toString()
                .toLowerCase();
            final oldStatus = (payload.oldRecord['account_status'] ?? '')
                .toString()
                .toLowerCase();

            if (newStatus == 'active' && oldStatus != 'active') {
              showNotification(
                id: 99901,
                title: 'Akun Mitra UMKM Aktif!',
                body:
                    'Akun Anda telah diverifikasi admin. Harga grosir khusus UMKM kini berlaku.',
              );
            }
          },
        )
        .subscribe();
  }

  static Map<String, String> _mapOrderStatusMessage(
    String status,
    String orderNumber,
  ) {
    final code = orderNumber.isNotEmpty ? '#$orderNumber' : 'Anda';
    switch (status) {
      case 'confirmed':
      case 'processing':
      case 'diproses':
        return {
          'title': 'Pesanan Sedang Diproses',
          'body':
              'Pesanan $code sedang disiapkan oleh tim pabrik Kube Crystal Ice.',
        };
      case 'delivering':
      case 'shipped':
      case 'dikirim':
        return {
          'title': 'Kurir Sedang Menuju Lokasi!',
          'body':
              'Pesanan $code sedang dalam perjalanan ke titik lokasi outlet Anda.',
        };
      case 'completed':
      case 'delivered':
      case 'selesai':
        return {
          'title': 'Pesanan Selesai Diantar',
          'body':
              'Pesanan $code telah sampai. Terima kasih telah memesan di Kube!',
        };
      case 'cancelled':
      case 'dibatalkan':
        return {
          'title': 'Pesanan Dibatalkan',
          'body':
              'Pesanan $code telah dibatalkan. Silakan cek detail riwayat pesanan.',
        };
      default:
        return {
          'title': 'Update Status Pesanan',
          'body': 'Status pesanan $code berubah menjadi: $status.',
        };
    }
  }

  /// Hentikan listener saat logout
  static Future<void> stopListening() async {
    final client = Supabase.instance.client;
    if (_orderChannel != null) {
      await client.removeChannel(_orderChannel!);
      _orderChannel = null;
    }
    if (_userChannel != null) {
      await client.removeChannel(_userChannel!);
      _userChannel = null;
    }
  }
}