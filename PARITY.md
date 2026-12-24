# Parity with the web

What the web app does that this app also does, what it leaves to the website on
purpose, and what it doesn't do yet. The web is the reference: the server and
the web app ship as one image, so whatever the web does is what the API
supports. This app aims for parity of function and layout on public-facing
features first, then member actions, in a native iOS feel rather than the web's
styling.

**Last checked:** web `v0.38.0` (`54c03ec`) against app main `9abfd28`, on
2026-12-06. Since then only the release notes' client sections have been
read, through `v0.45.0`; the route table has not been compared again.

## Keeping it current

At every web release:

1. Read the release's **For client developers** section in
   `release-notes/vX.Y.Z.md` (required from v0.36.0, see web
   `docs/adr/2026-11-11-a-release-says-what-it-means-for-clients.md`). If
   `client_breaking` is true, fix that first. A broken post or a misread field
   comes before any new feature.
2. Compare the web's route table (`addRoute` in `web/src/App.svelte`) and the
   rest of the release notes against this file. Add rows for anything new, and
   move rows whose status changed.
3. Update **Last checked** above.

When this app learns a route that a link should open, change `Links.swift`
and the web's `appleLinkComponents` (`internal/handler/native_apps.go`)
together. The web test `TestApplinksClaimMatchesTheClientsRoutes` holds the
two to each other.

**Statuses:**
- **Built:** the app does what the web does.
- **Partial:** the app does part of it; the note says what's missing.
- **Not yet:** missing, and wanted.
- **Website:** left to the website on purpose; the app links out or doesn't offer it.
- **Redirect:** an old address the web forwards; the app follows the same forwarding.

## Pages

| Web route | Status | In the app | Notes |
|---|---|---|---|
| `/`, `/patches`, `/my` | Built | `QuiltHome`, `QuiltBrowser`, `QuiltCanvas` | Quilt, My Quilt, list mode |
| `/map`, `/map/my` | Built | `QuiltMap` | Zoom buttons and the in-view lens left out |
| `/events`, `/events/my` | Partial | `Events`, `EventFilters`, `EventMarks` | Rows lead with the calendar square and state cancelled, going, how often it repeats and up to two co-hosts. Muted patches sit at the foot of the whole-quilt list. Date presets, tag filter. Since v0.38.0 the web offers Subscribe here, to each selected tag's feed or the quilt's (`tags/{name}/events.ics` and `.rss`, `events.ics` and `.rss`); the app has none. An `/events` link's view (`when`, `from`, `to`, `tags`, `q`) isn't read, so it opens unfiltered. The tag filter narrows only the pages loaded, which the web stopped doing in v0.38.0. No search inside a patch's calendar yet (below) |
| `/events/:id` | Built | `Events` (detail), `EventMarks`, `EventHosts`, `EventRepeat` | Cancelled, paid, "I'm going", the rule a date repeats by, "Hosted by" and the co-host handshake, detach. Replacing one of your own events when confirming a co-host, and naming a patch on another quilt, stay on the website |
| `/events/new`, `/events/:id/edit` | Built | `EventForm`, `EventPosting`, `EventEditing`, `EventRepeat`, `EventHosts` | Opened from the patch, not as a bare page. Paid event, Repeats and co-hosts included |
| `/discover` | Built | `Discover` | |
| `/dashboard` | Partial | `Dashboard` | Attention needed, Add a patch. Since v0.36.0 the web splits "Needs you" (invitations, requests, votes owed, then your own requests waiting on an answer) from "Coming up", and every line names its patch |
| `/notifications` | Partial | `Notifications` | Rows don't name the sender (`node_name`). The web dropped its category chips; the app keeps them |
| `/activity` | Not yet | | What's New feed, `GET /api/v1/activity`. The web has no link to it yet either |
| `/about`, `/label`, `/lining`, `/governance`, `/privacy`, `/terms` | Built | `QuiltInfo` | One info stack on the account menu. About's invite-only line isn't here (below) |
| `/ai` | Not yet | | Patchwork & AI page, `GET /api/v1/ai`. Belongs in the `QuiltInfo` stack and in `Links.swift` |
| `/patches/:slug` | Built | `PatchProfile`, `PatchProfileParts` | Docked profile and four glimpses. |
| `/patches/:slug/events` | Built | `PatchCalendar` | ICS and RSS subscribe |
| `/patches/:slug/members` | Partial | `PatchMembers` | Since v0.36.0 the web lists outstanding invitations to admins, each with who sent it (`invited_by`); the app shows only their count. Since v0.37.0 an admin's row acts follow how the patch decides: Propose removal where the members vote, Remove and Ban (with an optional end day) where an admin decides or the patch decides at its meetings, with the web's note under the list |
| `/patches/:slug/governance` and below: docs, history, propose, proposals, record, rules, new | Partial | `Governance`, `PatchGovernance`, `GovernanceDocuments`, `DocumentAuthoring`, `ProposalDetail`, `ProposalForm`, `RulesChange*` | v0.36.0's governance additions aren't here yet, nor the early-close warning (below). v0.37.0's removal proposals are (below), and so are v0.43.0's sense checks, reject reasons and withheld voter names; raising a sense check, revising a proposal and outcome notes are not (below). The interim-admin offer has no Accept or Decline (below) |
| `/patches/:slug/noticeboard`, `/:id`, `/new` | Built | `PatchNoticeboard`, `NoticeDetail`, `Noticeboard` | |
| `/patches/:slug/claim`, `/setup` | Built | `Claiming`, `PatchCreation` | |
| `/patches/:slug/settings/info`, `/appearance` | Built | `PatchForm` (edit mode), `PatchSettings` | Edit patch, from the profile's ⋯ menu |
| `/patches/:slug/settings/members`, `/noticeboard` | Partial | `PatchAdmin`, `JoinRequests`, `NoticeReports` | Doors at the head of the admin's rooms. A request from a follower wears a "follows" pill and drops the "Asked" day the listing can't give. Followers have their own room, each with Invite and Ban. The removed list is Banned, with each ban's end or its vote, and Lift ban |
| `/patches/:slug/settings/intro`, `/sources`, `/notifications`, `/verification`, `/danger` | Website | | Admin-only. The edit form links out |
| `/patches/new`, `/submit` | Partial | `PatchCreation`, `PatchSuggestion` | Since v0.36.0 the web asks a new patch's timezone (`POST /nodes` takes `timezone`); the app sets it only in Edit patch. Since v0.38.0 the web runs creation in four steps (About, Where, Appearance, How it's run, `?step=N`) and offers the block drafter at Appearance; the app is one form with a preset tile, and leaves drafting to the website as Patch Settings does. Still one `POST /nodes` |
| `/quilts/:host/patches/:slug` | Partial | `RemotePatch` | Read-only; no Follow for a patch on another quilt (`users/me/remote-follows`) |
| `/users/:username` | Built | `PersonProfile` | |
| `/invite/:token` | Built | `AccountInvites` | Doesn't yet say who sent the invitation (`invited_by` on `users/me/invitations`, v0.36.0) |
| `/login`, `/signup/complete`, `/welcome` | Built | `SignIn`, `Welcome`, `Passkeys` | Code sign-in and passkeys. Doesn't say before the address that the quilt is by invitation (below) |
| `/login/link/:token`, `/claims/verify-email` | Website | | Email links. They stay in the browser and aren't claimed by app links |
| `/settings`, `/settings/notifications`, `/settings/patches`, `/settings/security` | Built | `Settings`, `NotificationPreferences`, `MyPatches`, `Passkeys` | |
| `/settings/blocked` | Built | `BlockedPeopleSettings` | Each with Unblock; the rest of a row opens the person |
| `/settings/quilts` | Not yet | `QuiltSwitcher` (device only) | Connected quilts synced with the account (`users/me/quilts`) |
| `/admin`, `/admin/*` | Website | | Instance administration. So are v0.37.0's Administration card on a profile and v0.38.0's escalated reports and Label messages (`admin/label/messages`) |
| `/patches/:slug/` + `manage*`, `charters*`, `proposals*`, `events/:id`, `governance-setup` | Redirect | `Links.swift` | |

## Features that span pages

| Feature | Status | In the app | Notes |
|---|---|---|---|
| AI disclosure: the question on every form that posts, the "Made with AI" tag, the patch's AI work badge, the reader's hide switch, the `unlabelled_ai` report reason | Built | `AIUse`, the posting forms, `Events`, `NoticeDetail`, `ProposalDetail`, `PatchCard`, `Settings` | Web ADR 2026-10-20. Follows the quilt's `ai_disclosure`; on `required` a post is refused in the form, before the server would refuse it |
| Struck records on the governance Record (v0.36.0, client-breaking) | Built | `GovernanceRecordEntry`, `GovernanceRecordList` | A record marked `entered_in_error` stays on the Record, crossed out and muted, under the web's "Entered in error. This record counts for nothing." Council entries name who stood down (`stood_down`). The `seat` entries (a seat added or removed with the council's new size, vacated, stepped in, made admin) read as the web's do. Striking a record is still the website's |
| Blocking a person (web #494, ADR "a block is the reader's, not the room's") | Built | `Blocking`, `PersonProfile`, `NoticeDetail`, `PatchNoticeboard`, `PatchProfile`, `ProposalDetail` | Block beside Report on a profile, a notice, a reply and a proposal comment; the web's sheet as a full-height sheet with its "also report" toggle. A blocked person's notice, reply or comment reads "Hidden. You blocked {name}" in its place, and an admin keeps their tools on it. No toast: the item changing is the confirmation, and VoiceOver says it |
| Replies to replies under a proposal (v0.38.0, client-breaking) | Built | `Discussion.rows`, `ProposalDetail` | Three levels, as the web draws them. Reply, Edit and Delete are offered at every level, as web #515 has them; a reply under the third joins its parent's replies, and anything deeper is drawn at the third rather than lost |
| Invite-only quilts at sign-in (v0.38.0, client-breaking) | Built | `SignInFlow`, `SignInSheet` | `invite_required` from verify, or from signup, ends on "No account for this address" and the web's sentence, with "Use a different email". The invite link itself is the website's |
| Invite-only quilts, said up front (v0.38.0) | Not yet | | `invite_only` on `GET instance` isn't read. The web's sign-in says "New accounts on {quilt} are by invitation" before an address is typed and drops "Create an account"; About says it too, with "Join {quilt}" leading to sign-in |
| Requests and invitations beside a follow (v0.37.0, client-breaking) | Built | `Relationship`, `RelationshipControls`, `MyPatches`, `Dashboard`, `JoinRequests` | A follower's request (`requested` on `me/nodes`, or a pending row on an older quilt) is worn beside Following on the patch head, with Withdraw request; somebody who asked without following can Follow while they wait. The row is under both Following and Requested on the Dashboard and in My Patches, which offers no second request and asks the day from `requested_at`. A follower's invitation sits under Following with Accept and Decline, naming who sent it (`invited_by`). The head still offers no "Become a member" rung beside Following, as before; a follower asks from My Patches |
| Removing a member the patch's way (v0.37.0, client-breaking) | Built | `PatchMembers`, `PatchAdmin`, `JoinRequests`, `ProposalForm`, `ProposalPosting`, `ProposalDetail` | Where the members vote, a row offers Propose removal, which opens the proposal form as a Removal on that person (Remove or Ban, days, and for an admin "Ban them now while the members vote"); the Removal type is also on New proposal. Elsewhere Remove (`status: "removed"`) and Ban (a sheet with an optional end day, `banned_until`) are two acts. A refusal puts the row back and re-reads the rules. A removal shows as "Removal" or "Ban" on the list and says what it does on its page. The confirmation lines are the app's own; the web says only "Are you sure?" |
| Sense checks, shown and answered (v0.43.0, client-breaking) | Built | `SenseRules`, `SenseMark`, `ProposalDetail`, `PatchGovernance`, `PatchProfile`, `Dashboard` | `sense_check` is read as `true`/`false` on a row and as the counts object on the page. A sense check never reads as a vote: "Sense check" on the list row (with "asked by"), the profile glimpse and the page's type line, its own banner and clock ("closing" once the time is up), no tally, buttons, voters or decision acts. The page answers with Looks good, Could be better and Needs a rethink, takes an answer back, and shows the counts as muted shares of those who answered, with "N of M members answered" and "Nothing is decided by a sense check." Its author withdraws it while its clock runs. The overview's Proposals row counts only proposals, and a row of its own says "N sense checks" (`open_sense_checks`) and opens the same list; the Dashboard's open count leaves them out |
| Raising a sense check, and building on one (v0.43.0) | Built | `ProposalForm`, `ProposalDetail`, `ProposalChanges` | A Proposal / Sense check choice on New proposal, where the overview counts sense checks (an older quilt would open a real vote). "Raise as a proposal" opens a form with its words |
| A reject that says why (v0.43.0, client-breaking) | Built | `VoteRules.asksReason`, `RejectReasonSheet`, `ProposalDetail` | Where `reject_needs_reason` is true and the reader holds no live reason (`my_reason_comment_id`), Reject (in the card or the bar) opens a sheet for the reason, posted with the vote; a reader whose reason was deleted is asked again. Never offered on any other vote. The reason's comment wears "Reason for rejecting", deleting it says the reject stays, and a rejecting voter's row offers Reason, which scrolls to it. The web hides its sticky bar on such a proposal; the app keeps it, and its Reject opens the same sheet |
| Removal votes keep their names back (v0.43.0, client-breaking) | Built | `VoteRules.voterNamesNote`, `ProposalDetail` | The web's sentence for `voter_names` (`after_close`, `withdrawn`, `room_only`, `never`) stands in place of the voter list, with no Show voters. Entries marked `withheld` with no `voter_names` are left out rather than drawn as "Someone" |
| Suspended accounts (v0.43.0, client-breaking) | Built | `QuiltSession`, `Suspended`, `API`, `Settings`, `StepUp` | `suspended_at` on `auth/me` holds the account apart (the app reads `auth/me` after every sign-in, because the sign-in answers don't carry it), and the quilt's tabs give way to one page: since when, an appeal to the stewards (`users/me/suspension`, `…/appeal`) with their reply, Download my data, Delete account, Sign out, the privacy policy and user agreement, and Switch quilt. A `403` with `"suspended": true` from anywhere asks `auth/me` again. Deleting while suspended names the patches only the stewards can hand on, and the Confirm sheet never offers to make recovery codes (refused while suspended); it offers to add a passkey where the app can use one. Coming back to the app reads the account again, so a lifted suspension lets the quilt back in |
| Notification types from v0.43.0 | Built | `Notifications` | `proposal.revised`, `.outcome`, `.review_due`, `.sense_check`, `.sense_check_closed` and `admin.claim_verified` show the server's title and body, and a link to a proposal opens it here |
| Changing how you sign in (v0.45.0, client-breaking) | Built | `StepUp`, `Settings`, `Passkeys` | Adding or removing a passkey, or making recovery codes, on a sign-in older than the quilt's fresh window (`fresh_signin_minutes`) opens the Confirm sheet with the web's reason, and Sign out as the second way through |
| Link addresses refused (v0.40.0, v0.41.0) | Built | `LinkAddress`, `PatchForm`, `Settings` | A patch's or profile's link with a scheme other than http or https is answered in the server's words before it is sent; the server adds `https://` to an address typed without one. Every other refusal is the server's sentence, sentence-cased |
| Outcome notes (v0.43.0) | Built | `ProposalChanges` | "What happens next" on a settled proposal or a closed sense check: read, add with an optional review date, withdraw. The Record shows the latest note |
| Several locations on a patch (v0.43.0) | Built | `PatchLocations`, `QuiltMap` | About lists them, the map marks each, and Edit patch keeps the list by the whole-list PUT. A quilt that sends no `locations` keeps the one address field |
| Revising an open proposal (v0.43.0) | Built | `ProposalChanges` | Edit, for its author, with what changed; the history lists each edit and its line diff |
| Votes that close early (v0.37.0, client-breaking) | Partial | `ProposalDetail`, `Governance` | The proposal is read again after every vote, so a vote that closed on turnout reads closed. Missing: the warning before the ballot that would close it (`closing_ballots`), the "Closes early once everyone eligible has voted" line (`closes_on_turnout`), and "You did not vote." (`could_have_voted`) |
| Smaller additions in v0.43.0 | Not yet | | An election's tie line (`election_tie`), the proposals feed, and the "followers" wording and follower counts on every patch |
| Governance from v0.36.0 | Not yet | | A member can stand for a vacant seat (a membership proposal naming themselves). A member can file minutes on a patch that decides elsewhere (always members-only). The meeting-place note (`venue_note` in the rules) shows on the Governance tab and is edited with the rules. An admin can strike a record (`POST nodes/{slug}/attestations/{id}/strike`, step-up). Rules changes already carry `venue_note` through untouched |
| Interim-admin offer (`membership.interim_offer`) | Not yet | | Accept or Decline on the governance overview: `POST nodes/{slug}/interim-offer/accept` and `/decline` |
| Nonprofit badge (`nodes.nonprofit`) | Built | `PatchProfile`, `PatchForm`, `PatchSuggestion` | Shown on the patch head; set on create, on suggest and in Edit patch |
| Search inside a patch | Not yet | | `search=` on `/events`, `/nodes/{slug}/proposals`, `/nodes/{slug}/members`, as `.searchable` |
| Filter chips (web ADR 2026-10-29) | Partial | `FilterSheet` | The web shows one row of chips on the canvas, plus a find field; the app shows every chip in a sheet |
| Event co-hosts (v0.38.0) | Built | `EventHosts`, `EventForm` | Asked, confirmed and removed from the event's page or the form, with "Can edit". Co-hosts of every date (`event-series/{id}/links`) need a quilt newer than v0.45.0; an older one is told so in a line |
| Repeating events (v0.38.0) | Built | `EventRepeat`, `EventForm` | Weekly on chosen days, monthly by date or by weekday, with an interval and a last date. Edit this date, this and later, or every date; Stop repeating |
| Feedback (v0.38.0, the quilt's own since v0.44.0) | Built | `Feedback`, `QuiltInfo`, `LabelView` | `POST label/message`, no account needed. On About this quilt, the footer and the Label. "Something is broken" sends the app and system version, shown above Send |
| How the quilt is drawn (v0.42.0 to v0.45.0) | Built | `QuiltCloth`, `QuiltCanvas`, `QuiltBadges` | The tile gap and its growth close up, the lattice, weave, seam ink and stitch, bare corner marks with the reader's star or heart, the motif inside the name badge, and the dashed badge on an unclaimed patch. A repeating event sizes a tile once (`sizing_event_count`). The web's bevel, folds and `?quiltx=` variants are off there by default and not built here. Covers and card miniatures still wear the old disc marks |
| Events since v0.41.0 | Built | `EventMarks` | Going, paid, muting a patch's events (patch menu), cancelled. "Cancel event" is offered only where the quilt sends `cancelled_at` (after v0.45.0) |
| A person in a patch (v0.41.0) | Built | `YouInPatch`, `MyPatches`, `PatchMembers` | "You in this patch", from the patch's standing mark and from My Patches: the name you go by there, a title you may hand back, and what the patch may send you. A patch's admins give titles and clear a name from a member's row |
| Noticeboard since v0.41.0 | Built | `NoticeDetail`, `Mentions`, `ModerationLog` | Pinning, reactions on notices and replies, names offered after an "@" and drawn as links, and the moderation log. "@Hidden member" and its kin read as plain words, not a muted chip |
| Inviting by link or email (v0.42.0) | Built | `PatchInvites`, `JoinRequests` | The link and the emailed invitations are on Invite somebody, for the patch's admins. A `/join/{token}` link opens a page with Join on it, and the account menu takes a pasted one |
| Help requests and volunteering (v0.45.0) | Built | `Help`, `HelpDesk`, `HelpRequestViews`, `HelpGlimpse` | Lend a hand (signing up, what you were put on, and the coordinators' requests and volunteers), Ask for a hand, and one request with its acts. Setting it up is Patch Settings, on the website |
| Home patch, "Not following yet", What's new (v0.42.0) | Not yet | | `home_patch` and `whats_new` on `GET instance`; the lens is client-side |
| Reporting a proposal comment (v0.38.0) | Built | `ProposalDetail`, `NoticeReports` | Report on every comment that isn't the reader's own. The patch queue names a comment as one, opens its proposal and offers dismiss and remove; a report about the viewing admin's own comment says another admin answers it |
| Reporting a patch, an event or a proposal | Built | `PatchProfile`, `Events`, `ProposalDetail`, `NoticeDetail` | Report in a patch’s More menu (never to its own admin), on an event and on a proposal, for anyone signed in. The report goes to the instance admins |
| Bell dropdown | Built | `Notifications` | Desktop-only on the web; a phone gets the page, like the app's sheet |
| Long lists past page one | Built | `MembershipPage`, `PatchCalendar` | Cursors followed |
