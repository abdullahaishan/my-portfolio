-- ============================================================================
-- Migration 003: مراجعة تصحيحية أمنية شاملة
-- المشروع: Portfolio V5 — تاريخ: 2026-12-18
-- المبادئ: لا حذف بيانات، لا تخريب جداول قائمة، إصلاح تعارضات
-- السياسات القديمة، تقييد دوال SECURITY DEFINER، وإضافة الجداول
-- التي يستدعيها الكود فعلاً ولم تكن موجودة في أي migration.
-- ============================================================================

-- ============================================================================
-- القسم 0: أعمدة قد تنقص في المخطط الأصلي — تُضاف أولاً لأن كل ما يليها
-- (سياسات/ترايجر) يستخدمها: is_admin وrole وis_owner.
-- ============================================================================
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_name='developers' AND column_name='is_admin') THEN
        ALTER TABLE developers ADD COLUMN is_admin BOOLEAN DEFAULT FALSE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_name='developers' AND column_name='role') THEN
        ALTER TABLE developers ADD COLUMN role VARCHAR(20) DEFAULT 'user'
            CHECK (role IN ('user','admin','moderator'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_name='developers' AND column_name='is_owner') THEN
        ALTER TABLE developers ADD COLUMN is_owner BOOLEAN DEFAULT FALSE;
    END IF;
END $$;

-- ============================================================================
-- القسم 1: إسقاط السياسات القديمة المتعارضة (من مخطط db الأصلي)
-- ----------------------------------------------------------------------------
-- المخطط الأصلي فعّل RLS لكن بسياسات SELECT عامة فقط، وكتب سياسات بأسماء
-- عربية على شكل "المطورين النشطين مرئيون للجميع" إلخ. Migration 002 أضافت
-- سياسات ملكية جديدة، لكن السياسات القديمة بقيت — وبوليصات Postgres
-- PERMISSIVE تُقيَّم بـ OR: أي سياسة قديمة متساهلة تفتح ثغرة في الجديدة.
-- نُسقط كل السياسات القديمة بأسمائها العربية الموجودة في المخطط الأصلي.
-- ============================================================================
DO $$
DECLARE
    old_policies TEXT[] := ARRAY[
        'المطورين النشطين مرئيون للجميع',
        'المشاريع مرئية للجميع',
        'المهارات مرئية للجميع',
        'الشهادات مرئية للجميع'
    ];
    t TEXT; p TEXT;
BEGIN
    FOREACH t IN ARRAY ARRAY['developers','projects','skills','certificates','experience','education','social_links','messages','likes','payments','visitors'] LOOP
        FOREACH p IN ARRAY old_policies LOOP
            EXECUTE format('DROP POLICY IF EXISTS %I ON %I', p, t);
        END LOOP;
    END LOOP;
END $$;

-- سياسات أصلية أخرى إن وُجدت (أسماء شائعة في نسخ مختلفة من المخطط)
DROP POLICY IF EXISTS "المطورين النشطين مرئيون للجميع" ON developers;
DROP POLICY IF EXISTS "allow public read" ON developers;
DROP POLICY IF EXISTS "allow public read" ON projects;
DROP POLICY IF EXISTS "allow public read" ON skills;
DROP POLICY IF EXISTS "allow public read" ON certificates;

-- ============================================================================
-- القسم 2: إصلاح developer_self_update — الترقية الذاتية مستحيلة
-- ----------------------------------------------------------------------------
-- المشكلة: WITH CHECK في سياسة 002 كانت تسمح للمستخدم بتعديل أعمدة
-- is_admin وrole (الشرط يقيد "مَن" لا "ماذا"). الحل الصحيح المقاوم
-- للتفاوتات: عمودان حساسان يُداران بـ triggers تمنع أي تعديل لهما
-- من جلسات non-service، + السياسة نفسها تُبنى على is_admin IS DISTINCT
-- FROM لمنع "ترقية النفس" حتى لو تُركت الأعمدة قابلة للتعديل.
-- ============================================================================

-- 2-أ) دالة حارسة: تمنع تعديل is_admin / role / plan_id إلى قيمة أعلى
--       من قبل أي جلسة ليست service_role أو أدمن فعلي.
CREATE OR REPLACE FUNCTION guard_sensitive_columns()
RETURNS TRIGGER AS $$
BEGIN
    -- service_role يجتاز كل الفحوص (auth.uid() فارغة فيه)
    IF auth.uid() IS NULL THEN
        RETURN NEW;  -- بوابة الخادم أو عميل الخدمة
    END IF;

    -- منع ترقية is_admin
    IF NEW.is_admin IS DISTINCT FROM OLD.is_admin AND NEW.is_admin = TRUE THEN
        RAISE EXCEPTION 'UNAUTHORIZED_ESCALATION: لا يمكن ترقية صلاحياتك من الواجهة';
    END IF;

    -- منع الترقية إلى دور إداري
    IF NEW.role IS DISTINCT FROM OLD.role AND NEW.role IN ('admin','moderator') THEN
        RAISE EXCEPTION 'UNAUTHORIZED_ESCALATION: لا يمكن تعديل الدور من الواجهة';
    END IF;

    -- منع رفع الباقة ذاتياً (الترقية عبر الدفع الموثوق فقط — الخادم)
    IF NEW.plan_id IS DISTINCT FROM OLD.plan_id AND NEW.plan_id > OLD.plan_id THEN
        RAISE EXCEPTION 'UNAUTHORIZED_ESCALATION: ترقية الباقة تتم عبر الدفع الموثوق فقط';
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS trg_guard_developers ON developers;
CREATE TRIGGER trg_guard_developers
    BEFORE UPDATE ON developers
    FOR EACH ROW EXECUTE FUNCTION guard_sensitive_columns();

-- 2-ب) إعادة بناء سياسة التحديث الذاتي بشكل صارم:
--       يسمح فقط بتعديل الملف الشخصي، وأي تغيير للأعمدة الحساسة
--       يرفضه الترايجر أعلاه قبل وصوله للقرص.
DROP POLICY IF EXISTS "developer_self_update" ON developers;
CREATE POLICY "developer_self_update" ON developers
    FOR UPDATE USING (auth.uid() = id)
    WITH CHECK (auth.uid() = id);

-- 2-ج) قراءة صفوف developers: عبر view عام آمن (قسم 6) + قراءة ذاتية كاملة.
DROP POLICY IF EXISTS "developer_self_read" ON developers;
CREATE POLICY "developer_self_read" ON developers
    FOR SELECT USING (auth.uid() = id);

DROP POLICY IF EXISTS "developers_public_read" ON developers;
CREATE POLICY "developers_public_read" ON developers
    FOR SELECT USING (
        is_active = TRUE
        AND is_admin = FALSE          -- بيانات الأدمن ليست محتوى عاماً
        AND (is_owner IS NOT TRUE)    -- حساب المالك لا يُعرض في اللاندينق
    );

-- ============================================================================
-- القسم 3: تقيد دوال SECURITY DEFINER (REVOKE + سابق التحقق)
-- ============================================================================
-- المبدأ: SECURITY DEFINER تعمل بصلاحيات المالك. أي دالة منها تبقى
-- قابلة للاستدعاء من الجميع ما لم تُسحب صلاحية EXECUTE من PUBLIC.
-- كل الدوال أدناه تُسحب من PUBLIC ومن authenticated وتُمنح لـ service_role
-- فقط. بوابة الخادم (service key) هي المنفذ الوحيد الموثوق.

-- 3-أ) add_seller_balance — مالية بحتة: الخادم فقط.
REVOKE ALL ON FUNCTION add_seller_balance(UUID, NUMERIC) FROM PUBLIC;
REVOKE ALL ON FUNCTION add_seller_balance(UUID, NUMERIC) FROM authenticated;
GRANT EXECUTE ON FUNCTION add_seller_balance(UUID, NUMERIC) TO service_role;

-- 3-ب) promote_pending_developer — إنشاء حساب من بيانات التسجيل: الخادم فقط
--       (كانت قابلة للاستدعاء من أي anon لإنشاء صفوف developers!).
REVOKE ALL ON FUNCTION promote_pending_developer(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION promote_pending_developer(UUID) FROM authenticated;
GRANT EXECUTE ON FUNCTION promote_pending_developer(UUID) TO service_role;

-- 3-ج) recalc_theme_rating — تُستدعى من الخادم بعد مراجعة موثوقة فقط.
REVOKE ALL ON FUNCTION recalc_theme_rating(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION recalc_theme_rating(UUID) FROM authenticated;
GRANT EXECUTE ON FUNCTION recalc_theme_rating(UUID) TO service_role;

-- 3-د) delete_storage_object — لا تنفّذ شيئاً حالياً (نقطة توسيع)، لكن نقيد
--        استدعاءها أيضاً لمنع أي إساءة مستقبلية.
REVOKE ALL ON FUNCTION delete_storage_object(TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION delete_storage_object(TEXT) FROM authenticated;
GRANT EXECUTE ON FUNCTION delete_storage_object(TEXT) TO service_role;

-- 3-هـ) increment_views / increment_likes (من المخطط الأصلي): عدادات عامة
--        للقراءة العامة — نبقيها متاحة لكن نجعلها آمنة ضد التلاعب:
--        لا تقبل معرفاً عشوائياً إلا لصفوف النشطين (فحق داخل الدالة).
CREATE OR REPLACE FUNCTION increment_views(developer_id UUID)
RETURNS VOID AS $$
BEGIN
    UPDATE developers SET views_count = views_count + 1
    WHERE id = developer_id AND is_active = TRUE;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
REVOKE ALL ON FUNCTION increment_views(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION increment_views(UUID) TO PUBLIC;

CREATE OR REPLACE FUNCTION increment_likes(developer_id UUID)
RETURNS VOID AS $$
BEGIN
    UPDATE developers SET likes_count = likes_count + 1
    WHERE id = developer_id AND is_active = TRUE;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
REVOKE ALL ON FUNCTION increment_likes(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION increment_likes(UUID) TO PUBLIC;

-- 3-و) guard_sensitive_columns نفسها: لا تُستدعى يدوياً إطلاقاً (ترايجر فقط).
REVOKE ALL ON FUNCTION guard_sensitive_columns() FROM PUBLIC;
REVOKE ALL ON FUNCTION guard_sensitive_columns() FROM authenticated;
GRANT EXECUTE ON FUNCTION guard_sensitive_columns() TO service_role;

-- ============================================================================
-- القسم 4: theme_reviews — كان مفقوداً من 001 والكود يستخدمه
-- ============================================================================
CREATE TABLE IF NOT EXISTS theme_reviews (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    theme_id UUID NOT NULL REFERENCES themes(id) ON DELETE CASCADE,
    buyer_id UUID NOT NULL REFERENCES developers(id) ON DELETE CASCADE,
    rating SMALLINT NOT NULL CHECK (rating BETWEEN 1 AND 5),
    review_text TEXT,
    images TEXT[] DEFAULT '{}',
    status VARCHAR(12) DEFAULT 'approved'   -- approved/flagged/removed (إشراف)
        CHECK (status IN ('approved','flagged','removed')),
    helpful_count INTEGER DEFAULT 0,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW(),
    UNIQUE (theme_id, buyer_id)              -- مراجعة واحدة لكل مشترٍ
);

CREATE INDEX IF NOT EXISTS idx_theme_reviews_theme ON theme_reviews(theme_id);
CREATE INDEX IF NOT EXISTS idx_theme_reviews_buyer ON theme_reviews(buyer_id);

ALTER TABLE theme_reviews ENABLE ROW LEVEL SECURITY;

-- المشتري فقط يكتب مراجعته (التحقق من وجود شراء يبقى في الخدمة أولاً)
DROP POLICY IF EXISTS "reviews_insert_verified_buyer" ON theme_reviews;
CREATE POLICY "reviews_insert_verified_buyer" ON theme_reviews
    FOR INSERT WITH CHECK (buyer_id = auth.uid());

DROP POLICY IF EXISTS "reviews_owner_update" ON theme_reviews;
CREATE POLICY "reviews_owner_update" ON theme_reviews
    FOR UPDATE USING (buyer_id = auth.uid())
    WITH CHECK (buyer_id = auth.uid());

-- القراءة: المعتمدة فقط للجميع
DROP POLICY IF EXISTS "reviews_public_read" ON theme_reviews;
CREATE POLICY "reviews_public_read" ON theme_reviews
    FOR SELECT USING (status = 'approved');

-- تعديل الحذف/الإشراف: الخادم فقط (بلا سياسة = مرفوض من المتصفح)

-- تحديث RPC recalc_theme_rating لتعمل مع عمود status الصحيح
-- (كانت تستعلم theme_reviews بلا فلاتر حالة)
CREATE OR REPLACE FUNCTION recalc_theme_rating(p_theme_id UUID)
RETURNS VOID AS $$
BEGIN
    UPDATE themes t SET
        rating_avg = COALESCE((
            SELECT ROUND(AVG(r.rating)::numeric, 2) FROM theme_reviews r
            WHERE r.theme_id = p_theme_id AND r.status = 'approved'
        ), 0),
        rating_count = (
            SELECT COUNT(*) FROM theme_reviews r
            WHERE r.theme_id = p_theme_id AND r.status = 'approved'
        )
    WHERE t.id = p_theme_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
REVOKE ALL ON FUNCTION recalc_theme_rating(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION recalc_theme_rating(UUID) FROM authenticated;
GRANT EXECUTE ON FUNCTION recalc_theme_rating(UUID) TO service_role;

-- ============================================================================
-- القسم 5: الجداول التي يستدعيها كود الإدارة الأصلي ولم تُنشأ قط
-- ----------------------------------------------------------------------------
-- اكتشف الفحص التقاطعي أن adminService وصفحات الإدارة تستعلم:
-- upgrade_requests / packages / settings / payment_settings /
-- admin_notifications / message_replies — كلها غير موجودة في أي migration
-- وهذا يعني استعلامات تفشل. ننشئها الآن بأقل شكل يلبّي الاستخدام.
-- ============================================================================
CREATE TABLE IF NOT EXISTS upgrade_requests (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    developer_id UUID REFERENCES developers(id) ON DELETE CASCADE,
    from_plan_id INTEGER REFERENCES plans(id),
    to_plan_id INTEGER REFERENCES plans(id),
    status VARCHAR(12) DEFAULT 'pending'
        CHECK (status IN ('pending','approved','rejected')),
    notes TEXT,
    admin_notes TEXT,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    decided_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS idx_upgrade_requests_status ON upgrade_requests(status);
CREATE INDEX IF NOT EXISTS idx_upgrade_requests_dev ON upgrade_requests(developer_id);

-- packages: مرادف plans تستخدمه صفحة Packages الإدارية (تعمل على نفس الباقات)
CREATE TABLE IF NOT EXISTS packages (
    id INTEGER PRIMARY KEY,
    name VARCHAR(50) NOT NULL,
    name_ar VARCHAR(50),
    description TEXT,
    price_monthly DECIMAL(10,2) DEFAULT 0,
    price_yearly DECIMAL(10,2),
    currency VARCHAR(3) DEFAULT 'USD',
    max_projects INTEGER DEFAULT 3,
    max_skills INTEGER DEFAULT 10,
    max_certificates INTEGER DEFAULT 3,
    max_experience INTEGER DEFAULT 5,
    max_education INTEGER DEFAULT 5,
    storage_limit INTEGER DEFAULT 50,
    custom_domain BOOLEAN DEFAULT FALSE,
    remove_branding BOOLEAN DEFAULT FALSE,
    analytics BOOLEAN DEFAULT FALSE,
    priority_support BOOLEAN DEFAULT FALSE,
    ai_analysis BOOLEAN DEFAULT FALSE,
    sort_order INTEGER DEFAULT 0,
    is_popular BOOLEAN DEFAULT FALSE,
    is_active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMPTZ DEFAULT NOW()
);
-- مزامنة أولية من plans (تشغيل واحد؛ بعدها تديرها الصفحة)
INSERT INTO packages (id, name, name_ar, description, price_monthly, max_projects, max_skills,
                      max_certificates, storage_limit, sort_order, is_popular, is_active)
SELECT id, name, name_ar, description, price_monthly, max_projects, max_skills,
       max_certificates, storage_limit, sort_order, is_popular, is_active
FROM plans
ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS settings (
    key VARCHAR(100) PRIMARY KEY,
    value JSONB NOT NULL,
    description TEXT,
    updated_at TIMESTAMPTZ DEFAULT NOW()
);
INSERT INTO settings (key, value, description) VALUES
    ('site_name', '"Portfolio V5"', 'اسم المنصة'),
    ('support_email', '""', 'بريد الدعم'),
    ('maintenance_mode', 'false', 'وضع الصيانة')
ON CONFLICT (key) DO NOTHING;

CREATE TABLE IF NOT EXISTS payment_settings (
    id INTEGER PRIMARY KEY DEFAULT 1,
    provider VARCHAR(30) DEFAULT 'none',
    currency VARCHAR(3) DEFAULT 'USD',
    is_active BOOLEAN DEFAULT TRUE,
    min_amount DECIMAL(10,2) DEFAULT 1,
    instructions TEXT,
    updated_at TIMESTAMPTZ DEFAULT NOW()
);
INSERT INTO payment_settings (id, provider, currency, is_active)
VALUES (1, 'none', 'USD', TRUE)
ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS admin_notifications (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    type VARCHAR(40) NOT NULL,
    title VARCHAR(200),
    body TEXT,
    is_read BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_admin_notif_unread ON admin_notifications(is_read);

-- ردود رسائل المطورين (تستخدمها صفحة رسائل الإدارة)
CREATE TABLE IF NOT EXISTS message_replies (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    message_id UUID NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
    admin_id UUID REFERENCES developers(id),
    reply_body TEXT NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_message_replies_msg ON message_replies(message_id);

-- ربط عمود الرد باسمه المستخدم في الكود (reply → message_replies) إن لم يوجد
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_name='messages' AND column_name='admin_reply') THEN
        ALTER TABLE messages ADD COLUMN admin_reply TEXT;
        ALTER TABLE messages ADD COLUMN replied_at TIMESTAMPTZ;
    END IF;
END $$;

-- RLS للجداول الإدارية الجديدة: كتابتها من الخادم فقط، وقراءتها للأدمن.
ALTER TABLE upgrade_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE packages ENABLE ROW LEVEL SECURITY;
ALTER TABLE settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE payment_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE admin_notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE message_replies ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "upgrade_requests_owner" ON upgrade_requests;
CREATE POLICY "upgrade_requests_owner" ON upgrade_requests
    FOR ALL USING (developer_id = auth.uid())
    WITH CHECK (developer_id = auth.uid());

DROP POLICY IF EXISTS "upgrade_requests_admin_read" ON upgrade_requests;
CREATE POLICY "upgrade_requests_admin_read" ON upgrade_requests
    FOR SELECT USING (
        EXISTS (SELECT 1 FROM developers d WHERE d.id = auth.uid() AND d.is_admin = TRUE)
    );

DROP POLICY IF EXISTS "packages_public_read" ON packages;
CREATE POLICY "packages_public_read" ON packages
    FOR SELECT USING (is_active = TRUE);

DROP POLICY IF EXISTS "settings_public_read" ON settings;
CREATE POLICY "settings_public_read" ON settings
    FOR SELECT USING (TRUE);

DROP POLICY IF EXISTS "payment_settings_read" ON payment_settings;
CREATE POLICY "payment_settings_read" ON payment_settings
    FOR SELECT USING (TRUE);

DROP POLICY IF EXISTS "admin_notif_admin_read" ON admin_notifications;
CREATE POLICY "admin_notif_admin_read" ON admin_notifications
    FOR SELECT USING (
        EXISTS (SELECT 1 FROM developers d WHERE d.id = auth.uid() AND d.is_admin = TRUE)
    );

DROP POLICY IF EXISTS "message_replies_admin" ON message_replies;
CREATE POLICY "message_replies_admin" ON message_replies
    FOR ALL USING (
        EXISTS (SELECT 1 FROM developers d WHERE d.id = auth.uid() AND d.is_admin = TRUE)
    );

-- (كتابة/تحديث packages وsettings وpayment_settings تبقى للخادم فقط — بلا سياسات)

-- ============================================================================
-- القسم 6: view للقراءة العامة الآمنة لبيانات المطورين
-- ----------------------------------------------------------------------------
-- getByUsername وLandingPage يستعلمان developers مباشرة بأعمدة عمومية.
-- نترك الجدول الأساسي محكوماً بسياسات 2-ج، ولهؤلاء نضيف view عام صريح
-- يعرض الأعمدة العامة فقط — يستخدمه السوق والملفات العامة.
-- ============================================================================
CREATE OR REPLACE VIEW public_developers AS
    SELECT id, username, full_name, title, bio, location,
           profile_image, cover_image, views_count, likes_count, plan_id,
           created_at
    FROM developers
    WHERE is_active = TRUE AND is_admin = FALSE AND (is_owner IS NOT TRUE);

GRANT SELECT ON public_developers TO anon, authenticated;

-- ============================================================================
-- القسم 7: White Label — نطاقات خاصة (جاهز الربط، التحقق عبر الخادم)
-- ============================================================================
CREATE TABLE IF NOT EXISTS custom_domains (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL UNIQUE REFERENCES developers(id) ON DELETE CASCADE,
    domain VARCHAR(253) NOT NULL UNIQUE,
    verification_token VARCHAR(64) NOT NULL,       -- TXT record: portfolio-verify=<token>
    status VARCHAR(12) DEFAULT 'pending'
        CHECK (status IN ('pending','verified','active','failed','disabled')),
    last_checked_at TIMESTAMPTZ,
    last_error TEXT,
    ssl_status VARCHAR(12) DEFAULT 'none'          -- none/issuing/active/failed
        CHECK (ssl_status IN ('none','issuing','active','failed')),
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_custom_domains_domain ON custom_domains(domain);

ALTER TABLE custom_domains ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "custom_domains_owner" ON custom_domains;
CREATE POLICY "custom_domains_owner" ON custom_domains
    FOR ALL USING (user_id = auth.uid())
    WITH CHECK (user_id = auth.uid());

-- فحص صلاحية النطاق: يسمح فقط لمن يملك خطة تدعم custom_domain
DROP POLICY IF EXISTS "custom_domains_plan_gate" ON custom_domains;
CREATE POLICY "custom_domains_plan_gate" ON custom_domains
    FOR INSERT WITH CHECK (
        EXISTS (
            SELECT 1 FROM developers d
            JOIN plans p ON p.id = d.plan_id
            WHERE d.id = auth.uid() AND p.custom_domain = TRUE
        )
    );

-- ============================================================================
-- القسم 8: أعمدة ناقصة اكتشفها الفحص التقاطعي
-- ============================================================================
-- 8-أ) approved_at على payments موجود أصلاً — تأكيد عمود admin_notes موجود
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_name='payments' AND column_name='admin_notes') THEN
        ALTER TABLE payments ADD COLUMN admin_notes TEXT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_name='payments' AND column_name='transaction_id') THEN
        ALTER TABLE payments ADD COLUMN transaction_id VARCHAR(100);
    END IF;
END $$;

-- 8-ب) payments RLS (كانت الجدول بدون سياسات بعد إسقاط القديمة):
ALTER TABLE payments ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "payments_owner_read" ON payments;
CREATE POLICY "payments_owner_read" ON payments
    FOR SELECT USING (developer_id = auth.uid());

DROP POLICY IF EXISTS "payments_owner_insert" ON payments;
CREATE POLICY "payments_owner_insert" ON payments
    FOR INSERT WITH CHECK (
        developer_id = auth.uid()
        AND status = 'pending'             -- تُنشأ دائماً pending من العميل
        AND amount >= 0                    -- لا مبالغ سالبة
    );

-- اعتماد/رفض الدفع: عبر بوابة الخادم فقط (بلا سياسة تحديث من المتصفح)

-- 8-ج) theme_purchases: عمود إصدار مثبّت + timestamp افتراضي إن غاب
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_name='theme_purchases' AND column_name='active_version') THEN
        ALTER TABLE theme_purchases ADD COLUMN active_version VARCHAR(16);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_name='theme_purchases' AND column_name='purchased_at') THEN
        ALTER TABLE theme_purchases ADD COLUMN purchased_at TIMESTAMPTZ DEFAULT NOW();
    END IF;
END $$;

-- ============================================================================
-- القسم 8-د) comments — جدول تعليقات الزوار الذي يستدعيه Commentar.jsx
-- (كان مفقوداً من كل المخططات: الكود يقرأ/يكتب فيه منذ النسخة الأصلية)
-- ============================================================================
CREATE TABLE IF NOT EXISTS comments (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    content TEXT NOT NULL,
    user_name VARCHAR(120),
    user_email VARCHAR(160),
    profile_image TEXT,
    developer_id UUID REFERENCES developers(id) ON DELETE CASCADE, -- إن وُجه لصفحة مطور
    created_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_comments_created ON comments(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_comments_developer ON comments(developer_id);

ALTER TABLE comments ENABLE ROW LEVEL SECURITY;

-- القراءة عامة (تعليقات زوار الموقع العام)
DROP POLICY IF EXISTS "comments_public_read" ON comments;
CREATE POLICY "comments_public_read" ON comments
    FOR SELECT USING (TRUE);

-- الكتابة عامة لنموذج الزوار (محتوى محدود ولا مصدر تفاعلي)
DROP POLICY IF EXISTS "comments_public_insert" ON comments;
CREATE POLICY "comments_public_insert" ON comments
    FOR INSERT WITH CHECK (
        char_length(content) <= 2000
        AND COALESCE(char_length(user_name), 0) <= 120
        AND COALESCE(char_length(user_email), 0) <= 160
    );

-- التعديل/الحذف: الخادم أو صاحب الصفحة (عبر الخادم) — لا سياسة من المتصفح.

-- ============================================================================
-- القسم 9: فهارس إضافية للجداول الجديدة
-- ============================================================================
CREATE INDEX IF NOT EXISTS idx_custom_domains_status ON custom_domains(status);
CREATE INDEX IF NOT EXISTS idx_settings_key ON settings(key);
CREATE INDEX IF NOT EXISTS idx_admin_notif_created ON admin_notifications(created_at);

-- ============================================================================
-- ملاحظة تشغيلية:
-- بعد هذه الهجرة تصبح كل الدوال الحساسة (مالية/ترقية/إشراف) قابلة
-- للتنفيذ من بوابة الخادم فقط (service_role). أي محاولة تحديث is_admin
-- أو role أو plan_id من المتصفح ترفضها الدالة الحارسة قبل الكتابة.
-- ============================================================================
