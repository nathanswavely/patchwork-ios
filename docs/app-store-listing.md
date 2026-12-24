# App Store listing: Seamlet for Patchwork 1.0.1

A draft for App Store Connect (app `6822570608`, locale en-US). Edit the
text here; once it reads right, `asc` can enter it. Character limits are
Apple's, and the counts were checked when the draft was written.

## Name (30)

Seamlet for Patchwork

(Already set in App Store Connect.)

## Subtitle (30)

Your town's events and groups

(1.0 went out with "Your town's community quilt".)

## Promotional text (170)

Find what's happening in your town: bands, venues, clubs and neighborhood groups on one quilt. Then take part in the patches you belong to. No ads, no feed.

## Description (4000)

Seamlet is the iPhone and iPad app for Patchwork, the open-source platform that towns and communities run for themselves.

A quilt is one community's Patchwork: the bands, venues, clubs, collectives and neighborhood groups of a town, each a patch, laid out together so you can see them at a glance. Seamlet opens the quilt you choose, shows you what's happening, and lets you take part.

FIND WHAT'S LOCAL
• Explore the quilt, a map or a list, and filter by what you're into
• Browse events for today, this weekend or any dates you pick
• Add an event to your calendar, get directions, or share it
• Ask Discover what you're drawn to and see the patches that fit
• Subscribe to a patch's calendar

TAKE PART
• Sign in with a code sent to your email, or with a passkey. There's no password to remember
• Follow patches, and join the ones you belong to
• Post events, or suggest them to a patch
• Put up notices and reply on a patch's noticeboard
• Propose changes, discuss them, vote, and stand in elections, under the rules each patch sets for itself
• Look after a patch you run: requests, invitations, members and reports

A COMMUNITY, NOT A FEED
Patchwork has no ads, no engagement tricks and no algorithmic feed. Each quilt is run by its own community, and you choose which quilts to connect to. Seamlet collects no analytics: it talks only to the quilts you choose.

THE EXIT IS PART OF THE PRODUCT
Download your data at any time, or delete your account from the app. Communities can leave with their data too.

Seamlet is free and open source. Lancaster's quilt is featured when you first open the app, and you can add any other Patchwork quilt by its web address.

## What's New in 1.0.1 (4000)

• Fixes a crash that could happen when you opened a patch
• Report a patch, an event, a proposal or a comment
• Answer a patch's sense checks, and say why when you reject a proposal that needs everyone's agreement
• Remove a member the way your patch decides, by a vote or by its admins
• Changing your passkeys or recovery codes now asks you to confirm it's you

## Keywords (100, commas, no spaces)

local,community,neighborhood,clubs,venues,bands,noticeboard,co-op,vote,calendar,civic,lancaster

(Leaves out "Seamlet" and "Patchwork", which the name already covers, and "town", "events" and "groups", which the subtitle does.)

## URLs

- **Support URL (required):** `https://github.com/nathanswavely/patchwork-ios/issues` (set in App Store Connect).
- **Privacy policy URL (required):** `https://github.com/nathanswavely/patchwork-ios/blob/main/PRIVACY.md` (set in App Store Connect). The policy is `PRIVACY.md` in this repo. It covers the app, and points to each quilt's own policy for what that quilt keeps.
- **Marketing URL (optional):** leave empty, or use the project's site.

## Category

- **Primary:** Social Networking (where Meetup and Nextdoor sit)
- **Secondary:** Lifestyle

## Copyright

© 2026 Swavely Creative Co

(Swavely Creative Co is the legal name.)

## Price and availability

Free. Available in the United States only.

## Content rights

"Does your app contain, show or access third-party content?" **Yes.** Patches, events and posts are written by people on each quilt, under that quilt's own terms.

## Age rating (draft answers)

- **Violence, sexual content, profanity, drugs, horror, medical, gambling, contests:** None.
- **User-generated content:** Yes.
- **Messaging and chat:** No. There are no private messages, only public replies inside a patch. If Apple counts noticeboard replies as chat, answer Yes.
- **Advertising:** No.
- **Unrestricted web access:** No (draft). Links in patches, events, profiles and notices already open in Safari, outside the app: they are SwiftUI `Link`s and the system's `openURL`. The one in-app view is `InAppSafari` (`SFSafariViewController`, `Links.swift`). It shows only a page on the quilt's own website that the app has no screen for, reached from a link to that quilt. It has no address bar, so nobody can type a web address into it.
- **Parental controls / age assurance:** No.

## App Privacy ("nutrition label")

Draft. The app sends data only to the quilt you sign in to, and Lancaster's quilt is run by the developer, so for that quilt:

- **Contact info, email address:** collected for App Functionality, linked to the user, not used for tracking
- **Name (username and display name):** App Functionality, linked, no tracking
- **User content (events, notices, replies, proposals and comments):** App Functionality, linked, no tracking
- **Identifiers (user ID):** App Functionality, linked, no tracking
- **Contact info you choose to share on your contact card (phone and others):** App Functionality, linked, no tracking
- **Usage data, diagnostics, location, purchases:** not collected (the map uses no location permission)

`PrivacyInfo.xcprivacy` declares no tracking.

## App Review information

- **Contact:** _your name, phone and email_ (Apple uses them; they aren't shown publicly).
- **Sign-in:** Apple needs to sign in without reaching your inbox. The app accepts a username plus a recovery code instead of an email code. Create a reviewer account on Lancaster and make its recovery codes. **Each code works only once** ("Each code works once." in `SignIn.swift`), and review can sign in more than once. So put one code in Apple's password field and a few spare codes in the notes.
- **Notes:**

> Seamlet is a client for Patchwork, an open-source community platform. On first launch it shows the Lancaster Patchwork quilt; tap "Start exploring" to keep it. Browsing needs no account.
>
> To sign in: account menu (top right) → Sign in → "Use a recovery code instead" → enter the username and a recovery code. Each recovery code works once; spare codes: _CODE-2_, _CODE-3_.
>
> People post only inside patches (community groups) they belong to; there is no public feed and no private messaging. A notice or reply can be reported ("Report this notice", "Report this reply"), and those reports go to the patch's admins. So does a comment under a proposal ("Report this comment"), which goes on to the quilt's stewards if nobody answers within a day. A patch, an event or a proposal can be reported to the quilt's stewards. A person can be reported from their profile ("Report this person"), and that report goes to the quilt's stewards. A person can block another person with "Block" on their profile, or beside any notice, reply or comment they wrote; Settings → Blocked people lists them, each with Unblock. To delete an account: Settings → Delete account.

Blocking needs the server change (web #494) deployed to Lancaster and an app build with blocking before submitting. Check each path against that build.

## Screenshots

Required: **6.9" iPhone** (1320 × 2868), and **13" iPad** (2064 × 2752) because the app runs on iPad (`TARGETED_DEVICE_FAMILY: '1,2'`). Apple accepts up to 10 per size.

Taken from the app's fictional sample quilt, signed in as a member of Common Thread Studio, by `PatchworkUITests/AppStoreScreenshotTests.swift`. Files are in `AppStoreScreenshots/iphone-6.9/` and `AppStoreScreenshots/ipad-13/`.
1. `01-quilt`: the whole quilt
2. `02-events`: events by date
3. `03-event`: an event (Fall mending circle)
4. `04-patch`: a patch's profile, with the member's chip
5. `05-noticeboard`: that patch's noticeboard
6. `06-proposal`: a proposal open for a vote

There's no map shot: only one sample patch has a location, so the map shows a single pin.

To take them again, set each simulator's status bar, then run the test with a folder:

```bash
xcrun simctl status_bar <udid> override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode notSupported --batteryState discharging --batteryLevel 100
TEST_RUNNER_SCREENSHOT_DIR=$PWD/AppStoreScreenshots/iphone-6.9 xcodebuild test -project Patchwork.xcodeproj -scheme Patchwork -testPlan Smoke -destination "id=<udid>" -parallel-testing-enabled NO -only-testing:PatchworkUITests/AppStoreScreenshotTests
```

Simulators: "AppStore iPhone 6.9" (iPhone 17 Pro Max, `470B9DB9-2A0D-442B-854F-C279A6B1A718`) and "AppStore iPad 13" (iPad Pro 13-inch M5, `15582216-122D-4EA2-BECF-1B09E7676248`).
