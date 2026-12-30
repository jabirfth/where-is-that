# Google Play listing

What to enter in Play Console for Where Is That. Prepared on 2026-12-30 for version 0.7.0 (version code 7). The steps to publish are in [internal-testing.md](internal-testing.md).

## Store listing

| Field | Value |
|---|---|
| App name | Where Is That |
| Package | `com.ilfaitout.whereisthat` |
| Default language | English (United States), en-US |
| Category | Productivity |
| Contact email | the developer's address, entered in Play Console only (never in this repository) |
| Website | https://github.com/jabirfth/where-is-that |
| Privacy policy | the URL recorded in [internal-testing.md](internal-testing.md), "Privacy policy URL" |

### Short description (80 characters at most)

```text
Photograph your things, note where they are kept, and find them again.
```

70 characters.

### Full description (4000 characters at most)

```text
Where Is That helps you find the things you put away.

Take a photo of an item, give it a name if you like, and say where it is kept: the attic, the garage shelf, box 3. Later, search by name or browse your places to see what each one holds.

• Record an item in a few taps, with a photo from the camera or the gallery.
• Places can sit inside other places: Garage › Shelf 2 › Box 3. Each item shows its full path.
• Search as you type, rename, move and remove places, and move or delete several items at once, with undo.
• Everything works offline.

Your data stays yours
• There is no server and no account to create. The app collects no data, and has no ads and no analytics.
• Optional backup to your own Google Drive, in a hidden folder that only this app can see. Photos are sent only if you choose, compressed, and on Wi-Fi only by default.
• Optional encryption of the cloud copy with a passphrase only you know.
• Export everything to one file, protected by a passphrase if you want, and import it on another phone.

Made for everyone
• Works with TalkBack, with the largest text sizes, and in light and dark themes.

Where Is That is free and open source.
```

### Graphics

| Asset | Requirement | Source |
|---|---|---|
| App icon | 512 × 512 PNG, 32-bit | exported from the launcher icon |
| Feature graphic | 1024 × 500 PNG or JPEG | to make: the app name on the app's colours |
| Phone screenshots | 2 to 8, PNG or JPEG, 320 to 3840 px per side, 9:16 | the list below |

### Screenshots

Take them on the `wit_api36` emulator (Pixel 6, 1080 × 2400), in the light theme, with sample items: no personal photos and no real addresses.

1. **Home**: the item list with photos, names and places.
2. **Item**: an item with its photo, name and full place path.
3. **Places**: the places screen, one place open showing what it holds.
4. **Settings**: cloud backup connected, photo backup and encryption.
5. **Export**: the export screen with the counts and the photo choice.

For each screen, from Git Bash with the emulator running:

```bash
adb=/c/dev/worktools/android/platform-tools/adb.exe
"$adb" exec-out screencap -p > home.png
```

`exec-out` keeps the PNG bytes intact (`adb shell screencap` adds line-ending changes on Windows). Keep the files outside the repository.

## App content

### Privacy policy

The URL in [internal-testing.md](internal-testing.md).

### Ads

The app contains no ads.

### App access

All functionality is available without special access: no sign-in is needed. Cloud backup is optional and uses the tester's own Google account; reviewers do not need it.

### Content rating (IARC questionnaire)

- Category: Utility, Productivity, Communication or Other.
- Violence, sexuality, language, controlled substances, gambling: no.
- Users can interact or exchange content with other users: no. The export file is shared only by the owner, through Android's share sheet, to an app of their choice.
- Shares the user's location: no. Photos sent to the cloud have their location data removed.
- Allows purchases: no.

Expected rating: Everyone (PEGI 3).

### Target audience and content

- Age groups: 18 and over. The app is not designed for children, and choosing children would bring the Families policy requirements.
- The store listing does not appeal to children.

### Data safety

Internal testing apps are exempt from the form. The answers below are prepared for a later track.

| Question | Answer |
|---|---|
| Does the app collect or share any of the required user data types? | No |
| Is all user data encrypted in transit? | Yes: the only network traffic is to Google Drive, over HTTPS |
| Can users request that data be deleted? | Yes: deleting the app removes its data; the cloud copy is in the user's own Drive and is removed from Drive settings, *Manage apps* |

Reasoning: nothing is sent to the developer or to a third party. The optional cloud copy goes, at the user's request, to the user's own Google Drive app folder. Check this answer against Play's help on "data collection" when the form becomes mandatory, in case Play counts a transfer to the user's own account.

### Government app, financial features, health, news

None.

## Permissions

Release 0.7.0 (`aapt2 dump permissions` on `app-release.apk`, 2026-12-30):

| Permission | Used for |
|---|---|
| `android.permission.INTERNET` | optional cloud backup to Google Drive |
| `android.permission.ACCESS_NETWORK_STATE` | sending photos on Wi-Fi only |
| `com.ilfaitout.whereisthat.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` | added by AndroidX for the app's own internal broadcasts; not shown to the user |

Compared with 0.6.0 there is no new permission (FR-024): the only Android dependency added in 0.7.0 is `file_picker`, whose manifest declares no permission, only the `queries` for the system file picker. The biometric and fingerprint permissions that a library would add are removed in `app/android/app/src/main/AndroidManifest.xml`. Camera and gallery go through the system picker, so there is no camera or storage permission.

Badging of the same build: version code 7, version name 0.7.0, target SDK 36, minimum SDK from Flutter (Android 7.0).
