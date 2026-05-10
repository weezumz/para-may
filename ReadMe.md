# Website Improvements

A summary of all changes made to the Para marketing website from the initial v1.

---

## Navigation

- **Mobile hamburger menu** — added a toggle button that opens/closes the nav links on small screens, with body scroll lock while open
- **Contact link scrolls to footer** — the Contact nav item now anchors to `#footer` instead of opening an external link
- **Smooth scroll** — `scroll-behavior: smooth` applied site-wide so all anchor links animate

---

## Hero Section

- **Metric pills** — replaced emoji characters (⚡, ₱, ↔) with embedded GIF images from the asset library; pills are now clickable anchor links
- **Phone mockup** — scales down gracefully on mobile instead of being hidden
- **Route intel cards** — three animated sample route cards below the hero text to show the app UI at a glance

---

## Features Section

- **Lazy loading** — all six feature card GIFs use `loading="lazy"` so they don't block initial page load

---

## Demo Section

- **Click-to-embed YouTube player** — the video thumbnail is shown by default; clicking it swaps in the YouTube iframe with autoplay, avoiding an unnecessary network request on load

---

## Footer

- **Three-column layout** — expanded from a single line to a full grid with brand info, a spacer column, and a Support column
- **Social icons** — email (Gmail compose) and Facebook page links with hover animations
- **Legal links** — Privacy Policy and Terms of Service linked in both the grid and the footer-bottom bar
- **Gmail compose links** — all `mailto:` links replaced with Gmail compose URLs (`https://mail.google.com/mail/?view=cm&to=...`) so they open Gmail in the browser

---

## Privacy Policy (`privacy.html`)

- Full page created with 9 sections matching the in-app Flutter privacy page
- Covers: data collection, live location sharing (2-hour sessions), data use, Mapbox sharing, Philippine Data Privacy Act of 2012 rights, data retention, children's privacy, and contact
- Card-based layout consistent with the app's design language

---

## Terms of Service (`terms.html`)

- Full page created with 13 sections matching the in-app Flutter terms page
- Covers: acceptance, service description, accuracy disclaimer (LTFRB), location services, live location sharing, user accounts, prohibited uses, IP, disclaimers, liability, governing law (Philippines), and contact

---

## Dark / Light Mode

- **Theme toggle** — small pill button in the footer of all three pages (index, privacy, terms) with a sun/moon icon
- **Persistent preference** — choice saved to `localStorage` under the key `para-theme` and applied on every page load
- **Dark palette** — deep navy background (`#111827`), dark surface (`#1F2937`), blue accent (`#3B82F6`)
- **Phone mockup stays light** — the simulated app screen is hardcoded white so it always looks like a real device regardless of site theme
- **Per-element overrides in dark mode:**
  - Nav blur background darkened
  - Hero metric pills use a dark frosted glass
  - Demo feature-list pills become subtle dark chips instead of bright white
  - CTA section switches from solid blue to a deep navy gradient for a seamless look
  - Vehicle card and social icon image containers use a light slate background so dark PNGs remain visible

---

## Assets

- **`assets/youtube.png`** — YouTube logo used as the video play button, replacing the plain triangle character
- **`assets/Gif/`** — existing GIF set used for feature icons and hero metric pills

---

## SEO & Social Sharing

- **Open Graph tags** — `og:type`, `og:url`, `og:title`, `og:description`, `og:image` added to `<head>` of index.html
- **Twitter/X Card tags** — `twitter:card`, `twitter:title`, `twitter:description`, `twitter:image` added

---

## Pending

- `og:url` placeholder (`https://your-domain.com`) should be updated once the site is deployed
- Download App button link needs a Play Store or APK URL once available
