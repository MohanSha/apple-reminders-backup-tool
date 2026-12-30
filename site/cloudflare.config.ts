import { defineConfig } from "cf/config";

// Cloudflare deploys this by itself when site/ changes on main.
//
// A static page with no Worker code, on purpose. Cloudflare serves static files for free without a limit and absorbs
// attacks automatically, so there's no server to overload and no bill to run up. Adding an entrypoint, a form or an
// API would change that: put rate limits in front of it first.
export default defineConfig({
  worker: {
    name: "reminders-backup",
    compatibilityDate: "2026-12-01",
    // Otherwise every old version stays public at its own address.
    previewUrls: false,
  },
});
