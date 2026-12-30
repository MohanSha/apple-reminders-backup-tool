// Sends visitors of the old address to the same page on mohansha.com.
//
// mohansha.com shows this site by calling this Worker through a service binding, with mohansha.com as the hostname
// (showApp() in the mohansha-website project). Those requests must get the page itself: redirecting them would loop.
const OLD_HOST = "reminders-backup.mohansha.workers.dev";
const HOME = "https://mohansha.com/apps/reminders-backup";

export default {
  fetch(request, env) {
    const { hostname, pathname, search } = new URL(request.url);
    if (hostname === OLD_HOST && (request.method === "GET" || request.method === "HEAD")) {
      return Response.redirect(HOME + (pathname === "/" ? "" : pathname) + search, 301);
    }
    return env.ASSETS.fetch(request);
  },
};
