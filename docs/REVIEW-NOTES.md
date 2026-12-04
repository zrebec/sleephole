# App Review notes – the source text (build 14)

The text below goes into App Store Connect → the version → App Review Information → **Notes** when build 14 (or a
later build) is submitted; keep it under 4 000 characters (build 14: 3 996). Build 14 (step 14z, 2026-12-04) added
one sentence to ALARMKIT – the optional "Apple Watch buzz before the alarm" (W7, steps 14b2a / 14b2b: a silent AlarmKit
alarm 25s before the wake-up time, off by default) – and shortened other sentences to stay under the limit, without
changing what they say; the heading of LOCK DETECTION lost its build-7 history ("changed in build 7 after ITMS-90699 on
build 6"). Before that, build 10 changed steps 2 and 3 (10b: "Go to sleep" until 30 minutes after bedtime without Strict
mode; 10g: the setup time counts from a later start), and build 9 the 15-minute recipe (the times are set in the
first-run guide) and the Strict mode warning (15 seconds).
Changing the field in App Store Connect needs the owner's yes; keep this file and the field identical.

---

SleepHole is a sleep-habit app. At bedtime the user starts a "night" and a building starts to grow; the phone rests; confirming the wake-up in the morning finishes it. Night by night a small town grows. There is no account and no sign-in.

A WHOLE NIGHT IN ABOUT 15 MINUTES
1. On a fresh install the first-run guide opens. On its page "Your schedule" set Bedtime to about 3 minutes from now and Wake-up to about 15 minutes from now – times set in the guide apply at once. Finish the guide. (In Settings > Schedule a change made within 3 hours of bedtime applies only from the next day, so please use the guide; to see it again, reinstall the app.)
2. Today tab: tap "Go to sleep" (active from 10 minutes before bedtime until 30 minutes after it; 5 minutes with Strict mode on). A short first-night checklist appears once.
3. The first minutes are setup time (5 minutes by default; Settings > Setup time). Then lock the phone; SleepHole must stay the frontmost app, the screen can be off.
4. At the wake-up time the alarm rings. Shake the phone, or type the code shown in Settings > Morning confirmation (accepted from 30 minutes before the wake-up time, so straight away in this short test). The building is finished and stands on the Town tab.
To see the reminder: after the setup time, leave the app - a notification asks you to come back and shows the seconds left. "Cancel night" ends a test at any time.

BACKGROUND AUDIO (UIBackgroundModes: audio)
During a night the app plays the sleep sound the user chose (noise, rain, sound stories) and rings its own alarm at the wake-up time while the phone is locked and the ringer is off. With "Silence" or after the sleep timer, the audio session stays active without sound so that the alarm still rings and the night can be followed. Audio ends when the night ends. The app never records; it does not use the microphone.

LOCK DETECTION
The rule of a night is that the phone rests. The app observes only its own state, with documented UIApplication notifications only: background / foreground, and protectedDataWillBecomeUnavailable / protectedDataDidBecomeAvailable to tell locking the phone from leaving the app. It observes no system lock or display notification. It never blocks or limits other apps and does not use Screen Time APIs. On a device without a passcode with Face ID or Touch ID, leaving the app is not counted (Settings says so).

STRICT MODE (Settings, off by default)
By default, using the phone at night (the device recognised the user and stays in use outside the app for 8 seconds) brings one calm notification. With Strict mode on, a short warning rings as an AlarmKit alarm with a countdown; the app ends it when the phone is locked again, when the user returns to the app, or after 15 seconds. If the phone stays in use, tonight's building is lost.

ALARMKIT (iOS 26 and later)
A backup system alarm at the wake-up time, in case iOS closed the app during the night, and the Strict mode warning above. With "Apple Watch buzz before the alarm" on (Settings, off by default), also an alarm 25 seconds before the wake-up time, silent on the iPhone, so a paired Apple Watch vibrates first; the app ends it at the wake-up time.

EARLY START
"Go to sleep early today" appears from 3 hours before bedtime and asks for a confirmation first.

APPLE HEALTH
Optional and off by default (Settings > "Show when you fell asleep"). The app reads sleep analysis only, to show when the user fell asleep. It writes nothing to Health, and Health data is never stored in iCloud.

WEATHER
The coordinates of the city the user picked in Settings (not the device location) are sent to Apple WeatherKit, or to MET Norway when WeatherKit does not answer. The city search uses Apple Maps.

ICLOUD
With "Sync through iCloud" on (Settings), the user's nights, coins and settings are kept as files in the user's own iCloud Drive container, so the town is the same on all their devices. Nothing else leaves the device: no analytics, no ads, no tracking.
