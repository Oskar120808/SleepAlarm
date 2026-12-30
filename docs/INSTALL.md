# Install SleepAlarm

SleepAlarm isn't on the App Store. You install it from a computer with **atvloadly** or **iloader** and a free Apple ID.

Pick one of the two and keep using it. If you do switch, use the same Apple ID, so the app is installed over the old one and keeps its recordings. The new tool may ask to revoke the old tool's certificate. Other apps you installed with the old tool then stop opening.

A free Apple ID has two limits:

- You can have 3 apps installed this way at a time.
- An app stops opening after 7 days unless you [renew it](#renew-it-within-7-days).

## With atvloadly

1. Unlock the iPhone and connect it to the same Wi-Fi as the computer that runs atvloadly.
2. Open atvloadly and click the iPhone under **Paired Devices**. If it isn't there, [add it first](#add-the-iphone-to-atvloadly).
3. Click **Source**, then **GitHub**.
4. Enter `Oskar120808/SleepAlarm` and click **Fetch**.
5. Select `SleepAlarm.ipa` from the newest version.
6. Under **Apple ID or Certificate**, choose your Apple ID.
7. Leave **Install updates automatically** off. It installs new versions between 03:00 and 06:30, which would close the app in the middle of a night.
8. Click **Install**. Keep the iPhone unlocked until atvloadly says **Installation Successful**.

To install a newer version later, click **Check for updates** on atvloadly's home page, then **Update** next to SleepAlarm.

### Add the iPhone to atvloadly

You only do this once.

1. On the iPhone, go to **Settings > Privacy & Security > Developer Mode** and turn it on. The iPhone restarts. Unlock it, tap **Enable** and enter your passcode.
2. On the computer, install [iTunes](https://apple.com/itunes/download/win64) and download [idevice_pair](https://github.com/jkcoxson/idevice_pair/releases/latest/download/idevice_pair--windows-x86_64.exe).
3. Connect the iPhone with a cable, unlock it and tap **Trust**.
4. Open idevice_pair and choose the iPhone. **Wireless debugging** and **Developer mode** should both say **Enabled**.
5. Choose **Remote pairing**, click **Create**, then **Save to file…**. Keep the iPhone unlocked on the Home Screen while it works.
6. In atvloadly, click **Add New Device** and open the **iPhone / Vision** tab.
7. Choose the iPhone, upload the file you just saved and click **Start Connecting**.

If **Developer Mode** isn't in Settings, do steps 2 and 3 first and open idevice_pair once. iOS only shows it after a computer has tried to pair.

## With iloader

1. On the computer, install [iTunes](https://apple.co/ms) and [iloader](https://iloader.app).
2. Download [SleepAlarm.ipa](https://github.com/Oskar120808/SleepAlarm/releases/latest/download/SleepAlarm.ipa).
3. Connect the iPhone with a cable, unlock it and tap **Trust**.
4. In iloader, enter your Apple ID and password, click **Login** and type the code Apple sends you.
5. Click your iPhone under **iDevice**.
6. Click **Import IPA** and choose `SleepAlarm.ipa`. Keep the iPhone unlocked until iloader says **Operation completed**.

If signing in fails, change **Anisette Server** under **Settings** to **iloader** and try once more. Don't keep trying: after repeated failures Apple can lock your account until you unlock it at [iforgot.apple.com](https://iforgot.apple.com).

If the iPhone isn't listed, check that iTunes can see it, then click **Refresh**.

If iloader says **Maximum certificates reached**, apps you installed with another tool can stop opening when you continue.

## First start

1. If iOS says the developer isn't trusted, go to **Settings > General > VPN & Device Management**, tap your Apple ID and tap **Trust**.
2. If iOS says Developer Mode is needed, turn it on as described in step 1 [above](#add-the-iphone-to-atvloadly).
3. Open SleepAlarm and allow alarms, notifications and Bluetooth when it asks.

Two things can stop SleepAlarm from waking you, and it can't notice either of them:

- Don't hide the app or lock it with Face ID. iOS then [doesn't ring its alarms](https://developer.apple.com/forums/thread/797158).
- Don't set another alarm for the same minute, not even in the Clock app. They can [silence each other](https://developer.apple.com/forums/thread/855535).

## Connect the band

The band only sends its heart rate to other apps if you allow it. You do this once:

1. Open Google Health, go to **Connections** and tap your band.
2. Tap **Share heart rate**, then **Get started**.
3. Turn on **Always visible**.
4. Open SleepAlarm with the band on your wrist. Your heart rate should appear within a few seconds. If it doesn't, the start screen says what's wrong.

## Renew it within 7 days

**atvloadly** renews the app by itself about a day before it expires, but only while the iPhone is unlocked and on the same Wi-Fi. Going by atvloadly's code, this doesn't reinstall or close the app. Look at the **Expiration Date** on its home page once a week, and click **Refresh** if it's close.

**iloader** doesn't renew it. Repeat steps 2 to 6 at least every 7 days. Do it during the day, because installing closes the app.

Deleting the app from the iPhone also deletes everything it recorded. Installing over it doesn't.
