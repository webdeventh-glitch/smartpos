# Smart POS سسٹم — مکمل صارف گائیڈ (How to Use Documentation)

**تیار کردہ:** Webpixels Software Solutions (`Engr. Muhammad Rafiq`)  
**مقصد:** یہ گائیڈ Smart POS کے تمام روزمرہ اور ایڈوانس فیچرز کو آسان اردو میں قدم بہ قدم استعمال کرنے کا طریقہ بتاتی ہے۔

---

## فہرستِ مضامین (Table of Contents)
1. [پہلی بار سافٹ ویئر چلانا (First-Time Setup Wizard)](#1-پہلی-بار-سافٹ-ویئر-چلانا-first-time-setup-wizard)
2. [لاگ ان، یوزرز، رولز اور سیکیورٹی (Superadmin Password Lock)](#2-لاگ-ان-یوزرز-رولز-اور-سیکیورٹی-superadmin-password-lock)
3. [ڈیش بورڈ اور نیویگیشن (Dashboard & Quick Search)](#3-ڈیش-بورڈ-اور-نیویگیشن-dashboard--quick-search)
4. [پی او ایس ٹرمینل — مکمل بلنگ گائیڈ اور شارٹ کٹس](#4-پی-او-ایس-ٹرمینل--مکمل-بلنگ-گائیڈ-اور-شارٹ-کٹس)
5. [سیلز مینجمنٹ (Sales, Orders, Returns & Commission Agents)](#5-سیلز-مینجمنٹ-sales-orders-returns--commission-agents)
6. [پروڈکٹس، قیمتیں، ڈسکاؤنٹ اور اسٹاک مینجمنٹ](#6-پروڈکٹس-قیمتیں-ڈسکاؤنٹ-اور-اسٹاک-مینجمنٹ)
7. [خریداری (Purchases, Purchase Orders & Returns)](#7-خریداری-purchases-purchase-orders--returns)
8. [کسٹمرز، سپلائرز، کھاتہ سسٹم اور SMS/WhatsApp الرٹس](#8-کسٹمرز-سپلائرز-کھاتہ-سسٹم-اور-smswhatsapp-الرٹس)
9. [اخراجات، چیک مینجمنٹ، اور کیش و بینک اکاؤنٹس](#9-اخراجات-چیک-مینجمنٹ-اور-کیش-و-بینک-اکاؤنٹس)
10. [رپورٹس (12 مکمل رپورٹس اور PDF ایکسپورٹ)](#10-رپورٹس-12-مکمل-رپورٹس-اور-pdf-ایکسپورٹ)
11. [بزنس ماڈیولز حب اور انڈسٹری فیچرز](#11-بزنس-ماڈیولز-حب-اور-انڈسٹری-فیچرز)
12. [سیٹنگز، پرنٹنگ، بیک اپ، ملٹی پی سی (LAN/Cloud) اور AI](#12-سیٹنگز-پرنٹنگ-بیک-اپ-ملٹی-پی-سی-lancloud-اور-ai)
13. [لائسنس کیسے آرڈر کریں؟ (Order & Activation Contact)](#13-لائسنس-کیسے-آرڈر-کریں-order--activation-contact)

---

## 1. پہلی بار سافٹ ویئر چلانا (First-Time Setup Wizard)

جب آپ سافٹ ویئر کو پہلی بار انسٹال کر کے چلائیں گے تو خودکار طور پر **Setup Wizard** کھل جائے گا:

1. **کاروبار کی تفصیلات (Business Profile):**
   - اپنے اسٹور/کمپنی کا نام، برانچ کا نام (`Main Branch HQ`)، فون نمبر، ای میل اور پتہ درج کریں۔
   - اپنی کرنسی (مثلاً `PKR` / `Rs`، `USD`، `SAR` وغیرہ) اور ٹیکس کی بنیادی سیٹنگ منتخب کریں۔
2. **کاروبار کی قسم اور ماڈیولز کا انتخاب (Business Type & Modules):**
   - اپنا کاروبار منتخب کریں (مثلاً General Store، Supermarket، Pharmacy، Garments، Mobile & Electronics، Solar & Hardware، Restaurant، Hotel، Gym، Repairing، Wholesale، Manufacturing، Fruit Mandi، Poultry وغیرہ)۔
   - دستیاب اضافی ماڈیولز (جیسے Expenses، Returns، HRM، Accounting & CRM، WooCommerce، Multi-Currency، Multi-Language، LAN/Cloud Sync، Reports) میں سے اپنی ضرورت کے مطابق آن یا آف کریں۔
   - **اہم نوٹ:** جو ماڈیولز آپ **انسٹالیشن (Setup Wizard)** کے وقت **بند (Disable)** رکھیں گے یا جو آپ کے لائسنس میں شامل نہیں ہوں گے، وہ بعد میں **Module Settings** میں بھی **مستقل بند/لاک** رہیں گے۔ جو ماڈیولز لائسنس اور انسٹالیشن دونوں پر فعال ہوں، انہیں ایڈمن بعد میں کسی بھی وقت آن یا آف کر سکتا ہے۔
3. **ڈیٹا بیس / سنک موڈ (Deployment Mode):**
   - **Offline SQLite Only:** ایک کمپیوٹر پر بغیر انٹرنیٹ چلانے کے لیے۔
   - **Local LAN Multi-Counter:** دکان میں ایک مین کمپیوٹر (Server) اور متعدد کاؤنٹرز (Terminals) کو آپس میں جوڑنے کے لیے۔
   - **Cloud Hybrid Sync:** مرکزی آن لائن سرور / ویب پورٹل کے ساتھ سنک کرنے کے لیے۔
4. **Clean Start یا Demo Data:**
   - اگر آپ صاف ڈیٹا بیس سے کام شروع کرنا چاہتے ہیں تو **Seed Demo Data** کو ان چیک رہنے دیں (ڈیفالٹ)۔
   - اگر اسٹاف کی ٹریننگ کے لیے نمونہ (Sample) آئٹمز چاہئیں تو **Seed Sample Data** پر نشان لگائیں۔
5. **Save & Launch Smart POS** پر کلک کریں۔

---

## 2. لاگ ان، یوزرز، رولز اور سیکیورٹی (Superadmin Password Lock)

### ڈیفالٹ لاگ ان اور اسٹاف اکاؤنٹس
- **User Management** میں جا کر آپ نئے یوزرز بنا سکتے ہیں، ان کا رول مقرر کر سکتے ہیں اور مخصوص اجازتیں (Permissions) کنٹرول کر سکتے ہیں۔
- سافٹ ویئر میں **5 بنیادی رولز** ہیں:
  1. **Superadmin / Owner:** مکمل اختیار، حساس مالیاتی ریکارڈ اور یوزر مینجمنٹ تک رسائی۔
  2. **Admin:** اسٹور سیٹنگز، ماڈیول ٹوگلز، پروڈکٹس، اسٹاک اور آپریشنل کنٹرول۔
  3. **Manager:** روزمرہ سیلز، پرچیز، اسٹاک آڈٹ اور اسٹاف سپرویژن۔
  4. **Salesman:** آرڈرز اور کسٹمر سیلز۔
  5. **Cashier:** پی او ایس بلنگ، اپنا کیش رجسٹر شفٹ، اور کسٹمر سرچ۔
- سیکیورٹی کے لیے **Session Timeout** (بغیر استعمال کے خودکار لاگ آؤٹ وقت) اور نئے یوزرز کے لیے **Force Password Change** بھی موجود ہے۔

### Superadmin Password Lock (حساس سیکشنز کی حفاظت)
مالیاتی ڈیٹا کو محفوظ رکھنے کے لیے درج ذیل **تین اہم سیکشنز** پر **Superadmin Password Lock** لگا ہوا ہے:
- **Reports** (مکمل کاروباری و منافع نقصان رپورٹس)
- **Cash & Bank Accounts** (نقدی اور بینک اکاؤنٹس کا ریکارڈ)
- **Accounting & Ledgers** (`Accounting & CRM` ڈبل انٹری کھاتے و واؤچرز)

**استعمال کا طریقہ:**
1. جب بھی کوئی یوزر ان میں سے کسی سیکشن پر کلک کرے گا، سافٹ ویئر **Superadmin Password Required** ڈائیلاگ دکھائے گا۔
2. فعال **Superadmin** کا پاس ورڈ درج کر کے **Unlock** دبائیں (یا `Enter` دبائیں)۔
3. جیسے ہی آپ اس سیکشن سے باہر جائیں گے (مثلاً Dashboard یا POS پر واپس آئیں گے) یا یوزر لاگ آؤٹ/تبدیل ہوگا، وہ سیکشن خودکار طور پر دوبارہ لاک ہو جائے گا۔

---

## 3. ڈیش بورڈ اور نیویگیشن (Dashboard & Quick Search)

- **Dashboard:** لاگ ان ہوتے ہی آپ کو کاروباری پرائیویسی برقرار رکھتے ہوئے **Total Customers**، **Total Products**، **Invoice Due**، **Purchase Due**، **Sell/Purchase Returns** اور **Expense** کا خلاصہ نظر آتا ہے (`Total Sales`, `Net` اور `Total Purchase` کی رقم ڈیش بورڈ پر چھپی رہتی ہے اور صرف **Superadmin Password Lock** والی **Reports** اسکرین میں دیکھی جا سکتی ہے)۔ کارڈز پر کلک کر کے متعلقہ اسکرین پر جایا جا سکتا ہے۔
- **Top Bar (Smart App Bar):**
  - **Cash Balance:** موجودہ کیش بیلنس دکھاتا ہے (ایڈمن/مجاز یوزرز کے لیے)۔
  - **Branch / Location:** فعال برانچ کا نام دکھاتا ہے۔
  - **Quick POS بٹن (`F1`):** ڈیش بورڈ یا کسی بھی اسکرین سے فوراً POS کھولنے کے لیے۔
  - **Theme Toggle & About Support:** ڈارک/لائٹ موڈ تبدیل کرنے اور ڈویلپر سپورٹ معلومات دیکھنے کے لیے۔
- **Quick Command Palette (`Ctrl + K`):** POS ٹرمینل سے باہر کسی بھی اسکرین پر `Ctrl + K` دبائیں اور نام لکھ کر فوراً کسی بھی سیکشن یا پروڈکٹ پر جائیں۔

---

## 4. پی او ایس ٹرمینل — مکمل بلنگ گائیڈ اور شارٹ کٹس

### کیش رجسٹر / شفٹ شروع اور بند کرنا
1. پہلی بار بلنگ شروع کرتے وقت **Open Register** میں ابتدائی کیش (`Opening Cash`) درج کریں۔
2. کام کے دوران **`F10`** دبا کر **Cash Register Details** دیکھیں کہ کتنی کیش، کارڈ، بینک یا ادھار سیل ہوئی ہے۔
3. شفٹ کے اختتام پر **Close Register** سے کلوزنگ کیش گن کر شفٹ بند کریں (اگر سیٹنگز میں **Blind Register Closing** آن ہو تو کیشئر کو سسٹم کا متوقع بیلنس پہلے سے نظر نہیں آتا تاکہ دیانتداری برقرار رہے)۔

### کارٹ میں آئٹمز شامل کرنا
- **بارکوڈ اسکینر:** کرسر خودکار طور پر سرچ باکس میں رہتا ہے (`Esc` سے دوبارہ فوکس کریں)۔ اسکین کرتے ہی آئٹم کارٹ میں شامل ہو جاتا ہے۔
- **نام یا SKU سے تلاش:** سرچ باکس میں نام لکھیں یا دائیں/بائیں پینل سے کلک کریں۔
- **Barcode Superstore Mode (`Ctrl + B`):** اگر آپ صرف بارکوڈ اسکینر استعمال کرتے ہیں تو پروڈکٹ کیٹلاگ پینل چھپا کر بلنگ اسکرین بڑی کر سکتے ہیں۔
- **تعداد اور قیمت ایڈجسٹ کرنا:**
  - کارٹ کے آخری آئٹم کو منتخب کرنے کے لیے **`↑` / `↓`**، تعداد بڑھانے/کم کرنے کے لیے **`+` / `-`** اور ہٹانے کے لیے **`Delete`** دبائیں۔
  - آئٹم پر کلک کر کے **Unit** (مثلاً Piece سے Box/Carton)، **Discount**، یا **Price** تبدیل کی جا سکتی ہے۔
  - فارمیسی یا گارمنٹس/موبائل میں آئٹم منتخب کرتے وقت **Batch / Expiry**، **Color / Size Variation**، یا **IMEI / Serial Number** منتخب کرنے کا باکس کھلتا ہے۔
- **Quick / Custom Product (`F11`):** ایسا آئٹم جو لسٹ میں نہ ہو، فوراً نام و قیمت لکھ کر بل میں شامل کریں۔
- **Wholesale Mode (`F12` یا `Alt + W`):** ایک کلک میں پورے بل کو ہول سیل ریٹ پر منتقل کریں۔
- **Price Checker (`Ctrl + L`):** بغیر بل بنائے کسی بھی پروڈکٹ کا ریٹ اور اسٹاک چیک کریں۔

### کسٹمر، ہولڈ بل اور ادائیگی (Checkout)
- **کسٹمر منتخب کریں (`F3`) / نیا کسٹمر (`F6`) اور Party Salesman / Handover To:** ڈیفالٹ طور پر `Walk-in Customer` منتخب ہوتا ہے۔ کھاتے دار کسٹمر یا کسی دوسرے کاروبار کا کھاتہ لگانے پر اگر ان کا کوئی **سیلز مین یا نمائندہ** مال لینے آیا ہو، تو POS کارٹ پین یا Payment Modal میں **Party Salesman / Handover To** خانے میں اس کا نام درج کریں — بل اس کمپنی کے کھاتے میں جائے گا اور ساتھ آڈٹ کے لیے سیلز مین کا نام بھی بل، رسید اور لیجر پر محفوظ ہو جائے گا۔
- **بل ہولڈ / پارک کریں (`F4` - Suspend Sale):** اگر کسٹمر مزید سامان لینے جائے تو بل ہولڈ کر دیں اور اگلے گاہک کا بل بنائیں؛ بعد میں **Parked / Suspended Sales** سے دوبارہ لوڈ کریں۔
- **بل کی ادائیگی کے طریقے:**
  1. **Quick Cash (`F2`):** فوراً کیش بل مکمل کر کے رسید نکالیں۔
  2. **Payment Modal (`F7` یا Pay بٹن):**
     - **Cash:** وصول شدہ رقم لکھیں، بقایا (`Change`) خودکار حساب ہوگا۔
     - **Card / POS Machine:** کارڈ پیمنٹ۔
     - **EasyPaisa / JazzCash / Bank Transfer (Raast/IBFT):** موبائل والٹ یا بینک ٹرانسفر (Transaction ID نوٹ میں محفوظ کریں)۔
     - **Split / Multi-Pay:** ایک ہی بل کا کچھ حصہ Cash، کچھ Card اور کچھ Bank میں تقسیم کریں۔
     - **Credit / ادھار:** کسٹمر کے کھاتے میں رقم ڈالیں۔ اگر کسٹمر کی **Credit Limit** کراس ہو رہی ہو تو **Supervisor Credit Override** کے بغیر بل آگے نہیں بڑھے گا۔
     - **Cheque:** چیک نمبر، بینک کا نام اور تاریخ درج کریں (یہ ریکارڈ خودکار طور پر Cheque Management میں چلا جاتا ہے)۔
- **رسید اور کیش ڈراور:** بل سیو ہونے پر تھرمل (58mm/80mm) یا A4 رسید پرنٹ/پی ڈی ایف کریں، کیش ڈراور کھولیں (`Ctrl + D`)، یا سیٹنگ فعال ہونے پر WhatsApp رسید بھیجیں۔

### POS کی بورڈ شارٹ کٹس (ڈیفالٹ F-Keys)
*(آپ `F1` یا `?` دبا کر **Customize F-Keys** سے اپنی مرضی کی F-Keys تبدیل بھی کر سکتے ہیں)*

| شارٹ کٹ کلید | عمل (Action) |
|---|---|
| **`F1`** یا **`?`** | کی بورڈ شارٹ کٹس مدد اور F-Key سیٹنگ |
| **`F2`** | Quick Cash Checkout (فوری کیش بل) |
| **`F3`** | کسٹمر تلاش کریں (Live Customer Search) |
| **`F4`** | بل ہولڈ / پارک کریں (Suspend / Park Sale) |
| **`F5`** | Grid / List ویو تبدیل کریں |
| **`F6`** | نیا کسٹمر جلدی شامل کریں (Quick Add Customer) |
| **`F7`** | Multiple / Split Pay (مشترکہ یا غیر کیش ادائیگی) |
| **`F8`** | کارٹ خالی / آرڈر منسوخ کریں (Clear Cart) |
| **`F9`** | حالیہ سیلز اور رسید دوبارہ پرنٹ (Recent Sales) |
| **`F10`** | کیش رجسٹر / شفٹ تفصیلات (Register Details) |
| **`F11`** | فوری کسٹم آئٹم شامل کریں |
| **`F12`** / **`Alt+W`** | ہول سیل موڈ آن/آف (Wholesale Mode) |
| **`Ctrl + B`** | پروڈکٹ پینل چھپائیں/دکھائیں (Barcode Mode) |
| **`Ctrl + D`** | کیش ڈراور کھولیں (RJ11 Kick Drawer) |
| **`Ctrl + L`** | پرائس چیکر کھولیں |
| **`Ctrl + Z` / `Ctrl + Y`** | کارٹ میں آخری تبدیلی Undo / Redo کریں |
| **`Esc`** | سرچ / بارکوڈ باکس پر فوکس کریں |
| **`↑` / `↓` / `+` / `-` / `Delete`** | آئٹم منتخب کریں، تعداد بڑھائیں/گھٹائیں، یا حذف کریں |

---

## 5. سیلز مینجمنٹ (Sales, Orders, Returns & Commission Agents)

1. **Sales List:** تمام مکمل اور ادھار بل دیکھیں، تاریخ/کسٹمر/انوائس نمبر سے تلاش کریں، **Sell Details** کھول کر دوبارہ پرنٹ کریں یا WhatsApp شیئر کریں۔
2. **Sales Orders:** ایڈوانس کسٹمر آرڈرز (`Ordered → Partial → Completed`) بنائیں اور آرڈر مکمل ہونے پر ایک کلک سے Final Invoice میں تبدیل کریں۔
3. **Sales Return:** کسی پرانے بل سے پورے یا چند آئٹمز واپس لیں — اسٹاک خودکار بڑھ جائے گا اور کسٹمر کا کھاتہ/ریٹرن رقم ایڈجسٹ ہو جائے گی۔
4. **Commission Agents:** سیلز ایجنٹس یا مارکیٹنگ نمائندوں کا ریکارڈ رکھیں، بلنگ کے وقت ایجنٹ منتخب کریں، اور ان کے فیصد کمیشن و ادائیگیوں کا حساب دیکھیں۔

---

## 6. پروڈکٹس، قیمتیں، ڈسکاؤنٹ اور اسٹاک مینجمنٹ

- **Add / List Products:**
  - پروڈکٹ کا نام، SKU/Barcode، خرید قیمت (`Cost Price`)، فروخت قیمت (`Selling Price`)، ٹیکس، Alert Quantity، برانچ اسٹاک، اور تصویر شامل کریں۔
  - **Secondary Units:** مثلاً بنیادی یونٹ `Piece` اور ثانوی یونٹ `Box = 12 Pieces` سیٹ کریں تاکہ خرید و فروخت دونوں یونٹس میں ہو سکے۔
  - **Bulk Import:** Excel / CSV فائل کے ذریعے سینکڑوں پروڈکٹس ایک ساتھ امپورٹ کریں (**Import Products**)۔
- **Categories, Brands, Units, Variations & Warranties:**
  - مصنوعات کی درجہ بندی، برانڈز، پیمائش کی اکائیاں، گارمنٹس کے سائز/رنگ (`Variation Templates`)، اور الیکٹرانکس/سولر کی وارنٹی پالیسی (`Warranties`) الگ اسکرینز سے منظم کریں۔
- **Selling Price Groups:**
  - مختلف گاہکوں کے لیے الگ ریٹ گروپس (جیسے `Retail Price`، `Wholesale Price`، `Special VIP Price`) بنائیں۔
- **Discount Rules:**
  - مخصوص تاریخ، وقت، ہفتے کے دن، کیٹیگری یا برانڈ کے لیے خودکار پروموشن/ڈسکاؤنٹ رولز بنائیں (جو POS پر خود لاگو ہو جاتے ہیں)۔
- **Print Labels:**
  - منتخب پروڈکٹس کے بارکوڈ اسٹیکرز (قیمت، نام، SKU اور بارکوڈ سمیت) حسبِ ضرورت سائز میں پرنٹ کریں۔
- **Stock Transfers, Adjustments & Audit:**
  - **Stock Transfers:** ایک برانچ/گودام سے دوسری برانچ میں مال منتقل کریں۔
  - **Stock Adjustments:** ٹوٹ پھوٹ، ضیاع یا گنتی کے فرق کے مطابق اسٹاک ایڈجسٹ کریں۔
  - **Inventory Audit & Demand List:** اسٹاک کی فزیکل گنتی کریں، کم اسٹاک یا ختم ہونے والی تاریخ (`Expiry`) والے آئٹمز کی **Demand List** تیار کریں۔

---

## 7. خریداری (Purchases, Purchase Orders & Returns)

- **Purchase Orders:** سپلائر کو مال منگوانے کا آرڈر (`Ordered → Partial → Received`) جاری کریں۔
- **Add Purchase:** سپلائر کا بل درج کریں — نیا پروڈکٹ نہ ہو تو خریداری کے اندر سے ہی **Quick Add Product** یا **Quick Add Supplier** استعمال کریں۔ فارمیسی/الیکٹرانکس کے لیے **Batch / Expiry** یا **IMEI / Serials** یہیں درج ہوتے ہیں۔
- **Purchases List & Purchase Return:** پرانی خریداریاں دیکھیں، بقایا ادائیگی کریں، یا سپلائر کو مال واپس کر کے اسٹاک و کھاتہ کم کریں۔
- **اسٹاک کاسٹنگ:** سیٹنگز سے آپ **FIFO** یا **AVCO** (Weighted Average Cost) کا انتخاب کر سکتے ہیں۔

---

## 8. کسٹمرز، سپلائرز، کھاتہ سسٹم اور SMS/WhatsApp الرٹس

- **Customers & Suppliers:** تمام گاہکوں اور سپلائرز کے نام، موبائل، پتہ، اوپننگ بیلنس اور کریڈٹ لمٹ محفوظ کریں۔
- **Contact Ledger & Payment Collection:**
  - کسی بھی کسٹمر یا سپلائر کا **Ledger (کھاتہ)** کھول کر تمام بل، ادائیگیاں اور باقی بیلنس تاریخ وار دیکھیں۔
  - **Record Payment** بٹن سے ادھار وصولی (Customer Receipt) یا سپلائر کو ادائیگی (Supplier Payout) درج کریں اور رسید پرنٹ کریں۔ اگر پارٹی نے اپنے کسی **سیلز مین یا کیشئر** کے ذریعے رقم بھیجی یا وصول کی ہو تو **Received From / Paid To (Salesman / Cashier Name)** میں اس فرد کا نام ضرور لکھیں تاکہ آڈٹ کے وقت معلوم رہے کہ رقم کون دے کر یا لے کر گیا تھا۔
- **Payment Reminders & Notification Templates:**
  - ادھار وصولی کے لیے **Payment Reminder** ڈائیلاگ سے کسٹمر کو SMS یا WhatsApp یاددہانی بھیجیں۔
  - **Notification Templates** میں جا کر آٹو میسج ٹیمپلیٹس اور WhatsApp Cloud API سیٹنگ ترتیب دیں۔

---

## 9. اخراجات، چیک مینجمنٹ، اور کیش و بینک اکاؤنٹس

- **Expenses:** دکان کا کرایہ، بجلی کا بل، چائے/پانی، ٹرانسپورٹ اور دیگر اخراجات کیٹیگری اور تاریخ کے ساتھ ریکارڈ کریں (یہ منافع و نقصان رپورٹ میں خودکار منہا ہوتے ہیں)۔
- **Cheque Management:** کسٹمرز سے ملے ہوئے یا سپلائرز کو دیے گئے تمام چیکس (`Pending`, `Overdue`, `Cleared`, `Bounced`) کا اسٹیٹس اپڈیٹ اور ٹریک کریں۔
- **Cash & Bank Accounts *(Superadmin Password Lock)*:**
  - نئے بینک، ایزی پیسہ/جاز کیش یا کیش ڈراور اکاؤنٹس بنائیں۔
  - **Deposit**, **Transfer Funds** (ایک اکاؤنٹ سے دوسرے میں منتقلی)، **Account Statement**، اور **Adjust / Reconcile Balance** استعمال کریں۔
- **Annual Closing:** سال کے آخر میں حسابات بند کریں اور **Fiscal Lock Date** لگا کر پرانے مالی سال کے ریکارڈ میں غیر مجاز تبدیلی روکیں۔

---

## 10. رپورٹس (12 مکمل رپورٹس اور PDF ایکسپورٹ)

*(یہ سیکشن **Superadmin Password Lock** سے محفوظ ہے۔)*

اوپر موجود فلٹرز (`Today`, `Yesterday`, `This Week`, `This Month`, `Quarter`, `Year`, `Custom Date Range`) استعمال کر کے درج ذیل **12 رپورٹس** دیکھیں اور **Print / Export PDF** کریں:

1. **Profit & Loss Statement:** کل سیل، لاگت (`COGS`)، اخراجات، ریٹرنز اور خالص منافع (`Net Profit`)۔
2. **Purchase & Sale Report:** خرید و فروخت کا تقابلی خلاصہ۔
3. **Cashier & Shifts:** ہر کیشئر کی شفٹ، اوپننگ/کلوزنگ کیش اور کلیکشن رپورٹ۔
4. **Stock Expiry & Batches:** ایکسپائر ہو چکی یا 30/60/90 دن میں ایکسپائر ہونے والی مصنوعات۔
5. **Trending Top Products:** سب سے زیادہ تعداد یا رقم کے لحاظ سے بکنے والے آئٹمز۔
6. **Stock Valuation & Audit:** موجودہ کل انوینٹری کی مالیت (خرید و فروخت ریٹ کے حساب سے)۔
7. **Expense Breakdown:** کیٹیگری کے لحاظ سے اخراجات کا تجزیہ۔
8. **Tax / GST Report:** سیلز اور پرچیز پر جمع یا ادا کردہ ٹیکس کی تفصیل۔
9. **Customer & Supplier Dues:** کن کسٹمرز سے پیسے لینے ہیں اور کن سپلائرز کو دینے ہیں۔
10. **Activity Log:** سسٹم میں کس یوزر نے کب کون سا ریکارڈ بنایا، بدلا یا حذف کیا۔
11. **Cheque Reports:** چیکس کی کل مالیت اور کلیئرنس خلاصہ۔
12. **Commission Agents:** ایجنٹس کی سیلز اور کمیشن کمائی۔

---

## 11. بزنس ماڈیولز حب اور انڈسٹری فیچرز

### Modular Features (`Settings → Module Settings`)
- یہاں آپ اپنے لائسنس اور کاروبار کے مطابق فیچرز **Active** یا **Disabled** کر سکتے ہیں:
  - **لائسنس یافتہ اور انسٹالیشن پر فعال ماڈیولز:** ایڈمن اپنی مرضی سے ٹوگل آن/آف کر سکتا ہے، اور **Reset to Defaults**، **Minimalist Core Only** یا **Enable All Licensed** بٹن استعمال کر سکتا ہے۔
  - **`LICENSE LOCKED` ماڈیولز:** اگر آپ کا موجودہ لائسنس پیکیج کسی فیچر کی اجازت نہیں دیتا تو وہ آپشن **غیر فعال (Non-toggleable)** نظر آئے گا؛ ساتھ موجود **Upgrade** بٹن سے نیا لائسنس لگا کر اسے ان لاک کیا جا سکتا ہے۔
  - **`DISABLED AT INSTALL` ماڈیولز:** جو ماڈیولز انسٹالیشن کے وقت بند رکھے گئے تھے وہ مکمل طور پر غیر فعال اور ناقابلِ تبدیلی رہتے ہیں۔

### Business Modules Hub (مخصوص کاروباری ماڈیولز)
- **General Store / Supermarket / Wholesale / Garments / Electronics / Pharmacy / Solar & Hardware:** متعلقہ POS ورک فلو، سائز/کلر، IMEI/وارنٹی، بیچ/ایکسپائری، یا سولر BOM/Quotation۔
- **Restaurant & Cafe + KDS:** ڈائن ان ٹیبل لے آؤٹ، Takeaway/Delivery موڈز، **KOT** پرنٹنگ اور **Kitchen Display System (KDS)**۔
- **Repairing Shop / Service Center:** ڈیوائس جاب شیٹس، خرابی کی تفصیل، ٹیکنیشن تفویض اور مرمت اسٹیٹس ٹریکر۔
- **Hotel Management:** کمرے اور سوئٹس، گیسٹ Check-In / Check-Out، شناختی کارڈ ریکارڈ اور روم سروس بلنگ۔
- **Gym / Fitness Center:** ممبرز رجسٹریشن، ماہانہ/سالانہ پیکیجز، حاضری اور ممبرشپ ختم ہونے کے الرٹس۔
- **Manufacturing / Production:** بل آف میٹریل (**BOM**)، ریسیپی، خام مال کی کھپت اور پروڈکشن ورک آرڈرز۔
- **Fruit Wholesale / Mandi Arhat:** زمیندار (Grower) بمقابلہ بیوپاری، بولی/نیلامی، من/کلو وزن، آڑھت کمیشن اور باردانہ کٹوتی۔
- **Poultry Farm & Business:** فلاک بیچز، فیڈ بیگز، اموات (`Mortality`)، زندہ مرغی وزن اور انڈوں کی ٹرے کا کھاتہ۔
- **HR & Employee Management:** عملے کی ڈائریکٹری، روزانہ حاضری (`Attendance`)، تنخواہ حساب اور **Salary Slips**۔
- **Accounting & CRM *(Superadmin Password Lock)*:** Chart of Accounts، Journal Vouchers (Debit/Credit)، Trial Balance، اور کسٹمر CRM ہسٹری۔
- **Online Store / WooCommerce Sync:** API کے ذریعے پروڈکٹس آن لائن اسٹور پر اپلوڈ اور ویب سائٹ آرڈرز POS میں امپورٹ کریں۔

---

## 12. سیٹنگز، پرنٹنگ، بیک اپ، ملٹی پی سی (LAN/Cloud) اور AI

**Settings** اسکرین میں درج ذیل ٹیبز دستیاب ہیں:
1. **Store & Business Profile:** کاروبار کا نام، لوگو، کرنسی (اور **Multi-Currency FX** ریٹس)، زبان (`English`، `اردو`، `العربية` وغیرہ)، سیشن ٹائم آؤٹ، Touch Mode، اور پیمنٹ آپشنز آن/آف۔
2. **Business Locations:** ایک سے زیادہ برانچز یا دکانوں کا اندراج۔
3. **Tax Rates:** سنگل ٹیکس، ٹیکس گروپس اور FBR / ZATCA فِسکل سیٹنگز۔
4. **Invoice Schemes & Layouts:** بل نمبرنگ کا فارمیٹ (`INV-XXXX`) اور مختلف برانچز کے لیے رسید لے آؤٹ۔
5. **License & Activation:** موجودہ لائسنس اسٹیٹس دیکھیں یا نئی لائسنس کی (`License Key`) ایکٹیویٹ کریں۔
6. **Software Update & Backup:**
   - **Auto & Manual Backup:** اپنے ڈیٹا کا مقامی فولڈر یا آن لائن بیک اپ محفوظ کریں اور ضرورت پڑنے پر **Restore** کریں۔
   - **Software Updates:** آن لائن یا آف لائن اپڈیٹ پیکیج انسٹال کریں۔
7. **Bill Customization & Printing Studio:** لائیو **Receipt Preview** کے ساتھ تمام **6 دستاویزات** (`Sales Invoice`، `Quotation`، `Purchase Voucher`، `Party Khata Ledger`، `Payment Receipt`، `Return Note`) کا کاغذ سائز (`58mm` / `80mm` / `A5` / `A4`)، عنوان، اختتامی پیغام، فونٹ سائز، حاشیہ (Margins)، رنگ (Accent Color)، لوگو سائز، سیلزمین/نمائندہ اور دستخط لائن کسٹمائز کریں۔ اسی سیکشن میں **Urdu Script Font** (`Jameel Noori Nastaleeq`، `Noto Nastaliq Urdu`، `Noto Naskh Arabic` وغیرہ)، **Automatic Urdu Typing Keyboard** (ٹائٹل خانوں میں خودکار اردو ٹائپنگ) اور **Secondary Font Size** بھی منتخب کر سکتے ہیں۔
8. **AI Business Advisor:** کاروباری تجزیہ، فروخت کے رجحانات اور اسٹاک تجاویز کے لیے AI اسسٹنٹ سیٹ کریں۔
9. **Database & Maintenance *(Superadmin)*:** ڈیٹا بیس کی دیکھ بھال اور محفوظ ری سیٹ ٹولز۔
10. **Cloud Sync & LAN Multi-Counter:** سائیڈبار کے **Cloud Sync** آپشن سے Embedded LAN Server چلائیں، اضافی کاؤنٹر PCs جوڑیں، یا آن لائن سرور سنک ترتیب دیں۔

---

## 13. لائسنس کیسے آرڈر کریں؟ (Order & Activation Contact)

Smart POS کا آفیشل لائسنس حاصل کرنے، تجدید (Renewal) کرانے، یا پیکیج اپ گریڈ کرانے کا طریقہ انتہائی آسان ہے:

### آرڈر کرنے کے مراحل:
1. سافٹ ویئر کھول کر **Settings → License & Activation** (یا اوپر دائیں جانب **About Developer & Support (Webpixels)** بٹن) پر جائیں۔
2. وہاں نظر آنے والی اپنی منفرد **Machine Hardware ID** کاپی کریں۔
3. اپنا **نام / دکان کا نام**، مطلوبہ **لائسنس پیکیج / مدت** (اور اگر کوئی خاص ماڈیولز درکار ہوں)، اور کاپی کی گئی **Machine Hardware ID** ہمیں بھیجیں۔
4. آرڈر کی تصدیق کے بعد آپ کو آپ کے کمپیوٹر کے لیے **License Key** فراہم کر دی جائے گی۔
5. سافٹ ویئر میں **Settings → License & Activation** کھولیں، وہ Key پیسٹ کریں اور **Activate License** پر کلک کریں۔

### آفیشل رابطہ نمبر اور سپورٹ (Webpixels Software Solutions)
- **ڈویلپر / کمپنی:** Engr. Muhammad Rafiq — **Webpixels Software Solutions**
- **فون / واٹس ایپ (Call & WhatsApp):** `+92 313 8437438`
- **صرف واٹس ایپ (WhatsApp Only):** `+92 320 1166949`
- **ای میل:** `webdeventh@gmail.com`
- **ویب سائٹ:** `https://webpixels.net`
