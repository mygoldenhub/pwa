import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:pwa/supabase/supabase_config.dart';
import 'package:pwa/utils/app_time.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class StockAlert {
  final String id;
  final String message;
  final DateTime? createdAt;
  final bool isRead;

  const StockAlert({
    required this.id,
    required this.message,
    required this.createdAt,
    required this.isRead,
  });
}

class AdminUserRecord {
  final String id;
  final String email;
  final String displayName;
  final String companyName;
  final String phoneNumber;
  final int role;

  /// `1` may log in, `0` is waiting for / denied access.
  final int status;
  final DateTime? createdAt;

  /// `users.xero_account_id` (Xero contact id); null when the user isn't linked to Xero.
  final String? xeroAccountId;

  const AdminUserRecord({
    required this.id,
    required this.email,
    required this.displayName,
    required this.companyName,
    required this.phoneNumber,
    required this.role,
    required this.status,
    required this.createdAt,
    this.xeroAccountId,
  });

  AdminUserRecord copyWith({int? role, int? status}) {
    return AdminUserRecord(
      id: id,
      email: email,
      displayName: displayName,
      companyName: companyName,
      phoneNumber: phoneNumber,
      role: role ?? this.role,
      status: status ?? this.status,
      createdAt: createdAt,
      xeroAccountId: xeroAccountId,
    );
  }
}

class AdminCustomerPricingRecord {
  final String id;
  final String email;
  final String displayName;
  final String companyName;
  final double creditPlan;
  final double creditUsed;
  final String invoiceTerms;

  const AdminCustomerPricingRecord({
    required this.id,
    required this.email,
    required this.displayName,
    required this.companyName,
    required this.creditPlan,
    this.creditUsed = 0,
    required this.invoiceTerms,
  });

  AdminCustomerPricingRecord copyWith({
    double? creditPlan,
    String? invoiceTerms,
  }) {
    return AdminCustomerPricingRecord(
      id: id,
      email: email,
      displayName: displayName,
      companyName: companyName,
      creditPlan: creditPlan ?? this.creditPlan,
      creditUsed: creditUsed,
      invoiceTerms: invoiceTerms ?? this.invoiceTerms,
    );
  }
}

class AdminStockLevelRecord {
  final String id;
  final String code;
  final String name;
  final String onHand;
  final double stockLevel;

  const AdminStockLevelRecord({
    required this.id,
    required this.code,
    required this.name,
    required this.onHand,
    required this.stockLevel,
  });

  AdminStockLevelRecord copyWith({double? stockLevel}) {
    return AdminStockLevelRecord(
      id: id,
      code: code,
      name: name,
      onHand: onHand,
      stockLevel: stockLevel ?? this.stockLevel,
    );
  }
}

class AdminProductRecord {
  final String id;
  final String code;
  final String name;
  final String stock;
  final String price;
  final DateTime? updatedAt;

  const AdminProductRecord({
    required this.id,
    required this.code,
    required this.name,
    required this.stock,
    required this.price,
    required this.updatedAt,
  });
}

class AdminSupplierOption {
  final String id;
  final String name;

  const AdminSupplierOption({required this.id, required this.name});
}

class AdminPurchaseOrderRecord {
  final String id;
  final String reference;
  final String code;
  final String name;
  final String quantity;
  final String price;
  final String cost;
  final String supplier;
  final String supplierId;
  final String orderNum;
  final String externalOrderId;
  final String status;
  final String orderedBy;
  final DateTime? orderedAt;

  const AdminPurchaseOrderRecord({
    required this.id,
    required this.reference,
    required this.code,
    required this.name,
    required this.quantity,
    required this.price,
    required this.cost,
    required this.supplier,
    required this.supplierId,
    required this.orderNum,
    required this.externalOrderId,
    required this.status,
    required this.orderedBy,
    required this.orderedAt,
  });
}

class AdminInvoiceRecord {
  final String id;
  final String number;
  final String customer;
  final String status;
  final String total;
  final String amountDue;
  final DateTime? issuedAt;

  const AdminInvoiceRecord({
    required this.id,
    required this.number,
    required this.customer,
    required this.status,
    required this.total,
    required this.amountDue,
    required this.issuedAt,
  });
}

class AdminAnnouncementRecord {
  final String id;
  final String title;
  final String body;
  final DateTime? createdAt;
  /// Empty means the announcement is sent to everyone.
  final List<String> recipientIds;

  /// First names of the specific recipients, in selection order.
  final List<String> recipientNames;

  const AdminAnnouncementRecord({
    required this.id,
    required this.title,
    required this.body,
    required this.createdAt,
    this.recipientIds = const [],
    this.recipientNames = const [],
  });

  bool get sendsToEveryone => recipientIds.isEmpty;
}

class AdminPage<T> {
  final List<T> rows;
  final int total;

  const AdminPage({required this.rows, required this.total});
}

class AdminDashboardService {
  static const int pageSize = 20;

  /// [sortColumn] indexes the table's display columns: Name, Email, Company, Phone, Role, Status.
  /// A negative [sortColumn] means the default order: newest sign-ups first.
  static Future<AdminPage<AdminUserRecord>> listUsers({
    required int page,
    String query = '',
    int sortColumn = -1,
    bool ascending = false,
  }) async {
    // Older databases may lack `status` (migration 0008) or `role` (0005); missing
    // columns fall back to sorting by sign-up date.
    const attempts = <(String, List<String>)>[
      ('role, status', ['display_name', 'email', 'company_name', 'phone_number', 'role', 'status']),
      ('role', ['display_name', 'email', 'company_name', 'phone_number', 'role', 'created_at']),
      ('', ['display_name', 'email', 'company_name', 'phone_number', 'created_at', 'created_at']),
    ];
    Object? lastError;
    for (final (extra, columns) in attempts) {
      try {
        final result = await _fetchPage(
          table: 'users',
          select: 'id, email, display_name, company_name, phone_number, xero_account_id, created_at${extra.isEmpty ? '' : ', $extra'}',
          orderBy: sortColumn < 0 ? 'created_at' : _pick(columns, sortColumn),
          ascending: sortColumn < 0 ? false : ascending,
          tieBreaker: 'id',
          page: page,
          orFilter: _orIlike(query, const ['display_name', 'email', 'company_name', 'phone_number']),
        );
        return AdminPage(rows: result.rows.map(_userFromRow).toList(), total: result.total);
      } catch (e) {
        lastError = e;
        if (!_missingColumn(e)) rethrow;
      }
    }
    throw lastError ?? 'Unable to load users.';
  }

  /// [sortColumn] indexes Name, Email, Company, Credit plan, Credit used, Invoice terms.
  static Future<AdminPage<AdminCustomerPricingRecord>> listCustomerPricing({
    required int page,
    String query = '',
    int sortColumn = 0,
    bool ascending = true,
  }) async {
    const columns = ['display_name', 'email', 'company_name', 'credit_plan', 'credit_used', 'invoice_terms'];
    try {
      final result = await _fetchPage(
        table: 'users',
        select: 'id, display_name, email, company_name, credit_plan, credit_used, invoice_terms',
        orderBy: _pick(columns, sortColumn),
        ascending: ascending,
        tieBreaker: 'id',
        page: page,
        orFilter: _orIlike(query, const ['display_name', 'email', 'company_name']),
      );
      return AdminPage(rows: result.rows.map(_pricingFromRow).toList(), total: result.total);
    } catch (e) {
      if (!_missingColumn(e) || !e.toString().toLowerCase().contains('credit_used')) rethrow;
      final fallbackColumns = ['display_name', 'email', 'company_name', 'credit_plan', 'credit_plan', 'invoice_terms'];
      final result = await _fetchPage(
        table: 'users',
        select: 'id, display_name, email, company_name, credit_plan, invoice_terms',
        orderBy: _pick(fallbackColumns, sortColumn),
        ascending: ascending,
        tieBreaker: 'id',
        page: page,
        orFilter: _orIlike(query, const ['display_name', 'email', 'company_name']),
      );
      return AdminPage(rows: result.rows.map(_pricingFromRow).toList(), total: result.total);
    }
  }

  /// Updates pricing columns on the user's own row.
  static Future<void> saveCustomerPricing(AdminCustomerPricingRecord row) async {
    await SupabaseService.update(
      'users',
      {
        'credit_plan': row.creditPlan,
        'invoice_terms': row.invoiceTerms,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      filters: {'id': row.id},
    );
  }

  /// Allows (1) or blocks (0) a user's login. Only admins can change it (enforced in the database).
  static Future<void> setUserStatus({required String userId, required int status}) async {
    await SupabaseService.update(
      'users',
      {
        'status': status,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      filters: {'id': userId},
    );
  }

  static Future<void> setUserRole({required String userId, required int role}) async {
    await SupabaseService.update(
      'users',
      {
        'role': role,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      filters: {'id': userId},
    );
  }

  /// [sortColumn] indexes the display columns: Code, Name, On hand, Price, Updated.
  /// Password that [formatUserPassword] sets; must match migration 0007.
  static const String defaultPassword = '12345678';

  /// Make webhook that removes the user's account in Xero. Responds `true` on success.
  static const String _removeAccountWebhookUrl = 'https://hook.eu1.make.com/mdrecc2eivgk8m4x3njmk3vjlj263wi4';

  /// Removes a user's account (admin only, enforced in the database).
  ///
  /// Users linked to Xero: POST `{id: xero_account_id}` to Make first, and only delete when it
  /// answers `true`. Then delete the login (auth.users), which cascades to the users row.
  static Future<void> removeUserAccount(AdminUserRecord user) async {
    final xeroId = user.xeroAccountId?.trim() ?? '';
    if (xeroId.isNotEmpty) {
      final res = await http
          .post(
            Uri.parse(_removeAccountWebhookUrl),
            headers: const {
              'content-type': 'application/json; charset=utf-8',
              'accept': 'application/json',
            },
            body: jsonEncode({'id': xeroId}),
          )
          .timeout(const Duration(seconds: 25));
      final body = utf8.decode(res.bodyBytes);
      final ok = res.statusCode >= 200 && res.statusCode < 300 && _isTrueResponse(body);
      if (!ok) {
        final shown = body.trim().isEmpty ? 'status ${res.statusCode}' : body.trim();
        throw 'Xero did not confirm the removal (response: $shown). The account was not removed.';
      }
    }
    await SupabaseConfig.client.rpc('admin_delete_user', params: {'target_user_id': user.id});
  }

  /// `true` as plain text, JSON `true`/`"true"`, or a JSON object whose result/success/ok/deleted is true.
  static bool _isTrueResponse(String body) {
    bool isTrue(dynamic v) => v == true || v?.toString().trim().toLowerCase() == 'true';
    final text = body.trim();
    if (isTrue(text)) return true;
    try {
      final decoded = jsonDecode(text);
      if (isTrue(decoded)) return true;
      if (decoded is Map) {
        for (final key in decoded.keys) {
          if (const {'result', 'success', 'ok', 'deleted'}.contains(key.toString().toLowerCase()) && isTrue(decoded[key])) {
            return true;
          }
        }
      }
    } catch (_) {}
    return false;
  }

  /// Resets a user's login password to [defaultPassword] (admin only, enforced in the database).
  static Future<void> formatUserPassword(String userId) async {
    await SupabaseConfig.client.rpc('admin_format_user_password', params: {'target_user_id': userId});
  }

  /// [sortColumn] indexes Code, Name, On hand, Stock level.
  static Future<AdminPage<AdminStockLevelRecord>> listStockLevels({
    required int page,
    String query = '',
    int sortColumn = 1,
    bool ascending = true,
  }) async {
    const columns = ['code', 'name', 'quantity_on_hand', 'stock_level'];
    final result = await _fetchPage(
      table: 'xero_products',
      select: 'item_id, code, name, quantity_on_hand, stock_level',
      orderBy: _pick(columns, sortColumn),
      ascending: ascending,
      tieBreaker: 'item_id',
      page: page,
      orFilter: _stockLevelWordFilter(query),
      notIlikeColumn: 'name',
      notIlikePattern: '%[Archived]%',
    );
    return AdminPage(rows: result.rows.map(_stockLevelFromRow).toList(), total: result.total);
  }

  /// Every product id matching the stock-level search, across all pages.
  static Future<List<String>> listStockLevelIds({String query = ''}) async {
    const chunk = 1000;
    final ids = <String>[];
    final filter = _stockLevelWordFilter(query);
    var offset = 0;
    while (true) {
      dynamic request = SupabaseConfig.client.from('xero_products').select('item_id');
      if (filter != null && filter.isNotEmpty) request = request.or(filter);
      request = request.not('name', 'ilike', '%[Archived]%');
      request = request.order('item_id', ascending: true).range(offset, offset + chunk - 1);
      final raw = await request;
      final rows = (raw as List).cast<Map<String, dynamic>>();
      for (final row in rows) {
        final id = _text(row['item_id'], fallback: '');
        if (id.isNotEmpty) ids.add(id);
      }
      offset += rows.length;
      if (rows.length < chunk) return ids;
    }
  }

  /// Sets one product's minimum stock level. Admins only; enforced in the database.
  static Future<void> saveStockLevel({required String itemId, required double stockLevel}) async {
    await SupabaseConfig.client.rpc(
      'admin_set_stock_level',
      params: {'target_item_id': itemId, 'next_level': stockLevel},
    );
  }

  /// The five newest low-stock notices for the admin bell, plus unread and overall totals.
  static Future<({List<StockAlert> rows, int unread, int total})> listStockAlerts() async {
    final listed = await SupabaseConfig.client
        .from('stock_alerts')
        .select('id, message, created_at, read_at')
        .order('created_at', ascending: false)
        .limit(5);
    final unreadCount = await SupabaseConfig.client
        .from('stock_alerts')
        .select('id')
        .isFilter('read_at', null)
        .count(CountOption.exact);
    final allCount = await SupabaseConfig.client.from('stock_alerts').select('id').count(CountOption.exact);
    final rows = _stockAlertsFrom(listed);
    return (rows: rows, unread: unreadCount.count, total: allCount.count);
  }

  /// One page of every stock alert, newest first. [page] is zero-based.
  static Future<AdminPage<StockAlert>> listStockAlertsPage({required int page}) async {
    final result = await _fetchPage(
      table: 'stock_alerts',
      select: 'id, message, created_at, read_at',
      orderBy: 'created_at',
      ascending: false,
      tieBreaker: 'id',
      page: page,
    );
    return AdminPage(rows: _stockAlertsFrom(result.rows), total: result.total);
  }

  static List<StockAlert> _stockAlertsFrom(dynamic listed) {
    final rows = listed is List ? listed : const <dynamic>[];
    return rows.map((row) {
      final map = Map<String, dynamic>.from(row as Map);
      return StockAlert(
        id: _text(map['id'], fallback: ''),
        message: _text(map['message'], fallback: ''),
        createdAt: AppTime.parseUtc(map['created_at']),
        isRead: map['read_at'] != null,
      );
    }).where((alert) => alert.id.isNotEmpty && alert.message.isNotEmpty).toList();
  }

  /// Clears the badge. The messages stay in the list.
  static Future<void> markStockAlertsRead() async {
    await SupabaseConfig.client.from('stock_alerts').update({
      'read_at': DateTime.now().toUtc().toIso8601String(),
    }).isFilter('read_at', null);
  }

  /// Sets the same stock level on every listed product. Admins only; enforced in the database.
  static Future<void> saveStockLevels({required List<String> itemIds, required double stockLevel}) async {
    const chunk = 400;
    final ids = itemIds.where((id) => id.trim().isNotEmpty).toList();
    for (var start = 0; start < ids.length; start += chunk) {
      final end = start + chunk > ids.length ? ids.length : start + chunk;
      await SupabaseConfig.client.rpc(
        'admin_set_stock_levels',
        params: {'target_item_ids': ids.sublist(start, end), 'next_level': stockLevel},
      );
    }
  }

  static Future<AdminPage<AdminProductRecord>> listProducts({
    required int page,
    String query = '',
    int sortColumn = 1,
    bool ascending = true,
  }) async {
    Object? lastError;
    final attempts = <_ProductAttempt>[
      _ProductAttempt(
        select: 'item_id, code, name, quantity_on_hand, sales_details, updated_date_utc',
        orderBy: _pick(const ['code', 'name', 'quantity_on_hand', 'sales_details->UnitPrice', 'updated_date_utc'], sortColumn),
        tieBreaker: 'item_id',
      ),
      _ProductAttempt(
        select: 'xero_item_id, code, name, sale_price_cents, description, updated_at',
        // The legacy schema has no stock column; On hand falls back to Name.
        orderBy: _pick(const ['code', 'name', 'name', 'sale_price_cents', 'updated_at'], sortColumn),
        tieBreaker: 'xero_item_id',
      ),
    ];
    for (final attempt in attempts) {
      try {
        final result = await _fetchPage(
          table: 'xero_products',
          select: attempt.select,
          orderBy: attempt.orderBy,
          ascending: ascending,
          tieBreaker: attempt.tieBreaker,
          page: page,
          orFilter: _orIlike(query, const ['name', 'code']),
        );
        return AdminPage(rows: result.rows.map(_productFromRow).toList(), total: result.total);
      } catch (e) {
        lastError = e;
        if (!_missingColumn(e) && !_missingTable(e)) rethrow;
      }
    }
    throw lastError ?? 'Unable to load products.';
  }

  /// Loads every column of one product row for the detail modal.
  static Future<Map<String, dynamic>> getProduct(String id) async {
    Object? lastError;
    for (final idColumn in const ['item_id', 'xero_item_id']) {
      try {
        final row = await SupabaseConfig.client.from('xero_products').select().eq(idColumn, id).maybeSingle();
        if (row != null) return row;
      } catch (e) {
        lastError = e;
        if (!_missingColumn(e)) rethrow;
      }
    }
    throw lastError ?? 'Product not found.';
  }

  /// [sortColumn] indexes Order num, Reference, Code, Name, Count, Price, Cost, Supplier, Ordered by, Ordered time.
  static Future<AdminPage<AdminPurchaseOrderRecord>> listPurchaseOrders({
    required int page,
    String query = '',
    int sortColumn = 9,
    bool ascending = false,
  }) async {
    const columns = ['order_num', 'order_reference', 'product_code', 'product_name', 'quantity', 'price', 'cost', 'supplier_name', 'ordered_by_name', 'ordered_at', 'status'];
    final result = await _fetchPage(
      table: 'purchase_orders',
      select: 'id, order_id, order_num, order_reference, product_code, product_name, quantity, price, cost, supplier_contact_id, supplier_name, ordered_by_name, ordered_at, status',
      orderBy: _pick(columns, sortColumn),
      ascending: ascending,
      tieBreaker: 'id',
      page: page,
      orFilter: _orIlike(query, const ['order_num', 'order_reference', 'product_code', 'product_name', 'supplier_name', 'ordered_by_name', 'status']),
    );
    return AdminPage(rows: result.rows.map(_purchaseOrderFromRow).toList(), total: result.total);
  }

  /// Supplier names for the purchase form. Ordered by name.
  static Future<List<AdminSupplierOption>> listSuppliers() async {
    final rows = await SupabaseConfig.client.from('xero_suppliers').select('contact_id, name').order('name', ascending: true).limit(1000);
    final suppliers = <AdminSupplierOption>[];
    for (final row in rows as List) {
      final map = Map<String, dynamic>.from(row as Map);
      final id = _text(map['contact_id'], fallback: '');
      final name = _text(map['name'], fallback: '');
      if (id.isEmpty || name.isEmpty) continue;
      suppliers.add(AdminSupplierOption(id: id, name: name));
    }
    return suppliers;
  }

  /// Make webhook that receives a new purchase: full supplier, full product, reference, and count.
  static const String _purchaseOrderWebhookUrl = 'https://hook.eu1.make.com/ay4x5ek8l7xurrwgwym3b3m033qvn4di';

  /// Records a purchase for [itemId]. Does not change the product's on-hand stock.
  /// After the order is saved, sends the supplier, product, reference, and count to Make.
  static Future<void> createPurchaseOrder({
    required String itemId,
    required double quantity,
    required String reference,
    required String supplierId,
  }) async {
    final supplier = await _purchaseSupplier(supplierId);
    final product = await _purchaseProduct(itemId);
    final created = await SupabaseConfig.client.rpc(
      'admin_create_purchase_order',
      params: {
        'target_item_id': itemId,
        'purchase_quantity': quantity,
        'order_reference': reference,
        'supplier_id': supplierId,
      },
    );
    final orderId = created?.toString().trim() ?? '';
    if (orderId.isEmpty) {
      throw 'Purchase was saved, but its id was not returned. Run supabase/migrations/0034_purchase_order_number.sql in the Supabase SQL editor.';
    }
    final res = await http
        .post(
          Uri.parse(_purchaseOrderWebhookUrl),
          headers: const {
            'content-type': 'application/json; charset=utf-8',
            'accept': 'application/json',
          },
          body: jsonEncode({
            'order_reference': reference,
            'purchase_count': quantity,
            'status': 0,
            'supplier': supplier,
            'product': product,
          }),
        )
        .timeout(const Duration(seconds: 25));
    final body = utf8.decode(res.bodyBytes).trim();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw 'Purchase was saved, but sending it failed (${res.statusCode}${body.isEmpty ? '' : ': $body'}).';
    }
    final reply = _webhookFields(body);
    final result = reply['result'] ?? '';
    if (result.toLowerCase() != 'success') {
      throw 'Purchase was saved, but Make did not succeed${result.isEmpty ? '' : ': $result'}.';
    }
    final orderNum = reply['order_num'] ?? '';
    if (orderNum.isEmpty) {
      throw 'Purchase was saved, but Make did not return an order number.';
    }
    final status = reply['status'] ?? '';
    if (status.isEmpty) {
      throw 'Purchase was saved, but Make did not return a status.';
    }
    final externalOrderId = reply['order_id'] ?? '';
    if (externalOrderId.isEmpty) {
      throw 'Purchase was saved, but Make did not return an order id.';
    }
    await SupabaseConfig.client.rpc(
      'admin_set_purchase_order_number',
      params: {
        'purchase_id': orderId,
        'new_order_num': orderNum,
        'new_status': status,
        'new_order_id': externalOrderId,
      },
    );
  }

  /// Asks Make to pay the purchase. Saves status Billed when Make returns Success.
  static Future<void> payPurchaseOrder({
    required String purchaseId,
    required String orderId,
  }) async {
    final id = orderId.trim();
    if (id.isEmpty || id == '—') {
      throw 'Failed to pay order. This order has no order id.';
    }
    final res = await http
        .post(
          Uri.parse(_purchaseOrderWebhookUrl),
          headers: const {
            'content-type': 'application/json; charset=utf-8',
            'accept': 'application/json',
          },
          body: jsonEncode({
            'status': 4,
            'order_id': id,
          }),
        )
        .timeout(const Duration(seconds: 25));
    final body = utf8.decode(res.bodyBytes).trim();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw 'Failed to pay order (${res.statusCode}${body.isEmpty ? '' : ': $body'}).';
    }
    final result = _webhookFields(body)['result'] ?? '';
    if (result.toLowerCase() != 'success') {
      throw 'Failed to pay order${result.isEmpty ? '' : ': $result'}.';
    }
    await SupabaseConfig.client.rpc(
      'admin_bill_purchase_order',
      params: {'purchase_id': purchaseId},
    );
  }

  /// Asks Make to approve the purchase. Saves status Authorized when Make returns Success.
  static Future<void> approvePurchaseOrder({
    required String purchaseId,
    required String orderId,
  }) async {
    final id = orderId.trim();
    if (id.isEmpty || id == '—') {
      throw 'Failed to approve order. This order has no order id.';
    }
    final res = await http
        .post(
          Uri.parse(_purchaseOrderWebhookUrl),
          headers: const {
            'content-type': 'application/json; charset=utf-8',
            'accept': 'application/json',
          },
          body: jsonEncode({
            'status': 3,
            'order_id': id,
          }),
        )
        .timeout(const Duration(seconds: 25));
    final body = utf8.decode(res.bodyBytes).trim();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw 'Failed to approve order (${res.statusCode}${body.isEmpty ? '' : ': $body'}).';
    }
    final result = _webhookFields(body)['result'] ?? '';
    if (result.toLowerCase() != 'success') {
      throw 'Failed to approve order${result.isEmpty ? '' : ': $result'}.';
    }
    await SupabaseConfig.client.rpc(
      'admin_authorize_purchase_order',
      params: {'purchase_id': purchaseId},
    );
  }

  /// Asks Make to delete the purchase. Removes the row only when Make returns Success.
  static Future<void> deletePurchaseOrder({
    required String purchaseId,
    required String orderId,
  }) async {
    final id = orderId.trim();
    if (id.isEmpty || id == '—') {
      throw 'This order has no order id, so it cannot be deleted.';
    }
    final res = await http
        .post(
          Uri.parse(_purchaseOrderWebhookUrl),
          headers: const {
            'content-type': 'application/json; charset=utf-8',
            'accept': 'application/json',
          },
          body: jsonEncode({
            'status': 1,
            'order_id': id,
          }),
        )
        .timeout(const Duration(seconds: 25));
    final body = utf8.decode(res.bodyBytes).trim();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw 'Delete failed (${res.statusCode}${body.isEmpty ? '' : ': $body'}).';
    }
    final result = _webhookFields(body)['result'] ?? '';
    if (result.toLowerCase() != 'success') {
      throw 'Make did not delete the order${result.isEmpty ? '' : ': $result'}.';
    }
    await SupabaseConfig.client.rpc(
      'admin_delete_purchase_order',
      params: {'purchase_id': purchaseId},
    );
  }

  /// Sends an edited purchase to Make with status 2, then saves it when Make returns Success.
  static Future<void> updatePurchaseOrder({
    required String purchaseId,
    required String externalOrderId,
    required String itemCode,
    required String itemName,
    required double quantity,
    required String reference,
    required String supplierId,
  }) async {
    final external = externalOrderId.trim();
    if (external.isEmpty || external == '—') {
      throw 'This order has no order id, so it cannot be updated.';
    }
    final supplier = await _purchaseSupplier(supplierId);
    final product = await _purchaseProductForOrder(code: itemCode, name: itemName);
    final res = await http
        .post(
          Uri.parse(_purchaseOrderWebhookUrl),
          headers: const {
            'content-type': 'application/json; charset=utf-8',
            'accept': 'application/json',
          },
          body: jsonEncode({
            'status': 2,
            'order_id': external,
            'order_reference': reference,
            'purchase_count': quantity,
            'supplier': supplier,
            'product': product,
          }),
        )
        .timeout(const Duration(seconds: 25));
    final body = utf8.decode(res.bodyBytes).trim();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw 'Update failed (${res.statusCode}${body.isEmpty ? '' : ': $body'}).';
    }
    final result = _webhookFields(body)['result'] ?? '';
    if (result.toLowerCase() != 'success') {
      throw 'Make did not update the order${result.isEmpty ? '' : ': $result'}.';
    }
    await SupabaseConfig.client.rpc(
      'admin_update_purchase_order',
      params: {
        'purchase_id': purchaseId,
        'purchase_quantity': quantity,
        'order_reference': reference,
        'supplier_id': supplierId,
      },
    );
  }

  static Future<Map<String, dynamic>> _purchaseProductForOrder({
    required String code,
    required String name,
  }) async {
    final cleanedCode = code.trim();
    if (cleanedCode.isNotEmpty && cleanedCode != '—') {
      final byCode = await SupabaseConfig.client.from('xero_products').select().eq('code', cleanedCode).limit(1);
      if (byCode.isNotEmpty) return Map<String, dynamic>.from(byCode.first as Map);
    }
    final cleanedName = name.trim();
    if (cleanedName.isNotEmpty && cleanedName != '—') {
      final byName = await SupabaseConfig.client.from('xero_products').select().eq('name', cleanedName).limit(1);
      if (byName.isNotEmpty) return Map<String, dynamic>.from(byName.first as Map);
    }
    throw 'Product not found.';
  }

  static Map<String, String> _webhookFields(String body) {
    final outer = _decodeWebhookMap(body);
    if (outer == null) return const {};
    final innerRaw = outer['body'];
    final Map<String, dynamic>? inner;
    if (innerRaw is Map) {
      inner = Map<String, dynamic>.from(innerRaw);
    } else if (innerRaw != null) {
      inner = _decodeWebhookMap(innerRaw.toString());
    } else {
      inner = null;
    }
    final source = inner ?? outer;
    String field(Map<String, dynamic> map, List<String> names) {
      for (final entry in map.entries) {
        final key = entry.key.toString().toLowerCase();
        if (names.contains(key)) return entry.value?.toString().trim() ?? '';
      }
      return '';
    }

    final result = field(source, const ['result']);
    final orderNum = field(source, const ['order_num', 'ordernum']);
    var externalOrderId = field(source, const ['order_id', 'orderid']);
    if (externalOrderId.isEmpty && inner != null) externalOrderId = field(outer, const ['order_id', 'orderid']);
    var status = field(source, const ['status']);
    if (status.isEmpty && inner != null) status = field(outer, const ['status']);
    return {
      'result': result,
      'order_num': orderNum,
      'order_id': externalOrderId,
      'status': status,
    };
  }

  /// Accepts a JSON object or Make's `{result: "Success", order_num: "PO-0225", order_id: "...", status: "Draft"}` text.
  static Map<String, dynamic>? _decodeWebhookMap(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      if (decoded is String) return _decodeWebhookMap(decoded);
    } catch (_) {}
    final fields = <String, dynamic>{};
    final pattern = RegExp(r'([A-Za-z_][A-Za-z0-9_]*)\s*:\s*(?:"([^"]*)"|(-?\d+(?:\.\d+)?)|([^,}\s]+))');
    for (final match in pattern.allMatches(trimmed)) {
      fields[match.group(1)!] = match.group(2) ?? match.group(3) ?? match.group(4) ?? '';
    }
    return fields.isEmpty ? null : fields;
  }

  static Future<Map<String, dynamic>> _purchaseSupplier(String supplierId) async {
    final row = await SupabaseConfig.client.from('xero_suppliers').select().eq('contact_id', supplierId).maybeSingle();
    if (row == null) throw 'Supplier not found.';
    return Map<String, dynamic>.from(row);
  }

  static Future<Map<String, dynamic>> _purchaseProduct(String itemId) async {
    final row = await SupabaseConfig.client.from('xero_products').select().eq('item_id', itemId).maybeSingle();
    if (row == null) throw 'Product not found.';
    return Map<String, dynamic>.from(row);
  }

  /// [sortColumn] indexes the display columns: Number, Customer, Status, Total, Due, Issued.
  static Future<AdminPage<AdminInvoiceRecord>> listInvoices({
    required int page,
    String query = '',
    int sortColumn = 5,
    bool ascending = false,
  }) async {
    try {
      final result = await _fetchPage(
        table: 'invoice',
        select: 'invoice_id, invoice_num, status, total, amount_due, currency_code, date, contact',
        orderBy: _pick(const ['invoice_num', 'contact->>name', 'status', 'total', 'amount_due', 'date'], sortColumn),
        ascending: ascending,
        tieBreaker: 'invoice_id',
        page: page,
        // Customer name lives in the `contact` JSON ({contact_id, name}) written by the invoice sync.
        orFilter: _orIlike(query, const ['invoice_num', 'contact->>name', 'status']),
      );
      return AdminPage(rows: result.rows.map(_invoiceFromInvoiceTable).toList(), total: result.total);
    } catch (e) {
      if (!_missingColumn(e) && !_missingTable(e)) rethrow;
    }

    final result = await _fetchPage(
      table: 'xero_invoices',
      select: 'id, xero_invoice_id, invoice_number, contact_id, status, total, amount_due, currency, issue_date',
      orderBy: _pick(const ['invoice_number', 'contact_id', 'status', 'total', 'amount_due', 'issue_date'], sortColumn),
      ascending: ascending,
      tieBreaker: 'id',
      page: page,
      orFilter: _orIlike(query, const ['invoice_number', 'status', 'contact_id']),
    );
    return AdminPage(rows: result.rows.map(_invoiceFromXeroTable).toList(), total: result.total);
  }

  /// Loads every column of one invoice (including line items and payments) for the detail modal.
  /// [id] is `invoice.invoice_id`, or `xero_invoices.id` when the legacy table is in use.
  static Future<Map<String, dynamic>> getInvoice(String id) async {
    try {
      final row = await SupabaseConfig.client.from('invoice').select().eq('invoice_id', id).maybeSingle();
      if (row != null) return row;
    } catch (e) {
      if (!_missingColumn(e) && !_missingTable(e)) rethrow;
    }
    final legacy = await SupabaseConfig.client.from('xero_invoices').select().eq('id', id).maybeSingle();
    if (legacy == null) throw 'Invoice not found.';
    return legacy;
  }

  static Future<List<AdminAnnouncementRecord>> listAnnouncements() async {
    try {
      final rows = await SupabaseService.select(
        'announcements',
        select: 'id, title, body, created_at, recipient_ids',
        orderBy: 'created_at',
        ascending: false,
        limit: 200,
      );
      return rows.map(_announcementFromRow).toList();
    } catch (e) {
      if (!_missingColumn(e)) rethrow;
      final rows = await SupabaseService.select(
        'announcements',
        select: 'id, title, body, created_at',
        orderBy: 'created_at',
        ascending: false,
        limit: 200,
      );
      return rows.map(_announcementFromRow).toList();
    }
  }

  /// People an admin can address a broadcast to.
  static Future<List<AdminUserRecord>> listBroadcastRecipients() async {
    try {
      final rows = await SupabaseService.select(
        'users',
        select: 'id, email, display_name, company_name, phone_number, role, created_at',
        orderBy: 'display_name',
        ascending: true,
        limit: 1000,
      );
      return rows.map(_userFromRow).where((user) => user.id.isNotEmpty).toList();
    } catch (e) {
      if (!_missingColumn(e)) rethrow;
      final rows = await SupabaseService.select(
        'users',
        select: 'id, email, display_name, company_name, phone_number, created_at',
        orderBy: 'display_name',
        ascending: true,
        limit: 1000,
      );
      return rows.map(_userFromRow).where((user) => user.id.isNotEmpty).toList();
    }
  }

  static Future<AdminAnnouncementRecord> createAnnouncement({
    required String title,
    required String body,
    required String createdBy,
    List<String> recipientIds = const [],
  }) async {
    final audience = recipientIds.where((id) => id.trim().isNotEmpty).toList();
    final names = await _recipientFirstNames(audience);
    final payload = <String, dynamic>{
      'title': title,
      'body': body,
      'created_by': createdBy,
      if (audience.isNotEmpty) 'recipient_ids': audience,
      if (names.isNotEmpty) 'recipient_names': names,
    };
    try {
      return await _insertAnnouncement(payload, audience, names);
    } catch (e) {
      if (!_missingColumn(e)) rethrow;
      if (names.isNotEmpty) {
        final withoutNames = Map<String, dynamic>.from(payload)..remove('recipient_names');
        try {
          return await _insertAnnouncement(withoutNames, audience, names);
        } catch (retry) {
          if (audience.isEmpty && _missingColumn(retry)) {
            return _insertAnnouncement({
              'title': title,
              'body': body,
              'created_by': createdBy,
            }, audience, names);
          }
          rethrow;
        }
      }
      if (audience.isEmpty) {
        return _insertAnnouncement({
          'title': title,
          'body': body,
          'created_by': createdBy,
        }, audience, names);
      }
      rethrow;
    }
  }

  static Future<AdminAnnouncementRecord> _insertAnnouncement(
    Map<String, dynamic> payload,
    List<String> audience,
    List<String> names,
  ) async {
    final rows = await SupabaseService.insert('announcements', payload);
    if (rows.isEmpty) {
      return AdminAnnouncementRecord(
        id: '',
        title: (payload['title'] ?? '').toString(),
        body: (payload['body'] ?? '').toString(),
        createdAt: DateTime.now().toUtc(),
        recipientIds: audience,
        recipientNames: names,
      );
    }
    final record = _announcementFromRow(rows.first);
    if (record.recipientNames.isNotEmpty || names.isEmpty) return record;
    return AdminAnnouncementRecord(
      id: record.id,
      title: record.title,
      body: record.body,
      createdAt: record.createdAt,
      recipientIds: record.recipientIds.isEmpty ? audience : record.recipientIds,
      recipientNames: names,
    );
  }

  static Future<List<String>> _recipientFirstNames(List<String> ids) async {
    if (ids.isEmpty) return const [];
    try {
      final rows = await SupabaseConfig.client.from('users').select('id, display_name, email').inFilter('id', ids);
      final byId = <String, String>{};
      for (final row in rows) {
        final id = (row['id'] ?? '').toString();
        if (id.isEmpty) continue;
        byId[id] = _firstName((row['display_name'] ?? '').toString(), (row['email'] ?? '').toString());
      }
      return [
        for (final id in ids)
          if ((byId[id] ?? '').isNotEmpty) byId[id]!,
      ];
    } catch (e) {
      debugPrint('Admin dashboard: could not read recipient names: $e');
      return const [];
    }
  }

  static String _firstName(String displayName, String email) {
    final name = displayName.trim();
    final source = name.isEmpty || name == '—' ? email.split('@').first.trim() : name;
    if (source.isEmpty) return '';
    return source.split(RegExp(r'\s+')).first;
  }

  static Future<void> deleteAnnouncement(String id) async {
    await SupabaseService.delete('announcements', filters: {'id': id});
  }

  static Future<({List<Map<String, dynamic>> rows, int total})> _fetchPage({
    required String table,
    required String select,
    required String orderBy,
    required bool ascending,
    required int page,
    String? tieBreaker,
    String? orFilter,
    String? eqColumn,
    Object? eqValue,
    String? notIlikeColumn,
    String? notIlikePattern,
  }) async {
    final from = page * pageSize;
    final to = from + pageSize - 1;
    dynamic query = SupabaseConfig.client.from(table).select(select);
    if (eqColumn != null) query = query.eq(eqColumn, eqValue);
    if (orFilter != null && orFilter.isNotEmpty) query = query.or(orFilter);
    if (notIlikeColumn != null && notIlikePattern != null) {
      query = query.not(notIlikeColumn, 'ilike', notIlikePattern);
    }
    query = query.order(orderBy, ascending: ascending);
    // A unique secondary key keeps page boundaries stable when sort values repeat.
    if (tieBreaker != null) query = query.order(tieBreaker, ascending: true);
    query = query.range(from, to);
    final res = await query.count(CountOption.exact);
    final data = (res.data as List?) ?? const <dynamic>[];
    final rows = data.cast<Map<String, dynamic>>();
    final count = res.count;
    return (rows: rows, total: count is int ? count : rows.length);
  }

  /// Maps a display column index to its database column.
  static String _pick(List<String> columns, int index) => columns[index.clamp(0, columns.length - 1)];

  static String? _orIlike(String query, List<String> columns) {
    final cleaned = query.trim().replaceAll(RegExp(r'[%*,()"]'), ' ').trim();
    if (cleaned.isEmpty || columns.isEmpty) return null;
    final pattern = '"%$cleaned%"';
    return columns.map((column) => '$column.ilike.$pattern').join(',');
  }

  /// Stock Level search. "Silver Cove" matches a name or code that contains both words, in any order.
  static String? _stockLevelWordFilter(String query) {
    final tokens = query
        .split(RegExp(r'\s+'))
        .map((word) => word.replaceAll(RegExp(r'[%*,()"]'), '').trim())
        .where((word) => word.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return null;
    String containsAll(String column) => tokens.map((word) => '$column.ilike."%$word%"').join(',');
    if (tokens.length == 1) return '${containsAll('name')},${containsAll('code')}';
    return 'and(${containsAll('name')}),and(${containsAll('code')})';
  }

  static AdminCustomerPricingRecord _pricingFromRow(Map<String, dynamic> row) {
    return AdminCustomerPricingRecord(
      id: _text(row['id']),
      email: _text(row['email'], fallback: '—'),
      displayName: _text(row['display_name'], fallback: '—'),
      companyName: _text(row['company_name'], fallback: '—'),
      creditPlan: _double(row['credit_plan'], 1000),
      creditUsed: _double(row['credit_used'], 0),
      invoiceTerms: _text(row['invoice_terms'], fallback: '7 days'),
    );
  }

  static double _double(dynamic value, double fallback) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? fallback;
  }

  static AdminUserRecord _userFromRow(Map<String, dynamic> row) {
    return AdminUserRecord(
      id: _text(row['id']),
      email: _text(row['email'], fallback: '—'),
      displayName: _text(row['display_name'], fallback: '—'),
      companyName: _text(row['company_name'], fallback: '—'),
      phoneNumber: _text(row['phone_number'], fallback: '—'),
      role: _int(row['role']),
      // No status column yet (before migration 0008) means everyone may log in.
      status: row['status'] == null ? 1 : _int(row['status']),
      createdAt: _date(row['created_at']),
      xeroAccountId: _text(row['xero_account_id'], fallback: '') == '' ? null : _text(row['xero_account_id']),
    );
  }

  static AdminStockLevelRecord _stockLevelFromRow(Map<String, dynamic> row) {
    final stock = row['quantity_on_hand'];
    return AdminStockLevelRecord(
      id: _text(row['item_id']),
      code: _text(row['code'], fallback: '—'),
      name: _text(row['name'], fallback: '—'),
      onHand: stock == null ? '0' : _qtyLabel(stock),
      stockLevel: _double(row['stock_level'], 0),
    );
  }

  static String _qtyLabel(dynamic value) {
    final qty = value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');
    if (qty == null) return '0';
    if (qty == qty.roundToDouble()) return qty.toInt().toString();
    return qty.toString();
  }

  static AdminProductRecord _productFromRow(Map<String, dynamic> row) {
    final rawId = row['item_id'] ?? row['xero_item_id'];
    final id = _text(rawId);
    final cents = row['sale_price_cents'];
    final price = cents is num ? (cents / 100).toStringAsFixed(2) : _unitPrice(row['sales_details']);
    final stock = row['quantity_on_hand'];
    return AdminProductRecord(
      id: id,
      code: _text(row['code'], fallback: '—'),
      name: _text(row['name'], fallback: '—'),
      stock: stock == null ? '—' : _text(stock),
      price: price,
      updatedAt: _date(row['updated_date_utc'] ?? row['updated_at']),
    );
  }

  static String _dollar(dynamic value) {
    final amount = value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');
    if (amount == null) return '—';
    return '\$${amount.toStringAsFixed(2)}';
  }

  static AdminPurchaseOrderRecord _purchaseOrderFromRow(Map<String, dynamic> row) {
    return AdminPurchaseOrderRecord(
      id: _text(row['id']),
      reference: _text(row['order_reference'], fallback: '—'),
      code: _text(row['product_code'], fallback: '—'),
      name: _text(row['product_name'], fallback: '—'),
      quantity: _qtyLabel(row['quantity']),
      price: _dollar(row['price']),
      cost: _dollar(row['cost']),
      supplier: _text(row['supplier_name'], fallback: '—'),
      supplierId: _text(row['supplier_contact_id'], fallback: ''),
      orderNum: _text(row['order_num'], fallback: '—'),
      externalOrderId: _text(row['order_id'], fallback: '—'),
      status: _text(row['status'], fallback: '—'),
      orderedBy: _text(row['ordered_by_name'], fallback: '—'),
      orderedAt: _date(row['ordered_at']),
    );
  }

  static AdminInvoiceRecord _invoiceFromInvoiceTable(Map<String, dynamic> row) {
    final currency = _text(row['currency_code']);
    return AdminInvoiceRecord(
      id: _text(row['invoice_id']),
      number: _text(row['invoice_num'], fallback: _text(row['invoice_id'], fallback: '—')),
      customer: _contactName(row['contact']),
      status: _text(row['status'], fallback: '—'),
      total: _money(row['total'], currency),
      amountDue: _money(row['amount_due'], currency),
      issuedAt: _date(row['date']),
    );
  }

  static AdminInvoiceRecord _invoiceFromXeroTable(Map<String, dynamic> row) {
    final currency = _text(row['currency']);
    final number = _text(row['invoice_number']);
    return AdminInvoiceRecord(
      id: _text(row['id']),
      number: number == '—' ? _text(row['xero_invoice_id'], fallback: '—') : number,
      customer: _text(row['contact_id'], fallback: '—'),
      status: _text(row['status'], fallback: '—'),
      total: _money(row['total'], currency),
      amountDue: _money(row['amount_due'], currency),
      issuedAt: _date(row['issue_date']),
    );
  }

  static AdminAnnouncementRecord _announcementFromRow(Map<String, dynamic> row) {
    return AdminAnnouncementRecord(
      id: _text(row['id']),
      title: _text(row['title'], fallback: 'Untitled'),
      body: _text(row['body']),
      createdAt: _date(row['created_at']),
      recipientIds: _idList(row['recipient_ids']),
      recipientNames: _idList(row['recipient_names']),
    );
  }

  static List<String> _idList(dynamic value) {
    if (value == null) return const [];
    if (value is List) {
      return [
        for (final id in value)
          if (id != null && id.toString().trim().isNotEmpty && id.toString() != 'null') id.toString(),
      ];
    }
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty || trimmed == '{}') return const [];
      final inner = trimmed.startsWith('{') && trimmed.endsWith('}')
          ? trimmed.substring(1, trimmed.length - 1)
          : trimmed;
      return [
        for (final part in inner.split(','))
          if (part.trim().isNotEmpty) part.trim().replaceAll('"', ''),
      ];
    }
    return const [];
  }

  static String _contactName(dynamic contact) {
    if (contact is Map) {
      final name = contact['name'] ?? contact['Name'];
      final text = _text(name);
      if (text != '—') return text;
    }
    return '—';
  }

  static String _unitPrice(dynamic sales) {
    if (sales is Map) {
      final value = sales['UnitPrice'] ?? sales['unit_price'] ?? sales['unitPrice'];
      if (value is num) return value.toStringAsFixed(2);
      final parsed = double.tryParse(value?.toString() ?? '');
      if (parsed != null) return parsed.toStringAsFixed(2);
    }
    return '—';
  }

  static String _money(dynamic value, String currency) {
    final number = value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');
    if (number == null) return '—';
    final amount = number.toStringAsFixed(2);
    return currency.isEmpty || currency == '—' ? amount : '$currency $amount';
  }

  static String _text(dynamic value, {String fallback = '—'}) {
    final text = value?.toString().trim() ?? '';
    if (text.isEmpty || text == 'null') return fallback;
    return text;
  }

  static int _int(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  // Supabase stores UTC; strings without an offset must not be read as device-local time.
  static DateTime? _date(dynamic value) {
    return AppTime.parseUtc(value);
  }

  static bool _missingColumn(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('column') || message.contains('schema cache') || message.contains('42703');
  }

  static bool _missingTable(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('does not exist') || message.contains('42p01') || message.contains('schema cache');
  }
}

class _ProductAttempt {
  final String select;
  final String orderBy;
  final String tieBreaker;
  const _ProductAttempt({required this.select, required this.orderBy, required this.tieBreaker});
}
