import { defineConfig } from "cf/config";

// Cloudflare deploys this by itself when site/ changes on main.
//
// Static pages, plus a few lines of Worker code that redirect the old workers.dev address to mohansha.com. The code runs
// only for the pages in runWorkerFirst and for addresses with no file. Cloudflare serves images, scripts and styles for
// free without a limit, so keep them out of it. Before adding a form or an API, put rate limits in front of it.
export default defineConfig({
  worker: {
    name: "reminders-backup",
    compatibilityDate: "2026-12-01",
    // Otherwise every old version stays public at its own address.
    previewUrls: false,
    entrypoint: "./src/worker.js",
    assets: { runWorkerFirst: ["/", "/recover-deleted-reminders", "/llms.txt"] },
    env: { ASSETS: { type: "assets" } },
  },
});
