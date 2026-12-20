# Portfolio V5 — منصة البورتفوليو وسوق التصاميم

منصة SaaS متكاملة لإنشاء المواقع الشخصية والبورتفوليو: منشئ بالذكاء الاصطناعي، محرر تصاميم حي، سوق قوالب بمصممين وعمولات، لوحات إدارة كاملة — مع فصل صارم للأسرار في بوابة خادم مستقلة.

---

## المعمارية

```
┌────────────────────────┐        ┌─────────────────────────────┐
│  Frontend (React/Vite) │  API   │  Backend Gateway (Node/Expr)│
│  - SPA عربي RTL/LTR    │ ─────► │  - بروكسي DeepSeek (AI)     │
│  - Supabase anon + RLS │  JWT   │  - روابط رفع Storj موقّعة  │
│  - لا يحوي أي سر        │        │  - Webhook الدفع (Idempotent)│
└────────────────────────┘        │  - صلاحيات الإدارة/العمولة    │
        │                          │  - عمليات SQL (service role) │
        ▼                          └─────────────────────────────┘
   Supabase (Postgres + RLS) ◄─────────────────┘
   - جداول المحتوى القائمة (developers, projects, ...)
   - سوق القوالب (themes, purchases, commissions, payouts...)
```

**المبادئ الحاكمة:**
1. لا سرّ في المتصفح إطلاقاً — أي متغير `VITE_` يُرى من كل زائر.
2. العمليات المالية (شراء/عمولة/سحب/اعتماد) تُنفَّذ في الخادم فقط.
3. قوالب بدون كود قابل للتنفيذ — Manifest JSON معقّم حصراً (منع XSS بنيوياً).
4. إعدادات التصميم منفصلة عن بيانات البورتفوليو (تغيير القالب لا يمس المحتوى).

---

## هيكل المشروع

| المسار | الوصف |
|---|---|
| `src/` | تطبيق React (صفحات عامة، لوحة مستخدم، سوق، محرر، لوحة مصمم، لوحة إدارة) |
| `src/theme/` | محرك القوالب: `themeEngine.js` (تعقيم/دمج/توافق إصدارات) + `themeService.js` |
| `src/lib/gateway.js` | عميل بوابة الخادم من الواجهة (JWT تلقائي) |
| `server/` | بوابة الخادم المستقلة (package خاص بها) |
| `server/ai/` | بروكسي DeepSeek مع Schema Validation |
| `server/storj/` | توقيع روابط رفع/تنزيل Storj (SigV4) |
| `server/payments/` | Payment Provider Adapter + Idempotency |
| `server/themes/` | مراجعة القوالب، العمولة، قرارات السحب (service role) |
| `supabase/migrations/` | 001: سوق القوالب كاملاً + RLS، 002: إصلاحات الأمان للمخطط القائم |
| `src/styles/design-system.css` | Design System الموحد (ألوان/خطوط/مكونات/حالات) |

---

## التشغيل المحلي

### 1) الواجهة
```bash
cp .env.example .env       # عدّل قيم Supabase و Gateway
npm install --legacy-peer-deps
npm run dev                 # http://localhost:3000
```

### 2) بوابة الخادم (مطلوبة لميزات AI/الرفع/الدفع)
```bash
cd server
cp .env.example .env       # الأسرار هنا فقط — انظر القسم التالي
npm install
npm run dev                 # http://localhost:4000
```

### 3) قاعدة البيانات
نفّذ ملفات الهجرة الثلاث في Supabase SQL Editor بالترتيب:
```
supabase/migrations/001_theme_marketplace.sql
supabase/migrations/002_security_and_existing_schema_fixes.sql
supabase/migrations/003_corrective_security.sql   ← إصلاحات المراجعة التصحيحية
```
(تحتاج `uuid-ossp` و`pgcrypto` — موجودان أصلاً في المخطط الأصلي.)

---

## متغيرات البيئة

### الواجهة `.env` (آمنة — لا أسرار)
| المتغير | الوصف |
|---|---|
| `VITE_SUPABASE_URL` | رابط مشروع Supabase |
| `VITE_SUPABASE_ANON_KEY` | مفتاح anon العام (يحميه RLS) |
| `VITE_GATEWAY_URL` | عنوان بوابة الخادم |

### الخادم `server/.env` (الأسرار هنا فقط)
| المتغير | الوصف |
|---|---|
| `SUPABASE_URL` + `SUPABASE_SERVICE_KEY` | عمليات SQL الحساسة |
| `SUPABASE_ANON_KEY` | التحقق من JWT المستخدمين |
| `DEEPSEEK_API_KEY` | تحليل السير الذاتية |
| `STORJ_ACCESS_KEY/SECRET_KEY/ENDPOINT/BUCKET` | توقيع الرفع |
| `PAYMENT_PROVIDER` | `none` حتى ربط مزود فعلي (Stripe/Paymob...) |
| `ALLOWED_ORIGIN` | CORS للواجهة |

> ⚠️ **قاعدة ذهبية**: أي مفتاح ظهر يوماً في `VITE_` يُعدّ مكشوفاً ويجب تدويره (انظر التقرير الأمني).

---

## المسارات الرئيسية

| المسار | الوظيفة |
|---|---|
| `/` | الموقع التعريفي |
| `/login` `/register` `/verify-otp` | المصادقة |
| `/u/:username` | البورتفوليو العام (مع SEO ديناميكي) |
| `/builder` | منشئ AI — استخراج ثم **مراجعة المستخدم** ثم حفظ |
| `/dashboard/*` | لوحة المستخدم (مشاريع/مهارات/شهادات/خبرات/تعليم/رسائل) |
| `/theme-editor` | المحرر الحي (ألوان/خطوط/أقسام/معاينة 3 شاشات/حفظ تلقائي/نشر) |
| `/marketplace` `/marketplace/theme/:id` | سوق التصاميم + التفاصيل والشراء |
| `/marketplace/purchases` | مكتبة مشترياتي |
| `/designer/*` | لوحة المصمم (تصاميمي/رفع/أرباح) + `/designer/u/:username` |
| `/admin/*` | لوحة الإدارة + `marketplace` و`payouts` الجديدة |

المسارات القديمة `/p/:slug` و`/app/dashboard` تُحوَّل دائماً إلى المسارات الصحيحة.

---

## دورة سوق التصاميم

1. **المصمم** يفعّل حسابه (`/dashboard?become-designer=1`) → يرفع تصميماً (Manifest + صور) → `submitted`.
2. **الإدارة** تراجع في `/admin/marketplace` → `approved` (يُنشر) أو `rejected` (بسبب موثق يظهر للمصمم).
3. **المشتري** يشتري → سجل order `pending` → **webhook موثوق** فقط يعتمد الدفع ويمنح الحق ويحتسب:
   - عمولة المنصة (نسبة قابلة للتعديل من `/admin/marketplace`، مثال 20%)
   - صافي رصيد المصمم (`seller_balances` عبر RPC `add_seller_balance`)
4. **المصمم** يطلب سحباً (بحد رصيده الفعلي) → الإدارة تقرر في `/admin/payouts` (خصم عند الموافقة يتم في الخادم).
5. **إصدار جديد** من تصميم → `theme_versions` → مراجعة → لا تضيع تخصيصات المستخدمين (فصل البيانات عن التصميم + Migration).

> ملاحظة الدفع: `PAYMENT_PROVIDER=none` يجعل الشراء يسجل `pending` بلا أي منح — يلزم توفير مزود فعلي ثم تنفيذ استدعائه داخل `paymentProvider.js` (المخطط جاهز: توقيع/Idempotency/إتمام).

---

## الاختبارات

| الفحص | النتيجة |
|---|---|
| `npm run build` | ✅ ناجح (2943 وحدة، code-splitting: 104+ chunks) |
| `npm run lint` | ✅ 0 أخطاء (355 تحذيراً أسلوبياً فقط) |
| اختبارات وحدة الخادم | `node --test server/tests/unit.test.js` → ✅ 13/13 |
| بروبات أمنية حية | `bash scripts/security_probes.sh` → ✅ 8/8 (كل المسارات الحساسة ترفض بلا JWT) |
| `node --check` لكل ملفات الخادم | ✅ |
| فحص الحزمة `dist/` بحثاً عن أسرار | ✅ نظيفة |
| إقلاع البوابة ببيئة تجريبية | ✅ (ترفض العمل بلا مفاتيح حقيقية) |

**ما يتطلب بيئة حقيقية للتحقق الكامل** (مفاتيح/حسابات خارجية): تحليل AI فعلي، رفع Storj فعلي، webhook مزود دفع، وبريد Supabase المُعد. كلها جاهزة التوصيل بتعزيز متغيرات `server/.env` بلا أي تغيير كود.

انظر `SECURITY_REPORT.md` و`TEST_REPORT.md` للتفاصيل الكاملة.

---

## النشر

1. **الواجهة**: `npm run build` → انشر `dist/` على أي استضافة ثابتة (Render/Vercel/Netlify). عيّن `VITE_GATEWAY_URL` برابط بوابتك.
2. **البوابة**: انشر `server/` كخدمة Node (Render/Railway/Fly). عيّن أسرارها في متغيرات بيئة الاستضافة — لا تضعها في Git.
3. **قاعدة البيانات**: نفّذ الهجرتين ثم فعّل التحقق البريدي وRLS من لوحة Supabase (الهجرتان فعّلتا RLS أصلاً).
4. **دوران المفاتيح المكشوفة قديماً** (إلزامي قبل الإطلاق — انظر التقرير الأمني): DeepSeek وStorj وSupabase (anon استُبدل بمرجع آمن لكن درو الجلسات القديمة إن رغبت).

---

## White Label — النطاق الخاص

صفحة `/dashboard/domains` تدعم ربط نطاق خاص (لميزة الباقات الداعمة):
1. أضف النطاق → يظهر لك سجل TXT (`portfolio-verify=<token>`).
2. ضعه عند مزود نطاقك ثم اضغط «تحقق» — البوابة تقرأ سجلات DNS TXT الفعلية وتطابق حرفياً.
3. بعد التوثيق: إعداد HTTPS والـ routing على نطاقك يُنجَز في طبقة الاستضافة:
   - إن كنت على Render: أضف custom domain من لوحة المشروع نفسه (يصدر SSL تلقائياً).
   - خلف Caddy/Traefik: سجّل النطاق في Caddyfile/Entrypoint ليكفي certbot التلقائي.
> النظام يعرض `ssl_status` كما هو بلا أي ادعاء — الملكية موثقة هنا، والباقي خطوة استضافة موثقة.

---

## حقوق الملكية

- **محتوى المستخدم**: ملكه بالكامل؛ موقعه العام يعرض هويته هو، بلا شعارات المنصة أو علامات مائية أو عبارات تسويقية.
- **تصميم القالب**: حقوق مصممه وفق الترخيص (`free/standard/extended`)؛ يُحترم شرط الإسناد إن اشترطه المصمم.
- **بنية المنصة**: ملك المشغل، وتُدار سياسات الإسناد والترخيص والعمولة من لوحة الإدارة.
