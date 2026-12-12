# Phone in Droppy

## 1. Identity
An operating surface for a glance or one action without leaving the Mac app in front. Check the Dynamic Island first, then notch and camera island, both alone and in a row.

## 2. Color
Use AdaptiveColors notch surface text levels for content, context and timestamps. Selection blue marks the current page or primary action. Green, blue and gray connection dots always have a text label. Red means a failure or low charge.

## 3. Type
System font, 13 pt semibold for a focused sender, 12 pt for row titles, controls and body text, 11 pt for previews, 10 pt for times, 9 pt for counts. Use monospaced digits for changing numbers.

## 4. Layout
Phone is 420 pt solo or 220 pt paired, 176 pt tall. Only a focused notification or conversation can grow. Apply the host insets once. Wrap the header only when the host supplies a wrap. Leave it fixed while the results or conversation scroll vertically. Quick actions scroll horizontally.

Use the scroll-body-shell pattern for app conversations: keep the chat title and reply field fixed, and scroll only the messages to the latest bubble. Use the SMS bubble layout with the sender above incoming group messages. When the notification expires, replace the composer with a read-only status.

## 5. Components
The battery opens status. PageSwitch owns inbox counts. Home fits whole 36 pt rows with DroppySpacing.xs gaps: reserve space for calls and offers, then one message before transfers, live updates and music. PhoneSearch stays above results. Use row wash controls and Liquid menus for actions.

Phone status prefers a 248 pt popover with `DroppySpacing.md` insets and group gaps. Keep the name and charge together, then [cluster](https://github.com/changeroa/StyleGallery/blob/main/patterns/in-line-grouping/cluster.md) the available connection details without scrolling. Keep the privacy switch above the optional location so it stays put. Explain when sharing or proximity hides previews automatically. Maps is the primary action. Forgetting a location uses a separate icon button with confirmation.

Keep all four glyphs centered regardless of count. Align badges 5 pt above the buttons, reserving the same clearance in paired rows. Keep counts on one line through `99+`: a 13 pt disc for a single digit, an 11 pt capsule for wider counts. Pair the SMS highlight with `selectionForegroundAuto` for Droppy's light and dark accents.

## 6. Interaction
Use Droppy's transitions. Overlay hover actions in the space reserved for the timestamp. On a HUD, × closes locally; the crossed bell removes the notification on the phone. A failed send offers Retry; an unconfirmed send requires checking the phone first.

## 7. Surfaces
Droppy owns the shell and its motion. Only content tiles and inputs get notchSurfaceCardFill with continuous corners or a capsule.

## 8. Accessibility and limits
Name symbol buttons by action and destination. Private previews redact content, imagery and accessible labels together; opening a detail is explicit. Sharing indicators are best effort, so manual privacy is available even in a paired row.
Keep the last location inside phone status, with capture time and accuracy before opening Maps. Hide it in private mode. Automation switches describe their trigger and result and start off.
