# Vesper Setup (web)

A page that sets up a Vesper account from any browser: profiles, each
profile's addons, what Play does, Home options, and the TMDB and MDBList keys.
It edits the account's saved copy on the Supabase project (docs/sync.md);
every device signed in to the account picks the change up at its next sync.

Three static files, no build step: index.html, style.css, app.js.

- Try it: open index.html in Chrome or Edge.
- Put it online: drag the `site` folder onto https://app.netlify.com/drop or
  Cloudflare Pages, or serve it from your own domain.
