import { execSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { cloudflare } from "@cloudflare/vite-plugin";
import { defineConfig, type Plugin } from "vite";

const site = "https://reminders-backup.mohansha.workers.dev/";
const repo = "https://github.com/MohanSha/apple-reminders-backup-tool";
const pages = { index: "index.html", "recover-deleted-reminders": "recover-deleted-reminders.html" };

/** Data for search engines and a sitemap, made from the page itself so they always match what visitors read. */
function seo(copy: boolean): Plugin {
  const plain = (html: string) =>
    html.replace(/<[^>]+>/g, "").replace(/&nbsp;/g, " ").replace(/&amp;/g, "&").replace(/\s+/g, " ").trim();
  return {
    name: "seo",
    transformIndexHtml(html, { path }) {
      const version = /VERSION = "([\d.]+)"/.exec(readFileSync("src/main.js", "utf8"))?.[1];
      const description = /<meta name="description" content="([^"]+)"/.exec(html)?.[1];
      const questions = [...html.matchAll(/<summary>(.*?)<\/summary>\s*<p>(.*?)<\/p>/gs)];
      if (!version || !description) throw new Error(`${path}: the version or description wasn't found.`);
      // The real download link, so the button works without JavaScript too.
      html = html.replace(/(<a [^>]*data-download )href="[^"]+"/g, `$1href="${repo}/releases/download/v${version}/Reminders-Backup-${version}.dmg"`);
      const add = (data: object) => ({
        html,
        tags: [{ tag: "script", attrs: { type: "application/ld+json" }, children: JSON.stringify(data).replace(/</g, "\\u003c"), injectTo: "head" as const }],
      });
      const author = { "@type": "Person", name: "Mohan Sha", url: "https://me.mohansha.workers.dev/", sameAs: "https://github.com/MohanSha" };
      if (path.includes("recover-deleted-reminders")) {
        return add({
          "@context": "https://schema.org",
          "@type": "Article",
          headline: plain(/<h1>(.*?)<\/h1>/s.exec(html)?.[1] ?? ""),
          description,
          url: `${site}recover-deleted-reminders`,
          image: `${site}img/og.png`,
          dateModified: /<time datetime="([^"]+)"/.exec(html)?.[1],
          author,
        });
      }
      if (!questions.length) throw new Error("The questions weren't found.");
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
            author,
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
      return add(data);
    },
    generateBundle() {
      if (copy) return;  // Search engines should list the main site only.
      const today = new Date().toISOString().slice(0, 10);
      const urls = Object.entries(pages).map(([name, file]) => {
        const changed = execSync(`git log -1 --format=%cs -- ${file}`).toString().trim() || today;
        return `  <url><loc>${site}${name === "index" ? "" : name}</loc><lastmod>${changed}</lastmod></url>\n`;
      });
      const source = `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${urls.join("")}</urlset>\n`;
      this.emitFile({ type: "asset", fileName: "sitemap.xml", source });
    },
  };
}

/** GitHub Pages serves the copy from a folder and has no _headers file, so links get the folder and the rules move into the page. */
function pagesCopy(base: string): Plugin {
  return {
    name: "pages-copy",
    enforce: "post",
    transformIndexHtml: {
      order: "post",
      handler(html) {
        const policy = /Content-Security-Policy: (.*)/.exec(readFileSync("public/_headers", "utf8"))?.[1].replace(/;\s*frame-ancestors[^;]*/, "");
        return {
          html: html.replace(/(<a [^>]*href=")\/(?!\/)/g, (whole, start) => (whole.includes(base) ? whole : start + base)),
          tags: [{ tag: "meta", attrs: { "http-equiv": "Content-Security-Policy", content: policy }, injectTo: "head-prepend" }],
        };
      },
    },
  };
}

// Fixed file names, with no hash: a deploy removes the old files, so a visitor with the previous page still open
// or cached would otherwise ask for a style file that is gone. Cloudflare has browsers check for changes each time.
// "vite build --mode pages" makes the GitHub Pages copy in dist/. Everything else is for Cloudflare, the main site.
export default defineConfig(({ mode }) => {
  const copy = mode === "pages", base = copy ? "/apple-reminders-backup-tool/" : "/";
  return {
  base,
  plugins: copy ? [seo(true), pagesCopy(base)] : [cloudflare(), seo(false)],
  build: {
    rollupOptions: {
      input: pages,
      output: {
        entryFileNames: "assets/[name].js",
        chunkFileNames: "assets/[name].js",
        // Both pages share one style file, whatever Vite would call it.
        assetFileNames: (file) => (file.names[0]?.endsWith(".css") ? "assets/index.css" : "assets/[name][extname]"),
      },
    },
  },
  };
});
