-- ============================================================================
-- Migration 001: سوق التصاميم (Theme Marketplace) + نظام المصممين + العمولات
-- Project: Portfolio V5
-- ملاحظة: لا يحذف أو يعدل أي جدول قائم؛ كل الإضافات جديدة فقط.
-- مطلوب قبل التشغيل: جداول developers وplans موجودة مسبقاً (قائمة في db).
-- ============================================================================

-- ============================================================================
-- 1) تصنيفات القوالب
-- ============================================================================
CREATE TABLE IF NOT EXISTS theme_categories (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    slug VARCHAR(80) UNIQUE NOT NULL,
    name VARCHAR(120) NOT NULL,
    name_ar VARCHAR(120),
    description TEXT,
    is_active BOOLEAN DEFAULT TRUE,
    sort_order INTEGER DEFAULT 0,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

INSERT INTO theme_categories (slug, name, name_ar, sort_order) VALUES
    ('developer',     'Developer Portfolio',     'بورتفوليو مطور',        1),
    ('designer',       'Designer Portfolio',       'بورتفوليو مصمم',        2),
    ('freelancer',     'Freelancer Portfolio',    'بورتفوليو مستقل',       3),
    ('personal-brand', 'Personal Branding',       'علامة شخصية',           4),
    ('creative',       'Creative Portfolio',      'بورتفوليو إبداعي',      5),
    ('minimal',        'Minimal',                 'بسيط',                  6),
    ('business',       'Business',                'أعمال',                 7),
    ('technology',     'Technology',              'تقنية',                 8)
ON CONFLICT (slug) DO NOTHING;

-- ============================================================================
-- 2) ملفات المصممين
-- ============================================================================
CREATE TABLE IF NOT EXISTS designer_profiles (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    developer_id UUID NOT NULL UNIQUE REFERENCES developers(id) ON DELETE CASCADE,
    username VARCHAR(60) UNIQUE,                      -- رابط المعرض العام
    display_name VARCHAR(120) NOT NULL,
    bio TEXT,
    specialization VARCHAR(60) DEFAULT 'general',      -- general/ui/ux/branding/dev
    avatar_url TEXT,
    website_url TEXT,
    social_links JSONB DEFAULT '{}'::jsonb,
    badges TEXT[] DEFAULT '{}',                        -- شارات محسوبة (verified, top_seller..)
    total_sales INTEGER DEFAULT 0,
    total_earnings NUMERIC(12,2) DEFAULT 0,
    rating_avg NUMERIC(3,2) DEFAULT 0,
    is_active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- ربط username بسيط من اسم المطور عند الإنشاء
CREATE OR REPLACE FUNCTION sync_designer_username() RETURNS TRIGGER AS $$
BEGIN
    IF NEW.username IS NULL THEN
        NEW.username := (SELECT lower(replace(developers.username, ' ', '-'))
                         FROM developers WHERE id = NEW.developer_id);
    END IF;
    RETURN NEW;
END $$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_sync_designer_username ON designer_profiles;
CREATE TRIGGER trg_sync_designer_username
    BEFORE INSERT ON designer_profiles
    FOR EACH ROW EXECUTE FUNCTION sync_designer_username();

-- ============================================================================
-- 3) القوالب + الإصدارات + الأصول
-- ============================================================================
CREATE TABLE IF NOT EXISTS themes (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    designer_id UUID REFERENCES designer_profiles(id) ON DELETE SET NULL,
    category_id UUID REFERENCES theme_categories(id) ON DELETE SET NULL,

    name VARCHAR(160) NOT NULL,
    slug VARCHAR(180) UNIQUE NOT NULL,
    description TEXT,

    is_free BOOLEAN DEFAULT FALSE,
    price NUMERIC(10,2) DEFAULT 0,
    currency VARCHAR(3) DEFAULT 'USD',

    -- الحالة: draft → submitted → under_review → approved(published) / rejected / suspended
    status VARCHAR(24) DEFAULT 'draft'
        CHECK (status IN ('draft','submitted','under_review','published','rejected','suspended')),

    -- Theme Package: Manifest JSON آمن فقط — لا كود قابل للتنفيذ إطلاقاً
    manifest JSONB NOT NULL DEFAULT '{}'::jsonb,
    preview_images TEXT[] DEFAULT '{}',
    demo_url TEXT,
    license_type VARCHAR(16) DEFAULT 'standard'      -- free/standard/extended
        CHECK (license_type IN ('free','standard','extended')),

    current_version VARCHAR(16) DEFAULT '1.0.0',
    compatibility JSONB DEFAULT '{"engineMin": 1}'::jsonb,

    downloads_count INTEGER DEFAULT 0,
    sales_count INTEGER DEFAULT 0,
    rating_avg NUMERIC(3,2) DEFAULT 0,
    rating_count INTEGER DEFAULT 0,

    review_notes TEXT,
    reviewed_by UUID REFERENCES developers(id),
    reviewed_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS theme_versions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    theme_id UUID NOT NULL REFERENCES themes(id) ON DELETE CASCADE,
    version VARCHAR(16) NOT NULL,
    changelog TEXT,
    manifest JSONB,
    known_issues TEXT,
    status VARCHAR(24) DEFAULT 'submitted'
        CHECK (status IN ('submitted','approved','rejected','published','deprecated')),
    released_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    UNIQUE (theme_id, version)
);

CREATE TABLE IF NOT EXISTS theme_assets (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    theme_id UUID NOT NULL REFERENCES themes(id) ON DELETE CASCADE,
    asset_key TEXT NOT NULL,           -- مسار Storj
    asset_type VARCHAR(24) DEFAULT 'image'   -- image/font/preview/cover
        CHECK (asset_type IN ('image','font','preview','cover','other')),
    size_bytes INTEGER,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    UNIQUE (theme_id, asset_key)
);

-- إرسال تصميم للمراجعة (submission log) — تاريخ كامل لدورة المراجعة
CREATE TABLE IF NOT EXISTS theme_submissions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    theme_id UUID NOT NULL REFERENCES themes(id) ON DELETE CASCADE,
    version_id UUID REFERENCES theme_versions(id) ON DELETE SET NULL,
    submitted_by UUID REFERENCES designer_profiles(id) ON DELETE SET NULL,
    submitted_at TIMESTAMPTZ DEFAULT NOW(),
    decided_at TIMESTAMPTZ,
    decision VARCHAR(16)
        CHECK (decision IN ('approved','rejected','pending'))
        DEFAULT 'pending',
    notes TEXT
);

-- ============================================================================
-- 4) إعدادات تصميم البورتفوليو — منفصلة تماماً عن بيانات المستخدم
-- ============================================================================
CREATE TABLE IF NOT EXISTS portfolio_theme_settings (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL UNIQUE REFERENCES developers(id) ON DELETE CASCADE,
    theme_id UUID REFERENCES themes(id) ON DELETE SET NULL,
    settings JSONB DEFAULT '{}'::jsonb,      -- تخصيصات آمنة معقّمة (themeEngine)
    status VARCHAR(12) DEFAULT 'draft'      -- draft/saved/published
        CHECK (status IN ('draft','saved','published')),
    is_published BOOLEAN DEFAULT FALSE,
    published_at TIMESTAMPTZ,
    version_history JSONB DEFAULT '[]'::jsonb,  -- آخر 20 إصدار تخصيص للتراجع
    updated_at TIMESTAMPTZ DEFAULT NOW(),
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- ============================================================================
-- 5) الطلبات والعمولات والرصيد والسحوبات
-- ============================================================================
CREATE TABLE IF NOT EXISTS marketplace_orders (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    order_ref VARCHAR(24) UNIQUE DEFAULT ('ORD-' || substr(md5(random()::text), 1, 12)),
    buyer_id UUID NOT NULL REFERENCES developers(id) ON DELETE CASCADE,
    item_type VARCHAR(12) NOT NULL CHECK (item_type IN ('theme','plan')),
    item_id UUID NOT NULL,
    amount NUMERIC(10,2) NOT NULL DEFAULT 0,
    currency VARCHAR(3) DEFAULT 'USD',
    provider VARCHAR(24) DEFAULT 'none',
    provider_ref TEXT,

    status VARCHAR(16) DEFAULT 'pending'
        CHECK (status IN ('pending','completed','failed','refunded')),

    -- العمولة تُحتسب وتُثبَّت لحظة الإتمام (server-side فقط)
    commission_percent NUMERIC(5,2),
    commission_amount NUMERIC(10,2),
    net_to_seller NUMERIC(10,2),

    failure_reason TEXT,
    completed_at TIMESTAMPTZ,
    refunded_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS payment_events (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    event_id VARCHAR(120) UNIQUE NOT NULL,    -- Idempotency key من المزود
    provider VARCHAR(24) NOT NULL,
    payload JSONB,
    received_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS theme_purchases (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    order_id UUID REFERENCES marketplace_orders(id) ON DELETE SET NULL,
    theme_id UUID NOT NULL REFERENCES themes(id) ON DELETE CASCADE,
    buyer_id UUID NOT NULL REFERENCES developers(id) ON DELETE CASCADE,
    designer_id UUID REFERENCES designer_profiles(id) ON DELETE SET NULL,
    license_type VARCHAR(16) DEFAULT 'standard',
    price_paid NUMERIC(10,2) DEFAULT 0,
    active_version VARCHAR(16),              -- إصدار مثبت حالياً لدى المشتري
    purchased_at TIMESTAMPTZ DEFAULT NOW(),
    UNIQUE (buyer_id, theme_id)              -- منع شراء مكرر
);

CREATE TABLE IF NOT EXISTS theme_licenses (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    purchase_id UUID REFERENCES theme_purchases(id) ON DELETE CASCADE,
    license_key VARCHAR(40) UNIQUE DEFAULT ('LIC-' || substr(md5(random()::text), 1, 16)),
    license_type VARCHAR(16) NOT NULL,       -- standard/extended
    attribution_required BOOLEAN DEFAULT FALSE,  -- إلزام إظهار حقوق المصمم إن اشترط
    terms TEXT,
    issued_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS marketplace_commissions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    order_id UUID NOT NULL REFERENCES marketplace_orders(id) ON DELETE CASCADE,
    theme_id UUID REFERENCES themes(id) ON DELETE SET NULL,
    designer_id UUID REFERENCES designer_profiles(id) ON DELETE SET NULL,
    gross_amount NUMERIC(10,2) NOT NULL DEFAULT 0,
    commission_percent NUMERIC(5,2) NOT NULL,
    commission_amount NUMERIC(10,2) NOT NULL,
    net_to_seller NUMERIC(10,2) NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS seller_balances (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    designer_id UUID NOT NULL UNIQUE REFERENCES designer_profiles(id) ON DELETE CASCADE,
    available NUMERIC(12,2) DEFAULT 0,       -- قابل للسحب
    pending NUMERIC(12,2) DEFAULT 0,         -- قيد طلبات سحب
    lifetime NUMERIC(12,2) DEFAULT 0,        -- إجمالي تاريخي
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS seller_payouts (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    designer_id UUID NOT NULL REFERENCES designer_profiles(id) ON DELETE CASCADE,
    amount NUMERIC(12,2) NOT NULL CHECK (amount > 0),
    method VARCHAR(40) DEFAULT 'bank_transfer',
    account_details TEXT,
    status VARCHAR(12) DEFAULT 'pending'
        CHECK (status IN ('pending','approved','paid','rejected')),
    admin_notes TEXT,
    processed_by UUID REFERENCES developers(id),
    processed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- سجل التدقيق — كل قرارات المراجعة/العمولة/السحب تُوثَّق للمحاسبة
CREATE TABLE IF NOT EXISTS theme_audit_logs (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    actor_id UUID REFERENCES developers(id) ON DELETE SET NULL,
    theme_id UUID REFERENCES themes(id) ON DELETE SET NULL,
    action VARCHAR(60) NOT NULL,
    details JSONB,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- إعدادات السوق — نسبة العمولة القابلة للتعديل من الإدارة
CREATE TABLE IF NOT EXISTS marketplace_settings (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    commission_percent NUMERIC(5,2) DEFAULT 20.00,
    min_payout NUMERIC(10,2) DEFAULT 10.00,
    updated_at TIMESTAMPTZ DEFAULT NOW()
);
INSERT INTO marketplace_settings (commission_percent) VALUES (20.00) ON CONFLICT DO NOTHING;

-- ============================================================================
-- 6) الإشعارات (مركز النشاط)
-- ============================================================================
CREATE TABLE IF NOT EXISTS notifications (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES developers(id) ON DELETE CASCADE,
    type VARCHAR(40) NOT NULL,
    title VARCHAR(200) NOT NULL,
    body TEXT,
    link TEXT,
    is_read BOOLEAN DEFAULT FALSE,
    read_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- ============================================================================
-- 7) الدوال (RPC) المالية — تعمل بـ SECURITY DEFINER عبر بوابة الخادم فقط
-- ============================================================================
-- تراكم رصيد المصمم (يستدعى من webhook الدفع في الخادم حصراً)
CREATE OR REPLACE FUNCTION add_seller_balance(p_designer_id UUID, p_amount NUMERIC)
RETURNS VOID AS $$
BEGIN
    INSERT INTO seller_balances (designer_id, available, lifetime)
    VALUES (p_designer_id, p_amount, GREATEST(p_amount, 0))
    ON CONFLICT (designer_id) DO UPDATE
        SET available = seller_balances.available + p_amount,
            lifetime = seller_balances.lifetime + GREATEST(p_amount, 0),
            updated_at = NOW();
END $$ LANGUAGE plpgsql SECURITY DEFINER;

-- إعادة حساب متوسط تقييم قالب (بعد كل مراجعة مشترٍ موثق)
CREATE OR REPLACE FUNCTION recalc_theme_rating(p_theme_id UUID)
RETURNS VOID AS $$
BEGIN
    UPDATE themes t SET
        rating_avg = COALESCE((SELECT ROUND(AVG(rating)::numeric, 2) FROM theme_reviews r
                                WHERE r.theme_id = p_theme_id AND r.status = 'approved'), 0),
        rating_count = (SELECT COUNT(*) FROM theme_reviews r
                        WHERE r.theme_id = p_theme_id AND r.status = 'approved')
    WHERE t.id = p_theme_id;
END $$ LANGUAGE plpgsql SECURITY DEFINER;

-- حذف كائن تخزين (يستدعى من RLS policy للسماح ب حذف صورة قديمة للمستخدم نفسه)
CREATE OR REPLACE FUNCTION delete_storage_object(p_key TEXT)
RETURNS VOID AS $$
BEGIN
    -- لا تنفيذ فعلي هنا: الحذف يحدث عبر بوابة الخادم (بواسطة مفاتيح Storj)
    -- الدالة موجودة كنقطة قابلة للتوسيع عند نقل التخزين إلى Supabase Storage.
    RAISE NOTICE 'delete_storage_object called for %', p_key;
END $$ LANGUAGE plpgsql SECURITY DEFINER;

-- ============================================================================
-- 8) الفهارس
-- ============================================================================
CREATE INDEX IF NOT EXISTS idx_themes_status ON themes(status);
CREATE INDEX IF NOT EXISTS idx_themes_category ON themes(category_id);
CREATE INDEX IF NOT EXISTS idx_themes_designer ON themes(designer_id);
CREATE INDEX IF NOT EXISTS idx_themes_sort_popular ON themes(sales_count DESC, downloads_count DESC);
CREATE INDEX IF NOT EXISTS idx_themes_sort_rating ON themes(rating_avg DESC);
CREATE INDEX IF NOT EXISTS idx_theme_versions_theme ON theme_versions(theme_id);
CREATE INDEX IF NOT EXISTS idx_theme_purchases_buyer ON theme_purchases(buyer_id);
CREATE INDEX IF NOT EXISTS idx_theme_purchases_theme ON theme_purchases(theme_id);
CREATE INDEX IF NOT EXISTS idx_orders_buyer ON marketplace_orders(buyer_id);
CREATE INDEX IF NOT EXISTS idx_orders_status ON marketplace_orders(status);
CREATE INDEX IF NOT EXISTS idx_commissions_designer ON marketplace_commissions(designer_id);
CREATE INDEX IF NOT EXISTS idx_payouts_designer ON seller_payouts(designer_id);
CREATE INDEX IF NOT EXISTS idx_payouts_status ON seller_payouts(status);
CREATE INDEX IF NOT EXISTS idx_notifications_user ON notifications(user_id);
CREATE INDEX IF NOT EXISTS idx_notifications_unread ON notifications(user_id, is_read);
CREATE INDEX IF NOT EXISTS idx_settings_user ON portfolio_theme_settings(user_id);

-- ============================================================================
-- 9) RLS — تفعيل + سياسات
-- ============================================================================
ALTER TABLE theme_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE designer_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE themes ENABLE ROW LEVEL SECURITY;
ALTER TABLE theme_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE theme_assets ENABLE ROW LEVEL SECURITY;
ALTER TABLE theme_submissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE portfolio_theme_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE marketplace_orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE payment_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE theme_purchases ENABLE ROW LEVEL SECURITY;
ALTER TABLE theme_licenses ENABLE ROW LEVEL SECURITY;
ALTER TABLE marketplace_commissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE seller_balances ENABLE ROW LEVEL SECURITY;
ALTER TABLE seller_payouts ENABLE ROW LEVEL SECURITY;
ALTER TABLE theme_audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE marketplace_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE notifications ENABLE ROW LEVEL SECURITY;

-- التصنيفات: قراءة عامة
DROP POLICY IF EXISTS "categories_public_read" ON theme_categories;
CREATE POLICY "categories_public_read" ON theme_categories
    FOR SELECT USING (is_active = TRUE);

-- ملف المصمم: قراءة عامة للنشطين
DROP POLICY IF EXISTS "designer_public_read" ON designer_profiles;
CREATE POLICY "designer_public_read" ON designer_profiles
    FOR SELECT USING (is_active = TRUE);

-- ملف المصمم: إنشاء/تعديل مالكه فقط
DROP POLICY IF EXISTS "designer_self_insert" ON designer_profiles;
CREATE POLICY "designer_self_insert" ON designer_profiles
    FOR INSERT WITH CHECK (developer_id = auth.uid());

DROP POLICY IF EXISTS "designer_self_update" ON designer_profiles;
CREATE POLICY "designer_self_update" ON designer_profiles
    FOR UPDATE USING (developer_id = auth.uid());

-- القوالب: قراءة المنشورة للجميع + كل حقول مصممها لمصممها
DROP POLICY IF EXISTS "themes_public_read" ON themes;
CREATE POLICY "themes_public_read" ON themes
    FOR SELECT USING (
        status = 'published'
        OR designer_id IN (SELECT id FROM designer_profiles WHERE developer_id = auth.uid())
    );

DROP POLICY IF EXISTS "themes_designer_insert" ON themes;
CREATE POLICY "themes_designer_insert" ON themes
    FOR INSERT WITH CHECK (
        designer_id IN (SELECT id FROM designer_profiles WHERE developer_id = auth.uid())
    );

DROP POLICY IF EXISTS "themes_designer_update" ON themes;
CREATE POLICY "themes_designer_update" ON themes
    FOR UPDATE USING (
        designer_id IN (SELECT id FROM designer_profiles WHERE developer_id = auth.uid())
        AND status IN ('draft','submitted','rejected')   -- لا تعديل بعد النشر إلا عبر مراجعة
    );

-- الإصدارات: قراءة مع القالب، وكتابة لمصمم القالب فقط
DROP POLICY IF EXISTS "versions_read" ON theme_versions;
CREATE POLICY "versions_read" ON theme_versions
    FOR SELECT USING (
        EXISTS (SELECT 1 FROM themes t WHERE t.id = theme_id AND t.status = 'published')
        OR EXISTS (SELECT 1 FROM themes t
                    JOIN designer_profiles dp ON dp.id = t.designer_id
                    WHERE t.id = theme_id AND dp.developer_id = auth.uid())
    );

DROP POLICY IF EXISTS "versions_designer_write" ON theme_versions;
CREATE POLICY "versions_designer_write" ON theme_versions
    FOR INSERT WITH CHECK (
        EXISTS (SELECT 1 FROM themes t
                JOIN designer_profiles dp ON dp.id = t.designer_id
                WHERE t.id = theme_id AND dp.developer_id = auth.uid())
    );

-- الأصول: وفق سياسة القالب الأم
DROP POLICY IF EXISTS "assets_read" ON theme_assets;
CREATE POLICY "assets_read" ON theme_assets
    FOR SELECT USING (
        EXISTS (SELECT 1 FROM themes t WHERE t.id = theme_id AND t.status = 'published')
        OR EXISTS (SELECT 1 FROM themes t
                    JOIN designer_profiles dp ON dp.id = t.designer_id
                    WHERE t.id = theme_id AND dp.developer_id = auth.uid())
    );

-- إعدادات تصميم المستخدم: مالكها فقط (قراءة وكتابة)
DROP POLICY IF EXISTS "settings_owner_all" ON portfolio_theme_settings;
CREATE POLICY "settings_owner_all" ON portfolio_theme_settings
    FOR ALL USING (user_id = auth.uid())
    WITH CHECK (user_id = auth.uid());

-- الطلبات: المشتري يرى طلباته فقط — الإنشاء والإتمام عبر الخادم
DROP POLICY IF EXISTS "orders_buyer_read" ON marketplace_orders;
CREATE POLICY "orders_buyer_read" ON marketplace_orders
    FOR SELECT USING (buyer_id = auth.uid());

-- أحداث الدفع: لا وصول من المتصفح إطلاقاً (الخادم فقط عبر service key)
-- (لا سياسة SELECT = رفض الجميع افتراضياً)

-- المشتريات: المشتري يرى مشترياته — الإنشاء عبر webhook الخادم فقط
DROP POLICY IF EXISTS "purchases_buyer_read" ON theme_purchases;
CREATE POLICY "purchases_buyer_read" ON theme_purchases
    FOR SELECT USING (buyer_id = auth.uid());

-- التراخيص: حامل الترخيص يقرأ ترخيصه فقط
DROP POLICY IF EXISTS "licenses_buyer_read" ON theme_licenses;
CREATE POLICY "licenses_buyer_read" ON theme_licenses
    FOR SELECT USING (
        EXISTS (SELECT 1 FROM theme_purchases p
                WHERE p.id = purchase_id AND p.buyer_id = auth.uid())
    );

-- العمولات: المصمم يقرأ عمولاته فقط
DROP POLICY IF EXISTS "commissions_designer_read" ON marketplace_commissions;
CREATE POLICY "commissions_designer_read" ON marketplace_commissions
    FOR SELECT USING (
        designer_id IN (SELECT id FROM designer_profiles WHERE developer_id = auth.uid())
    );

-- رصيد المصمم: صاحبه فقط يقرأه — التعديل عبر دوال الخادم حصراً
DROP POLICY IF EXISTS "balances_owner_read" ON seller_balances;
CREATE POLICY "balances_owner_read" ON seller_balances
    FOR SELECT USING (
        designer_id IN (SELECT id FROM designer_profiles WHERE developer_id = auth.uid())
    );

-- السحوبات: المصمم يقرأ طلباته وينشئ طلبات سحب (بحدود رصيده الفعلية)
DROP POLICY IF EXISTS "payouts_designer_read" ON seller_payouts;
CREATE POLICY "payouts_designer_read" ON seller_payouts
    FOR SELECT USING (
        designer_id IN (SELECT id FROM designer_profiles WHERE developer_id = auth.uid())
    );

DROP POLICY IF EXISTS "payouts_designer_insert" ON seller_payouts;
CREATE POLICY "payouts_designer_insert" ON seller_payouts
    FOR INSERT WITH CHECK (
        designer_id IN (SELECT id FROM designer_profiles WHERE developer_id = auth.uid())
        AND amount <= (SELECT COALESCE(available, 0) FROM seller_balances
                       WHERE designer_id = seller_payouts.designer_id)
    );

-- الإعدادات العامة للسوق: قراءة عامة (نسبة العمولة شفافة)
DROP POLICY IF EXISTS "mkt_settings_public_read" ON marketplace_settings;
CREATE POLICY "mkt_settings_public_read" ON marketplace_settings
    FOR SELECT USING (TRUE);

-- الإشعارات: مستلمها يقرأها ويعلّمها مقروءة
DROP POLICY IF EXISTS "notifications_owner_read" ON notifications;
CREATE POLICY "notifications_owner_read" ON notifications
    FOR SELECT USING (user_id = auth.uid());

DROP POLICY IF EXISTS "notifications_owner_update" ON notifications;
CREATE POLICY "notifications_owner_update" ON notifications
    FOR UPDATE USING (user_id = auth.uid());

-- التدقيق والمراجعات وطلبات التسليم: قراءة عبر الخادم فقط (بلا سياسات متصفح)

-- ============================================================================
-- ملاحظة تشغيلية: عمليات الإدارة (review/commission/payout) تعمل عبر
-- بوابة الخادم (server/) بمفاتيح الخدمة، وبالتالي لا تحتاج سياسات RLS
-- للمتصفح — الحماية الفعلية: auth.uid() للمالك + is_admin في الخادم.
-- ============================================================================
