# Dayline

Native iOS calendar app with a Google Calendar–style vertical day timeline.

## Features (V1)

- Day timeline with fluid horizontal day paging
- Shared scroll position across days
- Event details with guests (name, email, RSVP status)
- RSVP: Yes / Maybe / No via Google Calendar API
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

## Google RSVP setup (one-time)

RSVP needs a Google Cloud OAuth iOS client (EventKit cannot send Google responses):

1. Google Cloud Console → create/select a project
2. Enable **Google Calendar API**
3. Configure OAuth consent screen
4. Create credentials → **OAuth client ID** → Application type **iOS**
5. Bundle ID: `com.theodorerichardson.dayline`
6. Paste the client ID into `Dayline/Services/GoogleAuthConfig.swift`
7. Add a URL Type in Xcode (Target → Info → URL Types) whose scheme is the **reversed client ID**  
   (e.g. client `123-abc.apps.googleusercontent.com` → scheme `com.googleusercontent.apps.123-abc`)

Then sign in from an event’s detail sheet when prompted.

## Create events

Long-press empty space on the day timeline, drag to set the duration, release — a create sheet opens. Events save through EventKit into your writable calendars (Google preferred when available).
