# Mando for Droppy

Your Android phone in the Dynamic Island or notch. A [Droppy](https://getdroppy.app) droplet for
[**Mando**](https://github.com/JosueGalRe/mando): it shows what
Mando mirrors from your phone and lets you act on it without leaving what
you're doing.

<p align="center">
<img src="shots/island-home.png" width="492" alt="Phone on the Dynamic Island with battery, inbox counts, a delivery, a message and music controls">
<br>
<img src="shots/island-hud.png" width="342" alt="A notification with quick replies, close on Mac and dismiss on Android">
<br>
<img src="shots/island-chat.png" width="492" alt="A chat in the Dynamic Island with recent messages, quick replies and a reply field">
</p>

## What it does

- **Phone widget:** click the battery for connection details, then **•••** for phone controls and apps, even when
  Phone shares a row with other widgets. Use the bell and message badges to open the right inbox.
- **Notifications:** close a card on the Mac with ×, or use the crossed bell to dismiss it on Android.
  Search recent and earlier notifications, prioritize a sender or app, or choose Announce, Show only or Hidden.
- **App chats:** open a notification to read the messages Android included and reply while its reply action is live.
  The app icon opens the corresponding Slack, Discord or Telegram conversation when Android supplies a supported
  destination, otherwise the Mac app. The window icon mirrors the phone app. Recent messages stay in memory
  (40 per conversation, up to 50 conversations); dismissed chats are read-only under Earlier. Clear removes this history.
- **Automations:** in Mando's Droppy settings, hide previews away from Bluetooth range, silence notification cards
  nearby, or get alerts after eight seconds disconnected or reconnected. Each rule starts off.
- **Last location:** on the phone, select the Mac, open **More** and turn on **Share last location**. Allow approximate
  location and keep sync running. Mando requests network fixes about every 15 minutes after movement and shares only
  the latest with that Mac. Pause or restart stops sharing. Click the battery for the saved time, accuracy, Maps and
  **Forget location**. Home also shows the last fix offline. Hidden previews hide the location too.
- **Private previews:** switch on Hide previews from the phone menu or battery popover before presenting.
  Automatic detection checks display mirroring and visible sharing indicators every two seconds. Some apps and macOS
  privacy settings hide these indicators. Opening a message or notification explicitly reveals its contents.
- **Drafts:** replies and texts stay in memory until confirmed or the droplet unloads. Check your phone before resending
  an unconfirmed message. A reply confirmation means Android handed it to the app, not that the recipient read it.
- **Clipboard:** search the first 500 characters of phone copies, pin a copy or remove it from Mando on this Mac.
- **Media controls:** when Droppy controls the phone, a shared Phone widget gives the song's row
  back to notifications. The controls return when Droppy switches players. Open Phone on its own
  to see the controls anytime.
- **Files and links:** drop files on the widget to send them to the phone,
  or drag them to **Send to phone** in the file tray, take the phone's files
  from a banner, open a link on the phone, and browse the phone's storage in
  Finder. **Recent transfers** lists the last 20 results this session. Retry sends the original file to the same phone.
- **Thunderstorm:** type a name to text or call that contact, or an app's to
  open it from the phone.
- **Command Center tiles** for the phone's battery, ringing, Do Not Disturb and
  hotspot.
- **Summaries** of long notification lists by Apple Intelligence, on this Mac.
- **Ring the phone**, and open Mando's mirroring and pairing.
- The phone's battery on the **lock screen**, and a **Phone menu** in the
  menu bar.
- **Shortcuts:** Ring, Messages, Notifications, Clipboard and Copy code take a global
  shortcut in Droppy, and `droppy://droplet/mando/ring`, `/mirror`,
  `/messages` and `/pair` work from Shortcuts, Raycast or a hotkey app.

## Requirements

- [Droppy](https://getdroppy.app) 17.0 with DroppyKit 1.35 or later.
- [Mando](https://github.com/JosueGalRe/mando#getting-the-fork) running on the same Mac and paired with your Android phone.
  The widget opens Mando first and falls back to the previous Gossip fork. Droppy's player recognizes both.
  Upstream Gossip doesn't have the bridge this droplet talks to.
  Update both devices for chat history, native chat links, reply confirmations and location sharing.
  Clipboard edits, automatic privacy, SMS confirmations and
  transfer retries require bridge version 2 on the Mac.

## Install

**Coming from Gossip 1.x?** Droppy treats `mando` as a new droplet. Remove the old droplet, install Mando below, then add Phone back to the shelf and reapply your settings. Replace `droppy://droplet/gossip/` with `droppy://droplet/mando/` in your shortcuts. You don't need to pair the phone again.

1. Download `Mando.droplet.zip` from the
   [latest release](https://github.com/JosueGalRe/mando-droplet/releases/latest)
   and unzip it.
2. In Droppy, open **Store → Local droplets** and drop `Mando.droplet` there.
3. Droppy didn't sign this droplet, so it asks before running it, once per
   launch. **Don't ask again for local droplets** turns that off for every
   local droplet.

Droppy checks this repository's releases for updates when the droplet's
Settings page opens, or with **Check for updates** in its options menu.

## License

[Apache 2.0](LICENSE)
