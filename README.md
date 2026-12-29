# matinee-win

Windows installer packaging for [Matinee](https://github.com/getmatinee/matinee). Produces a single `Matinee-Setup-x.y.z-x64.exe` for Windows Server and Windows 10/11 (x64) that installs the whole stack under `C:\Program Files\Matinee` by default:

| Folder | Contents |
|--------|----------|
| `server` | `matinee-server.exe`, the Go backend (API, transcoding) on port 8080 |
| `web` | The web interface on port 3000 |
| `node` | `node.exe`, the bundled Node.js runtime that serves the web interface |
| `ffmpeg` | Matinee's patched FFmpeg, statically linked |
| `svc` | WinSW and the rendered service definitions |
| `scripts` | `postinstall.ps1` and `preuninstall.ps1` |

The backend and the web interface run as the Windows services MatineeServer and MatineeWeb via WinSW. Data, the embedded SQLite database and logs live under `C:\ProgramData\Matinee`. The generated JWT secret is stored there in `credentials.json`, which only the Administrators group and SYSTEM can read. The installer asks for the media folder, opens the firewall for ports 8080 and 3000 and starts everything; after that the setup continues in the web interface at `http://localhost:3000`.

Change detection reports changes on local disks and on SMB shares as they happen. A Windows service does not see the drive letters a user mapped, so a library on a share uses its UNC path, such as `\\nas\media\movies`.

The patched FFmpeg is not optional: the transcode throttle depends on its pause patch, which stock Windows builds (gyan.dev, BtbN) do not carry; the recipe and patches live in [matinee-ffmpeg](https://github.com/getmatinee/matinee-ffmpeg).

The Windows FFmpeg is cross-compiled with mingw-w64 and links every dependency statically. It includes NVENC, NVDEC and the CUDA filters, Intel Quick Sync through libvpl, and D3D11VA and DXVA2 decode. VAAPI and OpenCL do not exist on this target. The server selects NVENC or Quick Sync after a test encode at start, see Known limitations.

## Building

Requirements: podman on a Linux x64 host. The build downloads Go modules, npm packages, the FFmpeg and codec sources, Node.js and WinSW, so it needs network access. The installer compile needs Inno Setup, either on Windows (`iscc`) or through the Wine-based `amake/innosetup` container image with `--installer`.

```
./build.sh --tag v2.3.0 --installer
./build.sh --source /path/to/matinee
./build.sh --source local --installer
```

`--tag` clones the tag from GitHub; `--source` builds from a local checkout instead, and the keyword `local` resolves to the workspace this repository sits in. Without either flag the tag `v$(cat VERSION)` is built. The payload is assembled in `dist/`, the installer lands in `out/`.

Tunables:

| Variable | Where | Default | Effect |
|----------|-------|---------|--------|
| `NODE_VERSION` | build.sh environment | 24.21.0 | Node.js runtime bundled as `node.exe` and used for the web build |
| `ISCC_IMAGE` | build.sh environment | `docker.io/amake/innosetup` | Inno Setup image that `--installer` runs |
| `JOBS` | build.sh environment | 4 | FFmpeg compile parallelism |
| `FFMPEG_REF` | fetch-source.sh environment | `7d045d82b547a1fbaa85a1d51e982a18f5f2f90a` | Reviewed matinee-ffmpeg commit for `--tag` builds |
| `REPO_BASE` | fetch-source.sh environment | `https://github.com/getmatinee` | Base URL the component repos are cloned from |

The Go toolchain is pinned as the `GO_VERSION` build argument in `containers/Containerfile`.

The first build cross-compiles FFmpeg and the static libraries it links, which takes a long time. The result is cached in `cache/` as `matinee-ffmpeg-<version>-<key>-win-x64.tar.zst`, where `<key>` covers the matinee-ffmpeg `build-windows.sh`, `common.sh`, `versions.env` and the patch series, so later builds take minutes. The FFmpeg build keeps codec sources and dependency prefixes in `cache/ffwork`. Every completed dependency is stamped, so an interrupted build resumes without repeating completed dependencies. The prefix identity includes the version pins, the shared helper, the build recipe, and the compiler version and flags.

The Node.js Windows zip and the Linux archive for the web build are cached per version in `cache/`. `SOURCES/fetch-node.sh`, which `fetch-source.sh` copies from matinee-web, checks each against the Node.js `SHASUMS256.txt` on download. WinSW is pinned in build.sh as `WINSW_VERSION` with its `WINSW_SHA256`, cached as `cache/WinSW-<version>-x64.exe`, and checked against that SHA-256 on every build, so a mismatch stops the build. Changing the version means updating both values.

`.github/workflows/build.yml` runs on pushes to `dev` and `main`, on pull requests to `dev`, on `v*` tags and by hand. It builds the payload on Linux and compiles the installer on a Windows runner with the Inno Setup 6 of the runner image. A branch build packages the release named in `VERSION` and keeps the installer as a workflow artifact, so the tag of that release must exist in matinee-server and matinee-web. Every run then installs the result on a clean Windows runner with `tests/install.ps1`, creates an account, plays media and uninstalls Matinee. On a tag push, the workflow attaches the installer and a `SHA256SUMS` file to the GitHub release.

## Upgrades and uninstall

Running a newer installer over an existing installation keeps the database, data and credentials. The installer replaces the program files, and the post-install step keeps the existing JWT secret, renders the service definitions again and restarts the existing services. Uninstalling stops and removes the services and the two firewall rules, and asks whether to delete the data folder `C:\ProgramData\Matinee`. The default answer keeps it, and so does a silent uninstall with `/VERYSILENT /SUPPRESSMSGBOXES`.

## Repository layout

| Path | Contents |
|------|----------|
| `matinee.iss` | The Inno Setup script |
| `build.sh` | Assembles `dist/` and, with `--installer`, the installer |
| `fetch-source.sh` | Source tarball from a tag or a local checkout, plus matinee-web's `scripts/fetch-node.sh` in `SOURCES/` for the checksum-verified Node.js downloads |
| `services/` | WinSW service definition templates |
| `scripts/` | `postinstall.ps1` and `preuninstall.ps1` |
| `containers/` | The payload build container |
| `tests/` | The install test. `install.mjs` is the same file in the RPM and DEB repositories |

## Known limitations

- The Windows package supports the embedded SQLite backend only, with the database at `C:\ProgramData\Matinee\matinee.db`; PostgreSQL deployments use Linux.
- The installer, `matinee-server.exe` and the FFmpeg binaries are not code-signed, so SmartScreen shows the "unknown publisher" warning.
- Hardware transcoding with NVIDIA and Intel Quick Sync is implemented and has not run on Windows hardware yet. A backend that fails its test encode at start leaves the server on software encoding. AMD AMF is not supported.
- The CPU and RAM panels of the server statistics are implemented for Windows and not verified on a Windows host.

## Support the project

Matinee is free software. You can support its maintenance through [GitHub Sponsors](https://github.com/sponsors/getmatinee) or [Ko-fi](https://ko-fi.com/matinee). Building the apps from source is free of charge. The phone and tablet apps cost CHF 3 once in the Apple App Store and on Google Play, and the TV app is free of charge. See [Support the project](https://github.com/getmatinee/matinee#support-the-project).

## License

AGPL-3.0-or-later, like Matinee itself. The FFmpeg build is GPL-3.0-or-later (GPL with the version3 option, no nonfree components). WinSW ships under MIT and Node.js under its own MIT-style license; all are redistributable.
