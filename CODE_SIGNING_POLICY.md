# Code Signing Policy / 代码签名策略

## Attribution

Free code signing provided by [SignPath.io](https://signpath.io), certificate by [SignPath Foundation](https://signpath.org).

Windows 开源代码签名由 [SignPath.io](https://signpath.io) 免费提供，数字证书由 [SignPath Foundation](https://signpath.org) 签发。

## Team Roles

The GemiNeko project (`link-wind/gemineko-app`) is maintained with the following explicit governance roles:

- **Authors / Committers**: [@link-wind](https://github.com/link-wind) (repository owner and maintainer authorized to push source changes to `main`)
- **Reviewers**: [@link-wind](https://github.com/link-wind) (reviews all external pull requests before merging into `main`)
- **Approvers**: [@link-wind](https://github.com/link-wind) (authorized to review and approve SignPath code-signing requests for release artifacts)

## Build Integrity & Verification

- Every official release binary (Windows `.exe` installer / `.zip`, Android `.apk`, macOS `.dmg` / `.zip`) is built exclusively from public source code on **GitHub-hosted runners** via [`.github/workflows/release.yml`](.github/workflows/release.yml) triggered by version tags (`v*`).
- Signed release artifacts match the version and product metadata (`GemiNeko`) defined in `pubspec.yaml` and `windows/runner/Runner.rc`, and are accompanied by `SHA256SUMS.txt` on the [GitHub Releases](https://github.com/link-wind/gemineko-app/releases) page.
- Android release APKs are signed using the project's dedicated release keystore stored in GitHub Actions Secrets, guaranteeing verifiable, consistent upgrades across versions.

## Privacy Policy / 隐私政策

GemiNeko is a pure-local, offline-first multimedia client with **zero built-in content sources** and **zero telemetry**:

- **No tracking or analytics**: GemiNeko does not collect, transmit, or sell usage telemetry, crash logs, device identifiers, or viewing history to the developer or any third-party analytics service.
- **Local-only storage**: All user-imported sources, favorites, watch progress, theme settings, and optional credentials (TMDB API Key, WebDAV password) are stored locally on the user's device in SQLite.
- **User-initiated network requests only**: Network traffic is only sent to endpoints explicitly imported or configured by the user (user-imported sources, user-configured rule repositories, optional user-configured WebDAV servers, or public metadata APIs such as Bangumi / Douban / optional TMDB).
