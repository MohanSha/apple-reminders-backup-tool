import { execSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { cloudflare } from "@cloudflare/vite-plugin";
import { defineConfig, type Plugin } from "vite";

const site = "https://reminders-backup.mohansha.workers.dev/";
const repo = "https://github.com/MohanSha/apple-reminders-backup-tool";

/** Data for search engines and a sitemap, made from the page itself so they always match what visitors read. */
function seo(): Plugin {
  const plain = (html: string) =>
    html.replace(/<[^>]+>/g, "").replace(/&nbsp;/g, " ").replace(/&amp;/g, "&").replace(/\s+/g, " ").trim();
  return {
    name: "seo",
    transformIndexHtml(html) {
      const version = /VERSION = "([\d.]+)"/.exec(readFileSync("src/main.js", "utf8"))?.[1];
      const description = /<meta name="description" content="([^"]+)"/.exec(html)?.[1];
      const questions = [...html.matchAll(/<summary>(.*?)<\/summary>\s*<p>(.*?)<\/p>/gs)];
      if (!version || !description || !questions.length) throw new Error("The page's version, description or questions weren't found.");
      const data = {
        "@context": "https://schema.org",
        "@graph": [
          {
            "@type": "SoftwareApplication",
            name: "Reminders Backup",
            description,
            url: site,
            image: `${site}img/og.png`,
            screenshot: `${site}img/overview-light.webp`,
            applicationCategory: "UtilitiesApplication",
            operatingSystem: "macOS 14 or later",
            softwareVersion: version,
            downloadUrl: `${repo}/releases/download/v${version}/Reminders-Backup-${version}.dmg`,
            releaseNotes: `${repo}/releases/tag/v${version}`,
            license: `${repo}/blob/main/LICENSE`,
            isAccessibleForFree: true,
            offers: { "@type": "Offer", price: "0", priceCurrency: "USD" },
            author: { "@type": "Person", name: "Mohan Sha", url: "https://me.mohansha.workers.dev/", sameAs: "https://github.com/MohanSha" },
            sameAs: repo,
          },
          {
            "@type": "FAQPage",
            url: `${site}#faq`,
            mainEntity: questions.map(([, q, a]) => ({
              "@type": "Question",
              name: plain(q),
              acceptedAnswer: { "@type": "Answer", text: plain(a) },
            })),
          },
        ],
      };
      return [{ tag: "script", attrs: { type: "application/ld+json" }, children: JSON.stringify(data).replace(/</g, "\\u003c"), injectTo: "head" }];
    },
    generateBundle() {
      const changed = execSync("git log -1 --format=%cs -- index.html").toString().trim() || new Date().toISOString().slice(0, 10);
      const source = `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n  <url><loc>${site}</loc><lastmod>${changed}</lastmod></url>\n</urlset>\n`;
      this.emitFile({ type: "asset", fileName: "sitemap.xml", source });
    },
  };
}

// Fixed file names, with no hash: a deploy removes the old files, so a visitor with the previous page still open
// or cached would otherwise ask for a style file that is gone. Cloudflare has browsers check for changes each time.
export default defineConfig({
  plugins: [cloudflare(), seo()],
  build: {
    rollupOptions: { output: { entryFileNames: "assets/[name].js", chunkFileNames: "assets/[name].js", assetFileNames: "assets/[name][extname]" } },
  },
});
