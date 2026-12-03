# Custom video screen saver

macOS uses its built-in Aerial wallpaper engine (`WallpaperAerialsExtension`,
provider `com.apple.wallpaper.choice.aerials`) without any third-party app by
replacing the cached video for Apple's **Tahoe Day** aerial
(`4C108785-A7BA-422E-9C79-B0129F1D5550`).

The video animates on the lock screen and screen saver, then slows to a still
frame on the unlocked desktop. Native macOS aerials do not loop continuously
behind desktop windows. `WallpaperAgent` exports a still frame for the
cold-boot login screen automatically.

The pre-encoded Hobbiton aerial video lives in Google Drive at
`~/Library/CloudStorage/GoogleDrive-*/My Drive/90 Archive/92 Software, Devices & Backups/Wallpapers/Hobbiton-Afternoon-in-the-Shire-120s-3456x2234-aerial.mov`,
next to the original `.mp4` archive. It is encoded in Apple's native Aerial
format (HEVC Main 10, `hvc1`, 60 fps with a 15 fps base temporal layer for
macOS 26's lock-to-desktop `TSA`/`tscl` ramp-down), so setup does not convert
media on the fly. The playback `.mov` lives locally under
`~/Library/Application Support/com.apple.wallpaper/aerials/videos/` so offline
availability never interrupts playback. Media, `state.json`, and previous
`Index.plist` backups under `~/Library/Application Support/Hobbiton Screen Saver/`
stay outside this repository.

## Automated setup and restoring after updates

`setup.sh` runs `scripts/configure-wallpaper.py` during macOS setup (skipped
on Linux and with `--no-macos`). If the Google Drive `.mov` is not present, it
prints a warning and leaves existing wallpaper settings untouched.

When present, it copies the `.mov` into the cached **Tahoe Day** slot, tags it
with Tahoe Day's `SourceURL` extended attribute from `entries.json` so macOS
treats it as already downloaded, links `AllSpacesAndDisplays` and
`SystemDefault` in
`~/Library/Application Support/com.apple.wallpaper/Store/Index.plist` to
`com.apple.wallpaper.choice.aerials`, records source and target metadata in
`state.json`, clears cached desktop `.bmp` snapshots, and restarts both
`WallpaperAerialsExtension` and `WallpaperAgent`.

Reruns are no-ops unless the cached `.mov` was overwritten (for example by a
macOS update), the Drive video changed, `format_version` bumped, or
`Index.plist` drifted.

**System Settings → Wallpaper** continues to show Apple's Tahoe Day preview
thumbnail. To re-apply standalone after a macOS update:

```sh
python3 -B scripts/configure-wallpaper.py
```
