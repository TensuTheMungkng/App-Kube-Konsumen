import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/widgets/custom_bottom_nav.dart';
import '../../../../theme/app_colors.dart';
import '../../home/ui/home_screen.dart';
import '../../profile/service/profile_service.dart';
import '../service/order_service.dart';
import 'address_form_sheet.dart';
import 'order_summary_screen.dart';

class OrderScreen extends StatefulWidget {
  final Map<dynamic, int>? initialQuantities;
  final String? initialAddress;
  final String? initialNotes;

  const OrderScreen({
    super.key,
    this.initialQuantities,
    this.initialAddress,
    this.initialNotes,
  });

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  final TextEditingController _notesController = TextEditingController();

  // Data Pemesan & Multi-Alamat
  String _ordererInfo = 'Memuat pemesan...';
  String _selectedAddressLabel = 'Alamat Utama (Profil)';
  String _selectedAddressText = 'Memuat alamat pengiriman...';
  String? _selectedAddressId;
  List _savedAddresses = [];

  // Privilege UMKM
  bool _isActiveUmkm = false;
  bool _isPendingUmkm = false;

  List _products = [];
  Map<String, dynamic>? _defaultPaymentMethod;
  final Map<dynamic, int> _quantities = {};
  bool _isLoadingData = true;
  bool _isSubmitting = false;

  bool get _hasValidAddress {
    return _savedAddresses.isNotEmpty &&
        _selectedAddressText.trim().isNotEmpty &&
        !_selectedAddressText.startsWith('Alamat belum diatur') &&
        !_selectedAddressText.startsWith('Memuat alamat') &&
        !_selectedAddressText.startsWith('Gagal memuat');
  }

  /// Cek apakah masih ada minimal 1 produk yang stoknya mencukupi minimal order
  bool get _hasAnyStockAvailable {
    for (final p in _products) {
      final map = Map<String, dynamic>.from(p as Map);
      final stock = (map['stock'] as num?)?.toInt() ?? 0;
      final minOrder = OrderService.resolveMinOrderQty(
        map,
        isActiveUmkm: _isActiveUmkm,
      );
      if (stock >= minOrder && stock > 0) return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialQuantities != null) {
      _quantities.addAll(widget.initialQuantities!);
    }
    if (widget.initialNotes != null && widget.initialNotes!.trim().isNotEmpty) {
      _notesController.text = widget.initialNotes!.trim();
    }
    _loadInitialData();
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  void _handleHeaderBack() {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const HomeScreen()),
      );
    }
  }

  Future<void> _loadInitialData() async {
    setState(() => _isLoadingData = true);
    await _loadUserPrivilege();
    await Future.wait([
      _loadUserAndAddresses(),
      _loadProducts(),
      _loadDefaultPaymentMethod(),
    ]);
    if (mounted) {
      setState(() => _isLoadingData = false);
    }
  }

  Future<void> _loadUserPrivilege() async {
    try {
      final priv = await OrderService.getUserOrderPrivilege();
      if (!mounted) return;
      setState(() {
        _isActiveUmkm = priv['is_active_umkm'] == true;
        _isPendingUmkm = priv['is_pending_umkm'] == true;
      });
    } catch (_) {}
  }

  Future<void> _loadUserAndAddresses() async {
    String name = 'Mitra Kube';
    String cafeName = '';
    String primaryAddress = '';
    double? primaryLat;
    double? primaryLng;
    List extraAddresses = [];

    try {
      final profileData = await ProfileService.getMitraProfile();
      final user = (profileData['user'] as Map?) ?? {};
      final consumer = (profileData['consumer'] as Map?) ?? {};

      name = (user['name'] ?? 'Mitra Kube').toString().trim();
      cafeName = (consumer['cafe_name'] ?? '').toString().trim();
      primaryAddress = (consumer['address'] ?? '').toString().trim();
      primaryLat = (consumer['latitude'] as num?)?.toDouble();
      primaryLng = (consumer['longitude'] as num?)?.toDouble();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _selectedAddressLabel = 'Mitra Kube';
        _selectedAddressText = 'Gagal memuat profil: $e';
        _ordererInfo = 'Pengguna Aktif';
      });
      return;
    }

    try {
      extraAddresses = await OrderService.getConsumerAddresses();
    } catch (_) {
      extraAddresses = [];
    }

    final List combined = [];

    Map<String, dynamic>? matchingPrimaryRow;
    if (primaryAddress.isNotEmpty) {
      for (final item in extraAddresses) {
        if ((item['address'] ?? '').toString().trim() == primaryAddress) {
          matchingPrimaryRow = item;
          break;
        }
      }

      final baseLabel = matchingPrimaryRow != null
          ? (matchingPrimaryRow['label'] ?? cafeName).toString().trim()
          : (cafeName.isNotEmpty ? cafeName : 'Outlet Utama');

      combined.add({
        'id': matchingPrimaryRow?['id']?.toString(),
        'raw_label': baseLabel,
        'label': '$baseLabel (Alamat Utama)',
        'address': primaryAddress,
        'latitude': matchingPrimaryRow?['latitude'] ?? primaryLat,
        'longitude': matchingPrimaryRow?['longitude'] ?? primaryLng,
        'is_primary': true,
      });
    }

    for (final item in extraAddresses) {
      if (matchingPrimaryRow != null &&
          item['id']?.toString() == matchingPrimaryRow['id']?.toString()) {
        continue;
      }
      final itemAddress = (item['address'] ?? '').toString().trim();
      if (primaryAddress.isNotEmpty && itemAddress == primaryAddress) {
        continue;
      }
      final lbl = (item['label'] ?? 'Alamat Tambahan').toString().trim();
      combined.add({
        'id': item['id']?.toString(),
        'raw_label': lbl,
        'label': lbl,
        'address': itemAddress,
        'latitude': item['latitude'],
        'longitude': item['longitude'],
        'is_primary': false,
      });
    }

    if (!mounted) return;
    setState(() {
      _ordererInfo = name;
      _savedAddresses = combined;

      if (combined.isNotEmpty) {
        final targetAddr = widget.initialAddress?.trim();
        int chosenIndex = -1;

        if (targetAddr != null && targetAddr.isNotEmpty) {
          chosenIndex = combined.indexWhere(
            (e) => e['address'].toString().trim() == targetAddr,
          );
        }

        if (chosenIndex == -1) {
          chosenIndex = combined.indexWhere(
            (e) =>
                e['id'] == _selectedAddressId &&
                e['address'] == _selectedAddressText,
          );
        }

        final chosen =
            chosenIndex != -1 ? combined[chosenIndex] : combined.first;
        _selectedAddressId = chosen['id'] as String?;
        _selectedAddressLabel = chosen['label'].toString();
        _selectedAddressText = chosen['address'].toString();
      } else {
        _selectedAddressId = null;
        _selectedAddressLabel = cafeName.isNotEmpty ? cafeName : name;
        _selectedAddressText =
            'Alamat belum diatur (Ketuk untuk menambah alamat)';
      }
    });
  }

  Future<void> _loadProducts() async {
    try {
      final list = await OrderService.getProducts();
      if (!mounted) return;
      setState(() {
        _products = list;
        for (final p in _products) {
          final map = Map<String, dynamic>.from(p as Map);
          final id = map['id'];
          final stock = (map['stock'] as num?)?.toInt() ?? 0;
          final minOrder = OrderService.resolveMinOrderQty(
            map,
            isActiveUmkm: _isActiveUmkm,
          );
          final currentQty = _quantities[id] ?? 0;

          if (stock < minOrder || stock <= 0) {
            _quantities[id] = 0;
          } else if (currentQty > stock) {
            _quantities[id] = stock;
          } else if (currentQty > 0 && currentQty < minOrder) {
            _quantities[id] = minOrder;
          } else {
            _quantities.putIfAbsent(id, () => 0);
          }
        }
      });
    } catch (_) {}
  }

  Future<void> _loadDefaultPaymentMethod() async {
    try {
      final list = await OrderService.getPaymentMethods();
      if (!mounted) return;
      if (list.isNotEmpty) {
        setState(() {
          _defaultPaymentMethod = Map<String, dynamic>.from(list.first);
        });
      }
    } catch (_) {}
  }

  void _showDirectQuantityDialog({
    required dynamic productId,
    required String productName,
    required int stock,
    required int minOrder,
    required double unitWeightKg,
    required int currentQty,
  }) {
    if (stock <= 0 || stock < minOrder) return;
    final qtyCtrl = TextEditingController(
      text: currentQty > 0 ? currentQty.toString() : '',
    );

    final weightStr = unitWeightKg % 1 == 0
        ? unitWeightKg.toInt().toString()
        : unitWeightKg.toString();

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            'Jumlah Pesanan ($productName)',
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.black100,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                minOrder > 1
                    ? 'Masukkan jumlah sak (1 sak = $weightStr kg, min. $minOrder sak, maks. $stock sak):'
                    : 'Masukkan jumlah sak yang diinginkan (1 sak = $weightStr kg, maks. $stock sak):',
                style: const TextStyle(fontSize: 12, color: AppColors.black70),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: qtyCtrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: GoogleFonts.inter(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.cerulean,
                ),
                decoration: InputDecoration(
                  hintText: 'Contoh: ${minOrder > 1 ? minOrder : 20}',
                  suffixText: 'sak',
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.cerulean),
                  ),
                ),
                onSubmitted: (_) {
                  _applyDirectQuantity(
                    dialogCtx: dialogCtx,
                    rawText: qtyCtrl.text.trim(),
                    productId: productId,
                    stock: stock,
                    minOrder: minOrder,
                  );
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text(
                'Batal',
                style: TextStyle(color: AppColors.black50),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.cerulean,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                elevation: 0,
              ),
              onPressed: () {
                _applyDirectQuantity(
                  dialogCtx: dialogCtx,
                  rawText: qtyCtrl.text.trim(),
                  productId: productId,
                  stock: stock,
                  minOrder: minOrder,
                );
              },
              child: const Text(
                'Terapkan',
                style: TextStyle(
                  color: AppColors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _applyDirectQuantity({
    required BuildContext dialogCtx,
    required String rawText,
    required dynamic productId,
    required int stock,
    required int minOrder,
  }) {
    final parsed = int.tryParse(rawText) ?? 0;
    Navigator.pop(dialogCtx);

    if (parsed <= 0) {
      setState(() => _quantities[productId] = 0);
      return;
    }

    if (parsed < minOrder) {
      setState(() => _quantities[productId] = minOrder);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Minimal pemesanan mitra UMKM adalah $minOrder sak. Jumlah disesuaikan ke $minOrder sak.',
          ),
          backgroundColor: Colors.orange[800],
        ),
      );
      return;
    }

    if (parsed > stock) {
      setState(() => _quantities[productId] = stock);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Jumlah disesuaikan ke stok maksimal ($stock sak).',
          ),
          backgroundColor: Colors.orange[800],
        ),
      );
      return;
    }

    setState(() => _quantities[productId] = parsed);
  }

  Future<void> _openAddressForm({
    Map<String, dynamic>? existingAddress,
    bool isFirstAddress = false,
  }) async {
    final result = await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AddressFormSheet(
        existingAddress: existingAddress,
        isFirstAddress: isFirstAddress,
      ),
    );

    if (result != null && mounted) {
      setState(() {
        _selectedAddressId = result['id']?.toString();
        _selectedAddressLabel = result['label'].toString();
        _selectedAddressText = result['address'].toString();
      });
      await _loadUserAndAddresses();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            existingAddress != null
                ? 'Alamat berhasil diperbarui!'
                : 'Alamat baru berhasil disimpan & dijadikan alamat utama!',
          ),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  Future<void> _confirmDeleteAddress(Map<String, dynamic> item) async {
    final bool isPrimary = item['is_primary'] == true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Hapus Alamat?',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: Text(
          isPrimary
              ? 'Alamat ini adalah alamat utama di Profil kamu. Jika dihapus, alamat di Profil juga akan otomatis diperbarui atau dikosongkan. Lanjutkan?'
              : 'Alamat "${item['label']}" akan dihapus dari daftar alamat tersimpan. Lanjutkan?',
          style: const TextStyle(fontSize: 13, color: AppColors.black70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Batal',
              style: TextStyle(color: AppColors.black50),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Hapus',
              style: TextStyle(
                color: AppColors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await OrderService.deleteConsumerAddress(
        addressId: item['id']?.toString(),
        isPrimaryProfile: isPrimary,
      );
      await _loadUserAndAddresses();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Alamat berhasil dihapus.'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menghapus alamat: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _showAddressPickerSheet() {
    if (_savedAddresses.isEmpty) {
      _openAddressForm(isFirstAddress: true);
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.alto,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Pilih atau Kelola Alamat',
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.black100,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Ketuk alamat untuk memilih, atau ubah/hapus alamat yang ada.',
                  style: TextStyle(fontSize: 12, color: AppColors.black50),
                ),
                const SizedBox(height: 14),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _savedAddresses.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, index) {
                      final item = _savedAddresses[index];
                      final isSelected =
                          item['id'] == _selectedAddressId &&
                          item['address'] == _selectedAddressText;
                      final isPrimary = item['is_primary'] == true;
                      final hasCoords =
                          item['latitude'] != null && item['longitude'] != null;

                      return InkWell(
                        onTap: () {
                          setState(() {
                            _selectedAddressId = item['id'] as String?;
                            _selectedAddressLabel = item['label'].toString();
                            _selectedAddressText = item['address'].toString();
                          });
                          Navigator.pop(sheetCtx);
                        },
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? AppColors.pattensBlue.withValues(alpha: 0.45)
                                : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isSelected
                                  ? AppColors.cerulean
                                  : AppColors.alto,
                              width: isSelected ? 1.5 : 1,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Icon(
                                  isPrimary
                                      ? Icons.store_rounded
                                      : Icons.location_on_rounded,
                                  color: AppColors.cerulean,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            item['label'].toString(),
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: AppColors.black100,
                                            ),
                                          ),
                                        ),
                                        if (hasCoords) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF10B981)
                                                  .withValues(alpha: 0.12),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: const Text(
                                              'Titik GPS',
                                              style: TextStyle(
                                                fontSize: 9,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF059669),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      item['address'].toString(),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppColors.black70,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 4),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Ubah Alamat',
                                    constraints: const BoxConstraints(),
                                    padding: const EdgeInsets.all(6),
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 18,
                                      color: AppColors.cerulean,
                                    ),
                                    onPressed: () {
                                      Navigator.pop(sheetCtx);
                                      _openAddressForm(
                                        existingAddress: item,
                                      );
                                    },
                                  ),
                                  IconButton(
                                    tooltip: 'Hapus Alamat',
                                    constraints: const BoxConstraints(),
                                    padding: const EdgeInsets.all(6),
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                      color: Colors.red,
                                    ),
                                    onPressed: () {
                                      Navigator.pop(sheetCtx);
                                      _confirmDeleteAddress(item);
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppColors.cerulean),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () {
                      Navigator.pop(sheetCtx);
                      _openAddressForm(isFirstAddress: false);
                    },
                    icon: const Icon(
                      Icons.add_location_alt_rounded,
                      color: AppColors.cerulean,
                      size: 20,
                    ),
                    label: const Text(
                      'Tambah Alamat Baru (Titik Peta)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppColors.cerulean,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  int get _totalBag {
    int total = 0;
    for (final qty in _quantities.values) {
      total += qty;
    }
    return total;
  }

  double get _totalWeightKg {
    double total = 0;
    for (final p in _products) {
      final map = Map<String, dynamic>.from(p as Map);
      final id = map['id'];
      final qty = _quantities[id] ?? 0;
      final weight = (map['unit_weight_kg'] as num?)?.toDouble() ?? 10.0;
      total += qty * weight;
    }
    return total;
  }

  num get _totalPrice {
    num total = 0;
    for (final p in _products) {
      final map = Map<String, dynamic>.from(p as Map);
      final id = map['id'];
      final qty = _quantities[id] ?? 0;
      final effectivePrice = OrderService.resolveEffectiveUnitPrice(
        map,
        isActiveUmkm: _isActiveUmkm,
      );
      total += qty * effectivePrice;
    }
    return total;
  }

  String _formatRupiah(num amount) {
    final intVal = amount.round();
    return intVal.toString().replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (Match m) => '${m[1]}.',
        );
  }

  Future<void> _submitOrder() async {
    if (_totalBag <= 0 || _isSubmitting || !_hasAnyStockAvailable) return;

    if (!_hasValidAddress) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Silakan lengkapi alamat pengiriman terlebih dahulu.'),
          backgroundColor: Colors.orange,
        ),
      );
      _openAddressForm(isFirstAddress: true);
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      Map<String, dynamic>? initialPayment = _defaultPaymentMethod;
      if (initialPayment == null) {
        final methods = await OrderService.getPaymentMethods();
        if (methods.isNotEmpty) {
          initialPayment = Map<String, dynamic>.from(methods.first);
          _defaultPaymentMethod = initialPayment;
        }
      }

      if (initialPayment == null) {
        throw Exception('Metode pembayaran belum tersedia di sistem.');
      }

      final List selectedItemsPayload = [];
      final List summaryItems = [];

      for (final p in _products) {
        final map = Map<String, dynamic>.from(p as Map);
        final id = map['id'];
        final qty = _quantities[id] ?? 0;
        final stock = (map['stock'] as num?)?.toInt() ?? 0;
        final minOrder = OrderService.resolveMinOrderQty(
          map,
          isActiveUmkm: _isActiveUmkm,
        );

        if (qty > 0) {
          if (qty < minOrder) {
            throw Exception(
              'Minimal pemesanan mitra UMKM untuk "${map['name']}" adalah $minOrder sak.',
            );
          }
          if (qty > stock) {
            throw Exception(
              'Jumlah "${map['name']}" melebihi stok tersisa ($stock sak).',
            );
          }
          final effectivePrice = OrderService.resolveEffectiveUnitPrice(
            map,
            isActiveUmkm: _isActiveUmkm,
          );
          final subtotal = qty * effectivePrice;
          selectedItemsPayload.add({
            'product_id': id,
            'quantity': qty,
            'price_per_unit': effectivePrice,
            'subtotal': subtotal,
          });
          summaryItems.add({
            'name': map['name'],
            'unit': 'sak',
            'quantity': qty,
            'price_per_unit': effectivePrice,
            'subtotal': subtotal,
          });
        }
      }

      final paymentMethodId = initialPayment['id'];
      final notesText = _notesController.text.trim();
      final orderTotal = _totalPrice;

      final createdOrder = await OrderService.createOrder(
        paymentMethodId: paymentMethodId,
        deliveryAddress: _selectedAddressText,
        deliveryAddressId: _selectedAddressId,
        deliveryType: 'instant',
        scheduledTime: null,
        totalAmount: orderTotal,
        items: selectedItemsPayload,
        notes: notesText.isEmpty ? null : notesText,
      );

      if (!mounted) return;

      final selectedPaymentCopy = Map<String, dynamic>.from(initialPayment);

      setState(() {
        for (final key in _quantities.keys) {
          _quantities[key] = 0;
        }
        _notesController.clear();
      });

      await _loadProducts();
      if (!mounted) return;

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => OrderSummaryScreen(
            orderId: createdOrder['order_code'] ?? createdOrder['id'],
            dbOrderId: createdOrder['id'],
            outletName: _selectedAddressLabel,
            outletAddress: _selectedAddressText,
            ordererInfo: _ordererInfo,
            deliveryScheduleLabel: 'Pengiriman Instan (Hari Ini)',
            paymentMethod: selectedPaymentCopy,
            orderedItems: summaryItems,
            totalAmount: (createdOrder['total_amount'] as num?) ?? orderTotal,
            notes: notesText.isEmpty ? null : notesText,
            isActiveUmkm: _isActiveUmkm,
          ),
        ),
      );
    } catch (e) {
      await _loadProducts();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toString().replaceAll('Exception: ', ''),
          ),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool needsAddress = !_isLoadingData && !_hasValidAddress;
    final bool allOutOfStock =
        !_isLoadingData && _products.isNotEmpty && !_hasAnyStockAvailable;
    final bool canOrder =
        _totalBag > 0 && !_isSubmitting && _hasAnyStockAvailable;

    final weightDisplay = _totalWeightKg % 1 == 0
        ? _totalWeightKg.toInt().toString()
        : _totalWeightKg.toStringAsFixed(1);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: AppColors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            size: 18,
            color: AppColors.black100,
          ),
          onPressed: _handleHeaderBack,
        ),
        title: Text(
          'Pesanan Baru',
          style: GoogleFonts.inter(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: AppColors.black100,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.cerulean,
          onRefresh: _loadInitialData,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
            children: [
              // Info Layanan Pengiriman Instan
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.pattensBlue.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.cerulean.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: AppColors.white,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.bolt_rounded,
                        color: AppColors.cerulean,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                'Pengiriman Instan',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.black100,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.cerulean,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  'Hari Ini',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          const Text(
                            'Pesan hari ini langsung diproses dan dikirim hari ini juga ke lokasi outletmu.',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.black70,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Banner Status Harga & Tempo Khusus UMKM
              if (!_isLoadingData && _isActiveUmkm) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.35),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.verified_rounded,
                        color: Color(0xFF059669),
                        size: 18,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Akun Mitra UMKM Aktif: Berlaku harga grosir UMKM & opsi pembayaran Tempo (DP 50%).',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF065F46),
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (!_isLoadingData && _isPendingUmkm) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.orange.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.hourglass_top_rounded,
                        color: Colors.orange[800],
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Akun Mitra UMKM masih menunggu verifikasi admin. Pemesanan saat ini menggunakan harga reguler.',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.orange[900],
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),

              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'ALAMAT & PEMESAN',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: AppColors.black50,
                      letterSpacing: 0.5,
                    ),
                  ),
                  GestureDetector(
                    onTap: _showAddressPickerSheet,
                    child: Text(
                      needsAddress
                          ? '+ Isi Alamat Wajib'
                          : 'Kelola / Ubah Alamat',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: needsAddress
                            ? Colors.orange[800]
                            : AppColors.cerulean,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              InkWell(
                onTap: _showAddressPickerSheet,
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: needsAddress
                        ? Colors.orange.withValues(alpha: 0.04)
                        : AppColors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: needsAddress ? Colors.orange : AppColors.alto,
                      width: needsAddress ? 1.3 : 1,
                    ),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Icon(
                            needsAddress
                                ? Icons.add_location_alt_rounded
                                : Icons.location_on_rounded,
                            color: needsAddress
                                ? Colors.orange[800]
                                : AppColors.cerulean,
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _selectedAddressLabel,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.black100,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _selectedAddressText,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: needsAddress
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                    color: needsAddress
                                        ? Colors.orange[800]
                                        : AppColors.black50,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right,
                            color: needsAddress
                                ? Colors.orange[800]
                                : AppColors.black50,
                            size: 20,
                          ),
                        ],
                      ),
                      const Divider(
                        height: 20,
                        thickness: 0.8,
                        color: AppColors.alto,
                      ),
                      Row(
                        children: [
                          const Icon(
                            Icons.person_outline_rounded,
                            color: AppColors.cerulean,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          const Text(
                            'Pemesan: ',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.black50,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              _ordererInfo,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppColors.black100,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'KATALOG ES BATU KRISTAL',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: AppColors.black50,
                      letterSpacing: 0.5,
                    ),
                  ),
                  if (!_isLoadingData && _products.isNotEmpty)
                    GestureDetector(
                      onTap: _loadProducts,
                      child: const Row(
                        children: [
                          Icon(
                            Icons.refresh_rounded,
                            size: 13,
                            color: AppColors.cerulean,
                          ),
                          SizedBox(width: 3),
                          Text(
                            'Cek Stok',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: AppColors.cerulean,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),

              if (allOutOfStock) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.red.withValues(alpha: 0.35),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        color: Colors.red,
                        size: 20,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Stok es batu kristal sedang tidak tersedia atau belum mencukupi minimal pemesanan.',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.red,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              if (_isLoadingData)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: CircularProgressIndicator(color: AppColors.cerulean),
                  ),
                )
              else if (_products.isEmpty)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.alto),
                  ),
                  child: const Center(
                    child: Text(
                      'Belum ada produk es kristal tersedia.',
                      style: TextStyle(fontSize: 12, color: AppColors.black50),
                    ),
                  ),
                )
              else
                ..._products.map((product) {
                  final map = Map<String, dynamic>.from(product as Map);
                  final id = map['id'];
                  final name = (map['name'] ?? 'Es Kristal').toString();
                  final regularPrice = (map['price'] as num?) ?? 0;
                  final umkmPrice = (map['umkm_price'] as num?) ?? 0;
                  final hasUmkmDiscount =
                      _isActiveUmkm && umkmPrice > 0 && umkmPrice != regularPrice;
                  final effectivePrice = OrderService.resolveEffectiveUnitPrice(
                    map,
                    isActiveUmkm: _isActiveUmkm,
                  );
                  final minOrder = OrderService.resolveMinOrderQty(
                    map,
                    isActiveUmkm: _isActiveUmkm,
                  );
                  final unitWeightKg =
                      (map['unit_weight_kg'] as num?)?.toDouble() ?? 10.0;
                  final weightLabel = unitWeightKg % 1 == 0
                      ? unitWeightKg.toInt().toString()
                      : unitWeightKg.toString();

                  final stock = (map['stock'] as num?)?.toInt() ?? 0;
                  final qty = _quantities[id] ?? 0;

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _buildProductCard(
                      title: name,
                      effectivePrice: _formatRupiah(effectivePrice),
                      regularPrice:
                          hasUmkmDiscount ? _formatRupiah(regularPrice) : null,
                      isUmkmPriceApplied:
                          _isActiveUmkm && umkmPrice > 0,
                      minOrder: minOrder,
                      unit: 'sak ($weightLabel kg)',
                      stockUnit: 'sak',
                      stock: stock,
                      quantity: qty,
                      onTapQuantity: () => _showDirectQuantityDialog(
                        productId: id,
                        productName: name,
                        stock: stock,
                        minOrder: minOrder,
                        unitWeightKg: unitWeightKg,
                        currentQty: qty,
                      ),
                      onDecrement: () {
                        if (qty <= 0) return;
                        if (qty <= minOrder) {
                          setState(() => _quantities[id] = 0);
                        } else {
                          setState(() => _quantities[id] = qty - 1);
                        }
                      },
                      onIncrement: () {
                        if (stock <= 0 || stock < minOrder) return;
                        if (qty == 0) {
                          setState(() => _quantities[id] = minOrder);
                          if (minOrder > 1) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Minimal pemesanan mitra UMKM untuk $name adalah $minOrder sak.',
                                ),
                                duration: const Duration(seconds: 2),
                                backgroundColor: AppColors.cerulean,
                              ),
                            );
                          }
                        } else if (qty < stock) {
                          setState(() => _quantities[id] = qty + 1);
                        } else {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Maksimal pemesanan sesuai sisa stok ($stock sak).',
                              ),
                              duration: const Duration(seconds: 2),
                              backgroundColor: Colors.orange[800],
                            ),
                          );
                        }
                      },
                    ),
                  );
                }),
              const SizedBox(height: 8),

              const Text(
                'CATATAN PENGIRIMAN (OPSIONAL)',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: AppColors.black50,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _notesController,
                maxLines: 2,
                decoration: InputDecoration(
                  hintText: 'Misal: Taruh di dalam freezer bagian belakang kafe',
                  hintStyle: const TextStyle(
                    fontSize: 12,
                    color: AppColors.black50,
                  ),
                  fillColor: AppColors.white,
                  filled: true,
                  contentPadding: const EdgeInsets.all(12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.alto),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.alto),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.cerulean),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
              color: AppColors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 10,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TOTAL PESANAN ($_totalBag Sak · $weightDisplay Kg)',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: AppColors.black50,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Rp. ${_formatRupiah(_totalPrice)}',
                        style: GoogleFonts.inter(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: AppColors.black100,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 44,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          canOrder ? AppColors.cerulean : AppColors.alto,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                    ),
                    onPressed: canOrder ? _submitOrder : null,
                    child: _isSubmitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.white,
                            ),
                          )
                        : Text(
                            allOutOfStock ? 'Stok Habis' : 'Pesan',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: AppColors.white,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
          const CustomBottomNav(currentIndex: 1),
        ],
      ),
    );
  }

  Widget _buildProductCard({
    required String title,
    required String effectivePrice,
    String? regularPrice,
    required bool isUmkmPriceApplied,
    required int minOrder,
    required String unit,
    required String stockUnit,
    required int stock,
    required int quantity,
    required VoidCallback onTapQuantity,
    required VoidCallback onDecrement,
    required VoidCallback onIncrement,
  }) {
    final bool isInsufficientForMin = stock > 0 && stock < minOrder;
    final bool isOutOfStock = stock <= 0 || isInsufficientForMin;
    final bool isLowStock = !isOutOfStock && stock <= (minOrder + 5);
    final bool canIncrement = !isOutOfStock && quantity < stock;

    final Color badgeBgColor = isOutOfStock
        ? Colors.red.withValues(alpha: 0.12)
        : isLowStock
            ? Colors.orange.withValues(alpha: 0.14)
            : const Color(0xFF10B981).withValues(alpha: 0.12);

    final Color badgeTextColor = isOutOfStock
        ? Colors.red[700]!
        : isLowStock
            ? Colors.orange[800]!
            : const Color(0xFF059669);

    final String stockLabel = stock <= 0
        ? 'Stok Habis'
        : isInsufficientForMin
            ? 'Stok < Min ($stock/$minOrder)'
            : isLowStock
                ? 'Sisa $stock $stockUnit'
                : 'Stok: $stock $stockUnit';

    return Opacity(
      opacity: isOutOfStock ? 0.65 : 1.0,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isOutOfStock
                ? Colors.red.withValues(alpha: 0.3)
                : AppColors.alto,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isOutOfStock
                    ? Colors.grey.withValues(alpha: 0.15)
                    : AppColors.pattensBlue,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.ac_unit_rounded,
                color: isOutOfStock ? AppColors.black50 : AppColors.cerulean,
                size: 26,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: AppColors.black100,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: badgeBgColor,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          stockLabel,
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: badgeTextColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (isUmkmPriceApplied || minOrder > 1) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (isUmkmPriceApplied)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.pattensBlue,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: const Text(
                              'Harga Mitra UMKM',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: AppColors.cerulean,
                              ),
                            ),
                          ),
                        if (minOrder > 1)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.orange.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              'Min. $minOrder $stockUnit',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: Colors.orange[800],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 5),
                  if (regularPrice != null)
                    Text(
                      'Rp. $regularPrice',
                      style: const TextStyle(
                        fontSize: 10,
                        decoration: TextDecoration.lineThrough,
                        color: AppColors.black50,
                      ),
                    ),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'Rp. $effectivePrice ',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: isOutOfStock
                                ? AppColors.black50
                                : AppColors.cerulean,
                          ),
                        ),
                        TextSpan(
                          text: '/ $unit',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.black50,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Row(
              children: [
                InkWell(
                  onTap: (!isOutOfStock && quantity > 0) ? onDecrement : null,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: (!isOutOfStock && quantity > 0)
                          ? AppColors.pattensBlue
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.remove,
                      size: 16,
                      color: (!isOutOfStock && quantity > 0)
                          ? AppColors.black100
                          : AppColors.black50,
                    ),
                  ),
                ),
                InkWell(
                  onTap: isOutOfStock ? null : onTapQuantity,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isOutOfStock
                            ? AppColors.alto
                            : AppColors.cerulean.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      '$quantity',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: isOutOfStock
                            ? AppColors.black50
                            : AppColors.black100,
                      ),
                    ),
                  ),
                ),
                InkWell(
                  onTap: canIncrement ? onIncrement : null,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: canIncrement ? AppColors.cerulean : AppColors.alto,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.add,
                      size: 16,
                      color: AppColors.white,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}