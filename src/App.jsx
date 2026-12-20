/**
 * App.jsx — مسارات المنصة الموحدة (نسخة معاد بناؤها).
 *
 * إصلاحات المسارات:
 *  - إزالة التوجيه القديم إلى /app/dashboard غير الموجود (كان يسبب 404).
 *  - إعادة توجيه دائمة من /p/:slug (النظام القديم) إلى /u/:username.
 *  - فصل واضح: عام / مصادقة / لوحة المستخدم / منشئ AI / سوق القوالب /
 *    لوحة المصمم / لوحة الإدارة / الموقع العام.
 *  - Lazy loading لكل الصفحات (Code Splitting) بعد أن كانت حزمة واحدة 2.1MB.
 *  - صفحة 404 حقيقية لكل ما سواها.
 */
import React, { useState, useEffect, Suspense, lazy } from 'react'
import { BrowserRouter, Routes, Route, Navigate, useParams, useLocation } from 'react-router-dom'
import { AnimatePresence } from 'framer-motion'
import './index.css'
import './styles/design-system.css'

import { DeveloperProvider } from './context/DeveloperContext'
import { useAuth } from './hooks/useAuth'
import LoadingScreen from './components/LoadingScreen'

// ---------- الصفحات العامة (خفيفة — تُحمّل مباشرة) ----------
import LandingPage from './pages/LandingPage'

// ---------- Lazy imports (تقسيم الكود) ----------
const WelcomeScreen = lazy(() => import('./pages/WelcomeScreen'))
const Login = lazy(() => import('./pages/auth/Login'))
const Register = lazy(() => import('./pages/auth/Register'))
const VerifyOtp = lazy(() => import('./pages/auth/VerifyOtp'))
const VerifyEmail = lazy(() => import('./pages/auth/VerifyEmail'))
const ConfirmEmail = lazy(() => import('./pages/auth/ConfirmEmail'))

// منشئ البورتفوليو AI
const Builder = lazy(() => import('./pages/Builder'))

// الموقع العام
const PublicPortfolio = lazy(() => import('./pages/PublicPortfolio'))
const ProjectDetail = lazy(() => import('./components/ProjectDetail'))

// لوحة تحكم المستخدم
const DashboardLayout = lazy(() => import('./pages/dashboard/DashboardLayout'))
const Overview = lazy(() => import('./pages/dashboard/Overview'))
const DashboardProjects = lazy(() => import('./pages/dashboard/Projects'))
const SkillsPage = lazy(() => import('./pages/dashboard/Skills'))
const CertificatesPage = lazy(() => import('./pages/dashboard/Certificates'))
const ExperiencePage = lazy(() => import('./pages/dashboard/Experience'))
const EducationPage = lazy(() => import('./pages/dashboard/Education'))
const SettingsPage = lazy(() => import('./pages/dashboard/Settings'))
const PlanStatus = lazy(() => import('./pages/dashboard/PlanStatus'))
const MessagesPage = lazy(() => import('./pages/dashboard/Messages'))
const NotificationsPage = lazy(() => import('./pages/dashboard/Notifications'))
const DomainsPage = lazy(() => import('./pages/dashboard/Domains'))

// سوق القوالب والمحرر
const ThemesMarketplace = lazy(() => import('./pages/marketplace/Marketplace'))
const ThemeDetail = lazy(() => import('./pages/marketplace/ThemeDetail'))
const ThemeEditor = lazy(() => import('./pages/marketplace/ThemeEditor'))
const MyPurchases = lazy(() => import('./pages/marketplace/MyPurchases'))

// لوحة المصمم
const DesignerLayout = lazy(() => import('./pages/designer/DesignerLayout'))
const DesignerOverview = lazy(() => import('./pages/designer/Overview'))
const DesignerThemes = lazy(() => import('./pages/designer/MyThemes'))
const DesignerUpload = lazy(() => import('./pages/designer/UploadTheme'))
const DesignerEarnings = lazy(() => import('./pages/designer/Earnings'))
const DesignerPublicProfile = lazy(() => import('./pages/designer/PublicProfile'))

// لوحة الإدارة
const AdminLogin = lazy(() => import('./pages/admin/Login'))
const AdminLayout = lazy(() => import('./pages/admin/AdminLayout'))
const AdminDashboard = lazy(() => import('./pages/admin/Dashboard'))
const AdminDevelopers = lazy(() => import('./pages/admin/Developers'))
const AdminPlans = lazy(() => import('./pages/admin/Plans'))
const AdminSubscriptions = lazy(() => import('./pages/admin/Subscriptions'))
const AdminUpgrades = lazy(() => import('./pages/admin/Upgrades'))
const AdminMessages = lazy(() => import('./pages/admin/Messages'))
const AdminAnalytics = lazy(() => import('./pages/admin/Analytics'))
const AdminSettings = lazy(() => import('./pages/admin/Settings'))
const AdminMarketplace = lazy(() => import('./pages/admin/Marketplace'))
const AdminPayouts = lazy(() => import('./pages/admin/Payouts'))

const NotFound = lazy(() => import('./pages/NotFound'))

// حمايات
import ProtectedRoute from './components/ProtectedRoute'
import AdminProtectedRoute from './components/AdminProtectedRoute'
import DesignerRoute from './components/DesignerRoute'

// ---------- الغلاف العام للموقع العام ----------
const PublicPortfolioWrapper = () => {
  const { username } = useParams()
  return (
    <DeveloperProvider username={username}>
      <PublicPortfolio />
    </DeveloperProvider>
  )
}

const ProjectDetailWrapper = () => {
  const { username } = useParams()
  return (
    <DeveloperProvider username={username}>
      <ProjectDetail />
    </DeveloperProvider>
  )
}

// ---------- إعادة توجيه النظام القديم /p/:slug → /u/:username ----------
const LegacyPRedirect = () => {
  const { slug } = useParams()
  return <Navigate to={`/u/${slug}`} replace />
}

// ---------- إعادة توجيه المسار القديم الخاطئ ----------
const OldAppDashboardRedirect = () => <Navigate to="/dashboard" replace />
const OldAppBuilderRedirect = () => <Navigate to="/app/builder" replace />

const AppRoutes = () => {
  const location = useLocation()
  const { user, loading } = useAuth()
  const [redirectTo, setRedirectTo] = useState(null)

  const noWelcomePaths = ['/confirm', '/verify-email', '/verify-otp', '/login', '/register', '/admin']
  const [showWelcome, setShowWelcome] = useState(() => {
    if (noWelcomePaths.some(p => location.pathname.startsWith(p))) return false
    if (location.pathname.startsWith('/u/')) return false
    return sessionStorage.getItem('hasSeenWelcome') !== 'true'
  })

  const handleWelcomeComplete = () => {
    sessionStorage.setItem('hasSeenWelcome', 'true')
    if (user) {
      setRedirectTo(user?.is_admin ? '/admin' : '/dashboard')
    } else {
      setShowWelcome(false)
    }
  }

  if (redirectTo) {
    return <Navigate to={redirectTo} replace />
  }

  if (loading && showWelcome) {
    return <WelcomeScreen onLoadingComplete={handleWelcomeComplete} />
  }

  return (
    <>
      <AnimatePresence mode="wait">
        {showWelcome && <WelcomeScreen onLoadingComplete={handleWelcomeComplete} />}
      </AnimatePresence>

      {!showWelcome && (
        <Suspense fallback={<LoadingScreen />}>
          <Routes>
            {/* ========== عام ========== */}
            <Route
              path="/"
              element={user ? <Navigate to="/dashboard" replace /> : <LandingPage />}
            />
            <Route path="/login" element={<Login />} />
            <Route path="/register" element={<Register />} />
            <Route path="/verify-otp" element={<VerifyOtp />} />
            <Route path="/verify-email" element={<VerifyEmail />} />
            <Route path="/confirm" element={<ConfirmEmail />} />

            {/* الموقع العام للمستخدم + صفحة المشروع */}
            <Route path="/u/:username" element={<PublicPortfolioWrapper />} />
            <Route path="/u/:username/project/:id" element={<ProjectDetailWrapper />} />

            {/* إعادة توجيه النظام القديم */}
            <Route path="/p/:slug" element={<LegacyPRedirect />} />
            <Route path="/app/dashboard" element={<OldAppDashboardRedirect />} />
            <Route path="/app/builder" element={<OldAppBuilderRedirect />} />

            {/* ========== منشئ البورتفوليو AI ========== */}
            <Route
              path="/builder"
              element={
                <ProtectedRoute>
                  <Builder />
                </ProtectedRoute>
              }
            />

            {/* ========== سوق القوالب (عام + مصادقة عند الشراء) ========== */}
            <Route path="/marketplace" element={<ThemesMarketplace />} />
            <Route path="/marketplace/theme/:themeId" element={<ThemeDetail />} />
            <Route
              path="/marketplace/purchases"
              element={
                <ProtectedRoute>
                  <MyPurchases />
                </ProtectedRoute>
              }
            />

            {/* ========== محرر التصميم ========== */}
            <Route
              path="/theme-editor"
              element={
                <ProtectedRoute>
                  <ThemeEditor />
                </ProtectedRoute>
              }
            />

            {/* ========== لوحة تحكم المستخدم ========== */}
            <Route
              path="/dashboard"
              element={
                <ProtectedRoute>
                  <DashboardLayout />
                </ProtectedRoute>
              }
            >
              <Route index element={<Overview />} />
              <Route path="projects" element={<DashboardProjects />} />
              <Route path="skills" element={<SkillsPage />} />
              <Route path="certificates" element={<CertificatesPage />} />
              <Route path="experience" element={<ExperiencePage />} />
              <Route path="education" element={<EducationPage />} />
              <Route path="settings" element={<SettingsPage />} />
              <Route path="plan-status" element={<PlanStatus />} />
              <Route path="messages" element={<MessagesPage />} />
              <Route path="notifications" element={<NotificationsPage />} />
              <Route path="domains" element={<DomainsPage />} />
              <Route path="appearance" element={<Navigate to="/theme-editor" replace />} />
            </Route>

            {/* ========== لوحة المصمم ========== */}
            <Route
              path="/designer"
              element={
                <DesignerRoute>
                  <DesignerLayout />
                </DesignerRoute>
              }
            >
              <Route index element={<DesignerOverview />} />
              <Route path="themes" element={<DesignerThemes />} />
              <Route path="upload" element={<DesignerUpload />} />
              <Route path="earnings" element={<DesignerEarnings />} />
            </Route>

            {/* الملف العام للمصمم */}
            <Route path="/designer/u/:username" element={<DesignerPublicProfile />} />

            {/* ========== لوحة الإدارة ========== */}
            <Route path="/admin/login" element={<AdminLogin />} />
            <Route
              path="/admin"
              element={
                <AdminProtectedRoute>
                  <AdminLayout />
                </AdminProtectedRoute>
              }
            >
              <Route index element={<AdminDashboard />} />
              <Route path="developers" element={<AdminDevelopers />} />
              <Route path="plans" element={<AdminPlans />} />
              <Route path="subscriptions" element={<AdminSubscriptions />} />
              <Route path="upgrades" element={<AdminUpgrades />} />
              <Route path="messages" element={<AdminMessages />} />
              <Route path="analytics" element={<AdminAnalytics />} />
              <Route path="settings" element={<AdminSettings />} />
              <Route path="marketplace" element={<AdminMarketplace />} />
              <Route path="payouts" element={<AdminPayouts />} />
            </Route>

            {/* ========== 404 ========== */}
            <Route path="*" element={<NotFound />} />
          </Routes>
        </Suspense>
      )}
    </>
  )
}

function App() {
  return (
    <BrowserRouter future={{ v7_startTransition: true, v7_relativeSplatPath: true }}>
      <AppRoutes />
    </BrowserRouter>
  )
}

export default App
