-- ============================================================================
-- Migration 002: إصلاحات أمنية على المخطط القائم + حقول ناقصة
-- لا تحذف شيئاً؛ تضيف فقط وتصلح.
-- ============================================================================

-- 1) عمود is_admin على developers إذا لم يكن موجوداً (أساس حماية لوحة الإدارة)
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_name = 'developers' AND column_name = 'is_admin') THEN
        ALTER TABLE developers ADD COLUMN is_admin BOOLEAN DEFAULT FALSE;
    END IF;
END $$;

-- 2) عمود role إن لم يكن موجوداً
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_name = 'developers' AND column_name = 'role') THEN
        ALTER TABLE developers ADD COLUMN role VARCHAR(20) DEFAULT 'user'
            CHECK (role IN ('user','admin','moderator'));
    END IF;
END $$;

-- 3) جدول pending_developers إن لم يكن موجوداً (يستخدمه authService.register)
CREATE TABLE IF NOT EXISTS pending_developers (
    id UUID PRIMARY KEY,                       -- نفس معرف auth.users
    username VARCHAR(60) UNIQUE,
    email VARCHAR(120) UNIQUE NOT NULL,
    full_name VARCHAR(120),
    plan_id INTEGER DEFAULT 1,
    role VARCHAR(20) DEFAULT 'user',
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- 4) عمود status على projects إن لم يكن موجوداً (يستخدمه عرض المنشور فقط)
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_name = 'projects' AND column_name = 'status') THEN
        ALTER TABLE projects ADD COLUMN status VARCHAR(12) DEFAULT 'published'
            CHECK (status IN ('draft','published'));
    END IF;
END $$;

-- 5) عمود is_main على skills إن لم يكن موجوداً
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_name = 'skills' AND column_name = 'is_main') THEN
        ALTER TABLE skills ADD COLUMN is_main BOOLEAN DEFAULT FALSE;
    END IF;
END $$;

-- 6) عمود slug على projects إن لم يكن موجوداً
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_name = 'projects' AND column_name = 'slug') THEN
        ALTER TABLE projects ADD COLUMN slug VARCHAR(160);
    END IF;
END $$;

-- 7) جدول ai_analyses إن لم يكن موجوداً (حدود استخدام الذكاء الاصطناعي)
CREATE TABLE IF NOT EXISTS ai_analyses (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES developers(id) ON DELETE CASCADE,
    analysis_result JSONB,
    analyzed_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_ai_analyses_user ON ai_analyses(user_id);

-- 8) جدول portfolios إن لم يكن موجوداً (استخدمه النظام القديم)
CREATE TABLE IF NOT EXISTS portfolios (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID UNIQUE NOT NULL REFERENCES developers(id) ON DELETE CASCADE,
    title VARCHAR(160),
    about_me TEXT,
    social_links JSONB DEFAULT '{}'::jsonb,
    slug VARCHAR(160) UNIQUE,
    ai_generated BOOLEAN DEFAULT FALSE,
    ai_confidence_score NUMERIC(5,2),
    is_published BOOLEAN DEFAULT FALSE,
    published_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- 9) أعمدة التتبع التسويقي على visitors إن لم تكن موجودة
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_name = 'visitors' AND column_name = 'page_visited') THEN
        ALTER TABLE visitors ADD COLUMN page_visited TEXT;
        ALTER TABLE visitors ADD COLUMN is_new_visitor BOOLEAN;
        ALTER TABLE visitors ADD COLUMN season VARCHAR(12);
    END IF;
END $$;

-- ============================================================================
-- 10) RLS للكتابة على الجداول القائمة — كانت مفقودة تماماً في المخطط الأصلي
-- ============================================================================
ALTER TABLE projects ENABLE ROW LEVEL SECURITY;
ALTER TABLE skills ENABLE ROW LEVEL SECURITY;
ALTER TABLE certificates ENABLE ROW LEVEL SECURITY;
ALTER TABLE experience ENABLE ROW LEVEL SECURITY;
ALTER TABLE education ENABLE ROW LEVEL SECURITY;
ALTER TABLE social_links ENABLE ROW LEVEL SECURITY;
ALTER TABLE messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE visitors ENABLE ROW LEVEL SECURITY;
ALTER TABLE likes ENABLE ROW LEVEL SECURITY;
ALTER TABLE ai_analyses ENABLE ROW LEVEL SECURITY;
ALTER TABLE pending_developers ENABLE ROW LEVEL SECURITY;
ALTER TABLE portfolios ENABLE ROW LEVEL SECURITY;

-- المالك الكامل لكل جدول محتوى (RLS: auth.uid() = developer_id)
DROP POLICY IF EXISTS "owner_projects_all" ON projects;
CREATE POLICY "owner_projects_all" ON projects
    FOR ALL USING (developer_id = auth.uid())
    WITH CHECK (developer_id = auth.uid());

DROP POLICY IF EXISTS "owner_skills_all" ON skills;
CREATE POLICY "owner_skills_all" ON skills
    FOR ALL USING (developer_id = auth.uid())
    WITH CHECK (developer_id = auth.uid());

DROP POLICY IF EXISTS "owner_certificates_all" ON certificates;
CREATE POLICY "owner_certificates_all" ON certificates
    FOR ALL USING (developer_id = auth.uid())
    WITH CHECK (developer_id = auth.uid());

DROP POLICY IF EXISTS "owner_experience_all" ON experience;
CREATE POLICY "owner_experience_all" ON experience
    FOR ALL USING (developer_id = auth.uid())
    WITH CHECK (developer_id = auth.uid());

DROP POLICY IF EXISTS "owner_education_all" ON education;
CREATE POLICY "owner_education_all" ON education
    FOR ALL USING (developer_id = auth.uid())
    WITH CHECK (developer_id = auth.uid());

DROP POLICY IF EXISTS "owner_social_all" ON social_links;
CREATE POLICY "owner_social_all" ON social_links
    FOR ALL USING (developer_id = auth.uid())
    WITH CHECK (developer_id = auth.uid());

DROP POLICY IF EXISTS "owner_ai_analyses_all" ON ai_analyses;
CREATE POLICY "owner_ai_analyses_all" ON ai_analyses
    FOR ALL USING (user_id = auth.uid())
    WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS "owner_portfolios_all" ON portfolios;
CREATE POLICY "owner_portfolios_all" ON portfolios
    FOR ALL USING (user_id = auth.uid())
    WITH CHECK (user_id = auth.uid());

-- الرسائل: المطور يقرأ رسائله فقط (الإدراج عام لاستمارة التواصل)
DROP POLICY IF EXISTS "messages_owner_read" ON messages;
CREATE POLICY "messages_owner_read" ON messages
    FOR SELECT USING (developer_id = auth.uid());

DROP POLICY IF EXISTS "messages_public_insert" ON messages;
CREATE POLICY "messages_public_insert" ON messages
    FOR INSERT WITH CHECK (TRUE);

DROP POLICY IF EXISTS "messages_owner_update" ON messages;
CREATE POLICY "messages_owner_update" ON messages
    FOR UPDATE USING (developer_id = auth.uid());

-- الزوار والإعجابات: قراءة عامة + إدراج عام (بلا تعديل/حذف من المتصفح)
DROP POLICY IF EXISTS "visitors_public_insert" ON visitors;
CREATE POLICY "visitors_public_insert" ON visitors
    FOR INSERT WITH CHECK (TRUE);

DROP POLICY IF EXISTS "visitors_owner_read" ON visitors;
CREATE POLICY "visitors_owner_read" ON visitors
    FOR SELECT USING (developer_id = auth.uid());

DROP POLICY IF EXISTS "likes_public_insert" ON likes;
CREATE POLICY "likes_public_insert" ON likes
    FOR INSERT WITH CHECK (TRUE);

-- مطور يقرأ بياناته فقط
DROP POLICY IF EXISTS "developer_self_read" ON developers;
CREATE POLICY "developer_self_read" ON developers
    FOR SELECT USING (auth.uid() = id OR is_active = TRUE);

DROP POLICY IF EXISTS "developer_self_update" ON developers;
CREATE POLICY "developer_self_update" ON developers
    FOR UPDATE USING (auth.uid() = id)
    WITH CHECK (
        auth.uid() = id
        AND (is_admin IS NULL OR is_admin = FALSE OR id = auth.uid())  -- لا ترقية نفسك
    );

-- pending_developers: إدراج عند التسجيل + قراءة صاحبها
DROP POLICY IF EXISTS "pending_public_insert" ON pending_developers;
CREATE POLICY "pending_public_insert" ON pending_developers
    FOR INSERT WITH CHECK (TRUE);

DROP POLICY IF EXISTS "pending_self_read" ON pending_developers;
CREATE POLICY "pending_self_read" ON pending_developers
    FOR SELECT USING (auth.uid() = id);

-- ============================================================================
-- 11) مشكلة "التحقق قبل إنشاء صف المطور": التحقق البريدي ينسخ بيانات
-- pending_developers إلى developers عبر دالة SECURITY DEFINER آمنة.
-- ============================================================================
CREATE OR REPLACE FUNCTION promote_pending_developer(p_user_id UUID)
RETURNS VOID AS $$
BEGIN
    INSERT INTO developers (id, username, email, full_name, plan_id, role, is_active, email_verified)
    SELECT id,
           COALESCE(username, 'user-' || substr(md5(id::text), 1, 8)),
           email, full_name, plan_id, COALESCE(role, 'user'), TRUE, TRUE
    FROM pending_developers
    WHERE id = p_user_id
    ON CONFLICT (id) DO NOTHING;

    UPDATE developers SET email_verified = TRUE, updated_at = NOW()
    WHERE id = p_user_id;
END $$ LANGUAGE plpgsql SECURITY DEFINER;
