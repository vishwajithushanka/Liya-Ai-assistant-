# GlobeCast

GlobeCast is now the browser-first cricket dashboard at `/`. The previous Lia multilingual voice assistant is preserved at [`/lia-assistant.html`](./lia-assistant.html).

## Run locally

- Install Node.js 18+ (no npm dependencies required).
- Optionally set `CRICKET_API_KEY` to a key from CricketData / CricAPI, then run `npm start` (or `node server.js`).
- Open `http://localhost:3000`.

The server keeps the provider key off the browser, polls only when requested, caches provider responses for 45 seconds, times out requests after 10 seconds, and enforces a basic per-IP request limit. The browser refresh interval is one minute. Without a key the app intentionally shows no fixtures or scores and gives setup status; it does not fabricate data.

## Data, terms and limitations

The first data adapter uses CricketData (formerly CricAPI), via its documented `GET https://api.cricapi.com/v1/currentMatches` endpoint. You must obtain and configure your own API key; availability, rate quota, coverage, latency and commercial/display rights depend on the plan and current provider terms. Consult the provider's [documentation](https://cricketdata.org/how-to-use-cricket-data-api.aspx), [pricing](https://cricketdata.org/pricing/), and [signup](https://cricketdata.org/signup.aspx) before launch. The current-matches endpoint does not amount to a guaranteed exhaustive future schedule or commentary feed; this initial adapter does not claim complete automatic worldwide schedule discovery. Provider errors are surfaced and cached data may be served only if a successful prior provider response exists.

No streaming URLs, unofficial TV channels, or fictitious watch buttons are included. The UI explicitly states that official streaming integration is not configured. A broadcaster directory, authorized region-specific stream resolver and playback integration require verified rights/source metadata and should only be added with provider authorization. The app will not bypass DRM, authentication, subscriptions or regional restrictions.

## Alerts

Reminders are device-local and evaluated while the page remains open. Browser notification permission is requested only after the user presses the bell. Browsers/OS may suppress notifications, and this app does not claim to deliver alerts after the page/browser is closed; true closed-page push needs a service worker, push subscription and a server-side scheduler/provider, not merely browser timers. The timezone selector defaults to Asia/Colombo. Match reminder records are stored in local storage.

## QA performed

The frontend has no third-party runtime dependencies, and its data rendering is driven only by the backend endpoint. Verify a configured deployment with the provider account's permitted key and test browser notification permission, refresh behavior, timezone display, and all supported target browsers. No provider credentials were available in this repository, so live scores, source quota, authorized streaming availability and end-to-end alerts could not be verified here.
