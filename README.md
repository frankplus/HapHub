# HAP Hub

An unofficial client for the HAP Store at <https://www.sydxky.cn/>, for Oniro / OpenHarmony.
It is not made or endorsed by the site's operator.

## How it works

- **Browse:** native lists over the site's public search API, one page at a time as you scroll
  (the site's terms forbid bulk crawling; do not add prefetching or mirroring).
- **Get:** opens the app's own page on the site inside HAP Hub. You accept the site's terms, sign in
  and tap its download button there; HAP Hub takes over the file and never handles the password.
- **Check:** the package is unpacked and inspected before anything is installed: bundle name against
  the one asked for, device type, API level, permissions, and `@hms:` modules this system lacks.
- **Install:** through the system bundle installer. For packages it cannot verify, the system shows
  its own warning, which HAP Hub does not bypass.

## Build

Needs the **full** OpenHarmony SDK, API 23 (`@ohos.bundle.installer` is a system API).

    oniro-app sign --apl system_core
    oniro-app build
    oniro-app test
    oniro-app app apply

`sign` writes machine-specific signing paths into `build-profile.json5`; do not commit them.

## Release

Bump `versionCode` and `versionName` in `AppScope/app.json5`, commit, and push a tag `vX.Y.Z`.
GitHub Actions builds it and publishes it to the [Oniro App Store](https://store.iparo.app),
where it waits for an admin's approval because it is signed at `system_core`.

## Licence

GPL-3.0. Module selection for `.app` bundles follows the Oniro App Store client.
