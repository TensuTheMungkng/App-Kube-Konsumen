import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../theme/app_colors.dart';
import '../service/order_service.dart';

class OrderSummaryScreen extends StatefulWidget {
  final dynamic orderId;
  final dynamic dbOrderId;
  final String outletName;
  final String outletAddress;
  final String ordererInfo;
  final String deliveryScheduleLabel;
  final Map<dynamic, dynamic> paymentMethod;
  final List<dynamic> orderedItems;
  final num totalAmount;
  final String? notes;
  final String? initialPaymentStatus;
  final String? initialPaymentProofUrl;
  final String? initialPaymentScheme;
  final num? initialDpAmount;
  final num? initialRemainingAmount;
  final bool isActiveUmkm;

  const OrderSummaryScreen({
    super.key,
    required this.orderId,
    required this.dbOrderId,
    required this.outletName,
    required this.outletAddress,
    required this.ordererInfo,
    required this.deliveryScheduleLabel,
    required this.paymentMethod,
    required this.orderedItems,
    required this.totalAmount,
    this.notes,
    this.initialPaymentStatus,
    this.initialPaymentProofUrl,
    this.initialPaymentScheme,
    this.initialDpAmount,
    this.initialRemainingAmount,
    this.isActiveUmkm = false,
  });

  @override
  State<OrderSummaryScreen> createState() => _OrderSummaryScreenState();
}

class _OrderSummaryScreenState extends State<OrderSummaryScreen> {
  final ImagePicker _picker = ImagePicker();
  late Map<String, dynamic> _currentPaymentMethod;
  List _availablePaymentMethods = [];
  bool _isUpdatingPaymentMethod = false;
  bool _isUpdatingScheme = false;
  bool _isConfirming = false;
  bool _isConfirmed = false;
  bool _isDpPaid = false;
  String? _uploadedProofUrl;
  String? _dpProofUrl;
  late String _paymentScheme; // 'full' atau 'dp'
  late bool _isUmkmUser;

  @override
  void initState() {
    super.initState();
    _currentPaymentMethod = Map<String, dynamic>.from(widget.paymentMethod);
    _isUmkmUser = widget.isActiveUmkm;

    final initScheme =
        (widget.initialPaymentScheme ?? 'full').toLowerCase().trim();
    _paymentScheme = initScheme == 'dp' ? 'dp' : 'full';
    if (_paymentScheme == 'dp') {
      _isUmkmUser = true;
    }

    final initStatus = (widget.initialPaymentStatus ?? '').toLowerCase().trim();
    if (initStatus == 'dp_paid') {
      _isDpPaid = true;
      _isConfirmed = false; // Buka kembali tombol upload untuk pelunasan
      if (widget.initialPaymentProofUrl != null &&
          widget.initialPaymentProofUrl!.trim().isNotEmpty) {
        _dpProofUrl = widget.initialPaymentProofUrl;
      }
    } else if (initStatus == 'waiting_verification' || initStatus == 'paid') {
      _isConfirmed = true;
      if (widget.initialPaymentProofUrl != null &&
          widget.initialPaymentProofUrl!.trim().isNotEmpty) {
        _uploadedProofUrl = widget.initialPaymentProofUrl;
      }
    } else if (widget.initialPaymentProofUrl != null &&
        widget.initialPaymentProofUrl!.trim().isNotEmpty) {
      _uploadedProofUrl = widget.initialPaymentProofUrl;
    }

    _syncUmkmPrivilegeIfNeeded();
    _loadAvailablePaymentMethods();
  }

  Future<void> _syncUmkmPrivilegeIfNeeded() async {
    if (_isUmkmUser) return;
    try {
      final priv = await OrderService.getUserOrderPrivilege();
      if (!mounted) return;
      if (priv['is_active_umkm'] == true) {
        setState(() => _isUmkmUser = true);
      }
    } catch (_) {}
  }

  bool _checkIsCod(Map<dynamic, dynamic> method) {
    final name = (method['name'] ?? '').toString().toLowerCase();
    final code = (method['code'] ?? '').toString().toUpperCase();
    return code == 'COD' || name.contains('tunai') || name.contains('cash');
  }

  bool _checkIsQris(Map<dynamic, dynamic> method) {
    final name = (method['name'] ?? '').toString().toLowerCase();
    final code = (method['code'] ?? '').toString().toUpperCase();
    return code == 'QRIS' || name.contains('qris');
  }

  /// DP hanya boleh via Transfer Bank (bukan Cash/COD & bukan QRIS)
  bool _isTransferMethod(Map<dynamic, dynamic> method) {
    return !_checkIsCod(method) && !_checkIsQris(method);
  }

  num get _dpNominal {
    if (_paymentScheme != 'dp') return widget.totalAmount;
    if (widget.initialPaymentScheme == 'dp' &&
        (widget.initialDpAmount ?? 0) > 0) {
      return widget.initialDpAmount!;
    }
    return (widget.totalAmount * 0.5).round();
  }

  num get _remainingNominal {
    if (_paymentScheme != 'dp') return 0;
    if (widget.initialPaymentScheme == 'dp' &&
        (widget.initialRemainingAmount ?? 0) > 0) {
      return widget.initialRemainingAmount!;
    }
    return widget.totalAmount - _dpNominal;
  }

  Future<void> _loadAvailablePaymentMethods() async {
    try {
      final list = await OrderService.getPaymentMethods();
      if (!mounted) return;
      setState(() {
        _availablePaymentMethods =
            list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      });
    } catch (_) {}
  }

  Future<void> _changePaymentScheme(String newScheme) async {
    if (!_isUmkmUser || _isDpPaid) return;
    if (_paymentScheme == newScheme || _isUpdatingScheme) return;
    setState(() => _isUpdatingScheme = true);

    final num nextDp =
        newScheme == 'dp'
            ? (widget.totalAmount * 0.5).round()
            : widget.totalAmount;
    final num nextRemaining =
        newScheme == 'dp' ? (widget.totalAmount - nextDp) : 0;

    try {
      Map<String, dynamic> targetMethod = _currentPaymentMethod;

      if (newScheme == 'dp' && !_isTransferMethod(_currentPaymentMethod)) {
        if (_availablePaymentMethods.isEmpty) {
          final list = await OrderService.getPaymentMethods();
          _availablePaymentMethods =
              list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        }
        final transferMethods = _availablePaymentMethods
            .where((m) => _isTransferMethod(m))
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
        if (transferMethods.isEmpty) {
          throw Exception(
            'Metode Transfer Bank belum tersedia untuk pembayaran DP.',
          );
        }
        targetMethod = transferMethods.first;
      }

      if (targetMethod['id'] != _currentPaymentMethod['id']) {
        await OrderService.updateOrderPaymentMethod(
          orderId: widget.dbOrderId,
          paymentMethodId: targetMethod['id'],
          paymentScheme: newScheme,
          dpAmount: nextDp,
          remainingAmount: nextRemaining,
        );
      } else {
        await OrderService.updateOrderPaymentScheme(
          orderId: widget.dbOrderId,
          paymentScheme: newScheme,
          dpAmount: nextDp,
          remainingAmount: nextRemaining,
        );
      }

      if (!mounted) return;
      setState(() {
        _currentPaymentMethod = Map<String, dynamic>.from(targetMethod);
        _paymentScheme = newScheme;
        _isUpdatingScheme = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUpdatingScheme = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceAll('Exception: ', '')),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _changePaymentMethod(Map<String, dynamic> newMethod) async {
    if (newMethod['id'] == _currentPaymentMethod['id']) return;

    if (_paymentScheme == 'dp' && !_isTransferMethod(newMethod)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pembayaran DP / Tempo hanya mendukung metode Transfer Bank.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _isUpdatingPaymentMethod = true);
    final num nextDp =
        _paymentScheme == 'dp'
            ? (widget.totalAmount * 0.5).round()
            : widget.totalAmount;
    final num nextRemaining =
        _paymentScheme == 'dp' ? (widget.totalAmount - nextDp) : 0;

    try {
      await OrderService.updateOrderPaymentMethod(
        orderId: widget.dbOrderId,
        paymentMethodId: newMethod['id'],
        paymentScheme: _paymentScheme,
        dpAmount: nextDp,
        remainingAmount: nextRemaining,
      );

      if (!mounted) return;
      setState(() {
        _currentPaymentMethod = Map<String, dynamic>.from(newMethod);
        _isUpdatingPaymentMethod = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Metode pembayaran diubah ke ${newMethod['name']}'),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUpdatingPaymentMethod = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal mengubah metode pembayaran: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _showPaymentMethodPickerSheet() {
    if (_availablePaymentMethods.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Memuat daftar metode pembayaran...')),
      );
      _loadAvailablePaymentMethods();
      return;
    }

    final bool isDpMode = _isUmkmUser && _paymentScheme == 'dp';
    final List filteredMethods = isDpMode
        ? _availablePaymentMethods
            .where((m) => _isTransferMethod(m))
            .map((m) => Map<String, dynamic>.from(m))
            .toList()
        : _availablePaymentMethods
            .map((m) => Map<String, dynamic>.from(m))
            .toList();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(sheetCtx).size.height * 0.62,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 14),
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pilih Metode Pembayaran',
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppColors.black100,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isDpMode
                            ? 'Skema Tempo (DP 50%) hanya tersedia melalui Transfer Bank.'
                            : 'Pilih metode pembayaran yang paling nyaman untuk pesanan ini.',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.black50,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                    itemCount: filteredMethods.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, index) {
                      final method = filteredMethods[index];
                      final isSelected =
                          method['id'] == _currentPaymentMethod['id'];
                      final mName = (method['name'] ?? '').toString();
                      final mCode =
                          (method['code'] ?? '').toString().toUpperCase();
                      final accNum =
                          (method['account_number'] ?? '').toString().trim();

                      IconData icon = Icons.account_balance_outlined;
                      String subtitle =
                          accNum.isNotEmpty
                              ? 'No. Rek: $accNum'
                              : 'Transfer Bank';

                      if (mCode == 'COD' ||
                          mName.toLowerCase().contains('tunai')) {
                        icon = Icons.payments_outlined;
                        subtitle = 'Bayar langsung ke kurir saat es tiba';
                      } else if (mCode == 'QRIS' ||
                          mName.toLowerCase().contains('qris')) {
                        icon = Icons.qr_code_2_rounded;
                        subtitle = 'Scan QRIS semua e-wallet & mobile banking';
                      }

                      return InkWell(
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          _changePaymentMethod(method);
                        },
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color:
                                isSelected
                                    ? AppColors.pattensBlue.withValues(
                                      alpha: 0.45,
                                    )
                                    : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color:
                                  isSelected
                                      ? AppColors.cerulean
                                      : AppColors.alto,
                              width: isSelected ? 1.5 : 1,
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
                                child: Icon(
                                  icon,
                                  color: AppColors.cerulean,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      mName,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.black100,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      subtitle,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppColors.black50,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                isSelected
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_off,
                                color:
                                    isSelected
                                        ? AppColors.cerulean
                                        : AppColors.alto,
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _formatRupiah(num amount) {
    final intVal = amount.round();
    return intVal.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]}.',
    );
  }

  void _copyToClipboard(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label berhasil disalin'),
        backgroundColor: AppColors.cerulean,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _pickAndUploadPaymentProof(ImageSource source) async {
    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 1280,
      );

      if (picked == null) return;

      setState(() => _isConfirming = true);

      final bytes = await picked.readAsBytes();
      final proofUrl = await OrderService.uploadPaymentProofAndConfirm(
        orderId: widget.dbOrderId,
        fileBytes: bytes,
        fileName: picked.name,
        paymentScheme: _isUmkmUser ? _paymentScheme : 'full',
        dpAmount: _dpNominal,
        remainingAmount: _remainingNominal,
      );

      if (!mounted) return;
      setState(() {
        _isConfirming = false;
        _isConfirmed = true;
        _uploadedProofUrl = proofUrl;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isDpPaid
                ? 'Bukti pelunasan sisa 50% berhasil dikirim! Menunggu verifikasi admin.'
                : (_isUmkmUser && _paymentScheme == 'dp')
                    ? 'Bukti transfer DP berhasil dikirim! Menunggu verifikasi admin.'
                    : 'Bukti pembayaran berhasil dikirim! Menunggu verifikasi admin.',
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isConfirming = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal mengunggah bukti pembayaran: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _showUploadSourceSheet() {
    final bool isDp = _isUmkmUser && _paymentScheme == 'dp';
    final bool isSettlementUpload = isDp && _isDpPaid;

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder:
          (ctx) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isSettlementUpload
                        ? 'Unggah Bukti Pelunasan (Sisa 50%)'
                        : isDp
                            ? 'Unggah Bukti Transfer DP (50%)'
                            : 'Unggah Bukti Pembayaran',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppColors.black100,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isSettlementUpload
                        ? 'Pastikan nominal pelunasan sebesar Rp. ${_formatRupiah(_remainingNominal)} terlihat jelas.'
                        : isDp
                            ? 'Pastikan nominal transfer DP sebesar Rp. ${_formatRupiah(_dpNominal)} terlihat jelas.'
                            : 'Pilih foto struk transfer atau screenshot bukti pembayaran kamu.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.black50,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.pattensBlue,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.photo_library_outlined,
                        color: AppColors.cerulean,
                      ),
                    ),
                    title: const Text(
                      'Pilih dari Galeri',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      _pickAndUploadPaymentProof(ImageSource.gallery);
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.pattensBlue,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.camera_alt_outlined,
                        color: AppColors.cerulean,
                      ),
                    ),
                    title: const Text(
                      'Ambil Foto Kamera',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      _pickAndUploadPaymentProof(ImageSource.camera);
                    },
                  ),
                ],
              ),
            ),
          ),
    );
  }

  void _showFullProofPreview(String imageUrl) {
    showDialog(
      context: context,
      builder:
          (ctx) => Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.all(16),
            child: Stack(
              alignment: Alignment.topRight,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: InteractiveViewer(
                    child: Image.network(
                      imageUrl,
                      fit: BoxFit.contain,
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) return child;
                        return Container(
                          height: 260,
                          color: AppColors.white,
                          child: const Center(
                            child: CircularProgressIndicator(
                              color: AppColors.cerulean,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: CircleAvatar(
                    backgroundColor: Colors.black54,
                    child: IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ),
                ),
              ],
            ),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final payName = (_currentPaymentMethod['name'] ?? 'Tunai').toString();
    final payCode =
        (_currentPaymentMethod['code'] ?? '').toString().toUpperCase();
    final accountNumber =
        (_currentPaymentMethod['account_number'] ?? '').toString().trim();
    final accountHolder =
        (_currentPaymentMethod['account_name'] ??
                _currentPaymentMethod['account_holder'] ??
                '')
            .toString()
            .trim();

    final rawQrisUrl =
        (_currentPaymentMethod['qris_image_url'] ?? '').toString().trim();
    final qrisUrl =
        rawQrisUrl.isNotEmpty
            ? rawQrisUrl
            : (accountNumber.startsWith('http')
                ? accountNumber
                : 'https://wopqozbstvtuhxkuciun.supabase.co/storage/v1/object/public/qris-kube/qr-kube.png');

    final isCod = _checkIsCod(_currentPaymentMethod);
    final isQris = _checkIsQris(_currentPaymentMethod);
    final isTransfer =
        !isCod &&
        !isQris &&
        (accountNumber.isNotEmpty || payCode.contains('TRF'));

    final currentPayStatus = (widget.initialPaymentStatus ?? '').toLowerCase();
    final isPaid = currentPayStatus == 'paid';
    final bool isDp = !isCod && _isUmkmUser && _paymentScheme == 'dp';
    final bool isSettlementStage = isDp && _isDpPaid && !isPaid;

    // Skema tidak bisa diubah lagi kalau DP sudah terverifikasi atau sudah lunas
    final bool canChangeScheme = !isPaid && !_isDpPaid && !_isConfirmed;
    // Metode transfer bank masih boleh diganti saat mau pelunasan sisa DP
    final bool canChangePaymentMethod = !isPaid && !_isConfirmed;

    final String headerTitle =
        isPaid
            ? 'Pembayaran Telah Diverifikasi'
            : (_isConfirmed
                ? (isSettlementStage
                    ? 'Bukti Pelunasan Terkirim'
                    : isDp
                        ? 'Bukti DP Terkirim'
                        : 'Bukti Pembayaran Terkirim')
                : (isSettlementStage
                    ? 'DP 50% Terverifikasi • Selesaikan Pelunasan'
                    : 'Pesanan Berhasil Dibuat!'));

    final String headerSubtitle =
        isPaid
            ? 'Pesanan kamu sudah terverifikasi lunas dan siap diproses.'
            : (_isConfirmed
                ? 'Admin Kube sedang memverifikasi bukti transfer kamu.'
                : (isSettlementStage
                    ? 'DP sebesar Rp. ${_formatRupiah(_dpNominal)} sudah diterima. Silakan lunasi sisa Rp. ${_formatRupiah(_remainingNominal)}.'
                    : (_isUmkmUser
                        ? 'Pilih metode & skema pembayaran (Bayar Penuh atau Tempo DP 50%) di bawah.'
                        : 'Pilih atau sesuaikan metode pembayaran di bawah, lalu selesaikan pembayaran.')));

    final String badgeText =
        isPaid
            ? 'Terverifikasi Lunas'
            : (_isConfirmed
                ? 'Menunggu Verifikasi'
                : (isSettlementStage
                    ? 'DP Lunas • Sisa 50%'
                    : (isCod
                        ? 'Bayar di Tempat'
                        : (isDp ? 'Menunggu DP 50%' : 'Menunggu Bayar'))));

    final Color badgeBg =
        (isPaid || _isConfirmed)
            ? Colors.green.withValues(alpha: 0.12)
            : (isSettlementStage
                ? AppColors.cerulean.withValues(alpha: 0.12)
                : Colors.orange.withValues(alpha: 0.12));

    final Color badgeFg =
        (isPaid || _isConfirmed)
            ? Colors.green[700]!
            : (isSettlementStage ? AppColors.cerulean : Colors.orange[800]!);

    final num activeTransferNominal =
        isSettlementStage ? _remainingNominal : _dpNominal;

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
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Ringkasan Pesanan',
          style: GoogleFonts.inter(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: AppColors.black100,
          ),
        ),
        centerTitle: false,
        titleSpacing: 0,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Banner Status Atas
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.pattensBlue,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.cerulean.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: const BoxDecoration(
                        color: AppColors.cerulean,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        (isPaid || _isConfirmed || _isDpPaid)
                            ? Icons.verified_rounded
                            : Icons.check_rounded,
                        color: AppColors.white,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            headerTitle,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: AppColors.black100,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            headerSubtitle,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.black70,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Kartu Kode Pesanan & Rincian Tagihan / DP
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.alto),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Kode Pesanan',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.black50,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: badgeBg,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            badgeText,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: badgeFg,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.orderId.toString(),
                            style: GoogleFonts.inter(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.cerulean,
                            ),
                          ),
                        ),
                        InkWell(
                          onTap:
                              () => _copyToClipboard(
                                widget.orderId.toString(),
                                'Kode pesanan',
                              ),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.copy_rounded,
                                size: 15,
                                color: AppColors.cerulean,
                              ),
                              SizedBox(width: 4),
                              Text(
                                'Salin',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.cerulean,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Divider(height: 1, color: AppColors.alto),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Total Pesanan',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.black70,
                          ),
                        ),
                        Text(
                          'Rp. ${_formatRupiah(widget.totalAmount)}',
                          style: GoogleFonts.inter(
                            fontSize: isDp ? 15 : 18,
                            fontWeight: FontWeight.bold,
                            color:
                                isDp ? AppColors.black70 : AppColors.black100,
                          ),
                        ),
                      ],
                    ),
                    if (isDp) ...[
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _isDpPaid || isPaid
                                ? 'Nominal DP (50% Lunas ✓)'
                                : 'Nominal DP (50% Sekarang)',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color:
                                  (_isDpPaid || isPaid)
                                      ? Colors.green[700]
                                      : AppColors.cerulean,
                            ),
                          ),
                          Text(
                            'Rp. ${_formatRupiah(_dpNominal)}',
                            style: GoogleFonts.inter(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color:
                                  (_isDpPaid || isPaid)
                                      ? Colors.green[700]
                                      : AppColors.cerulean,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            isPaid
                                ? 'Sisa Pelunasan (Lunas ✓)'
                                : isSettlementStage
                                    ? 'Tagihan Pelunasan (Bayar Sekarang)'
                                    : 'Sisa Pelunasan (Saat Tiba)',
                            style: TextStyle(
                              fontSize: isSettlementStage ? 13 : 12,
                              fontWeight:
                                  isSettlementStage
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                              color:
                                  isSettlementStage
                                      ? AppColors.cerulean
                                      : AppColors.black50,
                            ),
                          ),
                          Text(
                            'Rp. ${_formatRupiah(_remainingNominal)}',
                            style: GoogleFonts.inter(
                              fontSize: isSettlementStage ? 17 : 12,
                              fontWeight:
                                  isSettlementStage
                                      ? FontWeight.bold
                                      : FontWeight.w600,
                              color:
                                  isSettlementStage
                                      ? AppColors.cerulean
                                      : AppColors.black70,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Pilihan Skema Pembayaran (Khusus Mitra UMKM)
              if (_isUmkmUser) ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.alto),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Text(
                                'Skema Pembayaran',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.black100,
                                ),
                              ),
                              const SizedBox(width: 6),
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
                                  'Khusus UMKM',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.cerulean,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_isUpdatingScheme)
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.cerulean,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _buildSchemeOptionCard(
                              title: 'Bayar Penuh',
                              subtitle:
                                  'Rp. ${_formatRupiah(widget.totalAmount)}',
                              isSelected: _paymentScheme == 'full',
                              enabled: canChangeScheme,
                              onTap: () => _changePaymentScheme('full'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _buildSchemeOptionCard(
                              title: 'Tempo (DP 50%)',
                              subtitle:
                                  'DP Rp. ${_formatRupiah((widget.totalAmount * 0.5).round())}',
                              isSelected: _paymentScheme == 'dp',
                              enabled: canChangeScheme,
                              onTap: () => _changePaymentScheme('dp'),
                            ),
                          ),
                        ],
                      ),
                      if (isDp) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.alto),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.info_outline_rounded,
                                size: 15,
                                color: AppColors.cerulean,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  isSettlementStage
                                      ? 'DP 50% telah diverifikasi. Transfer sisa pelunasan sebesar Rp. ${_formatRupiah(_remainingNominal)} lalu unggah buktinya di bawah.'
                                      : 'Pembayaran DP 50% hanya melalui Transfer Bank, dan sisa 50% dilunasi saat es tiba.',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.black70,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Kartu Instruksi & Ubah Metode Pembayaran
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.alto),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.payments_outlined,
                          size: 18,
                          color: AppColors.cerulean,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Metode Pembayaran: $payName',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: AppColors.black100,
                            ),
                          ),
                        ),
                        if (canChangePaymentMethod)
                          InkWell(
                            onTap:
                                _isUpdatingPaymentMethod
                                    ? null
                                    : _showPaymentMethodPickerSheet,
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.pattensBlue,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child:
                                  _isUpdatingPaymentMethod
                                      ? const SizedBox(
                                        width: 12,
                                        height: 12,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: AppColors.cerulean,
                                        ),
                                      )
                                      : const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.swap_horiz_rounded,
                                            size: 14,
                                            color: AppColors.cerulean,
                                          ),
                                          SizedBox(width: 4),
                                          Text(
                                            'Ubah',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: AppColors.cerulean,
                                            ),
                                          ),
                                        ],
                                      ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (isCod)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.alto),
                        ),
                        child: const Text(
                          'Siapkan uang tunai sesuai total tagihan saat kurir Kube tiba di lokasi pengiriman.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.black70,
                            height: 1.4,
                          ),
                        ),
                      )
                    else if (isTransfer)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.alto),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isSettlementStage
                                  ? 'Transfer Pelunasan sebesar Rp. ${_formatRupiah(activeTransferNominal)} ke:'
                                  : isDp
                                      ? 'Transfer DP sebesar Rp. ${_formatRupiah(activeTransferNominal)} ke:'
                                      : 'Nomor Rekening Tujuan',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.black50,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  accountNumber.isNotEmpty
                                      ? accountNumber
                                      : '-',
                                  style: GoogleFonts.inter(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.black100,
                                  ),
                                ),
                                if (accountNumber.isNotEmpty)
                                  InkWell(
                                    onTap:
                                        () => _copyToClipboard(
                                          accountNumber,
                                          'Nomor rekening',
                                        ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.pattensBlue,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Text(
                                        'Salin Rekening',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.cerulean,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            if (accountHolder.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                'a.n. $accountHolder',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.black70,
                                ),
                              ),
                            ],
                          ],
                        ),
                      )
                    else if (isQris)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Center(
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: AppColors.alto),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.network(
                                  qrisUrl,
                                  height: 210,
                                  width: 210,
                                  fit: BoxFit.contain,
                                  loadingBuilder: (context, child, progress) {
                                    if (progress == null) return child;
                                    return const SizedBox(
                                      height: 210,
                                      width: 210,
                                      child: Center(
                                        child: CircularProgressIndicator(
                                          color: AppColors.cerulean,
                                        ),
                                      ),
                                    );
                                  },
                                  errorBuilder:
                                      (_, __, ___) => Container(
                                        height: 160,
                                        width: 210,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF8FAFC),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        child: const Text(
                                          'Gambar QRIS gagal dimuat',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: AppColors.black50,
                                          ),
                                        ),
                                      ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          const Center(
                            child: Text(
                              'Scan kode QRIS di atas lalu unggah bukti bayar',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.black50,
                              ),
                            ),
                          ),
                        ],
                      ),

                    // Preview Bukti DP Terverifikasi (jika sedang tahap pelunasan)
                    if (_dpProofUrl != null && _dpProofUrl!.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      const Divider(height: 1, color: AppColors.alto),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Bukti DP 50% (Terverifikasi ✓)',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.green,
                            ),
                          ),
                          InkWell(
                            onTap: () => _showFullProofPreview(_dpProofUrl!),
                            child: const Text(
                              'Lihat Bukti DP',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppColors.cerulean,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],

                    // Preview Bukti Transfer yang baru diunggah
                    if (_uploadedProofUrl != null &&
                        _uploadedProofUrl!.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      const Divider(height: 1, color: AppColors.alto),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            isSettlementStage
                                ? 'Bukti Pelunasan Terunggah'
                                : isDp
                                    ? 'Bukti Transfer DP Terunggah'
                                    : 'Bukti Transfer Terunggah',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.black70,
                            ),
                          ),
                          InkWell(
                            onTap:
                                () => _showFullProofPreview(_uploadedProofUrl!),
                            child: const Text(
                              'Perbesar Foto',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppColors.cerulean,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      GestureDetector(
                        onTap: () => _showFullProofPreview(_uploadedProofUrl!),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(
                            _uploadedProofUrl!,
                            height: 140,
                            width: double.infinity,
                            fit: BoxFit.cover,
                            errorBuilder:
                                (_, __, ___) => Container(
                                  height: 70,
                                  alignment: Alignment.center,
                                  color: const Color(0xFFF8FAFC),
                                  child: const Text(
                                    'Foto bukti transfer tersimpan',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppColors.black50,
                                    ),
                                  ),
                                ),
                          ),
                        ),
                      ),
                    ],

                    // Tombol Upload Bukti Pembayaran / Pelunasan
                    if (!isCod && !_isConfirmed && !isPaid) ...[
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: AppColors.cerulean),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed:
                              _isConfirming ? null : _showUploadSourceSheet,
                          icon:
                              _isConfirming
                                  ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppColors.cerulean,
                                    ),
                                  )
                                  : const Icon(
                                    Icons.upload_file_rounded,
                                    size: 18,
                                    color: AppColors.cerulean,
                                  ),
                          label: Text(
                            _isConfirming
                                ? 'Mengunggah Bukti...'
                                : (isSettlementStage
                                    ? 'Upload Bukti Pelunasan (Rp. ${_formatRupiah(_remainingNominal)})'
                                    : isDp
                                        ? 'Upload Bukti DP (Rp. ${_formatRupiah(_dpNominal)})'
                                        : 'Saya Sudah Bayar (Upload Bukti)'),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: AppColors.cerulean,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Kartu Rincian Pengiriman & Item
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.alto),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Detail Pengiriman',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppColors.black100,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildDetailRow('Penerima', widget.ordererInfo),
                    const SizedBox(height: 6),
                    _buildDetailRow('Tujuan', widget.outletName),
                    const SizedBox(height: 6),
                    _buildDetailRow('Alamat', widget.outletAddress),
                    const SizedBox(height: 6),
                    _buildDetailRow('Jadwal', widget.deliveryScheduleLabel),
                    if (widget.notes != null &&
                        widget.notes!.trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      _buildDetailRow('Catatan', widget.notes!.trim()),
                    ],
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Divider(height: 1, color: AppColors.alto),
                    ),
                    const Text(
                      'Rincian Produk',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppColors.black100,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ...widget.orderedItems.map((item) {
                      final name = (item['name'] ?? 'Produk').toString();
                      final qty = (item['quantity'] ?? 0).toString();
                      final subtotal = (item['subtotal'] as num?) ?? 0;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '$name ($qty Sak · $qty Kg)',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.black70,
                                ),
                              ),
                            ),
                            Text(
                              'Rp. ${_formatRupiah(subtotal)}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.black100,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Tombol Selesai / Kembali
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.cerulean,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    'Selesai & Kembali',
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: AppColors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSchemeOptionCard({
    required String title,
    required String subtitle,
    required bool isSelected,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color:
              isSelected
                  ? AppColors.pattensBlue.withValues(alpha: 0.45)
                  : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.cerulean : AppColors.alto,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isSelected ? AppColors.cerulean : AppColors.black100,
                  ),
                ),
                Icon(
                  isSelected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  size: 16,
                  color: isSelected ? AppColors.cerulean : AppColors.alto,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.black70,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 80,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, color: AppColors.black50),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.black100,
            ),
          ),
        ),
      ],
    );
  }
}