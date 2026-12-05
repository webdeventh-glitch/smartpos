import 'package:flutter/material.dart';
import '../../../widgets/app_toast.dart';
import 'package:intl/intl.dart';
import '../../../models/models.dart';
import '../../../services/auth_service.dart';
import '../../../services/database_service.dart';
import '../../../services/localization_service.dart';
import '../../../services/print_service.dart';
import '../../../services/theme_service.dart';
import '../../../services/urdu_font_service.dart';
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
  String urduFontFamily = 'system';
  double secondaryFontScale = 0.82;
  double uiFontScale = 1.0;
  bool autoUrduKeyboard = false;

  PrintDocumentConfig printConfig = const PrintDocumentConfig();
  PrintableDocType selectedDocType = PrintableDocType.sale;
  late TextEditingController docHeadingCtrl;
  late TextEditingController docFooterCtrl;
  late TextEditingController signatureLabelCtrl;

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
    final cfg = s.printConfig;
    docHeadingCtrl = TextEditingController(
      text: cfg.headingFor(PrintableDocType.sale, s),
    );
    docFooterCtrl = TextEditingController(
      text: cfg.footerFor(PrintableDocType.sale, s),
    );
    signatureLabelCtrl = TextEditingController(
      text: cfg.signatureLabel,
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
    totalInWordsLanguage = s.totalInWordsLanguage.isNotEmpty
        ? s.totalInWordsLanguage
        : primaryLanguage;
    enableSecondaryLanguage =
        s.isSecondaryLanguageAllowed ? s.enableSecondaryLanguage : false;
    secondaryLanguage =
        (s.secondaryLanguage.isNotEmpty && s.secondaryLanguage != 'en')
            ? s.secondaryLanguage
            : 'ur';
    urduFontFamily = s.urduFontFamily.isNotEmpty ? s.urduFontFamily : 'system';
    secondaryFontScale = s.secondaryFontScale.clamp(0.68, 1.0);
    uiFontScale = s.uiFontScale.clamp(0.75, 1.35).toDouble();
    autoUrduKeyboard = s.autoUrduKeyboard;
    printConfig = s.printConfig;
  }

  void syncFrom(BusinessSettings s) {
    _assignFieldsFrom(s);
    taglineCtrl.text = s.receiptHeaderTagline;
    noteCtrl.text = s.receiptHeaderNote;
    returnPolicyCtrl.text = s.receiptReturnPolicy;
    invoiceHeadingCtrl.text = s.invoiceHeading;
    docHeadingCtrl.text = printConfig.headingFor(selectedDocType, s);
    docFooterCtrl.text = printConfig.footerFor(selectedDocType, s);
    signatureLabelCtrl.text = printConfig.signatureLabel;
    notifyListeners();
  }

  void selectDocType(PrintableDocType nextType, BusinessSettings base) {
    commitDocTextControllers(base);
    selectedDocType = nextType;
    docHeadingCtrl.text = printConfig.headingFor(nextType, base);
    docFooterCtrl.text = printConfig.footerFor(nextType, base);
    notifyListeners();
  }

  void commitDocTextControllers(BusinessSettings base) {
    final headings = Map<String, String>.from(printConfig.headingsByType);
    final footers = Map<String, String>.from(printConfig.footersByType);
    final hText = docHeadingCtrl.text.trim();
    final fText = docFooterCtrl.text.trim();
    if (hText.isNotEmpty) {
      headings[selectedDocType.id] = hText;
    } else {
      headings.remove(selectedDocType.id);
    }
    if (fText.isNotEmpty) {
      footers[selectedDocType.id] = fText;
    } else {
      footers.remove(selectedDocType.id);
    }
    if (selectedDocType == PrintableDocType.sale && hText.isNotEmpty) {
      invoiceHeadingCtrl.text = hText;
    }
    final sigLabel = signatureLabelCtrl.text.trim();
    printConfig = printConfig.copyWith(
      headingsByType: headings,
      footersByType: footers,
      signatureLabel: sigLabel.isNotEmpty ? sigLabel : 'Authorized Signature',
    );
  }

  void updateDocPaperSize(String size, BusinessSettings base) {
    final paperSizes = Map<String, String>.from(printConfig.paperSizeByType);
    paperSizes[selectedDocType.id] = size;
    printConfig = printConfig.copyWith(paperSizeByType: paperSizes);
    if (selectedDocType == PrintableDocType.sale) {
      paperSize = size;
    }
    notifyListeners();
  }

  void update(VoidCallback fn) {
    fn();
    notifyListeners();
  }

  BusinessSettings applyTo(BusinessSettings base) {
    commitDocTextControllers(base);
    final effectiveFooter = docFooterCtrl.text.trim().isNotEmpty &&
            selectedDocType == PrintableDocType.sale
        ? docFooterCtrl.text.trim()
        : base.receiptFooter;
    return base.copyWith(
      receiptPaperSize: paperSize,
      receiptHeaderTagline: taglineCtrl.text.trim(),
      receiptHeaderNote: noteCtrl.text.trim(),
      receiptReturnPolicy: returnPolicyCtrl.text.trim(),
      receiptFooter: effectiveFooter,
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
      urduFontFamily: urduFontFamily,
      secondaryFontScale: secondaryFontScale,
      uiFontScale: uiFontScale.clamp(0.75, 1.35).toDouble(),
      autoUrduKeyboard: primaryLanguage == 'ur' ? autoUrduKeyboard : false,
      printConfigJson: printConfig.toJson(),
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
      await UrduFontService.ensureFontLoaded(updated.urduFontFamily);
      PosLocalization.setActiveSettings(updated);
      onSettingsUpdated(updated);

      if (context.mounted && showSnackbar) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(PosLocalization.tr('Settings saved successfully!')),
            backgroundColor: const Color(0xFF10B981),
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
    final activePaper =
        tempSettings.printConfig.paperSizeFor(selectedDocType, tempSettings);
    final String html;
    switch (selectedDocType) {
      case PrintableDocType.quotation:
        html = PrintService.generateQuotationHtml(
          quotation: Sale(
            id: 9999,
            invoiceNo: 'QT-2026-042',
            customerId: 1,
            customerName: sampleSale.customerName,
            subtotal: sampleSale.subtotal,
            discount: sampleSale.discount,
            taxAmount: sampleSale.taxAmount,
            paidAmount: 0.0,
            totalAmount: sampleSale.totalAmount,
            paymentMethod: 'quotation',
            paymentStatus: 'quotation',
            saleStatus: 'quotation',
            createdAt: sampleSale.createdAt,
            cashierName: sampleSale.cashierName,
            representativeName: 'Salman Ahmed',
            items: sampleSale.items,
          ),
          settings: tempSettings,
          paperSizeOverride: activePaper,
        );
      case PrintableDocType.purchase:
        html = PrintService.generatePurchaseVoucherPreviewHtml(
          settings: tempSettings,
          paperSizeOverride: activePaper,
        );
      case PrintableDocType.ledger:
        html = PrintService.generateOfficialLedgerHtml(
          settings: tempSettings,
          contact: Contact(
            id: 1,
            name: 'Al-Madina Pharmacy',
            phone: '+92 300 1234567',
            type: 'customer',
            address: 'Main Market, Lahore',
            balance: 14500.0,
            openingBalance: 5000.0,
          ),
          contactType: 'customer',
          openingBalance: 5000.0,
          totalDebit: 14500.0,
          totalCredit: 5000.0,
          closingBalance: 14500.0,
          periodText: 'Current Financial Period (Sample)',
          entries: [
            LedgerEntry(
              date: DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()),
              refNo: 'POS-8821',
              transactionType: 'sale_invoice',
              description: 'Credit Invoice • Cash/Khata (Salesman: Bilal)',
              paymentMethod: 'Credit / Khata',
              accountName: 'Accounts Receivable',
              debit: 14500.0,
              credit: 0.0,
              runningBalance: 19500.0,
            ),
            LedgerEntry(
              date: DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()),
              refNo: 'PAY-1042',
              transactionType: 'customer_payment',
              description: 'Cash Recovery • Recv via: Tariq',
              paymentMethod: 'Cash',
              accountName: 'Main Cash Drawer',
              debit: 0.0,
              credit: 5000.0,
              runningBalance: 14500.0,
            ),
          ],
        );
      case PrintableDocType.paymentReceipt:
        html = PrintService.generatePaymentReceiptPreviewHtml(
          settings: tempSettings,
          paperSizeOverride: activePaper,
        );
      case PrintableDocType.returnNote:
        html = PrintService.generateReturnNotePreviewHtml(
          settings: tempSettings,
          paperSizeOverride: activePaper,
        );
      case PrintableDocType.sale:
        html = PrintService.generateSaleInvoiceHtml(
          settings: tempSettings,
          sale: Sale(
            id: 9999,
            invoiceNo: sampleSale.invoiceNo,
            customerId: 1,
            customerName: sampleSale.customerName,
            subtotal: sampleSale.subtotal,
            discount: sampleSale.discount,
            taxAmount: sampleSale.taxAmount,
            paidAmount: sampleSale.paidAmount,
            totalAmount: sampleSale.totalAmount,
            paymentMethod: sampleSale.paymentMethod,
            paymentStatus: sampleSale.paymentStatus,
            createdAt: sampleSale.createdAt,
            cashierName: sampleSale.cashierName,
            representativeName: 'Bilal Salesman',
            items: sampleSale.items,
          ),
          paperSizeOverride: activePaper,
          tenderedAmount: 2000.0,
          changeReturn: 150.0,
          customerPreviousBalance: 1200.0,
        );
    }
    return (settings: tempSettings, html: html);
  }

  void testPrintSampleReceipt(BuildContext context, BusinessSettings base) {
    final preview = _buildSamplePreview(base);
    final activePaper = preview.settings.printConfig
        .paperSizeFor(selectedDocType, preview.settings);
    PrintService.openPrintWindow(
      context: context,
      settings: preview.settings,
      htmlContent: preview.html,
      title: activePaper == 'a4'
          ? 'Sample-A4-${selectedDocType.id}'
          : 'Sample-Thermal-${selectedDocType.id}',
    );
  }

  void openUniversalPreviewDialog(
    BuildContext context,
    BusinessSettings base,
  ) {
    final preview = _buildSamplePreview(base);
    final activePaper = preview.settings.printConfig
        .paperSizeFor(selectedDocType, preview.settings);
    showDialog(
      context: context,
      builder: (_) => UniversalPrintPreviewDialog(
        title: '${selectedDocType.label} — Live Preview',
        htmlContent: preview.html,
        defaultPaperSize: activePaper,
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
    docHeadingCtrl.dispose();
    docFooterCtrl.dispose();
    signatureLabelCtrl.dispose();
    super.dispose();
  }
}
