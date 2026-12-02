<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;

/**
 * Smart POS - Laravel REST API Sync Controller
 * 
 * Routes to add in routes/api.php:
 * Route::get('/health', [SyncController::class, 'health']);
 * Route::post('/sync/push', [SyncController::class, 'push']);
 * Route::get('/sync/pull', [SyncController::class, 'pull']);
 */
class SyncController extends Controller
{
    /**
     * Health check endpoint called by Smart POS app to test connection
     * GET /api/health
     */
    public function health()
    {
        try {
            DB::connection()->getPdo();
            return response()->json([
                'status' => 'ok',
                'service' => 'Smart POS Cloud Sync API',
                'database' => 'MySQL Connected',
                'server_time' => now()->toIso8601String(),
            ], 200);
        } catch (\Exception $e) {
            return response()->json([
                'status' => 'error',
                'message' => 'Database connection failed: ' . $e->getMessage()
            ], 500);
        }
    }

    /**
     * Validates Bearer or X-Api-Key token when SMARTPOS_SYNC_API_KEY is configured.
     */
    private function checkAuth(Request $request)
    {
        $configuredKey = trim((string) env('SMARTPOS_SYNC_API_KEY', ''));
        if ($configuredKey === '') {
            return null;
        }
        $bearer = trim((string) $request->bearerToken());
        $headerKey = trim((string) $request->header('X-Api-Key', ''));
        $provided = $bearer !== '' ? $bearer : $headerKey;
        if ($provided === '' || !hash_equals($configuredKey, $provided)) {
            return response()->json([
                'status' => 'error',
                'message' => 'Unauthorized sync request.',
            ], 401);
        }
        return null;
    }

    /**
     * Receive offline batch changes pushed from Flutter app
     * POST /api/sync/push
     */
    public function push(Request $request)
    {
        if ($unauth = $this->checkAuth($request)) {
            return $unauth;
        }

        $branchId = (int) $request->input('branch_id', 1);
        $batch = $request->input('batch', []);

        if (!is_array($batch) || empty($batch)) {
            return response()->json([
                'status' => 'success',
                'pushed' => 0,
                'processed' => 0,
                'acked_queue_ids' => [],
                'failed_items' => [],
                'message' => 'Batch is empty',
            ], 200);
        }

        $processedCount = 0;
        $ackedQueueIds = [];
        $failedItems = [];

        foreach ($batch as $item) {
            if (!is_array($item)) {
                continue;
            }
            $queueId = $item['queue_id'] ?? null;
            $type = (string) ($item['entity_type'] ?? '');
            $action = (string) ($item['action'] ?? 'create');
            $payload = is_array($item['payload'] ?? null) ? $item['payload'] : [];

            try {
                DB::transaction(function () use ($branchId, $type, $action, $payload, $item) {
                    switch ($type) {
                        case 'product':
                            $this->syncProduct($branchId, $action, $payload);
                            break;
                        case 'sale':
                            $this->syncSale($branchId, $action, $payload);
                            break;
                        case 'contact':
                        case 'customer':
                        case 'supplier':
                            $this->syncContact($branchId, $action, $payload);
                            break;
                        case 'purchase':
                            $this->syncPurchase($branchId, $action, $payload);
                            break;
                        case 'expense':
                            $this->syncExpense($branchId, $action, $payload);
                            break;
                        case 'account_transfer':
                        case 'deposit':
                            $this->syncAccountTransaction($branchId, $type, $action, $payload);
                            break;
                    }

                    DB::table('sync_logs')->insert([
                        'branch_id' => $branchId,
                        'direction' => 'push',
                        'entity_type' => $type,
                        'entity_id' => (string) ($item['entity_id'] ?? 'N/A'),
                        'action' => $action,
                        'status' => 'success',
                        'payload' => json_encode($payload),
                        'created_at' => now(),
                    ]);
                });

                $processedCount++;
                if ($queueId !== null) {
                    $ackedQueueIds[] = (int) $queueId;
                }
            } catch (\Exception $e) {
                Log::error("Smart POS Sync Item Error (queue_id={$queueId}, type={$type}): " . $e->getMessage());
                $failedItems[] = [
                    'queue_id' => $queueId,
                    'entity_type' => $type,
                    'error' => $e->getMessage(),
                ];
            }
        }

        $allFailed = $processedCount === 0 && !empty($failedItems);
        return response()->json([
            'status' => $allFailed ? 'error' : 'success',
            'message' => "Processed {$processedCount} changes in MySQL" . (!empty($failedItems) ? ' (' . count($failedItems) . ' failed).' : '.'),
            'processed' => $processedCount,
            'acked_queue_ids' => $ackedQueueIds,
            'failed_items' => $failedItems,
        ], $allFailed ? 422 : 200);
    }

    /**
     * Send remote changes down to Flutter desktop app
     * GET /api/sync/pull?since=YYYY-MM-DDTHH:mm:ss&branch_id=1&limit=200&product_cursor=0&customer_cursor=0
     */
    public function pull(Request $request)
    {
        if ($unauth = $this->checkAuth($request)) {
            return $unauth;
        }

        $since = $request->query('since');
        $branchId = (int) $request->query('branch_id', 1);
        $limit = max(1, min(500, (int) $request->query('limit', 200)));
        $productCursor = (int) $request->query('product_cursor', 0);
        $customerCursor = (int) $request->query('customer_cursor', 0);

        $queryProducts = DB::table('products')
            ->where('branch_id', $branchId)
            ->where('id', '>', $productCursor)
            ->orderBy('id', 'asc');
        $queryCustomers = DB::table('contacts')
            ->where('id', '>', $customerCursor)
            ->orderBy('id', 'asc');

        if (!empty($since)) {
            try {
                $sinceSql = \Carbon\Carbon::parse($since)->format('Y-m-d H:i:s');
                $queryProducts->where('updated_at', '>=', $sinceSql);
                $queryCustomers->where('updated_at', '>=', $sinceSql);
            } catch (\Throwable $e) {
                $queryProducts->where('updated_at', '>=', $since);
                $queryCustomers->where('updated_at', '>=', $since);
            }
        }

        $products = $queryProducts->limit($limit)->get();
        $customers = $queryCustomers->limit($limit)->get();

        $nextProductCursor = $products->isNotEmpty() ? (int) $products->last()->id : $productCursor;
        $nextCustomerCursor = $customers->isNotEmpty() ? (int) $customers->last()->id : $customerCursor;
        $hasMore = ($products->count() >= $limit) || ($customers->count() >= $limit);

        return response()->json([
            'status' => 'success',
            'timestamp' => now()->toIso8601String(),
            'pagination' => [
                'limit' => $limit,
                'next_product_cursor' => $nextProductCursor,
                'next_customer_cursor' => $nextCustomerCursor,
                'has_more' => $hasMore,
            ],
            'data' => [
                'products' => $products,
                'customers' => $customers,
            ]
        ], 200);
    }

    // ==================== HELPER SYNC METHODS ====================

    private function syncProduct($branchId, $action, array $data)
    {
        $sku = $data['sku'] ?? null;
        if (!$sku) return;

        if ($action === 'delete') {
            DB::table('products')
                ->where('branch_id', $branchId)
                ->where('sku', $sku)
                ->delete();
            return;
        }

        DB::table('products')->updateOrInsert(
            ['sku' => $sku],
            [
                'branch_id' => $branchId,
                'name' => $data['name'] ?? 'Product',
                'barcode' => $data['barcode'] ?? $sku,
                'category_name' => $data['category_name'] ?? null,
                'brand_name' => $data['brand_name'] ?? null,
                'unit' => $data['unit'] ?? 'Pc',
                'purchase_price' => $data['purchase_price'] ?? 0,
                'selling_price' => $data['selling_price'] ?? 0,
                'stock_quantity' => $data['stock_quantity'] ?? 0,
                'batch_number' => $data['batch_number'] ?? '',
                'expiry_date' => $data['expiry_date'] ?? '',
                'updated_at' => now(),
            ]
        );
    }

    private function syncSale($branchId, $action, array $data)
    {
        $saleData = (isset($data['sale']) && is_array($data['sale'])) ? $data['sale'] : $data;
        $inv = $saleData['invoice_no'] ?? ($data['invoice_no'] ?? null);
        if (!$inv) return;

        if ($action === 'delete') {
            $existing = DB::table('sales')->where('invoice_no', $inv)->first();
            if ($existing) {
                DB::table('sale_items')->where('sale_id', $existing->id)->delete();
                DB::table('sales')->where('id', $existing->id)->delete();
            }
            return;
        }

        DB::table('sales')->updateOrInsert(
            ['invoice_no' => $inv],
            [
                'branch_id' => $branchId,
                'customer_id' => $saleData['customer_id'] ?? null,
                'customer_name' => $saleData['customer_name'] ?? 'Walk-in Customer',
                'subtotal' => $saleData['subtotal'] ?? 0,
                'discount' => $saleData['discount'] ?? 0,
                'tax_amount' => $saleData['tax_amount'] ?? 0,
                'total_amount' => $saleData['total_amount'] ?? 0,
                'paid_amount' => $saleData['paid_amount'] ?? 0,
                'payment_method' => $saleData['payment_method'] ?? 'cash',
                'payment_status' => $saleData['payment_status'] ?? 'paid',
                'sale_status' => $saleData['sale_status'] ?? 'final',
                'note' => $saleData['note'] ?? null,
                'created_at' => $saleData['created_at'] ?? now(),
                'updated_at' => now(),
            ]
        );

        $items = $data['items'] ?? ($saleData['items'] ?? null);
        if (is_array($items)) {
            $parentSale = DB::table('sales')->where('invoice_no', $inv)->first();
            if ($parentSale) {
                DB::table('sale_items')->where('sale_id', $parentSale->id)->delete();
                foreach ($items as $item) {
                    if (!is_array($item)) continue;
                    DB::table('sale_items')->insert([
                        'sale_id' => $parentSale->id,
                        'product_id' => $item['product_id'] ?? null,
                        'product_name' => $item['product_name'] ?? 'Item',
                        'sku' => $item['sku'] ?? null,
                        'quantity' => $item['quantity'] ?? 1,
                        'unit_price' => $item['unit_price'] ?? 0,
                        'subtotal' => $item['subtotal'] ?? 0,
                        'created_at' => now(),
                    ]);
                }
            }
        }
    }

    private function syncContact($branchId, $action, array $data)
    {
        $name = $data['name'] ?? null;
        $phone = $data['phone'] ?? null;
        if (!$name) return;

        if ($action === 'delete') {
            DB::table('contacts')
                ->where('name', $name)
                ->when($phone !== null, fn ($q) => $q->where('phone', $phone))
                ->delete();
            return;
        }

        DB::table('contacts')->updateOrInsert(
            ['phone' => $phone, 'name' => $name],
            [
                'type' => $data['type'] ?? 'customer',
                'business_name' => $data['business_name'] ?? null,
                'email' => $data['email'] ?? null,
                'address' => $data['address'] ?? null,
                'balance' => $data['balance'] ?? 0,
                'updated_at' => now(),
            ]
        );
    }

    private function syncPurchase($branchId, $action, array $data)
    {
        $purchaseData = (isset($data['purchase']) && is_array($data['purchase'])) ? $data['purchase'] : $data;
        $refNo = $purchaseData['ref_no'] ?? ($data['ref_no'] ?? null);
        if (!$refNo) return;

        if ($action === 'delete') {
            DB::table('purchases')->where('ref_no', $refNo)->delete();
            return;
        }

        DB::table('purchases')->updateOrInsert(
            ['ref_no' => $refNo],
            [
                'supplier_name' => $purchaseData['supplier_name'] ?? 'Supplier',
                'status' => $purchaseData['status'] ?? 'received',
                'payment_status' => $purchaseData['payment_status'] ?? 'paid',
                'total_amount' => $purchaseData['total_amount'] ?? 0,
                'paid_amount' => $purchaseData['paid_amount'] ?? 0,
                'notes' => $purchaseData['notes'] ?? null,
                'updated_at' => now(),
            ]
        );
    }

    private function syncExpense($branchId, $action, array $data)
    {
        $refNo = $data['ref_no'] ?? ($data['reference_no'] ?? null);
        if (!$refNo) return;

        if ($action === 'delete') {
            DB::table('expenses')->where('ref_no', $refNo)->delete();
            return;
        }

        DB::table('expenses')->updateOrInsert(
            ['ref_no' => $refNo],
            [
                'category' => $data['category'] ?? 'General',
                'title' => $data['title'] ?? ($data['expense_for'] ?? 'Expense'),
                'amount' => $data['amount'] ?? 0,
                'paid_amount' => $data['paid_amount'] ?? ($data['amount'] ?? 0),
                'payment_method' => $data['payment_method'] ?? 'cash',
                'note' => $data['note'] ?? null,
                'date' => $data['date'] ?? now(),
                'updated_at' => now(),
            ]
        );
    }

    private function syncAccountTransaction($branchId, $type, $action, array $data)
    {
        if ($action === 'delete') {
            return;
        }
        if (DB::getSchemaBuilder()->hasTable('account_transfers') && $type === 'account_transfer') {
            DB::table('account_transfers')->insert([
                'from_account_id' => $data['from_account_id'] ?? null,
                'to_account_id' => $data['to_account_id'] ?? null,
                'amount' => $data['amount'] ?? 0,
                'reference_no' => $data['reference_no'] ?? null,
                'note' => $data['note'] ?? null,
                'transfer_date' => $data['transfer_date'] ?? now(),
                'created_at' => now(),
            ]);
        }
    }
}
