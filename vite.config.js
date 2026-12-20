import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

export default defineConfig({
  plugins: [react()],
  build: {
    outDir: 'dist',
    // تقسيم الحزم: مكتبات UI الضخمة بعيداً عن منطق التطبيق
    rollupOptions: {
      output: {
        manualChunks: {
          'vendor-react': ['react', 'react-dom', 'react-router-dom'],
          'vendor-motion': ['framer-motion'],
          'vendor-mui': ['@mui/material', '@mui/icons-material', '@emotion/react', '@emotion/styled', 'styled-components'],
          'vendor-pdf': ['pdfjs-dist'],
          'vendor-utils': ['lucide-react', 'clsx', 'uuid', 'sweetalert2']
        }
      }
    },
    chunkSizeWarningLimit: 900
  },
  server: {
    port: 3000,
    // بوابة الخادم المحلية
    proxy: {
      '/api': {
        target: 'http://localhost:4000',
        changeOrigin: true
      }
    }
  }
})
