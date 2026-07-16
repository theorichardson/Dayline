# Dayline

Native iOS calendar app with a Google Calendar–style vertical day timeline.

## Features (V1)

- Day timeline with fluid horizontal day paging
- Shared scroll position across days
- Event details with guests (name, email, RSVP status)
- RSVP: Yes / Maybe / No via Google Calendar API
- Live Google sync while the app is open (polls API every 15s)
- Create events by long-pressing and dragging on empty timeline space

## Open in Xcode

```bash
cd ~/Projects/Dayline
xcodegen generate
open Dayline.xcodeproj
```

Select your iPhone and press Run. The Home Screen widget is embedded in the same build — after installing the app, long-press the Home Screen → **Edit** → **Add Widget** → **Dayline** → **Up Next**.

## Google Calendar sync (events list)

1. **Settings → Calendar → Accounts → Add Account → Google**
2. Enable **Calendars**
3. Open Dayline and grant calendar access

That keeps EventKit as the baseline (local + iOS CalDAV). For **near-real-time** updates (new invites, RSVP changes from others), also sign into Google inside Dayline (cloud icon in the header) after OAuth is configured below. While the app is open, Dayline polls the Google Calendar API every 15 seconds and merges results over EventKit.

## Google OAuth + live sync setup (one-time)

RSVP writes and live event refresh use the Google Calendar API (EventKit cannot send Google responses or push remote changes instantly):

1. [Google Cloud Console](https://console.cloud.google.com/) → create/select a project
2. Enable **Google Calendar API** (APIs & Services → Library)
3. Configure OAuth consent screen (External is fine for personal testing; add your Google account as a test user)
4. Create credentials → **OAuth client ID** → Application type **iOS**
5. Bundle ID: `com.theodorerichardson.dayline`
6. Paste the client ID into `Dayline/Services/GoogleAuthConfig.swift` (`clientID`)
7. Add a URL Type in Xcode (Target **Dayline** → Info → URL Types) whose scheme is the **reversed client ID**  
   (e.g. client `123-abc.apps.googleusercontent.com` → scheme `com.googleusercontent.apps.123-abc`)

Sign-In with Google is enough: Calendar scope for live sync/RSVP, and your profile photo comes from the Sign-In profile (no Contacts access).

Then in Dayline:

1. Tap the cloud icon in the day/calendar header
2. **Sign in with Google** and allow calendar access
3. Leave the app open — the icon shows sync status; use **Sync now** to force a refresh

### Easiest way to verify live sync

1. Sign in via the cloud menu
2. On another device / [calendar.google.com](https://calendar.google.com), create an event or change an RSVP on an invite for today
3. Within ~15 seconds (or immediately via **Sync now**), it should appear/update in Dayline — without waiting for iOS Calendar

## Create events

Long-press empty space on the day timeline, drag to set the duration, release — a create sheet opens. Events save through EventKit into your writable calendars (Google preferred when available).
