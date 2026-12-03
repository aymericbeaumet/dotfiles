import importlib.util
import json
import plistlib
import stat
import tempfile
import unittest
from datetime import datetime
from pathlib import Path

SCRIPT_PATH = Path(__file__).with_name("configure-wallpaper.py")


def load_module():
    spec = importlib.util.spec_from_file_location("configure_wallpaper", SCRIPT_PATH)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def make_drive_video(
    root: Path, account: str = "user@example.com", payload: bytes = b"hevc-tsa-mov"
) -> Path:
    video = (
        root
        / f"GoogleDrive-{account}"
        / "My Drive"
        / "90 Archive"
        / "92 Software, Devices & Backups"
        / "Wallpapers"
        / "Hobbiton-Afternoon-in-the-Shire-120s-3456x2234-aerial.mov"
    )
    video.parent.mkdir(parents=True, exist_ok=True)
    video.write_bytes(payload)
    return video


def make_manifest(wallpaper_root: Path, asset_id: str, url: str) -> None:
    entries = wallpaper_root / "aerials" / "manifest" / "entries.json"
    entries.parent.mkdir(parents=True, exist_ok=True)
    entries.write_text(
        json.dumps({"assets": [{"id": asset_id, "url-4K-SDR-240FPS": url}]}),
        encoding="utf-8",
    )


class ConfigureWallpaperTest(unittest.TestCase):
    def setUp(self):
        self.mod = load_module()
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.cloud = self.root / "CloudStorage"
        self.wallpaper = self.root / "com.apple.wallpaper"
        self.state = self.root / "Hobbiton Screen Saver" / "state.json"
        self.cache = self.root / "snapshot-cache"
        self.fixed_now = datetime(2026, 12, 1, 15, 0, 0)

    def tearDown(self):
        self.tmp.cleanup()

    def test_missing_drive_video_warns_and_leaves_system_untouched(self):
        copy_calls = []
        restarts = []

        result = self.mod.configure_wallpaper(
            cloud_storage_dir=self.cloud,
            wallpaper_root=self.wallpaper,
            state_path=self.state,
            snapshot_cache_dir=self.cache,
            copy_video=lambda src, dst: copy_calls.append((src, dst)),
            set_source_url=lambda _p, _u: None,
            restart_agent=lambda: restarts.append(True),
            now_fn=lambda: self.fixed_now,
        )

        self.assertEqual(result.status, "skipped")
        self.assertIn("Google Drive", result.message)
        self.assertIn("Hobbiton", result.message)
        self.assertEqual(copy_calls, [])
        self.assertEqual(restarts, [])
        self.assertFalse((self.wallpaper / "Store" / "Index.plist").exists())
        self.assertFalse(
            (self.wallpaper / "aerials" / "videos" / f"{self.mod.ASSET_ID}.mov").exists()
        )

    def test_first_run_copies_sets_xattr_clears_cache_writes_index_and_restarts(self):
        drive_video = make_drive_video(self.cloud, payload=b"hevc-tsa-mov-bytes")
        manifest_url = "https://example.invalid/tahoe-day.mov"
        make_manifest(self.wallpaper, self.mod.ASSET_ID, manifest_url)
        self.cache.mkdir(parents=True)
        stale_bmp = self.cache / "old-snapshot.bmp"
        stale_bmp.write_bytes(b"stale")

        xattr_calls = []
        restarts = []

        result = self.mod.configure_wallpaper(
            cloud_storage_dir=self.cloud,
            wallpaper_root=self.wallpaper,
            state_path=self.state,
            snapshot_cache_dir=self.cache,
            set_source_url=lambda path, url: xattr_calls.append((path.suffix, url)),
            restart_agent=lambda: restarts.append(True),
            now_fn=lambda: self.fixed_now,
        )

        self.assertEqual(result.status, "configured")
        self.assertEqual(xattr_calls, [(".mov", manifest_url)])
        self.assertEqual(restarts, [True])
        self.assertFalse(stale_bmp.exists())

        mov = self.wallpaper / "aerials" / "videos" / f"{self.mod.ASSET_ID}.mov"
        self.assertEqual(mov.read_bytes(), b"hevc-tsa-mov-bytes")
        self.assertEqual(stat.S_IMODE(mov.stat().st_mode), 0o600)

        index = plistlib.loads((self.wallpaper / "Store" / "Index.plist").read_bytes())
        self.assertEqual(index["Displays"], {})
        self.assertEqual(index["Spaces"], {})
        for key in ("AllSpacesAndDisplays", "SystemDefault"):
            self.assertEqual(index[key]["Type"], "linked")
            choice = index[key]["Linked"]["Content"]["Choices"][0]
            self.assertEqual(choice["Provider"], "com.apple.wallpaper.choice.aerials")
            self.assertEqual(
                plistlib.loads(choice["Configuration"]),
                {"assetID": self.mod.ASSET_ID},
            )

        state = json.loads(self.state.read_text(encoding="utf-8"))
        self.assertEqual(state["format_version"], self.mod.FORMAT_VERSION)
        self.assertEqual(state["asset_id"], self.mod.ASSET_ID)
        self.assertEqual(state["source_size"], drive_video.stat().st_size)

    def test_rerun_is_noop_when_video_and_index_match(self):
        make_drive_video(self.cloud)

        self.mod.configure_wallpaper(
            cloud_storage_dir=self.cloud,
            wallpaper_root=self.wallpaper,
            state_path=self.state,
            snapshot_cache_dir=self.cache,
            set_source_url=lambda _p, _u: None,
            restart_agent=lambda: None,
            now_fn=lambda: self.fixed_now,
        )

        copy_calls = []
        restarts = []
        result = self.mod.configure_wallpaper(
            cloud_storage_dir=self.cloud,
            wallpaper_root=self.wallpaper,
            state_path=self.state,
            snapshot_cache_dir=self.cache,
            copy_video=lambda src, dst: copy_calls.append((src, dst)),
            set_source_url=lambda _p, _u: None,
            restart_agent=lambda: restarts.append(True),
            now_fn=lambda: self.fixed_now,
        )

        self.assertEqual(result.status, "unchanged")
        self.assertEqual(copy_calls, [])
        self.assertEqual(restarts, [])

    def test_legacy_state_replaces_video_from_drive(self):
        drive_video = make_drive_video(self.cloud, payload=b"new-aerial-mov")
        mov = self.wallpaper / "aerials" / "videos" / f"{self.mod.ASSET_ID}.mov"
        mov.parent.mkdir(parents=True, exist_ok=True)
        mov.write_bytes(b"legacy-mov")
        self.state.parent.mkdir(parents=True, exist_ok=True)
        self.state.write_text(
            json.dumps(
                {
                    "format_version": 2,
                    "asset_id": self.mod.ASSET_ID,
                    "source_size": drive_video.stat().st_size,
                    "source_mtime": int(drive_video.stat().st_mtime),
                    "target_size": mov.stat().st_size,
                    "target_mtime": int(mov.stat().st_mtime),
                }
            ),
            encoding="utf-8",
        )

        restarts = []
        result = self.mod.configure_wallpaper(
            cloud_storage_dir=self.cloud,
            wallpaper_root=self.wallpaper,
            state_path=self.state,
            snapshot_cache_dir=self.cache,
            set_source_url=lambda _p, _u: None,
            restart_agent=lambda: restarts.append(True),
            now_fn=lambda: self.fixed_now,
        )

        self.assertEqual(result.status, "configured")
        self.assertEqual(mov.read_bytes(), b"new-aerial-mov")
        self.assertEqual(restarts, [True])

    def test_overwritten_aerial_mov_is_restored_from_drive(self):
        make_drive_video(self.cloud, payload=b"hevc-tsa-mov")

        self.mod.configure_wallpaper(
            cloud_storage_dir=self.cloud,
            wallpaper_root=self.wallpaper,
            state_path=self.state,
            snapshot_cache_dir=self.cache,
            set_source_url=lambda _p, _u: None,
            restart_agent=lambda: None,
            now_fn=lambda: self.fixed_now,
        )

        mov = self.wallpaper / "aerials" / "videos" / f"{self.mod.ASSET_ID}.mov"
        mov.write_bytes(b"apple-re-downloaded-tahoe-day-video")

        restarts = []
        result = self.mod.configure_wallpaper(
            cloud_storage_dir=self.cloud,
            wallpaper_root=self.wallpaper,
            state_path=self.state,
            snapshot_cache_dir=self.cache,
            set_source_url=lambda _p, _u: None,
            restart_agent=lambda: restarts.append(True),
            now_fn=lambda: self.fixed_now,
        )

        self.assertEqual(result.status, "configured")
        self.assertEqual(mov.read_bytes(), b"hevc-tsa-mov")
        self.assertEqual(restarts, [True])

    def test_index_drift_repairs_plist_without_re_reading_drive_video(self):
        make_drive_video(self.cloud)

        self.mod.configure_wallpaper(
            cloud_storage_dir=self.cloud,
            wallpaper_root=self.wallpaper,
            state_path=self.state,
            snapshot_cache_dir=self.cache,
            set_source_url=lambda _p, _u: None,
            restart_agent=lambda: None,
            now_fn=lambda: self.fixed_now,
        )

        index_path = self.wallpaper / "Store" / "Index.plist"
        index_path.write_bytes(
            plistlib.dumps({"AllSpacesAndDisplays": {}}, fmt=plistlib.FMT_BINARY)
        )

        copy_calls = []
        restarts = []
        result = self.mod.configure_wallpaper(
            cloud_storage_dir=self.cloud,
            wallpaper_root=self.wallpaper,
            state_path=self.state,
            snapshot_cache_dir=self.cache,
            copy_video=lambda src, dst: copy_calls.append((src, dst)),
            set_source_url=lambda _p, _u: None,
            restart_agent=lambda: restarts.append(True),
            now_fn=lambda: self.fixed_now,
        )

        self.assertEqual(result.status, "configured")
        self.assertEqual(copy_calls, [])
        self.assertEqual(restarts, [True])
        repaired = plistlib.loads(index_path.read_bytes())
        self.assertTrue(self.mod.is_index_configured(repaired, self.mod.ASSET_ID))

    def test_failed_copy_cleans_temp_file_and_preserves_existing_mov(self):
        make_drive_video(self.cloud)
        mov = self.wallpaper / "aerials" / "videos" / f"{self.mod.ASSET_ID}.mov"
        mov.parent.mkdir(parents=True, exist_ok=True)
        mov.write_bytes(b"original-mov")

        def failing_copy(_src: Path, dst: Path):
            dst.write_bytes(b"partial")
            raise OSError("copy failed")

        with self.assertRaises(OSError):
            self.mod.configure_wallpaper(
                cloud_storage_dir=self.cloud,
                wallpaper_root=self.wallpaper,
                state_path=self.state,
                snapshot_cache_dir=self.cache,
                copy_video=failing_copy,
                set_source_url=lambda _p, _u: None,
                restart_agent=lambda: None,
                now_fn=lambda: self.fixed_now,
            )

        self.assertEqual(mov.read_bytes(), b"original-mov")
        leftovers = [p.name for p in mov.parent.iterdir() if p.name != mov.name]
        self.assertEqual(leftovers, [])


if __name__ == "__main__":
    unittest.main()
