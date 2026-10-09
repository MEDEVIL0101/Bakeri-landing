import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

// The web app is served by GitHub Pages at bakeriapp.com/app/ from the
// committed build output in ../app (same repo, same deploy as the rest of
// the site — no CI step). Source lives here in webapp/.
export default defineConfig({
  base: '/app/',
  plugins: [react()],
  build: {
    outDir: '../app',
    emptyOutDir: true,
  },
  server: { port: 5174 },
});
