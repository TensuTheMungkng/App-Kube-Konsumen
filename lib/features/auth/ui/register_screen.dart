import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import '../../../../theme/app_colors.dart';
import '../logic/register_logic.dart';
import 'login_screen.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final MapController _mapController = MapController();

  // Default titik awal: Purwokerto
  LatLng _selectedPoint = const LatLng(-7.4244, 109.2302);
  bool _hasPinCoordinate = false;
  bool _isLocating = false;
  bool _isReverseGeocoding = false;

  bool _isUmkm = false;
  bool _isPasswordVisible = false;
  bool _isConfirmPasswordVisible = false;
  bool _isAgreed = false;
  bool _isLoading = false;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _useCurrentLocation({bool overwriteAddressText = true}) async {
    if (_isLocating) return;
    setState(() => _isLocating = true);

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        throw Exception('Layanan lokasi (GPS) perangkat belum aktif.');
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception(
          'Izin lokasi ditolak. Aktifkan izin lokasi di pengaturan aplikasi.',
        );
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );

      final point = LatLng(pos.latitude, pos.longitude);
      if (!mounted) return;
      setState(() {
        _selectedPoint = point;
        _hasPinCoordinate = true;
      });
      _mapController.move(point, 17.0);

      if (overwriteAddressText || _addressController.text.trim().isEmpty) {
        await _reverseGeocode(point);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceAll('Exception: ', '')),
          backgroundColor: Colors.orange[800],
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  Future<void> _reverseGeocode(LatLng point) async {
    setState(() => _isReverseGeocoding = true);
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=${point.latitude}&lon=${point.longitude}&accept-language=id',
      );
      final resp = await http.get(
        uri,
        headers: {
          'User-Agent': 'KubeCrystalIceApp/1.0 (contact@kubecrystal.id)',
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 6));

      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final displayName = (data['display_name'] ?? '').toString().trim();
        if (displayName.isNotEmpty && mounted) {
          setState(() {
            _addressController.text = displayName;
          });
        }
      }
    } catch (_) {
      if (mounted && _addressController.text.trim().isEmpty) {
        setState(() {
          _addressController.text =
              'Titik Lokasi (${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)})';
        });
      }
    } finally {
      if (mounted) setState(() => _isReverseGeocoding = false);
    }
  }

  void _openFullMapPickerModal() {
    LatLng tempPoint = _selectedPoint;
    bool tempHasPin = _hasPinCoordinate;
    final modalMapCtrl = MapController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) {
        bool locatingModal = false;
        final systemNavPadding = MediaQuery.of(sheetCtx).viewPadding.bottom;

        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Future<void> locateInModal() async {
              if (locatingModal) return;
              setModalState(() => locatingModal = true);
              try {
                bool enabled = await Geolocator.isLocationServiceEnabled();
                if (!enabled) {
                  throw Exception('Layanan GPS belum aktif.');
                }
                LocationPermission perm = await Geolocator.checkPermission();
                if (perm == LocationPermission.denied) {
                  perm = await Geolocator.requestPermission();
                }
                if (perm == LocationPermission.denied ||
                    perm == LocationPermission.deniedForever) {
                  throw Exception('Izin lokasi ditolak.');
                }
                final pos = await Geolocator.getCurrentPosition(
                  locationSettings: const LocationSettings(
                    accuracy: LocationAccuracy.high,
                    timeLimit: Duration(seconds: 12),
                  ),
                );
                final p = LatLng(pos.latitude, pos.longitude);
                setModalState(() {
                  tempPoint = p;
                  tempHasPin = true;
                });
                modalMapCtrl.move(p, 17.0);
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content:
                          Text(e.toString().replaceAll('Exception: ', '')),
                      backgroundColor: Colors.orange[800],
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              } finally {
                setModalState(() => locatingModal = false);
              }
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                14,
                20,
                systemNavPadding + 24,
              ),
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
                  const SizedBox(height: 14),
                  Text(
                    'Tentukan Titik Lokasi Pengiriman',
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppColors.black100,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Ketuk pada peta atau gunakan GPS agar koordinat pengiriman akurat.',
                    style: TextStyle(fontSize: 11, color: AppColors.black50),
                  ),
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      height: 300,
                      child: Stack(
                        children: [
                          FlutterMap(
                            mapController: modalMapCtrl,
                            options: MapOptions(
                              initialCenter: tempPoint,
                              initialZoom: 16.0,
                              onTap: (_, latLng) {
                                setModalState(() {
                                  tempPoint = latLng;
                                  tempHasPin = true;
                                });
                              },
                            ),
                            children: [
                              TileLayer(
                                urlTemplate:
                                    'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                userAgentPackageName: 'com.kube.crystal_ice',
                              ),
                              MarkerLayer(
                                markers: [
                                  Marker(
                                    point: tempPoint,
                                    width: 44,
                                    height: 44,
                                    child: const Icon(
                                      Icons.location_pin,
                                      color: Colors.red,
                                      size: 42,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          Positioned(
                            right: 10,
                            bottom: 10,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.white,
                                foregroundColor: AppColors.cerulean,
                                elevation: 3,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(20),
                                  side: const BorderSide(
                                    color: AppColors.cerulean,
                                  ),
                                ),
                              ),
                              onPressed: locatingModal ? null : locateInModal,
                              icon: locatingModal
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppColors.cerulean,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.my_location_rounded,
                                      size: 16,
                                    ),
                              label: Text(
                                locatingModal
                                    ? 'Mencari GPS...'
                                    : 'Titik Sekarang',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 10,
                            top: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.68),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                tempHasPin
                                    ? '${tempPoint.latitude.toStringAsFixed(5)}, ${tempPoint.longitude.toStringAsFixed(5)}'
                                    : 'Ketuk peta untuk tandai titik',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: AppColors.white,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.cerulean,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        setState(() {
                          _selectedPoint = tempPoint;
                          _hasPinCoordinate = true;
                        });
                        _mapController.move(tempPoint, 16.5);
                        Navigator.pop(sheetCtx);
                        _reverseGeocode(tempPoint);
                      },
                      child: const Text(
                        'Gunakan Titik Lokasi Ini',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: AppColors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _onRegisterPressed() {
    AuthLogic.handleRegister(
      context: context,
      isUmkm: _isUmkm,
      fullName: _nameController.text.trim(),
      email: _emailController.text.trim(),
      phone: _phoneController.text.trim(),
      address: _addressController.text.trim(),
      latitude: _hasPinCoordinate ? _selectedPoint.latitude : null,
      longitude: _hasPinCoordinate ? _selectedPoint.longitude : null,
      password: _passwordController.text.trim(),
      confirmPassword: _confirmPasswordController.text.trim(),
      onStartLoading: () => setState(() => _isLoading = true),
      onStopLoading: () {
        if (mounted) setState(() => _isLoading = false);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final systemNavPadding = MediaQuery.of(context).viewPadding.bottom;

    return Scaffold(
      backgroundColor: AppColors.cerulean,
      body: SafeArea(
        bottom: true,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            children: [
              // Bagian Atas: Tombol Back & Logo
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    if (Navigator.canPop(context))
                      IconButton(
                        icon: const Icon(
                          Icons.arrow_back_ios_new,
                          color: AppColors.white,
                          size: 20,
                        ),
                        onPressed: () => Navigator.pop(context),
                      )
                    else
                      const SizedBox(height: 44),
                  ],
                ),
              ),
              Image.asset(
                'assets/images/logo-icon.png',
                height: 60,
                fit: BoxFit.contain,
              ),
              const SizedBox(height: 24),

              // Bagian Bawah: Card Form Putih
              Container(
                width: double.infinity,
                padding: EdgeInsets.fromLTRB(
                  24,
                  28,
                  24,
                  systemNavPadding + 40,
                ),
                decoration: const BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(32),
                    topRight: Radius.circular(32),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Buat Akun',
                      style: GoogleFonts.inter(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: AppColors.black100,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Pilih jenis akun dan lengkapi data pengiriman untuk mulai memesan es batu kristal.',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.black50,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Pemilih Tipe Akun: Konsumen Umum vs Mitra UMKM
                    const Text(
                      'Daftar Sebagai',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppColors.black100,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _buildRoleOption(
                            title: 'Konsumen Umum',
                            subtitle: 'Rumah tangga / acara',
                            icon: Icons.person_outline_rounded,
                            selected: !_isUmkm,
                            onTap: () => setState(() => _isUmkm = false),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildRoleOption(
                            title: 'Mitra UMKM',
                            subtitle: 'Kafe, warung & kedai',
                            icon: Icons.storefront_rounded,
                            selected: _isUmkm,
                            onTap: () => setState(() => _isUmkm = true),
                          ),
                        ),
                      ],
                    ),
                    if (_isUmkm) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.pattensBlue,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.cerulean.withValues(alpha: 0.3),
                          ),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.verified_outlined,
                              size: 16,
                              color: AppColors.cerulean,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Akun Mitra UMKM akan diverifikasi admin untuk mendapatkan harga khusus mitra.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.cerulean,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),

                    // Input Nama Lengkap / Nama Kafe
                    _buildTextField(
                      controller: _nameController,
                      label:
                          _isUmkm ? 'Nama Kafe / Usaha' : 'Nama Lengkap',
                      hint: _isUmkm
                          ? 'Contoh: Kopi Senja Purwokerto'
                          : 'Contoh: Rizky Julianto',
                      icon: _isUmkm
                          ? Icons.store_mall_directory_outlined
                          : Icons.person_outline_rounded,
                    ),
                    const SizedBox(height: 16),

                    // Input Email
                    _buildTextField(
                      controller: _emailController,
                      label: 'Email',
                      hint: 'nama@gmail.com',
                      icon: Icons.email_outlined,
                      keyboardType: TextInputType.emailAddress,
                    ),
                    const SizedBox(height: 16),

                    // Input No HP / WhatsApp
                    _buildTextField(
                      controller: _phoneController,
                      label: 'Nomor HP / WhatsApp',
                      hint: 'Contoh: 081234567890',
                      icon: Icons.phone_android_rounded,
                      keyboardType: TextInputType.phone,
                    ),
                    const SizedBox(height: 16),

                    // Pemilih Titik Peta & Alamat Pengiriman
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _isUmkm
                              ? 'Lokasi & Alamat Outlet'
                              : 'Lokasi & Alamat Pengiriman',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: AppColors.black100,
                          ),
                        ),
                        GestureDetector(
                          onTap: _openFullMapPickerModal,
                          child: const Row(
                            children: [
                              Icon(
                                Icons.open_in_full_rounded,
                                size: 13,
                                color: AppColors.cerulean,
                              ),
                              SizedBox(width: 4),
                              Text(
                                'Perbesar Peta',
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
                    const SizedBox(height: 8),

                    // Preview Peta Interaktif
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        height: 175,
                        decoration: BoxDecoration(
                          border: Border.all(color: AppColors.alto),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Stack(
                          children: [
                            FlutterMap(
                              mapController: _mapController,
                              options: MapOptions(
                                initialCenter: _selectedPoint,
                                initialZoom: 15.5,
                                onTap: (_, latLng) {
                                  setState(() {
                                    _selectedPoint = latLng;
                                    _hasPinCoordinate = true;
                                  });
                                  _reverseGeocode(latLng);
                                },
                              ),
                              children: [
                                TileLayer(
                                  urlTemplate:
                                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                  userAgentPackageName:
                                      'com.kube.crystal_ice',
                                ),
                                MarkerLayer(
                                  markers: [
                                    Marker(
                                      point: _selectedPoint,
                                      width: 40,
                                      height: 40,
                                      child: const Icon(
                                        Icons.location_pin,
                                        color: Colors.red,
                                        size: 38,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            Positioned(
                              left: 10,
                              top: 10,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.68),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  _hasPinCoordinate
                                      ? '${_selectedPoint.latitude.toStringAsFixed(5)}, ${_selectedPoint.longitude.toStringAsFixed(5)}'
                                      : 'Ketuk peta untuk tandai titik',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: AppColors.white,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              right: 10,
                              bottom: 10,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.white,
                                  foregroundColor: AppColors.cerulean,
                                  elevation: 3,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                    side: const BorderSide(
                                      color: AppColors.cerulean,
                                    ),
                                  ),
                                ),
                                onPressed: _isLocating
                                    ? null
                                    : () => _useCurrentLocation(
                                          overwriteAddressText: true,
                                        ),
                                icon: _isLocating
                                    ? const SizedBox(
                                        width: 13,
                                        height: 13,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: AppColors.cerulean,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.my_location_rounded,
                                        size: 15,
                                      ),
                                label: Text(
                                  _isLocating
                                      ? 'Mencari GPS...'
                                      : 'Titik Sekarang',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    if (_isReverseGeocoding)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 6),
                        child: Text(
                          'Mengambil nama jalan dari titik peta...',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.cerulean,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),

                    // Input Teks Alamat Pengiriman
                    TextField(
                      controller: _addressController,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText:
                            'Alamat lengkap otomatis terisi dari peta atau ketik manual...',
                        hintStyle: const TextStyle(
                          fontSize: 12,
                          color: AppColors.black50,
                        ),
                        prefixIcon: const Icon(
                          Icons.location_on_outlined,
                          color: AppColors.black50,
                          size: 20,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 12,
                          horizontal: 12,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppColors.alto),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide:
                              const BorderSide(color: AppColors.cerulean),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Input Password
                    _buildPasswordField(
                      controller: _passwordController,
                      label: 'Kata Sandi',
                      hint: 'Minimal 6 karakter',
                      isVisible: _isPasswordVisible,
                      onVisibilityChanged: () {
                        setState(
                          () => _isPasswordVisible = !_isPasswordVisible,
                        );
                      },
                    ),
                    const SizedBox(height: 16),

                    // Input Konfirmasi Password
                    _buildPasswordField(
                      controller: _confirmPasswordController,
                      label: 'Konfirmasi Kata Sandi',
                      hint: 'Ulangi kata sandi',
                      isVisible: _isConfirmPasswordVisible,
                      onVisibilityChanged: () {
                        setState(
                          () => _isConfirmPasswordVisible =
                              !_isConfirmPasswordVisible,
                        );
                      },
                    ),
                    const SizedBox(height: 16),

                    // Checkbox Terms
                    InkWell(
                      onTap: () => setState(() => _isAgreed = !_isAgreed),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 24,
                              height: 24,
                              child: Checkbox(
                                value: _isAgreed,
                                activeColor: AppColors.cerulean,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                side: const BorderSide(color: AppColors.alto),
                                onChanged: (val) {
                                  setState(() => _isAgreed = val ?? false);
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Text(
                                'Saya setuju dengan Syarat & Ketentuan',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.black70,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Tombol Daftar
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.cerulean,
                          disabledBackgroundColor: AppColors.alto,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: (_isAgreed && !_isLoading)
                            ? _onRegisterPressed
                            : null,
                        child: _isLoading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  color: AppColors.white,
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(
                                _isUmkm
                                    ? 'Daftar Sebagai Mitra UMKM'
                                    : 'Daftar Sekarang',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.white,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Link ke Login
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'Sudah punya akun? ',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.black50,
                          ),
                        ),
                        GestureDetector(
                          onTap: () {
                            Navigator.pushReplacement(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const LoginScreen(),
                              ),
                            );
                          },
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 6,
                            ),
                            child: Text(
                              'Masuk',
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
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRoleOption({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? AppColors.pattensBlue : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.cerulean : AppColors.alto,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: selected ? AppColors.cerulean : AppColors.black50,
                ),
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  size: 16,
                  color: selected ? AppColors.cerulean : AppColors.alto,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: selected ? AppColors.cerulean : AppColors.black100,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 10,
                color: AppColors.black50,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    TextInputType keyboardType = TextInputType.text,
    int maxLines = 1,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: AppColors.black100,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          keyboardType: keyboardType,
          maxLines: maxLines,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(fontSize: 13, color: AppColors.black50),
            prefixIcon: Icon(icon, color: AppColors.black50, size: 20),
            contentPadding: const EdgeInsets.symmetric(
              vertical: 14,
              horizontal: 12,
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
    );
  }

  Widget _buildPasswordField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required bool isVisible,
    required VoidCallback onVisibilityChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: AppColors.black100,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          obscureText: !isVisible,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(fontSize: 13, color: AppColors.black50),
            prefixIcon: const Icon(
              Icons.lock_outline_rounded,
              color: AppColors.black50,
              size: 20,
            ),
            suffixIcon: IconButton(
              icon: Icon(
                isVisible
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                color: AppColors.black50,
                size: 20,
              ),
              onPressed: onVisibilityChanged,
            ),
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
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
    );
  }
}