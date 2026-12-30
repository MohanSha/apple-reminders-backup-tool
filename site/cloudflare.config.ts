import { defineConfig } from "cf/config";

// A static page. There is no Worker code, and nothing is stored or tracked.
export default defineConfig({
  worker: {
    name: "reminders-backup",
    compatibilityDate: "2026-12-01",
  },
});
