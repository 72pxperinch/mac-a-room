# Sharing mac-a-room with friends

The only thing you send is **`mac-a-room.app`**, found in the `dist` folder.

## How to send it

- **AirDrop (easiest):**
  1. Right-click `mac-a-room.app` and choose **Share › AirDrop**.
  2. Your friend accepts it. They receive the app itself.
- **WhatsApp, Telegram, email, Google Drive, USB stick:**
  1. Right-click `mac-a-room.app` and choose **Compress "mac-a-room"**.
  2. Send the `mac-a-room.zip` that appears.
  3. Your friend double-clicks the zip to get `mac-a-room.app` back.

  A Mac app is a special folder, and chat apps can't send folders. That's why you zip it. Inside the zip is still just the app.

## What your friend sees the first time

mac-a-room isn't sold through the App Store, so macOS asks your friend to confirm they trust it. This happens **once**.

**macOS 15 Sequoia or newer:**

1. Drag mac-a-room into **Applications**, then double-click it.
2. macOS says it "could not verify" mac-a-room. Click **Done**. Don't choose "Move to Trash".
3. Open **System Settings › Privacy & Security**.
4. Scroll down to the message about mac-a-room and click **Open Anyway**.
5. Enter your Mac password, then click **Open Anyway** once more.

**macOS 13 Ventura or 14 Sonoma:**

1. Drag mac-a-room into **Applications**.
2. **Right-click** (or Control-click) mac-a-room and choose **Open**.
3. Click **Open** in the message that appears.

Every later launch works normally.

**For friends who use Terminal:** this one command does the same thing.

```bash
xattr -dr com.apple.quarantine /Applications/mac-a-room.app
```

## Message you can paste

> Here's **mac-a-room**, a little app that shows what's filling up your Mac and cleans it up safely. It works completely offline. It only ever moves things to the Trash, so you can put them back.
>
> **First time opening it:**
> 1. Drag mac-a-room into Applications and double-click it.
> 2. On macOS 15 or newer, macOS will say it can't verify the app. Click **Done**, go to **System Settings › Privacy & Security**, scroll down and click **Open Anyway**.
> 3. On macOS 13 or 14, right-click mac-a-room and choose **Open** instead.
>
> **Then:**
> - Click **Scan Home Folder**. If macOS asks whether mac-a-room can see your Desktop, Documents, Downloads or other apps' data, say **Allow**. mac-a-room only reads sizes.
> - Go to **Clean Up**, click **Select All Safe**, then **Move to Trash…**. Green items are caches that apps rebuild by themselves.
> - Look at the amber items yourself. They're big things like old downloads and backups.
> - Empty the Trash when you're happy, and the space is back.
>
> Needs macOS 13 Ventura or newer. Works on both Apple silicon and Intel Macs.

## Good to know

- mac-a-room never connects to the internet, so it can't phone home or update itself. To give friends a newer version, just send the new `mac-a-room.app` again.
- After a new version, macOS may ask for permissions again. That's normal for apps outside the App Store.
- Renaming `mac-a-room.app` is fine. Don't change anything inside it, or macOS will refuse to open it.
