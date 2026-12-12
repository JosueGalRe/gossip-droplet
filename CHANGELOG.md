# Changelog

## [2.0.0] - 2026-12-12

- Renamed the droplet to Mando. Install `Mando.droplet` as a new local droplet and remove the old Gossip droplet.
- Changed the shortcut prefix to `droppy://droplet/mando/`. The Mac app keeps its paired devices.

## [1.9.1] - 2026-12-12

- Open Mando from the phone widget, falling back to the previous Gossip app when Mando isn't installed.
- Recognize either Mac app in Droppy's media player.

## [1.9.0] - 2026-12-12

- Added the ••• menu to the battery popover for quick access to phone controls and apps in compact layouts.
- Grouped battery and connection details, explained when previews are hidden automatically, and made Open in Maps the primary location action.
- Added recent conversation bubbles, replies and native chat links when the phone supplies the destination.
- Added optional Bluetooth privacy, nearby quiet mode and connection alerts.
- Showed the phone's last shared location, time and accuracy in phone status and offline on Home.
- Loaded phone app settings as they scroll into view.

## [1.8.0] - 2026-12-11

- Kept drafts per conversation and notification in memory. Added sending, retry and unconfirmed states backed by Gossip's phone acknowledgements.
- Added clipboard search, pinning and deletion, recent transfers and retries for unsuccessful outgoing files.
- Added shortcuts for notifications and the clipboard, and favorite phone apps to the options menu.

## [1.7.0] - 2026-12-11

- Added private previews with a manual switch and automatic detection of supported screen sharing indicators.
- Added app and sender priorities, a single Announce / Show only / Hidden menu, burst counts and optional quiet alerts for apps running on the Mac.
- Made current and earlier notifications searchable and excluded recognized login codes from notification history.

## [1.6.0] - 2026-12-11

- Moved battery and inbox counts to the header and fitted calls, files, messages, live updates and music into whole rows at 176 points.
- Gave notification text the card's width, moved actions below it and separated closing on Mac from dismissing on the phone.
- Added a shortcut to open Gossip while reconnecting and rejected oversized drops instead of silently skipping files.

## [1.5.0] - 2026-12-11

- Added the phone to Thunderstorm: its contacts to text, call or copy, its apps to open on this Mac, and commands that ring it, copy its latest login code, show its messages or files and mirror its screen.
- Added Command Center tiles: the phone's battery, which opens the phone's menu, and switches for ringing, Do Not Disturb and the hotspot.
- Added Send to phone to the file tray's quick actions, with the real progress; a web link opens on the phone.
- Drew the phone's live notification as a ring the size of Droppy's own when it shares the notch with another activity.
- Fixed a notification or conversation opened from the Home row going back to it, cut off at the sides, on Droppy 17's nightly.
- Requires a Droppy with DroppyKit 1.35.

## [1.4.0] - 2026-12-04

- Sent files dropped on the widget to the phone, and brought the phone's files in through a banner with Accept and Decline, then as rows to drag out of the widget.
- Opened a dropped web link, or the one copied on this Mac, on the phone, and called a contact from Messages.
- Added a notification button that opens the matching Mac app (Slack, Telegram, Discord and others) and one that opens the notification's link on this Mac.
- Showed calls as Droppy's own call activity, ringing at attention, with Hang up on the home page.
- Summarized long app groups and Earlier with Apple Intelligence, on this Mac only and where its model is available.
- Added Show files in Finder to the phone's options: its storage as a read-only volume.
- Left the phone's song to Droppy's own music row and player, now that Gossip's Mac app is the Now Playing session, so it shows once; the live activity keeps the phone's live notifications, and each queue row has its cover.
- Requires the Gossip fork's apps from 2026-12-04 for files, links, calls and Finder; with an older one those stay out of sight or say what to update.

## [1.3.0] - 2026-12-02

- Added a shortcut that copies the phone's latest login code, and Droppy banners for copied codes, clipboard copies and errors in place of the notice card.
- Offered the phone to AI apps connected to Droppy (status, notifications, login codes, clipboard, contacts, replies and texts), off until switched on in settings.
- Added New message on the Messages page, with the recipient found among the phone's contacts as it is typed.
- Kept a day of the notifications that left the phone under Earlier, with Clear, and added Snooze for 15 minutes, an hour or four hours.
- Showed the phone's network and signal, and whether it is near this Mac, on the home page; added "Lock this Mac when it leaves" to the phone's options.
- Brought the phone's queue, shuffle and repeat into Droppy's player, a volume track to the home page's player, and the playing app's icon on its artwork.
- Requires the Gossip fork's matching Mac and Android apps for snooze, contacts, network, proximity, the queue and the volume track; with an older one those stay out of sight.

## [1.2.0] - 2026-12-02

- Brought what the phone is playing into Droppy's own player: the Music widget, the floating player, the lock screen and lyrics, with play, pause, skip and seek sent back to the phone.
- Enlarged the home page's volume buttons to Droppy's list-row size and sized the battery column to a third of the card.
- Requires Droppy 17 with DroppyKit 1.31.

## [1.1.0] - 2026-11-29

- Added a Clipboard page: what was copied on the phone, pinned first and then newest; a click copies it again.
- Moved the header beside the camera on MacBooks with the camera island, at Droppy's header height everywhere else.
- Gathered ringing the phone, its hotspot, Do Not Disturb, mirroring and its apps into one options menu.
- Restyled every button and the page switch like Droppy's own, and the settings' menus with Droppy's.
- Widened notification cards on the island and faded the quick actions at the edge instead of cutting one off.
- Moved the live activity's progress ring into the end of the compact row.
- Requires a Droppy with DroppyKit 1.30.

## [1.0.0] - 2026-10-27

- First release.
