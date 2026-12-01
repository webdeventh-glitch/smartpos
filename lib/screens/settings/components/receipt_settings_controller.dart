import 'package:flutter/material.dart';
import '../../../widgets/app_toast.dart';
import 'package:intl/intl.dart';
import '../../../models/models.dart';
import '../../../services/auth_service.dart';
import '../../../services/database_service.dart';
import '../../../services/print_service.dart';
import '../../../services/theme_service.dart';
import '../../../widgets/universal_print_preview_dialog.dart';

/// Shared state & actions controller for Tab 3 (Invoice Layouts) and Tab 7
/// (Bill Customization & Universal Printing) inside SettingsScreen.
class ReceiptSettingsController extends ChangeNotifier {
  String paperSize = '80mm';
  late TextEditingController taglineCtrl;
  late TextEditingController noteCtrl;
  late TextEditingController returnPolicyCtrl;
  late TextEditingController invoiceHeadingCtrl;
  int invoicePrintCopies = 1;

  bool showLogoOnReceipt = true;
  bool showBarcodeOnReceipt = true;
  bool showQrOnReceipt = true;
  bool showCustomerBalanceOnReceipt = true;
  bool showTaxBreakdownOnReceipt = true;
  bool showCashierNameOnReceipt = true;

  String invoiceLayoutDesign = 'detailed';
  bool showBatchOnInvoice = true;
  bool showExpiryOnInvoice = true;
  bool showBrandOnInvoice = true;
  bool showSkuOnInvoice = true;
  bool showWarrantyOnInvoice = true;
  bool showTotalInWords = true;
  bool enablePosSounds = true;
  String primaryLanguage = 'en';
  String totalInWordsLanguage = 'en';
  bool enableSecondaryLanguage = false;
  String secondaryLanguage = 'ur';

  bool isSaving = false;

  ReceiptSettingsController(BusinessSettings s) {
    taglineCtrl = TextEditingController(
      text: s.receiptHeaderTagline.isNotEmpty
          ? s.receiptHeaderTagline
          : 'Wholesale & Retail Distributor',
    );
    noteCtrl = TextEditingController(
      text: s.receiptHeaderNote.isNotEmpty
          ? s.receiptHeaderNote
          : 'Welcome to our store!',
    );
    returnPolicyCtrl = TextEditingController(
      text: s.receiptReturnPolicy.isNotEmpty
          ? s.receiptReturnPolicy
          : 'Goods once sold can only be exchanged within 7 days with original receipt.',
    );
    invoiceHeadingCtrl = TextEditingController(
      text: s.invoiceHeading.isNotEmpty ? s.invoiceHeading : 'TAX INVOICE',
    );
    _assignFieldsFrom(s);
  }

  void _assignFieldsFrom(BusinessSettings s) {
    paperSize = s.receiptPaperSize.isNotEmpty ? s.receiptPaperSize : '80mm';
    invoicePrintCopies = s.invoicePrintCopies > 0 ? s.invoicePrintCopies : 1;
    showLogoOnReceipt = s.showLogoOnReceipt;
    showBarcodeOnReceipt = s.showBarcodeOnReceipt;
    showQrOnReceipt = s.showQrOnReceipt;
    showCustomerBalanceOnReceipt = s.showCustomerBalanceOnReceipt;
    showTaxBreakdownOnReceipt = s.showTaxBreakdownOnReceipt;
    showCashierNameOnReceipt = s.showCashierNameOnReceipt;

    invoiceLayoutDesign =
        s.invoiceLayoutDesign.isNotEmpty ? s.invoiceLayoutDesign : 'detailed';
    showBatchOnInvoice = s.showBatchOnInvoice;
    showExpiryOnInvoice = s.showExpiryOnInvoice;
    showBrandOnInvoice = s.showBrandOnInvoice;
    showSkuOnInvoice = s.showSkuOnInvoice;
    showWarrantyOnInvoice = s.showWarrantyOnInvoice;
    showTotalInWords = s.showTotalInWords;
    enablePosSounds = s.enablePosSounds;
    primaryLanguage = s.primaryLanguage.isNotEmpty ? s.primaryLanguage : 'en';
    totalInWordsLanguage = primaryLanguage;
    enableSecondaryLanguage =
        s.isSecondaryLanguageAllowed ? s.enableSecondaryLanguage : false;
    secondaryLanguage =
        (s.secondaryLanguage.isNotEmpty && s.secondaryLanguage != 'en')
            ? s.secondaryLanguage
            : 'ur';
  }

  void syncFrom(BusinessSettings s) {
    _assignFieldsFrom(s);
    taglineCtrl.text = s.receiptHeaderTagline.isNotEmpty
        ? s.receiptHeaderTagline
        : 'Wholesale & Retail Distributor';
    noteCtrl.text = s.receiptHeaderNote.isNotEmpty
        ? s.receiptHeaderNote
        : 'Welcome to our store!';
    returnPolicyCtrl.text = s.receiptReturnPolicy.isNotEmpty
        ? s.receiptReturnPolicy
        : 'Goods once sold can only be exchanged within 7 days with original receipt.';
    notifyListeners();
  }

  void update(VoidCallback fn) {
    fn();
    notifyListeners();
  }

  BusinessSettings applyTo(BusinessSettings base) {
    return base.copyWith(
      receiptPaperSize: paperSize,
      receiptHeaderTagline: taglineCtrl.text.trim(),
      receiptHeaderNote: noteCtrl.text.trim(),
      receiptReturnPolicy: returnPolicyCtrl.text.trim(),
      invoicePrintCopies: invoicePrintCopies,
      showLogoOnReceipt: showLogoOnReceipt,
      showBarcodeOnReceipt: showBarcodeOnReceipt,
      showQrOnReceipt: showQrOnReceipt,
      showCustomerBalanceOnReceipt: showCustomerBalanceOnReceipt,
      showTaxBreakdownOnReceipt: showTaxBreakdownOnReceipt,
      showCashierNameOnReceipt: showCashierNameOnReceipt,
      invoiceLayoutDesign: invoiceLayoutDesign,
      showBatchOnInvoice: showBatchOnInvoice,
      showExpiryOnInvoice: showExpiryOnInvoice,
      showBrandOnInvoice: showBrandOnInvoice,
      showSkuOnInvoice: showSkuOnInvoice,
      showWarrantyOnInvoice: showWarrantyOnInvoice,
      showTotalInWords: showTotalInWords,
      enablePosSounds: enablePosSounds,
      primaryLanguage: primaryLanguage,
      totalInWordsLanguage: totalInWordsLanguage,
      enableSecondaryLanguage:
          primaryLanguage == 'en' ? enableSecondaryLanguage : false,
      secondaryLanguage: secondaryLanguage,
      invoiceHeading: invoiceHeadingCtrl.text.trim(),
    );
  }

  Future<void> save(
    BuildContext context, {
    required BusinessSettings Function() buildFullSnapshot,
    required Function(BusinessSettings) onSettingsUpdated,
    bool showSnackbar = true,
  }) async {
    isSaving = true;
    notifyListeners();
    try {
      final updated = buildFullSnapshot();
      ThemeService.setTouchFriendly(updated.touchFriendlyMode);
      AuthService.configureSessionTimeout(updated.sessionTimeoutMinutes);
      final db = await DatabaseService.initialize();
      await db.updateBusinessSettings(updated);
      onSettingsUpdated(updated);

      if (context.mounted && showSnackbar) {
        AppToast.of(context).showSnackBar(
          const SnackBar(
            content: Text('Settings saved successfully!'),
            backgroundColor: Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save receipt settings: $e'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      isSaving = false;
      notifyListeners();
    }
  }

  ({BusinessSettings settings, String html}) _buildSamplePreview(
    BusinessSettings base,
  ) {
    final sampleSale = Sale(
      id: 9999,
      invoiceNo: 'POS-INV-8821',
      customerId: 1,
      customerName: 'Muhammad Tariq (Regular Customer)',
      subtotal: 1900.0,
      discount: 50.0,
      taxAmount: 92.5,
      paidAmount: 1850.0,
      totalAmount: 1850.0,
      paymentMethod: 'cash',
      paymentStatus: 'paid',
      createdAt: DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
      cashierName: 'Admin Counter #1',
      items: [
        SaleItem(
          saleId: 9999,
          productId: 101,
          productName: 'Panadol Extra 500mg Tablets (Box of 20)',
          sku: 'MED-PAN-500',
          quantity: 2,
          unitPrice: 350.0,
          subtotal: 700.0,
          batchNumber: 'BN-9921',
          expiryDate: '12/2027',
        ),
        SaleItem(
          saleId: 9999,
          productId: 102,
          productName: 'Brufen 400mg Suspension Syrup 120ml',
          sku: 'MED-BRU-120',
          quantity: 1,
          unitPrice: 280.0,
          subtotal: 280.0,
          batchNumber: 'BN-4412',
          expiryDate: '08/2026',
        ),
        SaleItem(
          saleId: 9999,
          productId: 103,
          productName: 'Surgical Face Masks 3-Ply (Pack of 50)',
          sku: 'MED-MSK-050',
          quantity: 1,
          unitPrice: 870.0,
          subtotal: 870.0,
        ),
      ],
    );

    final tempSettings = applyTo(base);
    final html = PrintService.generateSaleInvoiceHtml(
      settings: tempSettings,
      sale: sampleSale,
      paperSizeOverride: paperSize,
      tenderedAmount: 2000.0,
      changeReturn: 150.0,
    );
    return (settings: tempSettings, html: html);
  }

  void testPrintSampleReceipt(BuildContext context, BusinessSettings base) {
    final preview = _buildSamplePreview(base);
    PrintService.openPrintWindow(
      context: context,
      settings: preview.settings,
      htmlContent: preview.html,
      title: paperSize == 'a4' ? 'Sample-A4-Invoice' : 'Sample-Thermal-Receipt',
    );
  }

  void openUniversalPreviewDialog(
    BuildContext context,
    BusinessSettings base,
  ) {
    final preview = _buildSamplePreview(base);
    showDialog(
      context: context,
      builder: (_) => UniversalPrintPreviewDialog(
        title: 'Thermal Bill Live Preview & Customization',
        htmlContent: preview.html,
        defaultPaperSize: paperSize,
        settings: preview.settings,
      ),
    );
  }

  @override
  void dispose() {
    taglineCtrl.dispose();
    noteCtrl.dispose();
    returnPolicyCtrl.dispose();
    invoiceHeadingCtrl.dispose();
    super.dispose();
  }
}
