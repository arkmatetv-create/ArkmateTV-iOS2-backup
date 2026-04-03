# App Store Release Checklist

## Project

- Confirm `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` are correct for the release build.
- Archive with the `Release` configuration and automatic signing enabled for the distribution profile.
- Verify the bundled `PrivacyInfo.xcprivacy` is present in the archive.
- Keep `ITSAppUsesNonExemptEncryption` as `false` unless crypto/export behavior changes.

## Manual App Store Connect Steps

- Prepare the App Store privacy nutrition answers in App Store Connect.
- Upload the latest screenshots for iPhone and iPad.
- Add support URL, marketing URL, and privacy policy URL.
- Fill in subtitle, keywords, promotional text, and release notes.
- Add App Review contact details.

## App Review Notes

- Explain that users add their own IPTV/Xtream portal URLs and streams, including HTTP endpoints, so the app must support arbitrary network loads for user-provided media sources.
- Explain that local network access is only used to discover compatible playback devices on the same network.
- If review needs access to protected content, provide a test account and an example portal URL.

## Final Verification

- Run a clean simulator build.
- Open the app and confirm it restores the last saved session without showing the login screen unexpectedly.
- Smoke-test live playback, VOD, series detail, AirPlay route discovery, favorites, and search before submitting.
