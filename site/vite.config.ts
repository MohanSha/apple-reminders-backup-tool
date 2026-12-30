import { cloudflare } from "@cloudflare/vite-plugin";
import { defineConfig } from "vite";

// Fixed file names, with no hash: a deploy removes the old files, so a visitor with the previous page still open
// or cached would otherwise ask for a style file that is gone. Cloudflare has browsers check for changes each time.
export default defineConfig({
  plugins: [cloudflare()],
  build: {
    rollupOptions: { output: { entryFileNames: "assets/[name].js", chunkFileNames: "assets/[name].js", assetFileNames: "assets/[name][extname]" } },
  },
});
