import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';

class OrderService {
  static final SupabaseClient _client = Supabase.instance.client;

  /// Mengambil daftar produk aktif beserta informasi stok, harga UMKM, dan minimal order terbaru
  static Future<List> getProducts() async {
    final res = await _client
        .from('products')
        .select()
        .eq('is_active', true)
        .order('id', ascending: true);

    return (res as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  /// Mengecek apakah user saat ini berstatus Mitra UMKM aktif (role_id == 6 & account_status == 'active')
  static Future getUserOrderPrivilege() async {
    final user = _client.auth.currentUser;
    if (user == null) {
      return {
        'role_id': 2,
        'account_status': 'active',
        'is_active_umkm': false,
        'is_pending_umkm': false,
      };
    }

    final userRow = await _client
        .from('users')
        .select('role_id, account_status')
        .eq('id', user.id)
        .maybeSingle();

    final roleId = (userRow?['role_id'] as num?)?.toInt() ?? 2;
    final status =
        (userRow?['account_status'] ?? 'active').toString().toLowerCase().trim();

    return {
      'role_id': roleId,
      'account_status': status,
      'is_active_umkm': roleId == 6 && status == 'active',
      'is_pending_umkm': roleId == 6 && status != 'active',
    };
  }

  /// Menghitung harga efektif produk sesuai privilege user
  static num resolveEffectiveUnitPrice(
    Map<String, dynamic> product, {
    required bool isActiveUmkm,
  }) {
    final regularPrice = (product['price'] as num?) ?? 0;
    final umkmPrice = (product['umkm_price'] as num?) ?? 0;
    if (isActiveUmkm && umkmPrice > 0) {
      return umkmPrice;
    }
    return regularPrice;
  }

  /// Menghitung minimal order produk sesuai privilege user
  static int resolveMinOrderQty(
    Map<String, dynamic> product, {
    required bool isActiveUmkm,
  }) {
    if (!isActiveUmkm) return 1;
    final minOrder = (product['umkm_min_order'] as num?)?.toInt() ?? 1;
    return minOrder > 0 ? minOrder : 1;
  }

  /// Mengambil daftar metode pembayaran aktif
  static Future<List> getPaymentMethods() async {
    final res = await _client
        .from('payment_methods')
        .select()
        .eq('is_active', true)
        .order('id', ascending: true);

    return (res as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  /// Memperbarui metode pembayaran (dan skema DP bila disertakan) pada pesanan yang masih menunggu bayar
  static Future<void> updateOrderPaymentMethod({
    required dynamic orderId,
    required dynamic paymentMethodId,
    String? paymentScheme,
    num? dpAmount,
    num? remainingAmount,
  }) async {
    final payload = <String, dynamic>{
      'payment_method_id': paymentMethodId,
    };
    if (paymentScheme != null) {
      if (paymentScheme == 'dp') {
        final privilege = await getUserOrderPrivilege();
        if (privilege['is_active_umkm'] != true) {
          throw Exception(
            'Skema pembayaran DP / Tempo hanya berlaku untuk Mitra UMKM terverifikasi.',
          );
        }
      }
      payload['payment_scheme'] = paymentScheme;
      payload['dp_amount'] = dpAmount ?? 0;
      payload['remaining_amount'] = remainingAmount ?? 0;
    }

    await _client.from('orders').update(payload).eq('id', orderId);
  }

  /// Memperbarui skema pembayaran (full vs dp) pada pesanan yang masih menunggu bayar
  static Future<void> updateOrderPaymentScheme({
    required dynamic orderId,
    required String paymentScheme,
    required num dpAmount,
    required num remainingAmount,
  }) async {
    if (paymentScheme == 'dp') {
      final privilege = await getUserOrderPrivilege();
      if (privilege['is_active_umkm'] != true) {
        throw Exception(
          'Skema pembayaran DP / Tempo hanya berlaku untuk Mitra UMKM terverifikasi.',
        );
      }
    }

    await _client.from('orders').update({
      'payment_scheme': paymentScheme,
      'dp_amount': dpAmount,
      'remaining_amount': remainingAmount,
    }).eq('id', orderId);
  }

  /// Mengambil daftar alamat tersimpan milik mitra dari tabel consumer_addresses
  static Future<List> getConsumerAddresses() async {
    final user = _client.auth.currentUser;
    if (user == null) return [];

    final res = await _client
        .from('consumer_addresses')
        .select()
        .eq('user_id', user.id)
        .order('created_at', ascending: false);

    return (res as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  static Future<List> getSavedAddresses() =>
      getConsumerAddresses();

  /// Helper untuk menyinkronkan alamat utama ke tabel consumer_profiles
  static Future<void> syncPrimaryProfileAddress({
    String? cafeName,
    required String? address,
    double? latitude,
    double? longitude,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) return;

    final existing = await _client
        .from('consumer_profiles')
        .select('id, cafe_name')
        .eq('user_id', user.id)
        .maybeSingle();

    final payload = <String, dynamic>{
      'address': address,
      'latitude': latitude,
      'longitude': longitude,
    };

    if (cafeName != null) {
      payload['cafe_name'] = cafeName;
    }

    if (existing != null) {
      await _client
          .from('consumer_profiles')
          .update(payload)
          .eq('user_id', user.id);
    } else {
      await _client.from('consumer_profiles').insert({
        'user_id': user.id,
        ...payload,
      });
    }
  }

  /// Tambah alamat baru & otomatis jadikan alamat utama untuk Order dan Profil
  static Future addConsumerAddress({
    required String label,
    required String address,
    double? latitude,
    double? longitude,
    bool setAsPrimaryProfile = true,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw Exception('Sesi pengguna tidak ditemukan. Silakan login ulang.');
    }

    final cleanLabel = label.trim();
    final cleanAddress = address.trim();

    final payload = <String, dynamic>{
      'user_id': user.id,
      'label': cleanLabel,
      'address': cleanAddress,
      'latitude': latitude,
      'longitude': longitude,
    };

    final res = await _client
        .from('consumer_addresses')
        .insert(payload)
        .select()
        .single();

    if (setAsPrimaryProfile) {
      await syncPrimaryProfileAddress(
        cafeName: cleanLabel,
        address: cleanAddress,
        latitude: latitude,
        longitude: longitude,
      );
    }

    return Map<String, dynamic>.from(res as Map);
  }

  static Future addSavedAddress({
    required String label,
    required String address,
    double? latitude,
    double? longitude,
  }) =>
      addConsumerAddress(
        label: label,
        address: address,
        latitude: latitude,
        longitude: longitude,
        setAsPrimaryProfile: true,
      );

  /// Ubah alamat
  static Future updateConsumerAddress({
    String? addressId,
    required String label,
    required String address,
    double? latitude,
    double? longitude,
    required bool isPrimaryProfile,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw Exception('Sesi pengguna tidak ditemukan. Silakan login ulang.');
    }

    final cleanLabel = label.trim();
    final cleanAddress = address.trim();

    Map<String, dynamic> resultMap;

    if (addressId != null && addressId.isNotEmpty) {
      final res = await _client
          .from('consumer_addresses')
          .update({
            'label': cleanLabel,
            'address': cleanAddress,
            'latitude': latitude,
            'longitude': longitude,
          })
          .eq('id', addressId)
          .eq('user_id', user.id)
          .select()
          .single();
      resultMap = Map<String, dynamic>.from(res as Map);
    } else {
      final res = await _client
          .from('consumer_addresses')
          .insert({
            'user_id': user.id,
            'label': cleanLabel,
            'address': cleanAddress,
            'latitude': latitude,
            'longitude': longitude,
          })
          .select()
          .single();
      resultMap = Map<String, dynamic>.from(res as Map);
    }

    if (isPrimaryProfile) {
      await syncPrimaryProfileAddress(
        cafeName: cleanLabel,
        address: cleanAddress,
        latitude: latitude,
        longitude: longitude,
      );
    }

    return resultMap;
  }

  /// Hapus alamat
  static Future<void> deleteConsumerAddress({
    String? addressId,
    required bool isPrimaryProfile,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw Exception('Sesi pengguna tidak ditemukan. Silakan login ulang.');
    }

    if (addressId != null && addressId.isNotEmpty) {
      await _client
          .from('consumer_addresses')
          .delete()
          .eq('id', addressId)
          .eq('user_id', user.id);
    }

    if (isPrimaryProfile) {
      final remaining = await getConsumerAddresses();
      if (remaining.isNotEmpty) {
        final nextPrimary = remaining.first;
        await syncPrimaryProfileAddress(
          cafeName: (nextPrimary['label'] ?? '').toString(),
          address: (nextPrimary['address'] ?? '').toString(),
          latitude: (nextPrimary['latitude'] as num?)?.toDouble(),
          longitude: (nextPrimary['longitude'] as num?)?.toDouble(),
        );
      } else {
        await syncPrimaryProfileAddress(
          address: null,
          latitude: null,
          longitude: null,
        );
      }
    }
  }

  static Future<void> deleteSavedAddress(dynamic addressId) =>
      deleteConsumerAddress(
        addressId: addressId?.toString(),
        isPrimaryProfile: false,
      );

  static Future createOrder({
    required dynamic paymentMethodId,
    required num totalAmount,
    required String deliveryAddress,
    dynamic deliveryAddressId,
    required String deliveryType,
    String? scheduledTime,
    String? notes,
    String paymentScheme = 'full',
    num dpAmount = 0,
    num remainingAmount = 0,
    required List<dynamic> items,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw Exception('Sesi pengguna tidak ditemukan. Silakan login ulang.');
    }

    if (items.isEmpty) {
      throw Exception('Pilih minimal 1 produk sebelum memesan.');
    }

    final privilege = await getUserOrderPrivilege();
    final bool isActiveUmkm = privilege['is_active_umkm'] == true;

    if (paymentScheme == 'dp' && !isActiveUmkm) {
      throw Exception(
        'Skema pembayaran DP / Tempo hanya berlaku untuk Mitra UMKM terverifikasi.',
      );
    }

    final productIds = items.map((e) => e['product_id']).toList();
    final latestProductsRes = await _client
        .from('products')
        .select('id, name, price, umkm_price, umkm_min_order, stock, is_active')
        .inFilter('id', productIds);

    final Map<dynamic, Map<String, dynamic>> latestProductMap = {
      for (final p in (latestProductsRes as List))
        p['id']: Map<String, dynamic>.from(p as Map),
    };

    num verifiedTotalAmount = 0;
    final List verifiedItemsPayload = [];

    for (final item in items) {
      final pid = item['product_id'];
      final requestedQty = (item['quantity'] as num?)?.toInt() ?? 0;
      final prod = latestProductMap[pid];

      if (prod == null || prod['is_active'] == false) {
        throw Exception('Salah satu produk sudah tidak tersedia.');
      }

      final currentStock = (prod['stock'] as num?)?.toInt() ?? 0;
      final prodName = (prod['name'] ?? 'Produk').toString();
      final minOrder = resolveMinOrderQty(prod, isActiveUmkm: isActiveUmkm);
      final effectivePrice =
          resolveEffectiveUnitPrice(prod, isActiveUmkm: isActiveUmkm);

      if (currentStock <= 0) {
        throw Exception('Stok "$prodName" sudah habis.');
      }
      if (requestedQty < minOrder) {
        throw Exception(
          'Minimal pemesanan mitra UMKM untuk "$prodName" adalah $minOrder sak.',
        );
      }
      if (requestedQty > currentStock) {
        throw Exception(
          'Stok "$prodName" tidak mencukupi (tersisa $currentStock sak).',
        );
      }

      final subtotal = requestedQty * effectivePrice;
      verifiedTotalAmount += subtotal;
      verifiedItemsPayload.add({
        'product_id': pid,
        'quantity': requestedQty,
        'price_per_unit': effectivePrice,
        'subtotal': subtotal,
      });
    }

    final bool isDp = isActiveUmkm && paymentScheme == 'dp';
    final num resolvedDp = isDp
        ? (dpAmount > 0 ? dpAmount : (verifiedTotalAmount * 0.5).round())
        : verifiedTotalAmount;
    final num resolvedRemaining =
        isDp ? (verifiedTotalAmount - resolvedDp) : 0;

    final now = DateTime.now();
    final orderCode =
        'KUBE-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-${now.millisecondsSinceEpoch.toString().substring(7)}';

    final orderPayload = <String, dynamic>{
      'order_code': orderCode,
      'consumer_id': user.id,
      'payment_method_id': paymentMethodId,
      'total_amount': verifiedTotalAmount,
      'payment_scheme': isDp ? 'dp' : 'full',
      'dp_amount': resolvedDp,
      'remaining_amount': resolvedRemaining,
      'payment_status': 'unpaid',
      'order_status': 'pending',
      'delivery_address': deliveryAddress,
      'delivery_type': deliveryType,
    };

    if (deliveryAddressId != null) {
      orderPayload['delivery_address_id'] = deliveryAddressId;
    }
    if (scheduledTime != null && scheduledTime.trim().isNotEmpty) {
      orderPayload['scheduled_time'] = scheduledTime.trim();
    }
    if (notes != null && notes.trim().isNotEmpty) {
      orderPayload['notes'] = notes.trim();
    }

    final insertedOrder =
        await _client.from('orders').insert(orderPayload).select().single();

    final orderMap = Map<String, dynamic>.from(insertedOrder as Map);
    final dbOrderId = orderMap['id'];

    try {
      final orderItemsPayload = verifiedItemsPayload.map((item) {
        return <String, dynamic>{
          'order_id': dbOrderId,
          'product_id': item['product_id'],
          'quantity': item['quantity'],
          'price_per_unit': item['price_per_unit'],
          'subtotal': item['subtotal'],
        };
      }).toList();

      await _client.from('order_items').insert(orderItemsPayload);
    } on PostgrestException catch (e) {
      await _client.from('orders').delete().eq('id', dbOrderId);
      throw Exception(e.message);
    } catch (e) {
      await _client.from('orders').delete().eq('id', dbOrderId);
      rethrow;
    }

    try {
      await _client.from('notifications').insert({
        'sender_id': user.id,
        'consumer_id': user.id,
        'category': 'order',
        'title': 'Pesanan Berhasil Dibuat 🎉',
        'message': isDp
            ? 'Pesanan $orderCode (Skema DP 50% · DP Rp.${resolvedDp.round()}) berhasil dibuat.'
            : 'Pesanan $orderCode senilai Rp.${verifiedTotalAmount.round()} berhasil dibuat dan menunggu konfirmasi admin.',
        'reference_id': orderCode,
        'is_read': false,
      });
    } catch (_) {}

    return orderMap;
  }

  static Future<String> uploadPaymentProofAndConfirm({
    required dynamic orderId,
    required Uint8List fileBytes,
    required String fileName,
    String paymentScheme = 'full',
    num? dpAmount,
    num? remainingAmount,
  }) async {
    final ext = fileName.contains('.') ? fileName.split('.').last : 'jpg';
    final path =
        'proof_${orderId}_${DateTime.now().millisecondsSinceEpoch}.$ext';

    await _client.storage.from('payment_proofs').uploadBinary(
          path,
          fileBytes,
          fileOptions: FileOptions(
            contentType:
                ext.toLowerCase() == 'png' ? 'image/png' : 'image/jpeg',
            upsert: true,
          ),
        );

    final publicUrl = _client.storage.from('payment_proofs').getPublicUrl(path);

    final updatePayload = <String, dynamic>{
      'payment_status': 'waiting_verification',
      'payment_proof_url': publicUrl,
      'payment_scheme': paymentScheme,
    };
    if (dpAmount != null) updatePayload['dp_amount'] = dpAmount;
    if (remainingAmount != null) {
      updatePayload['remaining_amount'] = remainingAmount;
    }

    await _client.from('orders').update(updatePayload).eq('id', orderId);

    final user = _client.auth.currentUser;
    if (user != null) {
      try {
        final orderInfo = await _client
            .from('orders')
            .select('order_code')
            .eq('id', orderId)
            .maybeSingle();
        final code = (orderInfo?['order_code'] ?? '#$orderId').toString();
        final isDp = paymentScheme == 'dp';

        await _client.from('notifications').insert({
          'sender_id': user.id,
          'consumer_id': user.id,
          'category': 'payment',
          'title': isDp
              ? 'Bukti Transfer DP Terkirim 🧾'
              : 'Bukti Pembayaran Terkirim 🧾',
          'message': isDp
              ? 'Bukti transfer DP untuk pesanan $code telah diunggah dan sedang diverifikasi admin.'
              : 'Bukti pembayaran untuk pesanan $code telah diunggah dan sedang diverifikasi admin.',
          'reference_id': code,
          'is_read': false,
        });
      } catch (e) {
        // ignore: avoid_print
        print('Gagal insert notifikasi pembayaran: $e');
      }
    }

    return publicUrl;
  }
}