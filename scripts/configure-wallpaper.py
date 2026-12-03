#!/usr/bin/env python3

from dataclasses import dataclass
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys

ASSET_ID = "4C108785-A7BA-422E-9C79-B0129F1D5550"
PROVIDER = "com.apple.wallpaper.choice.aerials"
FORMAT_VERSION = 3
DRIVE_RELATIVE_PATH = Path(
    "My Drive/90 Archive/92 Software, Devices & Backups/Wallpapers/Hobbiton-Afternoon-in-the-Shire-120s-3456x2234-aerial.mov"
)


@dataclass(frozen=True)
class Result:
    status: str
    message: str


def find_drive_video(cloud_storage_dir: Path) -> Path | None:
    if not cloud_storage_dir.is_dir():
        return None
    for drive_root in sorted(cloud_storage_dir.glob("GoogleDrive-*")):
        candidate = drive_root / DRIVE_RELATIVE_PATH
        if candidate.is_file():
            return candidate
    return None


def find_manifest_source_url(wallpaper_root: Path, asset_id: str) -> str | None:
    entries_path = wallpaper_root / "aerials" / "manifest" / "entries.json"
    if not entries_path.is_file():
        return None
    try:
        entries = json.loads(entries_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    for asset in entries.get("assets", []):
        if isinstance(asset, dict) and asset.get("id") == asset_id:
            url = asset.get("url-4K-SDR-240FPS")
            if isinstance(url, str) and url:
                return url
    return None


def build_index(asset_id: str, now: datetime) -> dict:
    linked = {
        "Content": {
            "Choices": [
                {
                    "Configuration": plistlib.dumps(
                        {"assetID": asset_id}, fmt=plistlib.FMT_BINARY
                    ),
                    "Files": [],
                    "Provider": PROVIDER,
                }
            ],
            "EncodedOptionValues": plistlib.dumps(
                {"values": {}}, fmt=plistlib.FMT_BINARY
            ),
            "Shuffle": "$null",
        },
        "LastSet": now,
        "LastUse": now,
    }
    entry = {"Linked": linked, "Type": "linked"}
    return {
        "AllSpacesAndDisplays": entry,
        "Displays": {},
        "Spaces": {},
        "SystemDefault": entry,
    }


def is_index_configured(index_data: dict, asset_id: str) -> bool:
    if not isinstance(index_data, dict):
        return False
    if index_data.get("Displays") != {} or index_data.get("Spaces") != {}:
        return False
    for key in ("AllSpacesAndDisplays", "SystemDefault"):
        section = index_data.get(key)
        if not isinstance(section, dict) or section.get("Type") != "linked":
            return False
        linked = section.get("Linked")
        content = linked.get("Content") if isinstance(linked, dict) else None
        choices = content.get("Choices") if isinstance(content, dict) else None
        if not isinstance(choices, list) or len(choices) != 1:
            return False
        choice = choices[0]
        if not isinstance(choice, dict) or choice.get("Provider") != PROVIDER:
            return False
        raw_config = choice.get("Configuration")
        if not isinstance(raw_config, bytes):
            return False
        try:
            config = plistlib.loads(raw_config)
        except Exception:
            return False
        if not isinstance(config, dict) or config.get("assetID") != asset_id:
            return False
    return True


def load_state(state_path: Path) -> dict | None:
    if not state_path.is_file():
        return None
    try:
        data = json.loads(state_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    return data if isinstance(data, dict) else None


def is_video_current(state: dict | None, src: Path, dst: Path, asset_id: str) -> bool:
    if not state or not dst.is_file():
        return False
    src_stat = src.stat()
    dst_stat = dst.stat()
    return (
        state.get("format_version") == FORMAT_VERSION
        and state.get("asset_id") == asset_id
        and state.get("source_size") == src_stat.st_size
        and state.get("source_mtime") == int(src_stat.st_mtime)
        and state.get("target_size") == dst_stat.st_size
        and state.get("target_mtime") == int(dst_stat.st_mtime)
    )


def write_bytes_atomic(path: Path, data: bytes, mode: int | None = None) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f".{path.name}.tmp.{os.getpid()}")
    try:
        tmp.write_bytes(data)
        if mode is not None:
            os.chmod(tmp, mode)
        os.replace(tmp, path)
    finally:
        if tmp.exists():
            tmp.unlink()


def default_set_source_url_xattr(path: Path, source_url: str) -> None:
    subprocess.run(
        ["/usr/bin/xattr", "-w", "SourceURL", source_url, str(path)],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    )
    subprocess.run(
        ["/usr/bin/xattr", "-d", "com.apple.quarantine", str(path)],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    )


def clear_snapshot_cache(cache_dir: Path) -> None:
    if not cache_dir.is_dir():
        return
    for bmp in cache_dir.glob("*.bmp"):
        try:
            bmp.unlink()
        except OSError:
            pass


def default_restart_agent() -> None:
    subprocess.run(
        ["killall", "WallpaperAerialsExtension", "WallpaperAgent"],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    )


def utc_now_naive() -> datetime:
    return datetime.now(timezone.utc).replace(tzinfo=None)


def configure_wallpaper(
    *,
    cloud_storage_dir: Path | None = None,
    wallpaper_root: Path | None = None,
    state_path: Path | None = None,
    snapshot_cache_dir: Path | None = None,
    asset_id: str = ASSET_ID,
    copy_video=None,
    set_source_url=None,
    restart_agent=None,
    now_fn=utc_now_naive,
) -> Result:
    home = Path.home()
    cloud_dir = cloud_storage_dir or (home / "Library/CloudStorage")
    wp_root = wallpaper_root or (home / "Library/Application Support/com.apple.wallpaper")
    st_path = state_path or (
        home / "Library/Application Support/Hobbiton Screen Saver/state.json"
    )
    cache_dir = snapshot_cache_dir or (
        home
        / "Library/Containers/com.apple.wallpaper.agent/Data/Library/Caches"
        / "com.apple.wallpaper.caches/extension-com.apple.wallpaper.extension.aerials"
    )
    install_video = copy_video or shutil.copyfile
    apply_source_url = set_source_url or default_set_source_url_xattr
    restart = restart_agent or default_restart_agent

    src = find_drive_video(cloud_dir)
    if src is None:
        return Result(
            "skipped",
            f"Hobbiton video not found in Google Drive (~/Library/CloudStorage/GoogleDrive-*/{DRIVE_RELATIVE_PATH}); skipping wallpaper setup",
        )

    dst_mov = wp_root / "aerials" / "videos" / f"{asset_id}.mov"
    index_path = wp_root / "Store" / "Index.plist"

    video_changed = False
    if not is_video_current(load_state(st_path), src, dst_mov, asset_id):
        dst_mov.parent.mkdir(parents=True, exist_ok=True)
        tmp_mov = dst_mov.with_name(f".{dst_mov.stem}.tmp.{os.getpid()}.mov")
        try:
            install_video(src, tmp_mov)
            source_url = find_manifest_source_url(wp_root, asset_id)
            if source_url:
                apply_source_url(tmp_mov, source_url)
            os.chmod(tmp_mov, 0o600)
            os.replace(tmp_mov, dst_mov)
        finally:
            if tmp_mov.exists():
                tmp_mov.unlink()

        src_stat = src.stat()
        dst_stat = dst_mov.stat()
        state_payload = (
            json.dumps(
                {
                    "format_version": FORMAT_VERSION,
                    "asset_id": asset_id,
                    "source_size": src_stat.st_size,
                    "source_mtime": int(src_stat.st_mtime),
                    "target_size": dst_stat.st_size,
                    "target_mtime": int(dst_stat.st_mtime),
                },
                indent=2,
            )
            + "\n"
        )
        write_bytes_atomic(st_path, state_payload.encode("utf-8"))
        clear_snapshot_cache(cache_dir)
        video_changed = True

    index_changed = False
    existing_index = None
    if index_path.is_file():
        try:
            existing_index = plistlib.loads(index_path.read_bytes())
        except Exception:
            existing_index = None
    if not is_index_configured(existing_index, asset_id):
        write_bytes_atomic(
            index_path,
            plistlib.dumps(build_index(asset_id, now_fn()), fmt=plistlib.FMT_BINARY),
        )
        index_changed = True

    if not video_changed and not index_changed:
        return Result(
            "unchanged",
            "Wallpaper and screen saver already configured for Hobbiton",
        )

    restart()
    return Result(
        "configured",
        "Configured native macOS aerial wallpaper and screen saver with Hobbiton",
    )


def main() -> int:
    if sys.platform != "darwin":
        return 0
    try:
        result = configure_wallpaper()
    except (OSError, RuntimeError, subprocess.SubprocessError) as exc:
        print(f"Wallpaper setup failed: {exc}", file=sys.stderr)
        return 1
    if result.status == "skipped":
        print(result.message, file=sys.stderr)
        return 2
    print(result.message)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
