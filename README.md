# Photo Swipe for Mac

Go through Apple Photos one item at a time. Swipe right to keep, swipe left to request deletion, or use the arrow keys. Press Space to play a video. **Batch Delete** lets you review your picks together before sending them to Photos.

[Download and installation guide](https://photo-swipe-mac.vercel.app/#install) · [Watch the 24-second demo](https://photo-swipe-mac.vercel.app/demo.mp4) · [Build from source](#build-from-source)

**Version 1.1.0 · macOS 14 Sonoma or later · Apple silicon and Intel**

## Install on your Mac

1. [Download Photo Swipe](https://photo-swipe-mac.vercel.app/#install), open the DMG and drag **Photo Swipe** to **Applications**.
2. In Finder, open **Applications** and double-click **Photo Swipe**. If the app opens, jump to [First use](#first-use).
3. If macOS says it can’t verify the developer or check the app for malicious software, dismiss that alert. This build is locally signed and has **no Apple notarization**. Only continue if you trust the source and the download is intact.
4. Open **Apple menu → System Settings → Privacy & Security**. Scroll down to **Security**, find the message naming **Photo Swipe** and choose **Open Anyway**. Authenticate if asked and confirm **Open**. This exception applies only to Photo Swipe.

The button appears for about an hour after you try to open the app. If it’s missing, try opening Photo Swipe from Applications again, then check the settings. On a work or school Mac, your administrator may restrict this option. **Stop if macOS reports damage or malware, or says the app will harm your computer.** [Apple’s safety guidance](https://support.apple.com/en-us/102445) and [first-launch instructions](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac).

<details>
<summary>Verify the 1.1.0 download</summary>

If the DMG is in Downloads, run this in Terminal.

```sh
shasum -a 256 ~/Downloads/Photo-Swipe-1.1.0.dmg
```

Compare the result with `88461a947929fe9e28d6f984ac4e89af46d1cff07e6254a5e9e52b4ad741e5d5`. Discard the file if it differs. A matching hash checks file integrity and does not establish safety.

</details>

## First use

Choose **Try demo** to practice with generated media without granting Photos access. Choose **Connect Photos** when ready to review your System Photo Library. To change an earlier permission decision, open **System Settings → Privacy & Security → Photos** and find Photo Swipe.

**Immediate mode requests real deletion.** With iCloud Photos, deletions can sync to your other devices. Use **Batch Delete** for a chance to review the full selection first.

![Photo Swipe in demo mode with an illustrated sunset and the Keep and Delete controls](Docs/demo.webp)

## Build from source

Use a Mac with recent Xcode Command Line Tools and the macOS SDK. If you need the tools, run `xcode-select --install` and finish the installer first.

```sh
git clone https://github.com/asvirani/photo-swipe.git
cd photo-swipe
./build.sh
open "build/Photo Swipe.app"
```

The default build targets the current architecture. For an Intel and Apple silicon bundle, use `UNIVERSAL=1 ./build.sh` with an SDK that supports both targets. Building again replaces the app in the build directory. Quit any running version before opening another. The app uses local ad hoc signing, the hardened runtime and a Photos Library entitlement. A rebuild may prompt for Photos access again.

## Find photos and videos

The first connection after this upgrade opens **Library** and **All time**. The app keeps your previous keep decisions, then remembers your new filter choices. Library shows visible photos and videos together, newest capture date first. **Videos** includes screen recordings. **Screenshots** uses the Photos screenshot flag. **This year** uses the Mac’s calendar and local time. All time includes undated items.

Kept items are skipped across filters. Use **… → Review Kept…** to clear the keeps for the current selection, including their status in other filters. This only changes your local progress. Refresh picks up changes from other devices or retries items skipped for now.

Hidden items are excluded and macOS can limit what the app sees. Burst groups and assets that Photos marks read-only are protected from deletion. A Live Photo has a still preview. Deleting it includes its motion component.

## Controls

| Action | Keyboard | Mouse or trackpad |
|---|---|---|
| Keep and advance | → | Swipe or drag right, or click Keep |
| Delete in Immediate mode | ← | Swipe or drag left, or click Delete |
| Add to a pending batch | ← | Swipe or drag left, or click Queue |
| Undo the most recent keep or queue action | ⌘Z | Undo keep or Undo queue |
| Cancel an unfinished drag | Esc | Move back to center |
| Play or pause video | Space | Play or Pause below the video |

Arrow keys work without modifiers or focusing a button. Start a drag or two-finger swipe on the picture or video, wait briefly for the release cue, then lift. Short movements, inertia, key repeats and rapid repeated deletes are ignored. Wait a moment to see each new item. If Photos asks for permission, use its dialog.

Videos start paused with the sound muted by default. Click the speaker to change sound and drag the timeline to seek. Playback starts on demand, so a video in iCloud may take time to load. Cancel stops a pending video request. Retry restarts a failed one. Advancing, disconnecting and changing filters release the player.

## Choose when to delete

**Immediate** is the initial mode. A left decision requests real deletion of the displayed item through Apple Photos. If you cancel, the item stays on screen.

**Batch Delete** is optional. Select it to avoid a Photos request on every left decision. Each left decision then adds the displayed item to a local pending batch and advances. The selected mode is remembered. Pending items stay in the batch when you change filters or return to Immediate.

1. Click **Review batch** to see pending items across all filters.
2. Click any preview to toggle selection. Use × to remove an item from the batch and return it to normal review. An unselected item stays pending.
3. Check the selected count. Click **Delete from Photos (N)** to submit only the selected items. This is a real deletion. Apple controls any confirmation dialogs.
4. Cancellation and failure keep the items pending. If any selected item is missing, hidden, protected, or changed since review, the app stops before submission. Remove or deselect affected items before retrying. An unconfirmed operation should be checked in Photos.

Photo Swipe never submits a batch on quit. You can close the window and quit during connection or loading. Close and Quit are guarded while a deletion request is in progress. The app cannot undo a successful Photos deletion.

With iCloud Photos, deletion syncs across devices and may affect Shared Library participants. Check Photos → Recently Deleted for recovery. Items are usually recoverable for 30 days, but recovery may be unavailable, including when iCloud storage is over its limit. See [Apple’s deletion guide](https://support.apple.com/guide/icloud/delete-and-recover-photos-and-videos-mm08b49040b5/icloud) and [iCloud storage guidance](https://support.apple.com/en-us/108922).

## Privacy and implementation

Local preferences store identifiers for kept items, filters, mode, and pending records with the selected flag and metadata used to check identity and revisions. Thumbnails and videos are never stored in the queue. Demo progress is temporary. There is no third-party service, telemetry, or upload code. Apple Photos may fetch the displayed preview and requested video from iCloud. Background prefetching and batch thumbnail requests use locally available data.

Both modes validate stable identifiers, visibility, media type, metadata, revision and edit eligibility, then use one PhotoKit change request per submitted selection. Apple controls prompts, including whether they appear. See [Requesting changes to the photo library](https://developer.apple.com/documentation/photokit/requesting-changes-to-the-photo-library).

## Test with sample media

From this folder, run the following commands.

```sh
./test.sh
./build.sh
codesign --verify --deep --strict --verbose=2 "build/Photo Swipe.app"
"build/Photo Swipe.app/Contents/MacOS/PhotoSwipe" --check-demo
./capture.sh build
./capture.sh build --input-test
./capture.sh build --media-test
```

The build creates or replaces build/Photo Swipe.app. Tools/Artwork.swift generates the icon and still samples. Resources/Swing.mp4 is a bundled synthetic pendulum animation with a quiet test noise track. No external dependencies are needed to build or play it.

Standalone checks use isolated preferences, fake authorization, local Photos predicate evaluation, and fake libraries. Diagnostic builds substitute sample data and a nonactivating panel with simulated focus, local input events and in-memory rendering. The media checks use AVFoundation to play the bundled clip. None of these checks reads a personal library or performs real deletion. They cannot verify physical trackpad hardware, privacy prompts, live PhotoKit operations, or iCloud transfers.
