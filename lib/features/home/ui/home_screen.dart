import 'package:flutter/material.dart';
import '../../../../core/widgets/custom_bottom_nav.dart';
import '../../../../theme/app_colors.dart';
import '../../chat/ui/order_chat_screen.dart';
import '../../history/ui/history_screen.dart';
import '../../notification/service/notification_service.dart';
import '../../notification/ui/notification_screen.dart';
import '../../order/ui/order_screen.dart';
import '../../profile/service/profile_service.dart';
import '../../profile/ui/profile_screen.dart';
import '../../track/ui/track_screen.dart';
import '../service/home_service.dart';

import 'widgets/expense_card.dart';
import 'widgets/operational_tips_card.dart';
import 'widgets/quick_reorder_card.dart';
import 'widgets/support_card.dart';
import 'widgets/tracking_card.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _userName = 'Mitra Kube';
  String _initials = 'MK';
  Map? _lastOrder;
  Map? _activeOrder;
  num _monthlyTotal = 0;
  int _monthlyQty = 0;

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
  }

  Future<void> _loadDashboardData() async {
    await Future.wait([
      _loadUserHeader(),
      _loadSummary(),
    ]);
  }

  Future<void> _loadUserHeader() async {
    try {
      final data = await ProfileService.getMitraProfile();
      final user = data['user'] as Map;
      final name = (user['name'] ?? 'Mitra Kube').toString().trim();

      if (!mounted) return;
      setState(() {
        _userName = name.isNotEmpty ? name : 'Mitra Kube';
        _initials = _getInitials(_userName);
      });
    } catch (_) {}
  }

  Future<void> _loadSummary() async {
    try {
      final summary = await HomeService.getHomeSummary();
      if (!mounted) return;
      setState(() {
        _lastOrder = summary['lastOrder'] as Map?;
        _activeOrder = summary['activeOrder'] as Map?;
        _monthlyTotal = (summary['monthlyTotal'] as num?) ?? 0;
        _monthlyQty = (summary['monthlyQty'] as int?) ?? 0;
      });
    } catch (_) {}
  }

  String _getInitials(String fullName) {
    final parts = fullName.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts[0].isEmpty) return 'MK';
    if (parts.length == 1) return parts[0][0].toUpperCase();
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour >= 4 && hour < 11) return 'Selamat Pagi';
    if (hour >= 11 && hour < 15) return 'Selamat Siang';
    if (hour >= 15 && hour < 18) return 'Selamat Sore';
    return 'Selamat Malam';
  }

  void _handleQuickReorder() {
    if (_lastOrder == null) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const OrderScreen()),
      ).then((_) => _loadDashboardData());
      return;
    }

    final Map<dynamic, int> prefillQuantities = {};
    final items = (_lastOrder!['order_items'] as List?) ?? [];
    for (final item in items) {
      final pid = item['product_id'];
      final qty = (item['quantity'] as num?)?.toInt() ?? 0;
      if (pid != null && qty > 0) {
        prefillQuantities[pid] = (prefillQuantities[pid] ?? 0) + qty;
      }
    }

    final prevAddress = _lastOrder!['delivery_address']?.toString();
    final prevNotes = _lastOrder!['notes']?.toString();

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => OrderScreen(
          initialQuantities: prefillQuantities,
          initialAddress: prevAddress,
          initialNotes: prevNotes,
        ),
      ),
    ).then((_) => _loadDashboardData());
  }

  void _handleOpenAdminChat() {
    final targetOrder = _activeOrder ?? _lastOrder;
    final int? orderId = targetOrder?['id'] != null
        ? int.tryParse(targetOrder!['id'].toString())
        : null;
    final String orderCode = orderId != null
        ? (targetOrder!['order_code'] ?? '#$orderId').toString()
        : '';

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => OrderChatScreen(
          orderId: orderId,
          orderCode: orderCode,
          roomType: 'consumer_admin',
          recipientName: 'Admin Kube',
          recipientSubtitle: 'Layanan Pelanggan & Bantuan Mitra',
          isOrderClosed: false,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.cerulean,
          onRefresh: _loadDashboardData,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
            children: [
              // Header Logo, Notifikasi & Profile
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Image.asset(
                              'assets/images/logo-icon.png',
                              height: 28,
                              fit: BoxFit.contain,
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              'Kube',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                color: AppColors.black100,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${_getGreeting()}, $_userName 👋',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.black50,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),

                  // Ikon Lonceng Notifikasi + Badge Real-Time
                  StreamBuilder<int>(
                    stream: NotificationService.unreadCountStream(),
                    builder: (context, snapshot) {
                      final unreadCount = snapshot.data ?? 0;
                      return GestureDetector(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const NotificationScreen(),
                            ),
                          );
                        },
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: AppColors.white,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color:
                                      AppColors.cerulean.withValues(alpha: 0.3),
                                ),
                              ),
                              child: const Center(
                                child: Icon(
                                  Icons.notifications_none_rounded,
                                  color: AppColors.cerulean,
                                  size: 22,
                                ),
                              ),
                            ),
                            if (unreadCount > 0)
                              Positioned(
                                top: -2,
                                right: -2,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 2,
                                  ),
                                  constraints: const BoxConstraints(
                                    minWidth: 18,
                                    minHeight: 18,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.red,
                                    shape: unreadCount < 10
                                        ? BoxShape.circle
                                        : BoxShape.rectangle,
                                    borderRadius: unreadCount >= 10
                                        ? BorderRadius.circular(9)
                                        : null,
                                    border: Border.all(
                                      color: AppColors.white,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Center(
                                    child: Text(
                                      unreadCount > 99
                                          ? '99+'
                                          : '$unreadCount',
                                      style: const TextStyle(
                                        color: AppColors.white,
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),

                  const SizedBox(width: 10),

                  // Avatar Profil
                  GestureDetector(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const ProfileScreen(),
                        ),
                      ).then((_) => _loadUserHeader());
                    },
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: AppColors.pattensBlue,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.cerulean.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Center(
                        child: Text(
                          _initials,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppColors.cerulean,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // 1. Kartu Order Cepat (MITRA BARU jika belum pernah pesan)
              QuickReorderCard(
                lastOrder: _lastOrder,
                onActionTap: _handleQuickReorder,
              ),
              const SizedBox(height: 16),

              // 2. Kartu Pengeluaran Bulan Ini (Rp. 0 jika belum ada transaksi)
              ExpenseCard(
                totalAmount: _monthlyTotal,
                totalQty: _monthlyQty,
                onDetailTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const HistoryScreen()),
                  );
                },
              ),
              const SizedBox(height: 16),

              // 3. Kartu Ringkasan Pengiriman (otomatis tersembunyi jika tidak ada pesanan aktif)
              TrackingCard(
                activeOrder: _activeOrder,
                onTrackTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => TrackingScreen(
                        initialOrderId: _activeOrder?['id'],
                      ),
                    ),
                  ).then((_) => _loadDashboardData());
                },
              ),

              // 4. Kartu Bantuan & Komplain (Chat Admin)
              SupportCard(
                onChatTap: _handleOpenAdminChat,
              ),
              const SizedBox(height: 16),

              // 5. Kartu Tips Operasional
              const OperationalTipsCard(),
            ],
          ),
        ),
      ),
      bottomNavigationBar: const CustomBottomNav(currentIndex: 0),
    );
  }
}