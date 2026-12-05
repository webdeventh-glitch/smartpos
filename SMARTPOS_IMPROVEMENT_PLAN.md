# SmartPOS v1.3.2+7 — Updated Audit & Phased Implementation Plan

> [!NOTE]
> **Updated Release Baseline (`v1.3.2+7` — Commit `06dc3ec`, local ahead of `origin/main`):**
> - **v1.3.0 / v1.3.1+6:** Privacy toggles, Cheque/Bank receipts, Urdu UI/Noto+Jameel Noori fonts, `ui_font_scale` (schema v35), Quick Add Customer/Supplier Urdu dialogs, RTL table column alignment.
> - **v1.3.2+7 (Latest Completed Changes):**
>   - ✅ **Self-Healing DB Migration (v36):** `DatabaseSchema.ensureCoreLedgerColumns` + `SalesRepository.createSale` single retry if legacy DBs miss `representative_name` / ledger columns.
>   - ✅ **POS Cash Sale & AppBar Reliability:** `_showCashSaleConfirmDialog` double-submit (`submitted`) guard, compact checkout error snackbars, and `SmartAppBar` user pill Nastaliq height fix (`BoxConstraints(minHeight: 38)`).
>   - ✅ **Zero-Installer Update Package (`SmartPOS_Update_v*.zip` / `.spup`):** Mandatory pre-update backup (DB + media + current app binaries + rollback guard) in `BackupUpdateService`, `SoftwareUpdateBackupTab`, and `installer/build_package.ps1`.
>   - ✅ **RTL Cart Stepper Border Fix:** Clipped rounded stepper borders cleanly in `pos_cart_pane.dart`, `add_product_screen.dart`, and `add_expense_screen.dart`.
>   - ✅ **Complete Printable, PDF, Thermal ESC/POS, Reports & WhatsApp Urdu i18n:** Fixed `I18nExtra.dictionaries` getter for Hot Reload, localized `ReceiptDialog`, `PdfExportService`, `PrintService`, `ThermalPrinterService`, `WhatsAppCloudService`, stripped `TAX` when `enableTax == false` in `PrintDocumentConfig.headingFor`, and removed Nastaliq italic styling (`fontStyle: FontStyle.italic`).
>   - ✅ **Smart Primary + Category-Filtered Secondary Units:** Enabled selecting same-family primary units (e.g., `Kilogram (Kg)` for `Gram (g)` and vice versa) with automatic standard conversion pre-fill (`1000` / `0.001`), filtered out unrelated unit families (`Meter`, `Roll`, `Coil`, `Sheet`, `Liter` hidden on `Weight` products), and added Unit Family/Category selector in `UnitsScreen`.
>   - ✅ **Verified Builds Generated:** `SmartPOS.exe`, `dist/SmartPOS_Portable_v1.3.2.zip` (50.1 MB), `dist/SmartPOS_Update_v1.3.2.zip` (50.1 MB), and `dist/SmartPOS_Enterprise_Setup_v1.3.2.exe` (30.51 MB).
>
> **Current Test Health (Post-Phase 1):**
> - `flutter analyze --no-fatal-infos --no-fatal-warnings` = **0 issues**
> - **Phase 1 Complete (`167/167` tests passing across 27 files):** All Phase 1.0 timer/lifecycle/overflow blockers, Phase 1.1 POS/Cart/Return/SO/Loyalty fixes, and Phase 1.2 Purchase/AVCO/Trial Balance/Report/Cheque/Ledger fixes are verified green (`test/phase1_financial_calculations_test.dart` + full regression & widget suites).

---

## Feasibility & Execution Schedule ("Can We Finish Today?")

| Sprint | Scope | Est. Quota / Effort | Status |
|---|---|---|---|
| **Sprint 1** | **Test Rescue** + **Phase 1: Critical POS, Return, AVCO, Trial Balance & Cheque Calculation Fixes** | Completed | ✅ **Completed (`167/167` green)** |
| **Sprint 2** | **Phase 2: RBAC Fail-Closed, 16-Table MySQL Parity, LAN `/orders` & Cloud Sync + POS Edit/SKU Guards** | ~3–4 hours | ⏳ Next |
| **Sprint 3** | **Phase 3 (Auto-Update / MySQL Backup UI) + Phase 6: Granular License-Driven Major Module Control ("Stock-Only" / Pay-Per-Module)** | ~3–4 hours | ⏳ Planned |
| **Sprint 4** | **Phase 4 (12 Modules + Exports + Smart Automation) + Phase 5 (UI/i18n/Goldens)** | ~4–6 hours | ⏳ Separate Session |
| **Sprint 5 (Last)** | **Phase 7: Dual-Engine Installer (Exclusive MySQL / PostgreSQL Selection) & PostgreSQL Parity** | ~4–5 hours | ⏳ Planned (Final Phase) |

---

## Remaining Open Audit Summary

| Domain | Critical Calculation / State Issues | Security, Sync & Schema Issues | UI / Performance / Test Gaps |
|---|---|---|---|
| **POS, Sales, Returns & Register** | Multi-unit partial return UI subtraction, per-product vs cart `taxInclusive`, `showOrderTax` double-extraction, SO conversion tax total, loyalty rounding/revocation, bundle batch deductions, negative exchange restore | `_loadResumedSale` + `updateSale` wipes cheque attachments/fields, non-atomic invoice counter, `deleteSale` orphan links & null-register shift drift, `openRegister` COA mutation & auto-close `0.00` | Full `_loadInitialData()` after checkout, `FutureBuilder` in cart unit dropdown, leaked dialog controllers, `_clearCart` stale fields, `setActiveSettings` `markNeedsBuild`, **`UrduKeyboardService` pending timer in widget tests** |
| **Purchases, Inventory, Finance & Reports** | `'partial'` purchase create/revert skipped, AVCO decimal precision & return omission, GRN tax proration mismatch, `supplier_refund` missing in Account Statement, Trial Balance missing `netOutputTax` liability, Annual Closing carry-forward | Cheque bounce/reactivate edge cases (`purchase_return`, `expense_refund`, ordered PO, refund sign inversion), missing `account_transactions` in Sales/Contacts/Expenses, SKU/barcode collision on soft-deleted rows | Missing receipt previews & cheque inputs on Purchases/Expenses, Supplier CRUD/advance visibility, missing CSV/Excel exports & bulk catalog actions |
| **Sync, MySQL, LAN, Auto-Update & Auth** | LAN `POST /orders` drops tax-inclusive, tiered pricing, bonus qty & batch metadata; `stock_delta` drops SKU/barcode | `BaseRepository.enforceStrictUnauthenticatedRbac` defaults `false`; null-actor UI bypasses; MySQL missing 16 tables + cheque/soft-delete/settings columns; `CloudSyncService` wrong pending count & retry stall | Auto-update `.exe` installer `skipifsilent` prevents auto-relaunch; `webpixels.net` startup badge; MySQL backup/restore missing in UI; dead PostgreSQL engine option; hardcoded `/health` `2.5.0` |
| **Business Modules, i18n & Test Suite** | Raw SQL mutations bypassing stock/sync/fiscal/expense ledgers in Manufacturing, Repair, HRM Payroll, Restaurant, Poultry (`< 0` flock) | Plaintext WooCommerce `ck`/`cs` keys, unguarded numeric casts, silent form `return`s, `Ready` vs `Ready to Serve` KDS mismatch | Missing keys in `ar`/`fa`/`ps`/`es`/`nl` (Urdu is 100% caught up); remaining `AboutDeveloperDialog` / `PosTerminalScreen` / Dark Mode polish; **18 remaining failing tests** |

---

## Phase 1: ✅ Critical Calculation, Accounting & Stock Integrity Fixes + Test Rescue (Completed)

> [!CAUTION]
> Prioritize financial, tax, stock math, and shared widget test blockers first so every calculation is verified green before touching sync/modules.

### 1.0 Shared Test & Lifecycle Unblockers (Immediate First Step)
1. **Fix `UrduKeyboardService` Timer Leak & `PosLocalization.setActiveSettings` `markNeedsBuild`**:
   - Ensure `UrduKeyboardService.ensureOsLayoutSyncListener` cancels cleanly in widget/app teardown or skips starting an unbounded periodic `Timer` under Flutter test bindings (`WidgetsBinding.instance` / explicit `stopOsLayoutSyncListener()`), resolving multiple `timersPending` failures (`bonus_system_and_disable_send_token_test`, etc.).
   - Defer `PosLocalization.setActiveSettings` / `SettingsNotifier.setSettings` notifications safely when invoked during child `initState` (`system_recheck_regression_test.dart`).
   - Fix `AboutDeveloperDialog` & `PosTerminalScreen` 1280×720 bilingual overflows and verify `license_module_enforcement_test` / `pos_widget_test` / `phase2` / `phase3` / `phase5` / `phase7` / `phase8`.

### 1.1 POS, Cart, Returns & Sales Orders Calculations
1. **Fix Multi-Unit Partial Return UI Math** — `lib/screens/returns/sales_return_dialog.dart:211-215`:
   - `_computeReturnedQuantitiesBySaleItem` (`lib/repositories/sales_repository.dart:2938-3000`) returns **base units**, while `SalesReturnDialog` subtracts it from pack/sold `i.quantity`. Divide `alreadyReturnedByItem[i.id!]` by `i.unitMultiplier` so multi-unit partial returns calculate remaining returnable qty accurately.
2. **Unify Per-Product & Cart Tax-Inclusive Math + `loadFromSaved`** — `lib/providers/cart_provider.dart:87-93, 430, 805-839`, `lib/repositories/sales_repository.dart:341-349, 1186-1194`:
   - Ensure `CartState.grandTotal` and `SalesRepository.createSale` / `updateSale` evaluate per-line `taxInclusive` consistently instead of `.every((i) => i.taxInclusive)` diverging from `state.isTaxInclusive`.
   - Restore `selectedTaxRate` inside `CartNotifier.loadFromSaved` so resumed drafts/quotations/invoices preserve single-rate tax selections.
3. **Fix Order Tax Modal Double-Extraction & Sales Order Conversion Total**:
   - `lib/screens/pos/components/pos_order_adjustment_dialogs.dart:1447-1567` (`showOrderTax`): Use `cartSnap.grossAfterDiscount` instead of `cartSnap.taxableSubtotal` when computing tax-inclusive preview.
   - `lib/screens/sales/sales_orders_screen.dart:508-512` (`computePlannedTotal`): Subtract/skip `invoiceTax` when order items are `taxInclusive`, matching `SalesRepository.convertSalesOrderToInvoice`.
4. **Fix Bonus Qty Cart Guard, Bundle Batch Deductions & Negative Exchange Restores**:
   - `lib/screens/pos/pos_terminal_screen.dart:964-1007, 1335-1338, 2121-2141, 2255-2258`: Include `bonusQuantity` (`(quantity + bonusQuantity) * unitMultiplier`) in all cart stock-check helpers.
   - `lib/repositories/sales_repository.dart:1325-1377, 1867-1876, 2464-2473`: Deduct `product_serials_batches` against bundle component `subProdId`s (not parent bundle ID), and add negative-exchange batch restoration (`baseDeduction < 0`) to `updateSale`.
   - `lib/models/sale_return.dart:48-52`: Fix `invoiceMaxExShipping == 0` fallback (`double.infinity`) and negative/zero net exchange bounds.
5. **Fix Loyalty Rounding, Multi-Return Revocation & Returned Output Tax Ratio**:
   - Align `payment_modal.dart:1175-1179` and `pos_terminal_screen.dart:2949` to use `.round()` consistently, and track cumulative returned points in `activity_logs` / `sale_returns` rather than flooring independently per partial return.
   - `lib/repositories/report_repository.dart:489-511` (`_getReturnedOutputTax`): Use `(s.totalAmount - s.shipping)` in denominator when prorating returned output tax.

### 1.2 Purchases, AVCO, Accounting, Cheques & Reports Calculations
1. **Fix `'partial'` Purchase Status & `received -> partial -> received` Transitions**:
   - `lib/repositories/purchase_repository.dart:1081, 1108, 1322-1519`: Support `'partial'` receiving cleanly on create/status transitions, revert partial stock/payable when moving `partial -> pending/ordered`, and clear/recompute `received_quantity` when reverting from `'received'`.
2. **Reconcile AVCO Precision, Purchase Return Valuation & GRN Tax Proration**:
   - `lib/repositories/purchase_repository.dart:764-775, 1096-1099, 2263-2314, 2454-2456`: Standardize 4-decimal base-unit AVCO rounding, revert AVCO on `addPurchaseReturn` (and credit open cash register on cash purchase returns), and align GRN tax proration (`purchase_orders_screen.dart` vs `purchase_repository.dart`).
3. **Fix Payment Account Reconciliation, Trial Balance, Annual Closing & Reports**:
   - `lib/repositories/accounting_repository.dart:658-666, 1483-1538`: Include `'supplier_refund'` in `isDeposit` inside `getPaymentAccountStatement` / `reconcilePaymentAccountsFromLedger`.
   - `accounting_repository.dart:799-955` (`getFinancialTrialBalance`): Add `netOutputTax` (`Tax Payable`) to `totalLiabilities` so `Assets = Liabilities + Equity` balances accurately; incorporate `product_serials_batches` / variation purchase prices and JV nominal accounts; update `accounting_crm_screen.dart` to verify live equality dynamically.
   - `accounting_repository.dart:1412-1478` (`closeFinancialYear`) & `annual_closing_screen.dart`: Post retained-earnings carry-forward entry, fix `_resolveFiscalStartDate` to honor `settings.startDate`, and dynamically compute fiscal year title.
   - `report_repository.dart`: Multiply `si.quantity * si.unit_multiplier` in top-selling queries, query `product_serials_batches` for multi-lot `getStockExpiryReport`, subtract `purchase_returns` in `getComprehensiveBusinessReport`, and align `item.netTaxAmount` in `convertSalesOrderToInvoice`.
4. **Fix Cheque State Machine Edge Cases & Unified `account_transactions` Logging**:
   - `lib/repositories/advanced_features_repository.dart:162-373`: Handle `'purchase_return'` / `'expense_refund'`, avoid adding payable balance on bounce of `'ordered'`/`'pending'` POs, check `isContactRefund` when re-activating bounced cheques, and log `account_transactions` on cheque clear/reversal.
   - Ensure Sales, Contacts, and Expenses log `account_transactions` consistently via `recordAccountTransactionInTxn`, fix `deletePaymentTransaction` for `'expense'`/`'expense_refund'`, and default `Expense.fromMap` `paid_amount` safely.

---

## Phase 2: Security, RBAC, MySQL Schema Parity & Sync/LAN Hardening (Session 2)

1. **Enforce Strict RBAC & Security Controls**:
   - Enable `BaseRepository.enforceStrictUnauthenticatedRbac = true` at startup in `lib/main.dart` (with `runWithSystemServiceAuth` reserved for system background/LAN tasks).
   - Fail closed when `AuthService.currentUser == null` in `UserManagementScreen` and `HrmEmployeeScreen`.
   - Enforce `AuthService.validatePasswordStrength()` in `saveHrmStaffWithOptionalLogin`, save `cleanName` in `UserManagementScreen`, wrap `_showPermissionsDialog` in `try/catch`, and enqueue `sync_queue` items on User CRUD.
   - Encrypt WooCommerce API credentials (`ck`/`cs`) at rest (`woocommerce_sync_screen.dart`) and propagate `BusinessModulesHubScreen` toggles back to `MainShell`.
2. **Close SQLite ↔ MySQL Schema & Sync Parity Gaps** (`database_schema.dart` vs `mysql_service.dart`):
   - Add missing MySQL tables (`roles`, `role_permissions`, `activity_log`, `product_locations`, `module_records`, `expense_categories`, `cash_register_movements`, `product_group_prices`, `narcotic_prescriptions`, `commission_agents`, `account_transactions`, `sms_gateways`, `message_logs`, `ai_settings`, `tax_groups`, `schema_migrations`).
   - Add missing columns in MySQL (`payment_transactions`, `contact_payments`, `purchases`, `products`/`sales` v4–v36 & soft-delete columns, `payment_accounts.is_closed`, `cash_registers.total_cash_in/out`, return items, `financial_years`, `business_settings` Urdu/font/backup columns).
   - Fix `_applyPayloadToMySql` (`barcode`/`category_name`/`brand_name`/`unit` + `'payment_transaction'` / `'contact_payment'` handlers) and `pullDataFromMySql` (`packSize`, `bonusMinQty`, `bonusQty`).
3. **Harden Cloud Sync & LAN Realtime Protocol**:
   - Switch `CloudSyncService` & `CloudSyncScreen` to `getPendingCloudSyncCount()`; preserve `'mysql_synced'` on retry, populate `next_retry_at`, prevent single failing batch queue stalls.
   - Upgrade LAN `POST /orders` to transmit & validate `bonus_quantity`, `tax_inclusive`, `tax_rate`, `batch_number`, `expiry_date`, `loyalty_*`, `cheque_*`, `commission_*`, `isTaxInclusive` on `/drafts`, `sku`/`barcode` on `stock_delta`, dynamic `BackupUpdateService.currentAppVersion` on `/health`, and fix Waiter HTML currency/button recovery.
4. **Fix POS Sale Edit Data Loss, Cash Register Accounting & SKU Collision Guards**:
   - Preserve `representativeName`, `commissionAgent`, `sellingPriceGroupPrices`, prior `cheque*`/`documentPath`, and `payment_transactions` on `_loadResumedSale` + `updateSale`.
   - Allocate invoice numbers inside the `createSale` DB transaction, clear/revert quotation & SO links in `deleteSale`, and block `deleteSale` null-register fallback from mutating unrelated open shifts.
   - Stop `RegisterRepository.openRegister` from mutating `payment_accounts.opening_balance`, compute closing balance properly when auto-closing stale shifts, pass post-close `CashRegister` to Z-Report, and normalize date-only strings in `_cashRefunds`/`_cashExpenses`.
   - Fix `addProductWithVariations` (`ConflictAlgorithm.abort` + `deleted_at IS NULL`), `bulkUpdateProductPrices` (`deleted_at IS NULL`), and `import_products_screen.dart` SKU collision/branch/`sync_queue` handling.

---

## Phase 3: Auto-Update (`webpixels.net`), Database Engine & Backup/Restore Improvements (Session 3)

1. **Complete Online Auto-Update & Silent EXE Relaunch** (`backup_update_service.dart`, `installer/smartpos_setup.iss`):
   - *(Note: Zero-Installer `.zip` / `.spup` offline updater is already completed in v1.3.2+7.)*
   - Remove `skipifsilent` (or add silent post-install relaunch script) at `installer/smartpos_setup.iss:60` so SmartPOS automatically restarts after `/VERYSILENT` EXE upgrade.
   - Pre-configure default `https://webpixels.net/updates/smartpos/version.json` fallback + optional non-blocking background update check badge on startup + optional SHA-256 verification.
2. **MySQL Backup UI & Temporary PostgreSQL Notice**:
   - Wire `BackupUpdateService.createMySqlSqlBackup` / `restoreMySqlSqlBackup` into `SoftwareUpdateBackupTab` when `primaryDbType == 'mysql'`, and verify `mysqldump.exe`/`mysql.exe` availability in `_resolveMySqlCliTool`.
   - Mark the **PostgreSQL Server** card as *"Coming Soon (Phase 7)"* in `database_purge_tab.dart` until Phase 7 delivers full Embedded PostgreSQL + `PostgresService` parity.

---

## Phase 4: Business Modules Hardening & High-Value Feature Enhancements (Session 3–4)

1. **Harden All 12 Business Module Screens**:
   - Wrap payroll disbursal + expense + loan deduction in an atomic DB transaction (`hrm_employee_screen.dart`); route Manufacturing production runs & overhead (`manufacturing_screen.dart`) and Repair spare parts (`repair_service_screen.dart`) through proper inventory/expense repositories with branch stock checks, non-negative guards, and `sync_queue` entries.
   - Fix `Ready` vs `'Ready to Serve'` KDS status mismatch (`kitchen_display_system_screen.dart`), add negative-flock/split/guest/fee/date guards & visible inline validation across `restaurant_cafe_screen.dart`, `fruit_mandi_screen.dart`, `gym_fitness_screen.dart`, `hotel_management_screen.dart`, `poultry_business_screen.dart`, and paginate `woocommerce_sync_screen.dart` (`> 50` SKUs).
2. **Finance, Receipt & Export Feature Gaps**:
   - Add **Cheque details** & **Attach/Preview Receipt** UI across `purchases_list_screen.dart`, `add_purchase_screen.dart`, `expenses_screen.dart` / `add_expense_screen.dart`, and `cheque_management_screen.dart`.
   - Add `sync_queue` enqueue on `AccountingRepository.updatePaymentAccountBalances`.
   - Upgrade `suppliers_screen.dart` with Edit/Delete, search, pagination, negative advance balance display, and CSV/Excel export; add CSV/Excel exports across `ReportsScreen`, `ProductsListScreen`, `PurchasesListScreen`, `ExpensesScreen`, `ChequeManagementScreen`, and `PaymentAccountsScreen`; add bulk category/brand/tax/status/delete actions in `ProductsListScreen`.
3. **Smart Retail & Wholesale Automation**:
   - *(Unit family filtering & primary-to-secondary unit conversions completed in v1.3.2+7.)*
   - **Smart Product Name -> Unit Auto-Inference** (`SmartUnitService`) for `AddProductScreen`/`AddProductDialog` (English/Urdu/Roman Urdu product names -> suggested base unit with 1-click override).
   - **Weighing Scale COM/USB Reader & Embedded Barcode Parser (`20 AAAAA WWWWW C`)** for loose weighed items.
   - **Quantity-Tiered Wholesale Pricing & Loss-Prevention Margin Guard** in POS cart.
   - **Predictive Stock Velocity & 1-Click Supplier PO Generation** + **Khata Credit Health Score & WhatsApp Reminder Chasing**.

---

## Phase 5: UI/UX Performance Polish, Remaining Languages & Full Green Suite (Session 4+)

1. **Fix Remaining POS Performance Bugs**:
   - Replace full `_loadInitialData()` reload after checkout (`pos_terminal_screen.dart:3146`) with targeted stock/customer delta refresh; remove `FutureBuilder` inside `_buildCartItemUnitDropdown`; dispose leaked `TextEditingController`s across POS/Sales dialogs; reset all promo/discount/agent/walk-in controllers in `_clearCart()`; clean up `ref.listen(cartProvider, ...)` side-effects.
2. **UI Layout & Dark Mode Contrast**:
   - Fix remaining unbounded `Row`s / fixed grids across `accounting_crm_screen.dart`, `repair_service_screen.dart`, `manufacturing_screen.dart`, `restaurant_cafe_screen.dart`, `hrm_employee_screen.dart`, `user_management_screen.dart`, and `business_modules_hub_screen.dart`.
   - Replace hardcoded light surface colors in `ai_settings_tab.dart`, `locations_tab.dart`, `tax_rates_tab.dart`, and `database_purge_tab.dart` with theme-aware `AppColorTokens`.
3. **Remaining Non-Urdu Languages**:
   - *(Urdu `ur` is 100% caught up across UI, printables, PDF, thermal & reports.)*
   - Fill remaining missing keys in `ar` (~1,524), `fa` (~1,532), `ps` (~1,586), `es` (~1,654), and `nl` (~1,654) in `lib/services/i18n/`, and wrap hardcoded strings in Business Modules and `LicenseManagementTab`.
4. **Regenerate Goldens & Achieve 100% Green Full Suite**:
   - Update `phase8_golden_ui_test.dart` golden PNGs (`--update-goldens`) after UI/layout fixes and verify entire `flutter test --no-pub -j 1` passes 100%.

---

## Phase 6: Granular License-Driven À La Carte Module Control (Add or Omit Any Module)

> [!IMPORTANT]
> Today, commercial feature gating (`BusinessSettings.commercialFeatureKeys`) covers add-ons (`expenses`, `returns`, `print_labels`, `wholesale_tools`, `variations`, `stock_transfers`, `stock_audit`, `fiscal_closing`, `accounting_crm`, `hrm`, `messaging`, `fiscal_tax`, `multi_currency`, `multi_language`, `lan_counter`, `cloud_sync`, `cloud_backup`, `woocommerce`, `advanced_reports`), **while core modules (`POS/Sales`, `Purchases`, `Products & Stock`, `Customers/Suppliers`, `Payment Accounts/Cheques`, and vertical industry modules)** remain unconditionally unlocked. Phase 6 makes **every major, add-on, and vertical module independently toggleable (include or leave out any combination of modules) from the ECDSA-signed license key** — NOT tied to any single preset like stock-only.

1. **Extend Signed License Payload for Full À La Carte Control** (`lib/models/business_settings.dart`, `lib/services/qulop_service.dart`):
   - Make **every major operational module** independently license-controllable alongside add-ons & industry verticals:
     - `moduleInventory` (`'inventory'` — Products, Categories, Brands, Units, Warranties, Stock Adjustments)
     - `modulePosSales` (`'pos_sales'` — POS Terminal, Sales Invoices, Quotations, Sales Orders, Quick Sell)
     - `modulePurchases` (`'purchases'` — Purchases, Purchase Orders, GRNs, Add Purchase)
     - `moduleContacts` (`'contacts'` — Customers, Suppliers, Khata Ledger Payments)
     - `modulePaymentAccounts` (`'payment_accounts'` — Cash & Bank Accounts, Fund Transfers, Cheque Management)
     - `moduleDashboardReports` (`'basic_reports'` / existing `'advanced_reports'` — Financial & Register Reports vs KPI-only view)
     - Plus all existing commercial add-ons (`expenses`, `returns`, `print_labels`, `wholesale_tools`, `variations`, `stock_transfers`, `stock_audit`, `fiscal_closing`, `accounting_crm`, `hrm`, `messaging`, `fiscal_tax`, `multi_currency`, `multi_language`, `lan_counter`, `cloud_sync`, `cloud_backup`, `woocommerce`, `advanced_reports`) and optional vertical modules (`restaurant`, `repair`, `hotel`, `gym`, `manufacturing`, `fruit_mandi`, `poultry`).
   - Any arbitrary subset must work cleanly in isolation or combination (e.g., POS-only without Purchases/Expenses; Purchases + Accounts without POS; Inventory-only without Sales; Restaurant + POS without Expenses/Accounting; CRM/Khata + Accounts only; or any custom mix).
   - **Zero Cross-Module Hard Crashes**: Decouple cross-module queries (e.g., POS checkout gracefully works if Contacts/Expenses/Payment Accounts are disabled, and Reports tabs only show sub-tabs for licensed modules).
   - **Backward Compatibility Guarantee**: Legacy `Starter` / `Standard` / `Pro` / `Enterprise` license keys issued before this change automatically retain all core modules (`inventory`, `pos_sales`, `purchases`, `contacts`, `payment_accounts`). Only `pkgCustom` (À La Carte / Custom) keys — or v2 payloads — enforce explicit opt-in per core, add-on, and vertical module (`f` list in ECDSA-signed `QulopService` payload).
2. **Hardened Software-Side Blocking & Dynamic Shell Adaptation** (`lib/navigation/route_permissions.dart`, `lib/widgets/smart_sidebar.dart`, `lib/screens/main_shell.dart`, `lib/screens/settings/module_settings_screen.dart`, `lib/screens/dashboard/dashboard_screen.dart`):
   - **Dynamic Sidebar & Dashboard**: Only show navigation items, Dashboard KPI cards, Quick Actions, and Report tabs whose governing module(s) are licensed & active — automatically hiding omitted modules (whether Stock, POS, Purchases, Expenses, Contacts, Payment Accounts, HRM, or verticals) with zero dead cards or broken buttons.
   - **Strict Route & Deep-Link Blocking**: Enforce `QulopStatus.isFeatureLicensed(...)` inside `RoutePermissions.isModuleEnabledForRoute`, `MainShell`, keyboard shortcuts, and action buttons for every core, add-on, and vertical route (`/pos`, `/sales`, `/purchases`, `/products`, `/customers`, `/suppliers`, `/expenses`, `/payment-accounts`, `/cheques`, `/reports`, `/hrm`, verticals). Direct access to any omitted module shows a **"Module Not Included in License — Renew / Upgrade Key Required"** gate.
   - **Smart Dynamic Landing Route**: `LoginScreen` / `MainShell` dynamically picks the first licensed & permitted route (`pos_sales` -> `/pos`, `inventory` -> `/products`, `purchases` -> `/purchases`, `contacts` -> `/customers`, `expenses` -> `/expenses`, else Dashboard) instead of assuming `/pos` or `/products` is always licensed.
   - **Fail-Closed Local Toggles**: In `ModuleSettingsScreen` (`_toggleModule`) and `BusinessModulesHubScreen`, any module omitted from the license key displays a 🔒 **License Required** lock badge and stays non-toggleable locally until a renewed license enables it.
3. **Seamless Pay-Per-Module Renewal & Vendor License Generator** (`lib/services/qulop_service.dart`, `lib/screens/settings/components/license_management_tab.dart`, `tool/license_generator_main.dart`):
   - **Vendor License Generator (`tool/license_generator_main.dart`)**:
     - Present a clean per-module checklist organized into **Core Modules** (`POS & Sales`, `Inventory & Stock`, `Purchases`, `Customers & Suppliers / Khata`, `Expenses`, `Returns`, `Payment Accounts & Cheques`) + **Add-On Features** + **Industry Verticals**, with **"Select All / Clear All"** plus optional quick-start templates (not hardcoded/limited to stock-only — you can toggle any individual module on or off freely).
     - Re-issuing / renewing an existing client (`VendorLicenseRegistryService`) lets you tick whichever additional module(s) the client paid to add (or remove unpaid ones) and generate an upgraded ECDSA-signed key (`renewalNumber + 1`) bound to the client's HWID.
   - **Instant In-App Unlock on Renewal**: Activating a renewed key in **Settings -> License** calls `QulopService.applyLicenseToSettings(..., unlockNewlyLicensedFeatures: true)`, immediately unlocking only the newly licensed module(s) in the sidebar, dashboard, routes, and database while keeping unpaid modules blocked and preserving all existing store data.
4. **Automated Tests** (`test/license_module_enforcement_test.dart`):
   - **Arbitrary Partial Subset Matrix**: Test multiple independent subsets — e.g. *(a)* `pos_sales` only (Stock/Purchases/Expenses/Contacts blocked), *(b)* `inventory` only (POS/Sales/Purchases/Expenses blocked), *(c)* `purchases` + `payment_accounts` + `contacts` (POS/Expenses blocked), *(d)* `expenses` + `payment_accounts` only — verifying `BusinessSettings.isModuleEnabled`, `RoutePermissions`, dynamic landing fallback, Dashboard/Sidebar visibility, and Module Settings locks for every omitted module.
   - **À La Carte Renewal Upgrade Flow**: Start with a partial subset key, activate a renewed ECDSA-signed key adding arbitrary extra modules (e.g., `expenses` + `purchases`), verify newly paid modules unlock immediately while still-unpaid ones stay locked.
   - **Legacy Preset Compatibility**: Verify pre-Phase-6 `Starter` / `Standard` / `Pro` / `Enterprise` keys retain all core modules.

---

## Phase 7: Dual-Engine Installer (Exclusive MySQL / PostgreSQL Selection) & PostgreSQL Parity (Last Phase)

1. **Exclusive Single-Engine Installer Packaging (`installer/smartpos_setup.iss`, `installer/setup_embedded_db.ps1`)**:
   - Bundle portable PostgreSQL Windows binaries (`postgres.exe`, `initdb.exe`, `pg_ctl.exe`, `pg_dump.exe`, `pg_restore.exe`, `lib/`, `share/`) under `Release/engine/pgsql/` alongside existing `Release/engine/mysql/`.
   - Add Inno Setup `Exclusive` `[Components]` (radio selection) during installation:
     - **SQLite Standalone** *(no central DB engine extracted on target PC)*
     - **Embedded MySQL / MariaDB** *(extracts only `engine\mysql\*`, opens port `3307`)*
     - **Embedded PostgreSQL** *(extracts only `engine\pgsql\*`, opens port `5433`)*
   - Ensure the setup `.exe` contains both engines compressed, **but extracts strictly the single selected engine** onto the client's disk and records the chosen engine preset so First-Time Setup Wizard pre-selects it automatically.
   - Keep zero-installer updater packages (`SmartPOS_Update_v*.zip` / `.spup`) safe by preserving the client's installed `engine/` folder untouched during upgrades.
2. **PostgreSQL Driver, Embedded Lifecycle & Schema Sync Parity (`pubspec.yaml`, `PostgresService`)**:
   - Add the `postgres` Dart package and implement `PostgresService` mirroring finalized `MySqlService` schema parity (55+ tables in PostgreSQL SQL dialect: `GENERATED BY DEFAULT AS IDENTITY`, `BOOLEAN`/`SMALLINT`, `ON CONFLICT DO UPDATE`, push/pull sync, and embedded `initdb` / `pg_ctl` start-stop lifecycle).
   - Wire `pg_dump.exe` / `psql.exe` / `pg_restore.exe` into `BackupUpdateService` (`SoftwareUpdateBackupTab`) when `primaryDbType == 'postgresql'`.
   - Unlock the **PostgreSQL Server** option in `SetupWizardScreen` and `DatabasePurgeTab`, auto-detecting whether `engine/pgsql` or `engine/mysql` exists on disk (plus External PostgreSQL server connection support).
