# SmartPOS v1.3.1+6 — Full Audit Report & Phased Improvement Plan

> [!NOTE]
> **Release Baseline Completed:** Version bumped to **`1.3.1+6`** (with v1.3.0 privacy/cheque receipts + v1.3.1 Urdu translations, Quick Add dialogs, Jameel Noori scaling, custom `ui_font_scale` setting, and RTL table column alignment), Flutter Windows Release + Portable ZIP + Inno Setup Installer rebuilt and pushed cleanly.
>
> **Audit Scope:** Static analysis (`dart analyze` = 0 issues), full test suite run (`flutter test --no-pub -j 1`: **455 passed, 21 failed** across all test files), and full code-level review across POS/Sales/Returns, Purchases/Inventory/Finance/Reports, Sync/MySQL/LAN/Auth/Update, Business Modules, and UI/i18n.

---

## Audit Executive Summary

| Domain | Critical Calculation / State Issues | Security, Sync & Schema Issues | UI / Performance / Test Gaps |
|---|---|---|---|
| **POS, Sales, Returns & Register** | Multi-unit partial return UI subtraction, per-product vs cart `taxInclusive`, `showOrderTax` double-extraction, SO conversion tax total, loyalty rounding/revocation, bundle batch deductions, negative exchange restore | `_loadResumedSale` + `updateSale` wipes cheque attachments/fields, non-atomic invoice counter, `deleteSale` orphan links & null-register shift drift, `openRegister` COA mutation & auto-close `0.00` | Full `_loadInitialData()` after checkout, `FutureBuilder` in cart unit dropdown, 7+ leaked dialog controllers, `_clearCart` stale fields, `setActiveSettings` `markNeedsBuild` error |
| **Purchases, Inventory, Finance & Reports** | `'partial'` purchase create/revert skipped, AVCO decimal precision & return omission, GRN tax proration mismatch, `supplier_refund` missing in Account Statement, Trial Balance missing `netOutputTax` liability, Annual Closing carry-forward | Cheque bounce/reactivate edge cases (`purchase_return`, `expense_refund`, ordered PO, refund sign inversion), missing `account_transactions` in Sales/Contacts/Expenses, SKU/barcode collision on soft-deleted rows | Missing receipt previews & cheque inputs on Purchases/Expenses, Supplier CRUD/advance visibility, missing CSV/Excel exports & bulk catalog actions |
| **Sync, MySQL, LAN, Auto-Update & Auth** | LAN `POST /orders` drops tax-inclusive, tiered pricing, bonus qty & batch metadata; `stock_delta` drops SKU/barcode | `BaseRepository.enforceStrictUnauthenticatedRbac` defaults `false`; null-actor UI bypasses; MySQL missing 16 tables + cheque/soft-delete/settings columns; `CloudSyncService` wrong pending count & retry stall | Auto-update installer `skipifsilent` prevents auto-relaunch; MySQL backup/restore missing in UI; dead PostgreSQL engine option; hardcoded `/health` `2.5.0` |
| **Business Modules, i18n & Test Suite** | Raw SQL mutations bypassing stock/sync/fiscal/expense ledgers in Manufacturing, Repair, HRM Payroll, Restaurant, Poultry (`< 0` flock) | Plaintext WooCommerce `ck`/`cs` keys, unguarded numeric casts, silent form `return`s, `Ready` vs `Ready to Serve` KDS mismatch | 1,524–1,654 missing keys in `ar`/`fa`/`ps`/`es`/`nl`; Dark Mode & `RenderFlex` overflows; **21 failing tests** across existing suite |

---

## Phase 1: Critical Calculation, Accounting, Print & Stock Integrity Fixes (Highest Priority)

> [!CAUTION]
> Fix these financial, tax, stock, and print bugs first before feature expansion.

### 1.1 POS, Cart, Returns & Sales Orders Calculations
1. **Fix Multi-Unit Partial Return UI Math** — `lib/screens/returns/sales_return_dialog.dart:211-215`:
   - `_computeReturnedQuantitiesBySaleItem` (`lib/repositories/sales_repository.dart:2938-3000`) returns **base units**, while `SalesReturnDialog` subtracts it from pack/sold `i.quantity`. Divide `alreadyReturnedByItem[i.id!]` by `i.unitMultiplier` (or compare in base units) so multi-unit partial returns work accurately.
2. **Unify Per-Product & Cart Tax-Inclusive Math + `loadFromSaved`** — `lib/providers/cart_provider.dart:87-93, 430, 805-839`, `lib/repositories/sales_repository.dart:341-349, 1186-1194`:
   - Ensure `CartState.grandTotal` and `SalesRepository.createSale` / `updateSale` evaluate per-line `taxInclusive` consistently instead of `.every((i) => i.taxInclusive)` diverging from `state.isTaxInclusive`.
   - Add `selectedTaxRate` restoration parameter to `CartNotifier.loadFromSaved` (`cart_provider.dart:805-839`) so resumed drafts/quotations/invoices preserve single-rate tax selections.
3. **Fix Order Tax Modal Double-Extraction & Sales Order Conversion Total**:
   - `lib/screens/pos/components/pos_order_adjustment_dialogs.dart:1447-1567` (`showOrderTax`): Use `cartSnap.grossAfterDiscount` instead of `cartSnap.taxableSubtotal` when computing tax-inclusive preview.
   - `lib/screens/sales/sales_orders_screen.dart:508-512` (`computePlannedTotal`): Subtract/skip `invoiceTax` when order items are `taxInclusive`, matching `SalesRepository.convertSalesOrderToInvoice` (`sales_repository.dart:2291-2298`).
4. **Fix Bonus Qty Cart Guard, Bundle Batch Deductions & Negative Exchange Restores**:
   - `lib/screens/pos/pos_terminal_screen.dart:964-1007, 1335-1338, 2121-2141, 2255-2258`: Include `bonusQuantity` (`(quantity + bonusQuantity) * unitMultiplier`) in all cart stock-check helpers so checkout never fails unexpectedly.
   - `lib/repositories/sales_repository.dart:1325-1377, 1867-1876, 2464-2473`: Deduct `product_serials_batches` against bundle component `subProdId`s (not parent bundle ID), and add negative-exchange batch restoration (`baseDeduction < 0`) to `updateSale`.
   - `lib/models/sale_return.dart:48-52`: Fix `invoiceMaxExShipping == 0` fallback (`double.infinity`) and negative/zero net exchange bounds.
5. **Fix Loyalty Rounding, Multi-Return Revocation & Returned Output Tax Ratio**:
   - Align `payment_modal.dart:1175-1179` and `pos_terminal_screen.dart:2949` to use `.round()` consistently, and track cumulative returned points in `activity_logs` / `sale_returns` rather than flooring independently per partial return (`sales_repository.dart:3265-3277`).
   - `lib/repositories/report_repository.dart:489-511` (`_getReturnedOutputTax`): Use `(s.totalAmount - s.shipping)` in denominator when prorating returned output tax so shipping does not understate refunded tax.

### 1.2 Purchases, AVCO, Accounting, Cheques & Reports Calculations
1. **Fix `'partial'` Purchase Status & `received -> partial -> received` Transitions**:
   - `lib/repositories/purchase_repository.dart:1081, 1108, 1322-1519`: Support `'partial'` receiving cleanly on create/status transitions, revert partial stock/payable when moving `partial -> pending/ordered`, and clear/recompute `received_quantity` when reverting from `'received'`.
2. **Reconcile AVCO Precision, Purchase Return Valuation & GRN Tax Proration**:
   - `lib/repositories/purchase_repository.dart:764-775, 1096-1099, 2263-2314, 2454-2456`: Standardize 4-decimal base-unit AVCO rounding, revert AVCO on `addPurchaseReturn` (and credit open cash register on cash purchase returns matching `purchase_return_screen.dart:439`), and align GRN tax proration (`purchase_orders_screen.dart:449-453` vs `purchase_repository.dart:2536-2555`).
3. **Fix Payment Account Reconciliation, Trial Balance, Annual Closing & Reports**:
   - `lib/repositories/accounting_repository.dart:658-666, 1483-1538`: Include `'supplier_refund'` in `isDeposit` inside `getPaymentAccountStatement` / `reconcilePaymentAccountsFromLedger`.
   - `accounting_repository.dart:799-955` (`getFinancialTrialBalance`): Add `netOutputTax` (`Tax Payable`) to `totalLiabilities` so `Assets = Liabilities + Equity` balances accurately; incorporate `product_serials_batches` / variation purchase prices and JV nominal accounts; update `accounting_crm_screen.dart:118-132, 640` to verify live equality dynamically.
   - `accounting_repository.dart:1412-1478` (`closeFinancialYear`) & `annual_closing_screen.dart:46-65, 145, 248-265`: Post retained-earnings carry-forward entry, fix `_resolveFiscalStartDate` to honor `settings.startDate`, and dynamically compute fiscal year title.
   - `report_repository.dart:91-209, 678-835, 771, 1008`: Multiply `si.quantity * si.unit_multiplier` in `topSellingProducts` / `getTopSellingProducts`, query `product_serials_batches` for multi-lot `getStockExpiryReport`, subtract `purchase_returns` in `getComprehensiveBusinessReport`, and align `item.netTaxAmount` in `convertSalesOrderToInvoice`.
4. **Fix Cheque State Machine Edge Cases & Unified `account_transactions` Logging**:
   - `lib/repositories/advanced_features_repository.dart:162-373`: Handle `'purchase_return'` / `'expense_refund'`, avoid adding payable balance on bounce of `'ordered'`/`'pending'` POs, check `isContactRefund` when re-activating bounced cheques, and log `account_transactions` on cheque clear/reversal.
   - Ensure Sales, Contacts, and Expenses log `account_transactions` consistently via `recordAccountTransactionInTxn`, fix `deletePaymentTransaction` for `'expense'`/`'expense_refund'` (`contacts_repository.dart:702-897`), and default `Expense.fromMap` `paid_amount` safely (`lib/models/expense.dart:53-55`).
5. **Fix Print Template Heading & Quotation Bugs (Detected by Test Suite)**:
   - `lib/services/print_service.dart`: Strip `'TAX'` from `resolveInvoiceHeading` and A4 bill headers when `settings.enableTax == false` (`form_validation_and_printing_test.dart`), and include `'COMMERCIAL QUOTATION'` in quotation HTML (`universal_printing_verification_test.dart`).

---

## Phase 2: Security, RBAC, MySQL Schema Parity & Sync/LAN Hardening

1. **Enforce Strict RBAC & Security Controls**:
   - Enable `BaseRepository.enforceStrictUnauthenticatedRbac = true` at startup in `lib/main.dart` (with `runWithSystemServiceAuth` reserved for system background/LAN tasks).
   - Fail closed when `AuthService.currentUser == null` in `UserManagementScreen` (`L1686`) and `HrmEmployeeScreen` (`L2260-2261`).
   - Enforce `AuthService.validatePasswordStrength()` in `saveHrmStaffWithOptionalLogin` (`auth_repository.dart:816, 868`), save `cleanName` in `UserManagementScreen` (`L816-871`), wrap `_showPermissionsDialog` in `try/catch`, and enqueue `sync_queue` items on User CRUD.
   - Encrypt WooCommerce API credentials (`ck`/`cs`) at rest (`woocommerce_sync_screen.dart:92-93`) and propagate `BusinessModulesHubScreen` toggles back to `MainShell`.
2. **Close SQLite ↔ MySQL Schema & Sync Parity Gaps** (`lib/services/database_schema.dart` vs `lib/services/mysql_service.dart`):
   - Add missing MySQL tables (`roles`, `role_permissions`, `activity_log`, `product_locations`, `module_records`, `expense_categories`, `cash_register_movements`, `product_group_prices`, `narcotic_prescriptions`, `commission_agents`, `account_transactions`, `sms_gateways`, `message_logs`, `ai_settings`, `tax_groups`, `schema_migrations`).
   - Add missing columns in MySQL: `payment_transactions` (`account_id`, `cheque_*`, `expense_id`, `cash_register_id`), `contact_payments` (`cheque_*`), `purchases` (17 missing columns), `products`/`sales` missing v4–v33 & `deleted_at`/`by`/`reason` columns, `payment_accounts.is_closed`, `cash_registers.total_cash_in/out`, return item columns, `financial_years.receivables/payables`, and `business_settings` Urdu/font/backup columns in `extraBusinessSettingsColumns`.
   - Fix `_applyPayloadToMySql` (include `barcode`/`category_name`/`brand_name`/`unit` on `'product'` update, plus add `'payment_transaction'` & `'contact_payment'` handlers) and `pullDataFromMySql` (`packSize`, `bonusMinQty`, `bonusQty`).
3. **Harden Cloud Sync & LAN Realtime Protocol**:
   - Switch `CloudSyncService` & `CloudSyncScreen` from `getPendingSyncCount()` to `getPendingCloudSyncCount()` (`sync_repository.dart:137-147`); preserve `'mysql_synced'` on retry, populate `next_retry_at`, and prevent single failing batch from stalling the queue (`cloud_sync_service.dart:295-317`).
   - Upgrade LAN `POST /orders` (`lan_realtime_service.dart:537-580`, `local_api_service.dart:848-1025`) to transmit & validate `bonus_quantity`, `tax_inclusive`, `tax_rate`, `batch_number`, `expiry_date`, `loyalty_*`, `cheque_*`, `commission_*`, `isTaxInclusive` on `/drafts`, `sku`/`barcode` on `stock_delta`, dynamic `BackupUpdateService.currentAppVersion` on `/health`, and fix Waiter HTML currency/button recovery.
4. **Fix POS Sale Edit Data Loss, Cash Register Accounting & SKU Collision Guards**:
   - Preserve `representativeName`, `commissionAgent`, `sellingPriceGroupPrices`, prior `cheque*`/`documentPath`, and `payment_transactions` on `_loadResumedSale` + `updateSale` (`pos_terminal_screen.dart:4371-4428`, `sales_repository.dart:1146-1152`).
   - Allocate invoice numbers inside the `createSale` DB transaction to avoid skipped sequences, clear/revert quotation & SO links in `deleteSale`, and block `deleteSale` null-register fallback from mutating unrelated open shifts (`sales_repository.dart:1484-1648`).
   - Stop `RegisterRepository.openRegister` from mutating `payment_accounts.opening_balance`, compute closing balance properly when auto-closing stale shifts, pass post-close `CashRegister` to Z-Report (`register_details_dialog.dart:339-353`), and normalize date-only strings in `_cashRefunds`/`_cashExpenses` queries.
   - Fix `addProductWithVariations` (`ConflictAlgorithm.abort` + `deleted_at IS NULL`), `bulkUpdateProductPrices` (`deleted_at IS NULL`), and `import_products_screen.dart` SKU collision/branch/`sync_queue` handling.

---

## Phase 3: Auto-Update (`webpixels.net`), Database Engine & Backup/Restore Improvements

1. **Make In-App Auto-Update Truly Seamless (`backup_update_service.dart`, `installer/smartpos_setup.iss`)**:
   - Remove `skipifsilent` (or add silent post-install relaunch script) at `installer/smartpos_setup.iss:60` so SmartPOS automatically restarts after `/VERYSILENT` upgrade.
   - Pre-configure default `https://webpixels.net/updates/smartpos/version.json` fallback (still editable in `SoftwareUpdateBackupTab`) + optional non-blocking background update check badge on startup.
   - Add SHA-256 verification option / `.zip` portable extraction support in `applyOfflineUpdatePackage` (`backup_update_service.dart:1549-1600`) so offline `.zip` packages actually apply updates instead of only running DB migration.
2. **MySQL Backup UI & Remove Dead PostgreSQL Option**:
   - Wire `BackupUpdateService.createMySqlSqlBackup` / `restoreMySqlSqlBackup` into `SoftwareUpdateBackupTab` when `primaryDbType == 'mysql'`, and verify `mysqldump.exe`/`mysql.exe` availability in `_resolveMySqlCliTool` (`backup_update_service.dart:931-939`).
   - Remove or mark "Coming Soon (Disabled)" the non-functional **PostgreSQL Server** card in `database_purge_tab.dart:842-896` so users cannot save an unsupported DB mode.

---

## Phase 4: Business Modules Hardening & High-Value Feature Enhancements

1. **Harden All 12 Business Module Screens**:
   - Wrap payroll disbursal + expense + loan deduction in an atomic DB transaction (`hrm_employee_screen.dart:1964-2073`); route Manufacturing production runs & overhead (`manufacturing_screen.dart:876-988`) and Repair spare parts (`repair_service_screen.dart:1238-1258`) through proper inventory/expense repositories with branch stock checks, non-negative guards, and `sync_queue` entries.
   - Fix `Ready` vs `'Ready to Serve'` KDS status mismatch (`kitchen_display_system_screen.dart:170, 696`), add negative-flock/split/guest/fee/date guards & visible inline validation across `restaurant_cafe_screen.dart`, `fruit_mandi_screen.dart`, `gym_fitness_screen.dart`, `hotel_management_screen.dart`, `poultry_business_screen.dart`, and paginate `woocommerce_sync_screen.dart` (`> 50` SKUs).
2. **Finance, Receipt & Export Feature Gaps**:
   - Add **Cheque details** & **Attach/Preview Receipt** UI across `purchases_list_screen.dart` (installment history + `updatePurchasePayment`/`deletePurchasePayment`), `add_purchase_screen.dart` (native file picker), `expenses_screen.dart` / `add_expense_screen.dart` (clickable `showChequeAttachmentPreviewDialog`), and `cheque_management_screen.dart` (voucher print/PDF + `'cancelled'` & `cleared -> bounced` transitions).
   - Add `sync_queue` enqueue on `AccountingRepository.updatePaymentAccountBalances` (`accounting_repository.dart:1576-1584`).
   - Upgrade `suppliers_screen.dart` with Edit/Delete, search, pagination, negative advance balance display, and CSV/Excel export; add CSV/Excel exports across `ReportsScreen`, `ProductsListScreen`, `PurchasesListScreen`, `ExpensesScreen`, `ChequeManagementScreen`, and `PaymentAccountsScreen`; add bulk category/brand/tax/status/delete actions in `ProductsListScreen`.
3. **Smart Retail & Wholesale Automation (from Roadmap)**:
   - **Smart Unit & Category Auto-Inference** (`SmartUnitService`) for `AddProductScreen`/`AddProductDialog` (English/Urdu/Roman Urdu product names -> suggested unit with 1-click override).
   - **Weighing Scale COM/USB Reader & Embedded Barcode Parser (`20 AAAAA WWWWW C`)** for loose weighed items.
   - **Quantity-Tiered Wholesale Pricing & Loss-Prevention Margin Guard** in POS cart.
   - **Predictive Stock Velocity & 1-Click Supplier PO Generation** + **Khata Credit Health Score & WhatsApp Reminder Chasing**.

---

## Phase 5: UI/UX Polish, Bilingual i18n, Dark Mode, Performance & 100% Green Test Suite

1. **Fix Performance & Lifecycle Bugs**:
   - Fix `PosLocalization.setActiveSettings` triggering `markNeedsBuild` during child `initState` (`system_recheck_regression_test.dart`).
   - Replace full `_loadInitialData()` reload after checkout (`pos_terminal_screen.dart:3146`) with targeted stock/customer delta refresh; remove `FutureBuilder` inside `_buildCartItemUnitDropdown` (`L1064-1067`); dispose all leaked `TextEditingController`s across POS/Sales dialogs; reset all promo/discount/agent/walk-in controllers in `_clearCart()` (`L4486-4531`); move `ref.listen(cartProvider, ...)` side-effects cleanly without redundant post-frame dispatches.
2. **Fix Remaining `RenderFlex` Overflows & Dark Mode Contrast**:
   - Fix `AboutDeveloperDialog` and `PosTerminalScreen` 1280×720 bilingual Grid/List overflows (`pos_widget_test.dart`), plus unbounded `Row`s / fixed grids across `accounting_crm_screen.dart`, `repair_service_screen.dart`, `manufacturing_screen.dart`, `restaurant_cafe_screen.dart`, `hrm_employee_screen.dart`, `user_management_screen.dart`, and `business_modules_hub_screen.dart`.
   - Replace hardcoded light surface colors in `ai_settings_tab.dart`, `locations_tab.dart`, `tax_rates_tab.dart`, and `database_purge_tab.dart` with theme-aware `AppColorTokens`.
3. **Complete Multilingual Dictionaries & Localization**:
   - Fill remaining missing keys in `ur` (3), `ar` (1,524), `fa` (1,532), `ps` (1,586), `es` (1,654), and `nl` (1,654) in `lib/services/i18n/`, and wrap hardcoded strings in Business Modules and `LicenseManagementTab`.
4. **Resolve All 21 Failing Tests & Regenerate Goldens** (Target: `476/476` = 100% pass):
   - Sync version & privacy assertions in `ui_ux_whatsapp_and_denominations_test.dart` (`v1.3.0`), `smart_pos_widget_test.dart`, and update `phase8_golden_ui_test.dart` golden PNGs (`--update-goldens`).
   - Diagnose and fix all remaining failures in `bonus_system_and_disable_send_token_test.dart` (3), `form_validation_and_printing_test.dart` (1), `license_module_enforcement_test.dart` (1), `phase2_architecture_and_riverpod_test.dart` (1), `phase3_features_test.dart` (1), `phase5_catalog_images_variations_pagination_test.dart` (1), `phase7_ux_polish_performance_test.dart` (1), `phase8_e2e_and_scale_test.dart` (1), `phase8_pos_terminal_toggles_widget_test.dart` (1), `pos_stock_sync_regression_test.dart` (1), `pos_widget_test.dart` (4), `system_recheck_regression_test.dart` (1), and `universal_printing_verification_test.dart` (1).
