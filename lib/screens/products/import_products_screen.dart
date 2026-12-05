import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import '../../services/regional_data_service.dart';

class ImportProductsScreen extends StatefulWidget {
  final BusinessSettings settings;
  final VoidCallback? onImportSuccess;

  const ImportProductsScreen(
      {super.key, required this.settings, this.onImportSuccess});

  @override
  State<ImportProductsScreen> createState() => _ImportProductsScreenState();
}

class _ImportProductsScreenState extends State<ImportProductsScreen> {
  final TextEditingController _csvInputCtrl = TextEditingController();
  List<Map<String, String>> _parsedRows = [];
  bool _isImporting = false;
  String? _statusMessage;
  bool _isSuccess = false;

  final String _sampleCsv =
      '''Product Name,Category,Brand,Unit,SKU,Purchase Price,Margin %,Selling Price,Opening Stock,Alert Qty
Samsung Galaxy Buds 2,Electronics,Samsung,Pc,ELEC-501,85.00,20,102.00,25,5
Organic Green Tea 250g,Groceries,Lipton,Box,GROC-201,4.50,30,5.85,50,10
Logitech MX Master 3S,Electronics,Logitech,Pc,ELEC-502,75.00,25,93.75,15,3
Whole Wheat Bread 400g,Groceries,Bakery,Pc,GROC-202,1.80,25,2.25,40,8
Sony WH-1000XM5,Electronics,Sony,Pc,ELEC-503,260.00,20,312.00,10,2''';

  @override
  void initState() {
    super.initState();
    _csvInputCtrl.text = _sampleCsv;
    _parseCsv(_sampleCsv);
  }

  @override
  void dispose() {
    _csvInputCtrl.dispose();
    super.dispose();
  }

  static String _detectDelimiter(String content) {
    final firstLine = content.split('\n').firstWhere(
          (l) => l.trim().isNotEmpty,
          orElse: () => '',
        );
    int commas = 0, tabs = 0, semis = 0;
    bool inQ = false;
    for (int i = 0; i < firstLine.length; i++) {
      final ch = firstLine[i];
      if (ch == '"') {
        inQ = !inQ;
      } else if (!inQ) {
        if (ch == ',') commas++;
        if (ch == '\t') tabs++;
        if (ch == ';') semis++;
      }
    }
    if (tabs > commas && tabs >= semis) return '\t';
    if (semis > commas && semis > tabs) return ';';
    return ',';
  }

  /// RFC-4180 compliant multi-line CSV parser supporting quoted newlines, escaped quotes,
  /// UTF-8 BOM stripping, and `,` / `\t` / `;` delimiter auto-detection.
  static List<List<String>> _parseCsvRecords(String raw) {
    var text = raw;
    if (text.startsWith('\uFEFF')) {
      text = text.substring(1);
    }
    text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final delim = _detectDelimiter(text);
    final records = <List<String>>[];
    var row = <String>[];
    final buf = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < text.length; i++) {
      final ch = text[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            buf.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          buf.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == delim) {
          row.add(buf.toString().trim());
          buf.clear();
        } else if (ch == '\n') {
          row.add(buf.toString().trim());
          buf.clear();
          if (row.any((cell) => cell.isNotEmpty)) {
            records.add(row);
          }
          row = <String>[];
        } else {
          buf.write(ch);
        }
      }
    }
    row.add(buf.toString().trim());
    if (row.any((cell) => cell.isNotEmpty)) {
      records.add(row);
    }
    return records;
  }

  static String _canonicalHeaderKey(String raw) {
    final norm = raw.trim().toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), ' ');
    switch (norm) {
      case 'product name':
      case 'name':
      case 'item name':
      case 'title':
      case 'product':
        return 'Product Name';
      case 'category':
      case 'category name':
      case 'cat':
        return 'Category';
      case 'brand':
      case 'brand name':
      case 'manufacturer':
      case 'company':
        return 'Brand';
      case 'unit':
      case 'uom':
      case 'unit name':
        return 'Unit';
      case 'sku':
      case 'item code':
      case 'product code':
      case 'code':
        return 'SKU';
      case 'barcode':
      case 'bar code':
      case 'ean':
      case 'upc':
      case 'gtin':
        return 'Barcode';
      case 'purchase price':
      case 'cost price':
      case 'cost':
      case 'buy price':
      case 'unit cost':
        return 'Purchase Price';
      case 'margin %':
      case 'margin':
      case 'profit %':
      case 'profit margin':
        return 'Margin %';
      case 'selling price':
      case 'sale price':
      case 'retail price':
      case 'price':
      case 'mrp':
        return 'Selling Price';
      case 'opening stock':
      case 'stock':
      case 'quantity':
      case 'qty':
      case 'stock quantity':
        return 'Opening Stock';
      case 'alert qty':
      case 'alert quantity':
      case 'reorder level':
      case 'min stock':
        return 'Alert Qty';
      default:
        return raw.trim();
    }
  }

  static double? _parseNumericCell(String? raw) {
    if (raw == null) return null;
    final cleaned =
        raw.replaceAll(',', '').replaceAll(RegExp(r'[^0-9.\-]'), '').trim();
    if (cleaned.isEmpty) return null;
    final parsed = double.tryParse(cleaned);
    if (parsed == null || !parsed.isFinite) return null;
    return parsed;
  }

  void _parseCsv(String content) {
    final records = _parseCsvRecords(content);
    if (records.length <= 1) {
      setState(() => _parsedRows = []);
      return;
    }

    final headers = records.first.map(_canonicalHeaderKey).toList();
    final List<Map<String, String>> rows = [];

    for (int i = 1; i < records.length; i++) {
      final values = records[i];
      if (values.every((v) => v.isEmpty)) continue;
      final map = <String, String>{};
      for (int j = 0; j < headers.length; j++) {
        map[headers[j]] = j < values.length ? values[j] : '';
      }
      rows.add(map);
    }

    setState(() {
      _parsedRows = rows;
      _statusMessage = null;
    });
  }

  Future<void> _executeImport() async {
    if (_parsedRows.isEmpty || _isImporting) return;
    setState(() {
      _isImporting = true;
      _statusMessage = null;
    });

    try {
      final db = await DatabaseService.initialize();
      final cats = await db.getCategories();
      final brs = await db.getBrands();
      final catByName = <String, Category>{
        for (final c in cats) c.name.trim().toLowerCase(): c,
      };
      final brandByName = <String, Brand>{
        for (final b in brs) b.name.trim().toLowerCase(): b,
      };

      // Pre-create any missing categories/brands before atomic product insert
      for (final row in _parsedRows) {
        final name = (row['Product Name'] ?? '').trim();
        if (name.isEmpty) continue;
        final catName = (row['Category']?.trim().isNotEmpty == true)
            ? row['Category']!.trim()
            : 'General';
        final catKey = catName.toLowerCase();
        if (!catByName.containsKey(catKey)) {
          final catCode = catName
              .replaceAll(RegExp(r'[^A-Za-z0-9]'), '')
              .toUpperCase()
              .padRight(3, 'X')
              .substring(0, 3);
          final newCatId = await db.addCategory(Category(
            name: catName,
            code: catCode,
          ));
          catByName[catKey] =
              Category(id: newCatId, name: catName, code: catCode);
        }
        final brandName = (row['Brand']?.trim().isNotEmpty == true)
            ? row['Brand']!.trim()
            : 'Standard';
        final brandKey = brandName.toLowerCase();
        if (!brandByName.containsKey(brandKey)) {
          final newBrandId = await db.addBrand(Brand(name: brandName));
          brandByName[brandKey] = Brand(id: newBrandId, name: brandName);
        }
      }

      int importedCount = 0;
      final rng = Random();
      final nowStr = DateTime.now().toIso8601String();
      final importedIds = <int>[];
      await db.db.transaction((txn) async {
        final defaultLocId = await db.productRepo.resolveDefaultLocationId(txn);
        final existingRows = await txn.query(
          'products',
          columns: ['id', 'sku', 'barcode', 'deleted_at'],
        );
        final activeSkus = <String>{};
        final activeBarcodes = <String>{};
        final allSkus = <String>{};
        final allBarcodes = <String>{};
        for (final r in existingRows) {
          final s = (r['sku'] as String? ?? '').trim().toLowerCase();
          final b = (r['barcode'] as String? ?? '').trim().toLowerCase();
          final isDel = r['deleted_at'] != null;
          if (s.isNotEmpty) {
            allSkus.add(s);
            if (!isDel) activeSkus.add(s);
          }
          if (b.isNotEmpty) {
            allBarcodes.add(b);
            if (!isDel) activeBarcodes.add(b);
          }
        }

        for (var row in _parsedRows) {
          final name = (row['Product Name'] ?? '').trim();
          if (name.isEmpty) continue;

          final catName = (row['Category']?.trim().isNotEmpty == true)
              ? row['Category']!.trim()
              : 'General';
          final brandName = (row['Brand']?.trim().isNotEmpty == true)
              ? row['Brand']!.trim()
              : 'Standard';
          final unit = (row['Unit']?.trim().isNotEmpty == true)
              ? row['Unit']!.trim()
              : 'Pc';
          final explicitSku = row['SKU']?.trim() ?? '';
          String sku;
          if (explicitSku.isNotEmpty) {
            final low = explicitSku.toLowerCase();
            if (activeSkus.contains(low)) {
              throw StateError(
                  'Duplicate SKU "$explicitSku" for "$name" already exists.');
            }
            sku = allSkus.contains(low)
                ? '$explicitSku-${100 + rng.nextInt(900)}'
                : explicitSku;
          } else {
            do {
              sku = 'IMP-${10000 + rng.nextInt(89999)}';
            } while (allSkus.contains(sku.toLowerCase()));
          }

          final explicitBarcode = row['Barcode']?.trim() ?? '';
          String barcode;
          if (explicitBarcode.isNotEmpty) {
            final lowB = explicitBarcode.toLowerCase();
            if (activeBarcodes.contains(lowB)) {
              throw StateError(
                  'Duplicate Barcode "$explicitBarcode" for "$name" already exists.');
            }
            barcode = allBarcodes.contains(lowB)
                ? '$explicitBarcode-${100 + rng.nextInt(900)}'
                : explicitBarcode;
          } else {
            barcode = sku;
            while (allBarcodes.contains(barcode.toLowerCase())) {
              barcode = '$sku-${100 + rng.nextInt(900)}';
            }
          }
          activeSkus.add(sku.toLowerCase());
          allSkus.add(sku.toLowerCase());
          activeBarcodes.add(barcode.toLowerCase());
          allBarcodes.add(barcode.toLowerCase());

          final purchase = (_parseNumericCell(row['Purchase Price']) ?? 0.0)
              .clamp(0.0, double.infinity);
          final marginPct = _parseNumericCell(row['Margin %']) ??
              widget.settings.defaultProfitPercent;
          final rawSell = _parseNumericCell(row['Selling Price']);
          final sell = (rawSell != null && rawSell > 0)
              ? rawSell
              : double.parse(
                  (purchase * (1.0 + (marginPct / 100.0))).toStringAsFixed(2));
          // Blank Opening Stock defaults strictly to 0.0 (never inject phantom units)
          final stock = (_parseNumericCell(row['Opening Stock']) ?? 0.0)
              .clamp(0.0, double.infinity);
          final alert = (_parseNumericCell(row['Alert Qty']) ?? 5.0)
              .clamp(0.0, double.infinity);

          final cat = catByName[catName.toLowerCase()];
          final brand = brandByName[brandName.toLowerCase()];

          final product = Product(
            name: name,
            sku: sku,
            barcode: barcode,
            type: 'single',
            barcodeType: widget.settings.defaultBarcodeType.isNotEmpty
                ? widget.settings.defaultBarcodeType
                : 'Code 128',
            categoryId: cat?.id,
            categoryName: catName,
            brandId: brand?.id,
            brandName: brandName,
            unit: unit,
            purchasePrice: purchase,
            sellingPrice: sell,
            stockQuantity: stock,
            alertQuantity: alert,
            imageColor: '#4F46E5',
          );

          final prodId = await txn.insert('products', product.toMap());
          importedIds.add(prodId);
          await txn.rawInsert(
            'INSERT OR REPLACE INTO product_locations (product_id, location_id, qty_available, updated_at) VALUES (?, ?, ?, ?)',
            [prodId, defaultLocId, stock, nowStr],
          );
          importedCount++;
        }
        await db.productRepo.queueProductSnapshotsInTxn(txn, importedIds);
      });
      db.invalidateReportCache();
      db.triggerAsyncMySqlSync();

      if (!mounted) return;
      setState(() {
        _isImporting = false;
        _isSuccess = true;
        _statusMessage =
            'Successfully imported $importedCount products into inventory!';
      });

      if (widget.onImportSuccess != null) {
        Future.delayed(const Duration(seconds: 1), widget.onImportSuccess!);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isImporting = false;
        _isSuccess = false;
        _statusMessage = 'Error importing products: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = widget.settings.currencySymbol;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scaffoldBg =
        isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Scaffold(
      backgroundColor: scaffoldBg,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PosLocalization.tr('Import Products'),
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: textPrimary),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        PosLocalization.tr(
                            'Bulk upload products from CSV or spreadsheet template',
                            settings: widget.settings),
                        style: TextStyle(fontSize: 13, color: textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                    elevation: 0,
                  ),
                  onPressed: _isImporting || _parsedRows.isEmpty
                      ? null
                      : _executeImport,
                  icon: _isImporting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.file_upload_outlined, size: 16),
                  label: Text(_isImporting
                      ? PosLocalization.tr('Importing...',
                          settings: widget.settings)
                      : PosLocalization.trParams(
                          'Import {count} Products',
                          {'count': '${_parsedRows.length}'},
                          settings: widget.settings,
                        )),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Notification Banner if any
            if (_statusMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _isSuccess
                      ? const Color(0xFFDEF7EC)
                      : const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                      color: _isSuccess
                          ? const Color(0xFF31C48D)
                          : const Color(0xFFF87171)),
                ),
                child: Row(
                  children: [
                    Icon(_isSuccess ? Icons.check_circle : Icons.error,
                        color: _isSuccess
                            ? const Color(0xFF03543F)
                            : const Color(0xFF991B1B),
                        size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _statusMessage!,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _isSuccess
                                ? const Color(0xFF03543F)
                                : const Color(0xFF991B1B)),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ],

            // Step 1: Instructions & CSV Formatting Guide
            Container(
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.info_outline,
                          size: 20, color: Color(0xFF4F46E5)),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                            PosLocalization.tr('Instructions & Column Mapping'),
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: textPrimary)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    PosLocalization.tr(
                      '1. The first line of the CSV must contain column headers.\n'
                      '2. Required columns: "Product Name", "Purchase Price", "Selling Price".\n'
                      '3. Optional columns: "Category", "Brand", "Unit", "SKU", "Opening Stock", "Alert Qty".\n'
                      '4. If SKU is left blank, a unique SKU will automatically be generated.',
                    ),
                    style: TextStyle(
                        fontSize: 13, color: textSecondary, height: 1.5),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4F46E5),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: () async {
                          final picked = await NativeFileHelper.pickCustomFile(
                            title: 'Select CSV File to Import',
                            filter:
                                'CSV Files (*.csv;*.txt)|*.csv;*.txt|All Files (*.*)|*.*',
                          );
                          if (picked != null && mounted) {
                            try {
                              final text = await File(picked).readAsString();
                              setState(() {
                                _csvInputCtrl.text = text;
                                _statusMessage = null;
                              });
                              _parseCsv(text);
                            } catch (e) {
                              if (mounted) {
                                setState(() {
                                  _isSuccess = false;
                                  _statusMessage = 'Could not read file: $e';
                                });
                              }
                            }
                          }
                        },
                        icon: const Icon(Icons.folder_open_rounded, size: 16),
                        label: Text(PosLocalization.tr('Browse .CSV File')),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF4F46E5),
                          side: const BorderSide(color: Color(0xFFC7D2FE)),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: () {
                          _csvInputCtrl.text = _sampleCsv;
                          _parseCsv(_sampleCsv);
                        },
                        icon: const Icon(Icons.refresh, size: 16),
                        label: Text(PosLocalization.tr('Reset Sample Data')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Step 2: CSV Text / Data Editor
            Container(
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(PosLocalization.tr('Paste CSV Text'),
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: textPrimary)),
                  const SizedBox(height: 6),
                  Text(
                      PosLocalization.tr(
                          'You can paste data copied directly from Excel, Google Sheets, or a .csv file:'),
                      style: TextStyle(fontSize: 12, color: textSecondary)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _csvInputCtrl,
                    maxLines: 6,
                    style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: textPrimary),
                    onChanged: (val) => _parseCsv(val),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: scaffoldBg,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: borderColor)),
                      enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: borderColor)),
                      focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                              color: Color(0xFF4F46E5), width: 1.5)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Step 3: Parsed Data Live Preview
            Container(
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.02),
                      blurRadius: 8,
                      offset: const Offset(0, 2))
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                            PosLocalization.trParams(
                              'Data Preview ({count} Items Found)',
                              {'count': '${_parsedRows.length}'},
                              settings: widget.settings,
                            ),
                            style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A))),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                              color: const Color(0xFFEEF2FF),
                              borderRadius: BorderRadius.circular(12)),
                          child: Text(
                              PosLocalization.trParams(
                                '{count} ready to import',
                                {'count': '${_parsedRows.length}'},
                                settings: widget.settings,
                              ),
                              style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF4F46E5))),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFFE2E8F0)),
                  _parsedRows.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(32),
                          child: Center(
                              child: Text(
                                  PosLocalization.tr(
                                      'No valid rows parsed. Please paste CSV data above.'),
                                  style: const TextStyle(
                                      color: Color(0xFF94A3B8)))),
                        )
                      : ClipRRect(
                          borderRadius: const BorderRadius.vertical(
                              bottom: Radius.circular(10)),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              headingRowColor: WidgetStateProperty.all(
                                  const Color(0xFFF8FAFC)),
                              columnSpacing: 20,
                              horizontalMargin: 20,
                              columns: [
                                const DataColumn(
                                    label: Text('#',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                            color: Color(0xFF475569)))),
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('PRODUCT NAME'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                            color: Color(0xFF475569)))),
                                const DataColumn(
                                    label: Text('SKU',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                            color: Color(0xFF475569)))),
                                DataColumn(
                                    label: Text(PosLocalization.tr('CATEGORY'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                            color: Color(0xFF475569)))),
                                DataColumn(
                                    label: Text(PosLocalization.tr('BRAND'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                            color: Color(0xFF475569)))),
                                DataColumn(
                                    label: Text(PosLocalization.tr('PURCHASE'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                            color: Color(0xFF475569)))),
                                DataColumn(
                                    label: Text(PosLocalization.tr('SELLING'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                            color: Color(0xFF475569)))),
                                DataColumn(
                                    label: Text(PosLocalization.tr('STOCK'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                            color: Color(0xFF475569)))),
                              ],
                              rows: List.generate(_parsedRows.length, (index) {
                                final row = _parsedRows[index];
                                return DataRow(
                                  cells: [
                                    DataCell(Text('${index + 1}',
                                        style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF64748B)))),
                                    DataCell(Text(row['Product Name'] ?? '',
                                        style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF0F172A)))),
                                    DataCell(Text(row['SKU'] ?? 'Auto',
                                        style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF64748B)))),
                                    DataCell(Text(row['Category'] ?? 'General',
                                        style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF64748B)))),
                                    DataCell(Text(row['Brand'] ?? 'Standard',
                                        style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF64748B)))),
                                    DataCell(Text(
                                        '$currency${row['Purchase Price'] ?? '0.00'}',
                                        style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF64748B)))),
                                    DataCell(Text(
                                        '$currency${row['Selling Price'] ?? '0.00'}',
                                        style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF10B981)))),
                                    DataCell(Text(row['Opening Stock'] ?? '0',
                                        style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF4F46E5)))),
                                  ],
                                );
                              }),
                            ),
                          ),
                        ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
