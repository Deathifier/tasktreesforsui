import { defineConfig } from "vite";
import path from "path";
import react from "@vitejs/plugin-react-swc";

// https://vitejs.dev/config/
export default defineConfig({
  envDir: path.resolve(__dirname, '../..'),    // Point Vite's envDir to the workspace root so the dapp can read the root .env
  plugins: [react()],
  server: {
    host: '0.0.0.0',
    watch: {
      usePolling: true,   // Vital for hot-reload to work on Windows/Docker
    },
  }
});
