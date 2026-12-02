# SmartPOS Full-App Audit & Master Implementation Plan

> [!IMPORTANT]
> This plan is based on a live, code-level audit of the entire SmartPOS Flutter codebase (`lib/`, `installer/`, `windows/installer/`, `pubspec.yaml`). Every item below maps to verified defects, missing guards, layout overflows, or incomplete features in the current code.

---

## Executive Summary of Audit Findings

| Domain | Critical Bugs | Validation / RBAC Gaps | RenderFlex / Dark Mode Issues | Incomplete / Dead Features |
|---|---|---|---|---|
| **POS, Sales, Returns & Register** | 8 (tax-inclusive double refund, Quick Cash/Card exchange bypass, return qty `+/-`, bonus qty/batch stock gaps) | 8 (discount >100%, blind close `0.00`, cheque fields, quotation/SO bounds) | 12 dialogs/screens at 1280×720 | Conflicting F6/F8 labels, unused `_showPromotionsDialog`, N+1 catalog queries |
| **Purchases, Products & Inventory** | 10 (pending cheque double-debit, broken AVCO, GRN dropping tax/disc/shipping, PO double-counting, cycle count corrupting variable & branch stock) | 11 (duplicate SKU overwrite, unreachable negative cost check, missing stock/RBAC/fiscal lock guards) | 12 dialogs/screens + 4 broken dark-mode screens | Missing Bundle/BOM UI, variable product purchase/audit/labels, 2 dead files (`add_purchase_dialog.dart`, `purchase_receipt_dialog.dart`) |
| **Ledgers, Finance, Expenses & Reports** | 12 (Trial Balance cash double-count, expense cheque clearing adds to bank, supplier ledger inverted, P&L mismatch, Annual Closing wrong formula & no carry-forward) | 9 (missing RBAC on `addContactPayment`/`depositToAccount`, overpayment drift, missing cheque inputs) | 10 dialogs/screens + broken dark mode in `PaymentAccountsScreen` | 8/12 report tabs have stubbed HTML print, missing Trial Balance/Cash Flow UI, Suppliers CRUD/search parity gap |
| **Auth, RBAC, Licensing & Security** | 11 (role privilege escalation, missing User CRUD RBAC, unenforced `branchId`, LAN API flaws, plaintext DB left on disk after logout) | 7 (weak password policy, duplicate username on edit, unverified license write) | 9 dialogs/screens | No self-service Change Password, no Cashier Switch/PIN UI, artificial 2.3s login delay |
| **Settings, Backup, Update & Installer** | 12 (Dark Mode never persists, 78 missing MySQL settings columns, orphaned `DatabasePurgeTab`/`EmbeddedServerCard`, unsaved tab edits, 2 conflicting `.iss` files, broken `--setup` shortcut) | 8 (unvalidated numeric/IP/URL fields, unhandled delete exceptions, 28 leaked controllers) | 10 settings tabs/cards + broken dark mode | MySQL backup/restore missing, no rollback on failed restore, 8 unwired settings |
| **UI/UX, Validation, i18n & Modules** | 5 (missing bundled Urdu/Arabic fonts, 0 `dir="rtl"` in HTML prints, `File()` asset load fails in release) | 87 of 92 form files bypass `InputValidators`; 0/12 business modules validate inputs | 25 unbounded `title: Row(...)` in business modules + 58mm print preview + pagination bar | 101–312 missing translation keys per language; disconnected auto-SMS/retry hooks; WooCommerce 50-SKU cap |

---

## Phase 1: Critical Calculation, Accounting & Stock Integrity Fixes (Highest Priority) ✅ Completed

> [!CAUTION]
> These bugs directly cause financial mismatches, wrong profit/tax numbers, stock corruption, and balance drift. Fix these first before any UI or feature work.

### 1.1 POS, Sales, Returns & Cash Register Calculations ✅ Implemented
1. **Fix tax-inclusive double refund on Sales Returns** — [sale_return.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/models/sale_return.dart#L37-L47): Only add `allocatedTax` when `!item.taxInclusive`.
2. **Fix tax-inclusive order discount/tax previews & per-product tax flag** — [pos_order_adjustment_dialogs.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/pos/components/pos_order_adjustment_dialogs.dart#L279-L283), [cart_provider.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/providers/cart_provider.dart#L281), [sales_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/sales_repository.dart#L371-L374). Preserve per-product `taxInclusive` and compute tax-inclusive net totals accurately.
3. **Guard Quick Cash (`F2`) & Quick Card (`F8`) on negative exchanges** — [pos_terminal_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/pos/pos_terminal_screen.dart#L2816-L2984): Route `_grandTotal < 0` to the refund modal instead of passing negative tenders.
4. **Fix `incrementQuantity` / `decrementQuantity` for return lines (`qty < 0`)** — [cart_provider.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/providers/cart_provider.dart#L422-L442): Handle negative quantities cleanly and remove item if it hits `0`.
5. **Fix Loyalty redemption state sync & return revocation** — [payment_modal.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/pos/payment_modal.dart#L157-L172), [payment_modal.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/pos/payment_modal.dart#L1099-L1114), [sales_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/sales_repository.dart#L2882-L2894): Use `payableTotal` on currency switch, recalculate split/foreign tenders on loyalty toggle, and revoke only proportional points actually earned.
6. **Fix aggregated stock checks, bonus qty & batch restoration** — [sales_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/sales_repository.dart#L316-L369), [pos_terminal_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/pos/pos_terminal_screen.dart#L784-L796):
   - Aggregate total base qty (`(qty + bonusQty) * unitMultiplier`) per product/variation across all cart lines before enforcing stock.
   - Add stock checks to `updateSale`, `convertQuotationToInvoice`, and `convertSalesOrderToInvoice`.
   - Respect `!item.product.manageStock` in `_tryIncrementCartItem`.
   - Restore `bonusQuantity` in `updateSale`/`deleteSale` and restore `product_serials_batches` on `addSaleReturn`.
7. **Fix Cash Register rounding, coin denomination & shift attribution** — [register_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/register_repository.dart#L70-L184), [register_details_dialog.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/pos/register_details_dialog.dart#L76-L102), [cash_register.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/models/cash_register.dart#L33-L34).
8. **Fix Sales Order conversion total & `settleSalePayment` overpayment clamp** — [sales_orders_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/sales/sales_orders_screen.dart#L452-L460), [sales_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/sales_repository.dart#L1985-L2048), [sales_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/sales_repository.dart#L2371-L2397).

### 1.2 Purchases, Products & Inventory Stock Calculations ✅ Implemented
1. **Fix pending cheque debit & reversal on Purchase/GRN** — [purchase_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/purchase_repository.dart#L626-L665), [purchase_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/purchase_repository.dart#L1552-L1587): Do not debit bank/cash when `paymentMethod == 'cheque'` (pending); debit only on cheque clearance.
2. **Fix AVCO (Weighted Average Cost) formula** — [purchase_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/purchase_repository.dart#L409-L470), [purchase_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/purchase_repository.dart#L712-L740), [purchase_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/purchase_repository.dart#L1425-L1436): Respect `stock_accounting_method`, exclude free `bonusQty` from purchase cost numerator (diluting unit cost properly), and apply AVCO consistently in PO/GRN receiving.
3. **Fix GRN prorated fields & serial/batch creation** — [purchase_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/purchase_repository.dart#L1473-L1540), [purchase_orders_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/purchases/purchase_orders_screen.dart#L421-L435): Persist `discount`, `tax`, `shipping`, `additionalExpenses` onto the GRN `Purchase` row and create `product_serials_batches`.
4. **Fix PO double-counting in Purchase Stats & List** — [purchase_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/purchase_repository.dart#L1125-L1145), [purchases_list_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/purchases/purchases_list_screen.dart#L69-L75): Filter `COALESCE(is_purchase_order, 0) = 0`.
5. **Fix Purchase Return cash double-credit & serial/batch restoration** — [purchase_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/purchase_repository.dart#L1259-L1285): Avoid double-crediting both cash register and cash payment account; update returned batch quantities; fix `generateNextPurchaseReturnRef` to use `MAX(id) + 1`.
6. **Fix `AddPurchaseScreen` edit-mode margin, empty Paid Amount, and default warranty** — [add_purchase_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/purchases/add_purchase_screen.dart#L55), [add_purchase_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/purchases/add_purchase_screen.dart#L292-L295), [add_purchase_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/purchases/add_purchase_screen.dart#L400-L403): Default warranty to `0`, divide pack `netCost` by `unitMultiplier`, and treat empty Paid Amount as `0.0` (credit).
7. **Fix `AddProductScreen` ignored stock edit & `AddProductDialog` field wipe** — [add_product_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/products/add_product_screen.dart#L1554-L1636), [add_product_dialog.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/products/add_product_dialog.dart#L82-L83), [add_product_dialog.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/products/add_product_dialog.dart#L277-L316).
8. **Standardize expiry dates to ISO `YYYY-MM-DD`** for accurate FIFO/FEFO SQL sorting — [add_product_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/products/add_product_screen.dart#L1430), [inventory_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/inventory_repository.dart#L632).
9. **Fix Physical Cycle Count for variable products & multi-branch stock** — [inventory_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/inventory_repository.dart#L90-L103), [inventory_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/inventory_repository.dart#L482-L503), [inventory_audit_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/inventory/inventory_audit_screen.dart#L364-L370): Add branch selector, default non-HQ missing `product_locations` rows to `0.0`, support variation IDs, and format fractional variances properly.
10. **Exclude `manage_stock = 0` & negative stock from inventory stats/valuation** — [product_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/product_repository.dart#L815-L930), [report_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/report_repository.dart#L548-L555).

### 1.3 Ledgers, Payment Accounts, Cheques, Expenses, Annual Closing & Reports ✅ Implemented
1. **Eliminate Cash double-counting in Trial Balance & unify cash flow tracking** — [accounting_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/accounting_repository.dart#L739-L747), [contacts_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/contacts_repository.dart#L338-L475): Ensure cash `payment_accounts` and `cash_registers` do not double-count in Trial Balance; wire contact cash payments to the active cash account and use selected bank account name instead of hardcoded `'Main Bank Account'`.
2. **Fix Account Statement classification & rounding** — [accounting_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/accounting_repository.dart#L616-L705), [expense_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/expense_repository.dart#L544): Write `transaction_type: 'expense_refund'` when `expense.isRefund == true` and classify it as inflow; normalize timestamps and round running balance to 2 decimals.
3. **Fix Expense Cheque clearance sign inversion & bounce reversal** — [advanced_features_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/advanced_features_repository.dart#L162-L260): Include `'expense'` in `isPayable` so clearing deducts from bank, revert `expenses.paid_amount` on bounce/cancel, and enforce `enforceFiscalLock()`.
4. **Fix Supplier Ledger & `RecordContactPaymentDialog` Dr/Cr inversion** — [record_contact_payment_dialog.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/widgets/record_contact_payment_dialog.dart#L681-L736), [contact_ledger_dialog.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/contacts/contact_ledger_dialog.dart#L609).
5. **Fix Expense overpayment cash drift, KPI refund math, & installment history wipe** — [expense_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/expense_repository.dart#L155-L336), [expenses_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/expenses/expenses_screen.dart#L350-L352). Also support true infinite recurring expenses when `recurringRepetitions == null`.
6. **Fix Annual Closing formula, carry-forward, fiscal year start month & duplicate guard** — [annual_closing_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/financial/annual_closing_screen.dart#L80-L286), [accounting_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/accounting_repository.dart#L1104-L1120): Use `ReportRepository.getProfitAndLossReport()` (COGS-based), compute next fiscal start from `financialYearStartMonth`, prevent duplicate year closings, and clearly execute or document balance carry-forward.
7. **Reconcile P&L, Tax & Trial Balance math** — [report_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/report_repository.dart#L432-L690), [reports_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/reports/reports_screen.dart#L1669-L1786), [accounting_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/accounting_repository.dart#L771-L819): Display Net Sales (Ex-Tax) and Stock Shrinkage explicitly in P&L so rows add up 100%, fix return tax double-deduction, include `'partial'` purchases consistently, and use historical `unit_cost_at_sale` in Trial Balance COGS.

### 1.4 Mandatory Referential, Inventory & Soft-Delete Integrity Guards (Default Strict) ✅ Implemented (Schema v26)
1. **Schema v26 Soft-Delete Audit Columns** — [database_schema.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/services/database_schema.dart), [base_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/base_repository.dart):
   - Add `deleted_at`, `deleted_by`, `delete_reason` + `deleted_at` indexes on `purchases`, `sales`, `expenses`, `users`, `contacts`, and `products`.
   - All active list, lookup, KPI, Dashboard, P&L, Stock Valuation, and Trial Balance queries filter `deleted_at IS NULL` so audit trails remain intact without polluting active reports.
2. **Purchases Guards (`deletePurchase`, `updatePurchaseStatus`, `updatePurchase`)** — [purchase_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/purchase_repository.dart), [purchases_list_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/purchases/purchases_list_screen.dart):
   - Strictly block deleting, reverting (`received -> pending/ordered`), or reducing a received purchase when linked `purchase_returns` exist, when any serial/batch from that purchase has been sold (`sale_id IS NOT NULL` or `status = 'sold'`), or when global, variation, or branch (`product_locations`) stock is lower than the required reversal quantity (preventing negative stock and corrupted COGS; advising **Purchase Return** instead).
   - Soft-delete `purchases` rows and wrap UI delete/status actions in `try/catch` with clear red `AppToast` feedback.
3. **Sales Guards (`deleteSale`)** — [sales_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/sales_repository.dart):
   - Block deleting a final sale when linked `sale_returns` exist (prevents double-restoring stock & corrupting customer/cash ledgers) or when its `cash_register_id` belongs to an already-closed shift (preserves Z-report integrity).
   - Soft-delete `sales` while retaining `sale_items` for audit history.
4. **Expenses Guards (`deleteExpense`)** — [expense_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/expense_repository.dart):
   - Require `'expense.delete'` (with fallback `anyOf: ['expense.edit', 'expense.add']`), enforce fiscal lock & `enforceRegisterNotClosed`, and soft-delete `expenses`.
5. **Users Guards (`deleteUser`)** — [auth_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/auth_repository.dart):
   - Require `'user.manage'`, block self-deletion, non-SuperAdmin deletion of privileged accounts, and deletion of the last active SuperAdmin; soft-delete & set `status = 'inactive'` so historical invoices, shifts, and audit logs stay attributable.
6. **Contacts & Products Guards (`deleteContact`, `deleteProduct`)** — [contacts_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/contacts_repository.dart), [product_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/product_repository.dart):
   - Block deleting default Walk-in Customer, contacts with non-zero Khata balance, or contacts with linked active sales/purchases; soft-delete `contacts`.
   - Block deleting products with linked active transactions or on-hand stock `> 0` (when `!force`); soft-delete `products`.

---

## Phase 2: Authentication, RBAC & Security Hardening ✅ Completed

1. **Fix Role Privilege Escalation & Missing Repository RBAC Guards**:
   - [auth_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/auth_repository.dart#L27-L347): Require `'role.manage'` only (remove `anyOf: ['user.manage']`) on `saveRole`/`setRolePermissions`; add `requirePermission('user.manage')` on `addUser`/`updateUser`/`deleteUser`; fix fail-open `deleteRole`.
   - Add `requirePermission` + `enforceFiscalLock` guards to:
     - [seeder_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/seeder_repository.dart#L3425) (`purgeAllBusinessData`, `factoryResetForNewBusiness`, `resetToFreshInstallation`)
     - [contacts_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/contacts_repository.dart#L423-L590) (`addContactPayment`, `deletePaymentTransaction`, `updateContactBalance`, `updateContactLoyaltyPoints`)
     - [accounting_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/accounting_repository.dart#L964-L1037) (`transferFunds`, `depositToAccount`)
     - [settings_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/settings_repository.dart#L244-L718) (tax/printer/layout mutations)
     - [inventory_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/inventory_repository.dart#L161-L681) (`deleteStockTransfer`, `updateStockTransferStatus`, `submitPhysicalStockCount`, serials/batches/bundles)
     - [expense_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/expense_repository.dart#L97-L201) (align `'expense.edit'`/`'expense.delete'` with UI).
2. **Enforce Branch / Location Scoping (`user.branchId`)** — [smart_app_bar.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/widgets/smart_app_bar.dart#L572-L650): Restrict non-admin users with an assigned `branchId` to their branch unless granted a multi-branch permission.
3. **Fix Supervisor Override & UI Permission Mismatches**:
   - [auth_service.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/services/auth_service.dart#L730-L738): Require manager/admin role or explicit permission instead of `pos.give_discount`.
   - [smart_app_bar.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/widgets/smart_app_bar.dart#L727-L1318), [smart_sidebar.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/widgets/smart_sidebar.dart#L629-L741), [main_shell.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/main_shell.dart#L131-L263): Align sidebar/shortcut/profile permission checks with `RoutePermissions` and fix Duplicate Product (`product.create`).
4. **Harden LAN API, Crypto & Licensing**:
   - [local_api_service.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/services/local_api_service.dart#L184-L812): Prefer `Authorization: Bearer` header, remove `hardware_id` from unauthenticated `/health`, sanitize 500 error responses, and recompute order prices server-side instead of trusting client totals.
   - [auth_service.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/services/auth_service.dart#L130-L175): Upgrade Argon2id memory parameter to OWASP recommendation (19 MiB) with upper bounds on parsed `m/t/p` parameters, and remove the artificial 2.3s `Future.delayed` login lag in [login_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/auth/login_screen.dart#L63-L81).
   - [settings_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/settings_repository.dart#L16-L136): Encrypt `whatsapp_cloud_token` at rest and re-verify license keys in `activateSoftwareLicense()`.
   - [qulop_service.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/services/qulop_service.dart#L800-L906): Persist a monotonic `last_seen_at` timestamp to prevent trial clock-rollback abuse and fail closed on `syncLicenseFeatureGate`.
   - [mysql_service.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/services/mysql_service.dart#L58-L703): Validate DB identifier regex `^[a-zA-Z0-9_]+$` before `USE`.

---

## Phase 3: Settings Persistence, Backup/Update & Windows Installer Fixes ✅ Completed

1. **Persist Dark/Light ThemeMode** — [theme_service.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/services/theme_service.dart#L17-L19), [business_settings.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/models/business_settings.dart), [main.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/main.dart): Save `themeMode` in `business_settings` (or local prefs) and load it on startup.
2. **Sync all 118 `business_settings` columns to MySQL** — [mysql_service.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/services/mysql_service.dart): Add the 78 missing columns so SQLite and MySQL have 100% schema parity.
3. **Fix Settings State Loss & Unwired Controls**:
   - Add `AutomaticKeepAliveClientMixin` to `TaxRatesTab`, `SoftwareUpdateBackupTab`, `LicenseManagementTab`, `AiSettingsTab` in [settings_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/settings/settings_screen.dart#L694).
   - Update immediate-save toggles (Touch Mode, POS Sound, Sync Live Rates) to use `_buildFullSettingsSnapshot()` so they never wipe unsaved edits.
   - Fix [receipt_settings_controller.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/settings/components/receipt_settings_controller.dart#L44-L106) (`totalInWordsLanguage`, `invoiceHeadingCtrl`, intentional empty strings) and Multi-Currency custom rate clear button ([settings_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/settings/settings_screen.dart#L2689-L2725)).
   - Mount the orphaned [database_purge_tab.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/settings/components/database_purge_tab.dart) & [embedded_server_card.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/settings/components/embedded_server_card.dart) (fixing sync disk-scan in `build()` and port `ValueKey` focus loss) as a dedicated **Database & Maintenance** tab in `SettingsScreen` (admin-only).
   - Add missing UI controls for `taxNumber`, `fiscalLockDate`, `taxInclusivePricing`, and `blindRegisterClosing`; wire runtime reads for `transactionEditDays`, `autoPrintKot`, `autoSendWhatsAppReceipt`, and `totalInWordsLanguage`.
   - Fix Cloud Sync periodic timer for `'online'` mode — [cloud_sync_service.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/services/cloud_sync_service.dart#L613), [cloud_sync_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/settings/cloud_sync_screen.dart#L166-L170).
4. **Harden Backup, Restore & Offline Updates**:
   - [backup_update_service.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/services/backup_update_service.dart#L121-L520): Run `PRAGMA wal_checkpoint(TRUNCATE)` before pre-migration backup; restore `preRestoreBak` automatically in `restoreFromBackup` `catch` block and clean it up on success; align active DB path; add `mysqldump`/SQL restore support when `primaryDbType == 'mysql'`.
   - [software_update_backup_tab.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/settings/components/software_update_backup_tab.dart#L102-L1190): Add passphrase option for portable backups, add native file picker for offline update packages, and fix stale `lastAutoBackupAt` overwrite.
5. **Fix & Consolidate Windows Installer**:
   - Delete conflicting legacy [windows/installer/smart_pos_setup.iss](file:///d:/MEGASync/Coding/flutter/pos/windows/installer/smart_pos_setup.iss) and keep [installer/smartpos_setup.iss](file:///d:/MEGASync/Coding/flutter/pos/installer/smartpos_setup.iss) as the single source of truth.
   - Fix `PrivilegesRequired=lowest` vs `netsh` firewall rule mismatch (either request admin when firewall task is checked or make firewall rule an optional admin task).
   - Fix broken Release `--setup` Start Menu shortcut ([installer/smartpos_setup.iss](file:///d:/MEGASync/Coding/flutter/pos/installer/smartpos_setup.iss#L50) vs [main.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/main.dart#L133-L138)).
   - Fix [installer/setup_embedded_db.ps1](file:///d:/MEGASync/Coding/flutter/pos/installer/setup_embedded_db.ps1#L31-L84) so it fails loudly or downloads a verified portable MariaDB zip instead of silently exiting `0` when Laragon is absent.
   - Fix [installer/build_package.ps1](file:///d:/MEGASync/Coding/flutter/pos/installer/build_package.ps1#L43-L158) to read version dynamically from `pubspec.yaml` and stop bundling 3 duplicate `.exe` binaries.

---

## Phase 4: App-Wide Validation & Error-Handling Sweep ✅ Completed

1. **Localize & Standardize `InputValidators`** — [input_validators.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/utils/input_validators.dart): Route all validation messages through `PosLocalization.tr()` and add helpers for percentage (`0–100`), positive money, non-negative stock, phone/email, IP:port, and date ranges (`start <= end`).
2. **Roll out strict validation across all core & module forms**:
   - **POS & Sales**: Clamp `%` discount to `0–100%`; validate blind register closing cash (never silently close at `0.00`) & Cash In/Out reason; validate cheque number/bank/due date; block negative/overpaid amounts in Quotations, Sales Orders, and `settleSalePayment`; validate Commission Agent name & `0–100%` rate; validate Purchase Return qty (`<= purchased` & `<= branch stock`) and bill reference.
   - **Purchases & Products**: Fix unreachable negative cost check in `AddPurchaseScreen`; block negative shipping/additional expenses; convert Loss Guard to a clear confirmation override; validate SKU/barcode uniqueness cleanly instead of silent random-suffix overwrite (`ConflictAlgorithm.replace`); validate CSV headers & duplicate SKUs in `ImportProductsScreen`; block deleting products with stock > 0 or categories/brands/units in use.
   - **Finance, Contacts & Expenses**: Add duplicate phone/email warnings & valid credit limit checks; fix Suppliers screen required Company Name validation; add cheque number/bank/due date fields to `PayDueDialog`, `RecordContactPaymentDialog`, and `AddPurchaseScreen`; show visible errors (not silent `return`) in `PaymentAccountsScreen`, `TaxRatesTab`, `InvoiceSchemesTab`, `PrinterManagementSection`, and `CloudSyncScreen`.
   - **Users & Settings**: Enforce stronger password policy (check against username, block common weak patterns), check duplicate username in `updateUser()`, validate non-empty full name on Edit User, clamp currency/qty precision (`0–4`) and tax rates (`0–100%`).
   - **Business Modules (all 12 screens)**: Add `Form` keys + `InputValidators` across all 83 text fields.
3. **Eliminate Unhandled Exceptions & Controller Memory Leaks**:
   - Wrap destructive/settings DB calls in `try/catch` with user-facing `AppToast` errors (`locations_tab.dart`, `stock_transfers_screen.dart`, `purchases_list_screen.dart`, `user_management_screen.dart`, `invoice_layouts_manager.dart`, `cloud_sync_screen.dart`).
   - Dispose all leaked `TextEditingController`s across POS, Purchases, Inventory, Contacts, Users, and Settings dialogs.

---

## Phase 5: RenderFlex Overflow, Dark Mode & UI/UX Overhaul ✅ Completed

1. **Eliminate all RenderFlex Overflows (verified at 1280×720, 1366×768, and narrow/RTL layouts)**:
   - Wrap all fixed-width / tall dialogs in `ConstrainedBox(maxWidth: ..., maxHeight: ...)` + `SingleChildScrollView` (`open_register_dialog.dart`, `purchase_return_screen.dart`, `pos_order_adjustment_dialogs.dart`, `payment_accounts_screen.dart`, `quick_customer_dialog.dart`, `suppliers_screen.dart`, `quick_add_product_dialog.dart`, `stock_transfers_screen.dart`, `force_password_change_screen.dart`, `login_screen.dart`).
   - Fix **58mm Print Preview Dialog** ([universal_print_preview_dialog.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/widgets/universal_print_preview_dialog.dart#L138-L388)) by enforcing minimum dialog chrome width (`max(previewWidth + 40, 560)`) while keeping the paper canvas at `320px`.
   - Fix **Pagination Bar** ([data_table_pagination_bar.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/widgets/data_table_pagination_bar.dart#L46-L148)) with `Wrap` + `Flexible`.
   - Fix **25 unbounded `title: Row(...)` blocks**, hardcoded `crossAxisCount: 4` grids, and non-scrollable `TabBar`s across `lib/screens/business_modules/**`, `inventory_audit_screen.dart`, `sales_orders_screen.dart`, `cheque_management_screen.dart`, `contact_ledger_dialog.dart`, `account_statement_dialog.dart`, `annual_closing_screen.dart`, `reports_screen.dart`, and `settings/components/**`.
   - Fix `expenses_screen.dart:614` negative `minWidth` crash (`math.max(0, width - 340)`).
   - Fix `print_labels_screen.dart:288-297` A4 PDF column width math (subtract `24pt` page margins).
2. **Fix Broken Dark Mode Screens**:
   - Replace hardcoded `Colors.white`, `Color(0xFFF8FAFC)`, and dark `#0F172A` text with `AppColorTokens.of(context)` / `Theme.of(context).colorScheme` in:
     - `payment_accounts_screen.dart`, `license_management_tab.dart`, `ai_settings_tab.dart`, `import_products_screen.dart`, `print_labels_screen.dart`, `inventory_audit_screen.dart`, `stock_transfers_screen.dart`.
3. **High-Impact POS & App UX Polish**:
   - Add **Enter-to-confirm** on tendered amount in [payment_modal.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/pos/payment_modal.dart#L1614).
   - Add **Live Shift Status Pill** (`Shift Open` / `Shift Closed`) in [pos_top_bar.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/pos/components/pos_top_bar.dart) and fix the misleading `Icons.undo` button (wire to `cartProvider.undo()`).
   - Resolve conflicting shortcut labels (`F6` and `F8`) in POS Cart/Summary/Footer bars.
   - Display **branch-specific stock** in POS cart rows and Stock Transfer source dropdown.
   - Add direct numeric qty input to `SalesReturnDialog` and confirmation dialogs before Cheque Clear/Bounce, Commission Agent delete, and Printer delete.
   - Fix Dashboard `"Add Purchase"` quick-action route (`AppRoute.addPurchase` instead of `purchasesList`).

---

## Phase 6: Translation (i18n), RTL Layout & Urdu/Arabic Font Upgrade ✅ Completed

1. **Bundle Urdu/Arabic/Pashto/Farsi Fonts & Material Localizations**:
   - Add `flutter_localizations` SDK dependency and bundle `NotoNaskhArabic-Regular.ttf` + `NotoNaskhArabic-Bold.ttf` in `assets/fonts/` and [pubspec.yaml](file:///d:/MEGASync/Coding/flutter/pos/pubspec.yaml).
   - Configure `localizationsDelegates` & `supportedLocales` in [main.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/main.dart#L62-L83).
   - Add `fontFamilyFallback: ['NotoNaskhArabic', 'Tahoma']` in [theme_service.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/services/theme_service.dart#L122).
   - Load fonts via `rootBundle.load()` in [pdf_export_service.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/services/pdf_export_service.dart#L31-L42).
   - Inject dynamic `dir="rtl"` and RTL CSS rules into HTML templates in [print_service.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/services/print_service.dart).
2. **Close Dictionary Gaps & Replace Hardcoded English Strings**:
   - Fill missing translation keys across `ur` (101), `ar` (182), `fa` (182), `ps` (234), `es` (312), `nl` (312) in `lib/services/i18n/*.dart`.
   - Wrap hardcoded strings in `main.dart`, `main_shell.dart`, `dashboard_screen.dart`, `native_print_dialog.dart`, `sales_list_screen.dart`, `messaging_service.dart`, and business modules (`accounting_crm_screen.dart`, `gym_fitness_screen.dart`, etc.) with `PosLocalization.tr()`.
3. **Fix RTL Alignment Bugs**:
   - Convert `Alignment.centerLeft`/`centerRight` and `EdgeInsets.only(left/right)` to `AlignmentDirectional` and `EdgeInsetsDirectional` in `smart_app_bar.dart`, `smart_sidebar.dart` (also localize compact tooltips), `dashboard_screen.dart`, and `stat_card.dart`.

---

## Phase 7: Missing Features, Performance & Codebase Cleanup ✅ Completed

1. **Close High-Value Feature Gaps**:
   - **Suppliers Screen Parity**: Add search, balance filter chips, pagination, Edit/Delete, and RBAC to [suppliers_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/contacts/suppliers_screen.dart).
   - **Dynamic Account Picker**: Load real `payment_accounts` in `PayDueDialog` and `RecordContactPaymentDialog`; add Edit/Archive to `PaymentAccountsScreen`.
   - **Reports & Exports**: Implement proper HTML print templates for the 8 stubbed report tabs in `reports_screen.dart`; expose Trial Balance & Cash Flow tabs; add CSV export to Reports, Expenses, and Ledgers; add PDF/Print to `AccountStatementDialog`.
   - **Product Bundles UI & Multi-Item Stock Transfers**: Add Bundle/Combo BOM editor in `AddProductScreen`; upgrade Stock Transfers & Adjustments to support multiple line items; add `.csv` file picker & template download to `ImportProductsScreen`.
   - **Sales Orders & Returns Actions**: Fix server-side status filtering/pagination in `SalesOrdersScreen`, add View/Print/Delete actions to Sales Orders & Returns screens.
   - **User Self-Service & Security UX**: Add Change Password in `SmartAppBar` profile dialog, refresh current session on self-edit, show Lockout/Reset badges & custom roles in `UserManagementScreen`.
   - **Messaging Hooks**: Wire `dispatchAutoCheckoutNotification` & `retryFailedMessages` (gated by `moduleMessaging` and `autoSendWhatsAppReceipt`) and replace hardcoded `'Rs'` / Pakistan `'92'` prefix with business settings.
2. **Performance Optimizations**:
   - Eliminate N+1 SQLite stock queries in [pos_terminal_screen.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/screens/pos/pos_terminal_screen.dart#L450-L467) (batch `WHERE product_id IN (...)`) and avoid full `_loadInitialData()` reload after every sale.
   - Fix N+1 queries in `getSaleReturns()` ([sales_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/sales_repository.dart#L2573-L2584)) and add SQL date `WHERE` filter to `getDailySalesTrend()` ([report_repository.dart](file:///d:/MEGASync/Coding/flutter/pos/lib/repositories/report_repository.dart#L824-L832)).
3. **Dead Code & Duplicate Screen Cleanup**:
   - Remove unused files: `lib/screens/expenses/add_expense_dialog.dart`, `lib/screens/purchases/add_purchase_dialog.dart`, `lib/screens/purchases/purchase_receipt_dialog.dart`, and dead `_showPromotionsDialog` in `pos_terminal_screen.dart`.
   - Consolidate `AddProductDialog` / `QuickAddProductDialog` to share validation and avoid wiping advanced product fields.

---

## Verification Plan

After each phase:
1. **Static Analysis**: Run `flutter analyze` (zero errors, zero new warnings).
2. **Automated Unit & Integration Tests**: Run existing `test/` suite + add targeted regression tests for:
   - Tax-inclusive returns, negative exchanges, AVCO with bonus qty, GRN prorating, Trial Balance cash non-duplication, expense cheque clearance/bounce, supplier ledger Dr/Cr signs, RBAC privilege escalation & branch scoping, backup WAL checkpoint & restore rollback.
3. **Widget / Overflow & Theme Tests**: Pump key screens & dialogs at `1280×720` in Light, Dark, and RTL (`ur`/`ar`) modes to assert zero `RenderFlex overflowed` exceptions.
4. **Localization Coverage Test**: Run `test/localization_coverage_test.dart` to verify 100% key coverage across all supported languages.
5. **Installer Build Check**: Verify `installer/build_package.ps1` produces a single-exe package with dynamic version from `pubspec.yaml` and valid embedded DB bundle.
