import hashlib
import io
import json
import os
from pathlib import Path
import plistlib
import struct
import subprocess
import sys
import tarfile
import tempfile
import unittest
import zipfile

import prebuilt_kit

sys.path.insert(0, str(prebuilt_kit.ROOT / "NativeDownloads/tools"))
from companion_build import companion_identity, copy_prebuilt_companion  # noqa: E402
from pixie_target import PROFILES, Target  # noqa: E402


class ArchiveTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.kit = self.root / "kit.tar.gz"
        self.out = self.root / "out"
        self.record = {"mode": 0o755, "size": 3, "sha256": hashlib.sha256(b"abc").hexdigest()}
        self.manifest = {"format_version": 1, "compiled_inputs_sha256": "0" * 64, "files": {"bin/tool": self.record}}

    def write(self, extra=None):
        with tarfile.open(self.kit, "w:gz") as tar:
            for name, data in (("manifest.json", json.dumps(self.manifest).encode()), ("bin/tool", b"abc")):
                entry = tarfile.TarInfo(name)
                entry.mode, entry.size = 0o755, len(data)
                tar.addfile(entry, io.BytesIO(data))
            if extra:
                tar.addfile(extra)
        digest = hashlib.sha256(self.kit.read_bytes()).hexdigest()
        Path(str(self.kit) + ".sha256").write_text(f"{digest}  kit.tar.gz\n")
        return digest

    def test_verified_extraction_preserves_mode_and_bytes(self):
        digest = self.write()
        prebuilt_kit.verify_extract(self.kit, self.out, Path(str(self.kit) + ".sha256"), "sha256:" + digest)
        tool = self.out / "bin/tool"
        self.assertEqual((tool.read_bytes(), tool.stat().st_mode & 0o777), (b"abc", 0o755))

    def test_mismatched_external_digest_beats_matching_sidecar(self):
        self.write()
        with self.assertRaises(ValueError):
            prebuilt_kit.verify_extract(self.kit, self.out, Path(str(self.kit) + ".sha256"), "0" * 64)

    def test_invalid_members_rejected_before_publication(self):
        for name, kind in (("../escape", tarfile.REGTYPE), ("/absolute", tarfile.REGTYPE),
                           ("bin/tool", tarfile.REGTYPE), ("BIN/tool", tarfile.REGTYPE),
                           ("extra", tarfile.REGTYPE), ("pipe", tarfile.FIFOTYPE),
                           ("symlink", tarfile.SYMTYPE), ("hardlink", tarfile.LNKTYPE)):
            with self.subTest(name=name):
                extra = tarfile.TarInfo(name)
                extra.type = kind
                extra.linkname = "bin/tool" if extra.islnk() or extra.issym() else ""
                self.write(extra)
                with self.assertRaises(ValueError):
                    prebuilt_kit.verify_extract(self.kit, self.out)
                self.assertFalse(self.out.exists())

    def test_broken_files_are_not_source_fallbacks(self):
        for field, invalid in (("mode", 0o644), ("size", 2), ("sha256", "f" * 64)):
            with self.subTest(field=field):
                self.manifest["files"]["bin/tool"] = {**self.record, field: invalid}
                self.write()
                with self.assertRaises(ValueError):
                    prebuilt_kit.verify_extract(self.kit, self.out, check_inputs=True)

    def test_non_integer_format_not_accepted_as_version_one(self):
        self.manifest["format_version"] = True
        self.write()
        with self.assertRaises(ValueError):
            prebuilt_kit.verify_extract(self.kit, self.out)

    def test_packed_kit_extracts_with_modes_and_bytes(self):
        stage = self.root / "stage"
        (stage / "tweak/standard/SpotiHoe.bundle/en.lproj").mkdir(parents=True)
        (stage / "tweak/standard/spotihoe.dylib").write_bytes(b"dylib")
        (stage / "tweak/standard/spotihoe.dylib").chmod(0o755)
        (stage / "tweak/standard/SpotiHoe.bundle/en.lproj/Localizable.strings").write_bytes(b"strings")
        prebuilt_kit.pack(stage, self.kit, {"compiled_inputs_sha256": "0" * 64, "pixie_companions": []})
        prebuilt_kit.verify_extract(self.kit, self.out)
        dylib = self.out / "tweak/standard/spotihoe.dylib"
        strings = self.out / "tweak/standard/SpotiHoe.bundle/en.lproj/Localizable.strings"
        self.assertEqual((dylib.read_bytes(), dylib.stat().st_mode & 0o777), (b"dylib", 0o755))
        self.assertEqual((strings.read_bytes(), strings.stat().st_mode & 0o777), (b"strings", 0o644))

    def test_source_mismatch_is_distinct_from_integrity_failure(self):
        self.write()
        result = subprocess.run([sys.executable, "-B", prebuilt_kit.__file__, "verify-extract", self.kit,
                                 "--out", self.out, "--check-inputs"], text=True, capture_output=True)
        self.assertEqual((result.returncode, json.loads(result.stdout)["outcome"]), (3, "source_required"))
        self.assertFalse(self.out.exists())

    def test_translator_sources_but_not_local_archives_invalidate_kit(self):
        subprocess.run(["git", "init", "-q"], cwd=self.root, check=True)
        (self.root / ".gitignore").write_bytes((prebuilt_kit.ROOT / ".gitignore").read_bytes())
        crate = self.root / "vendor/clover-wgsl"
        (crate / "src").mkdir(parents=True)
        source = crate / "src/lib.rs"
        source.write_text("pub fn translate() {}")
        before = prebuilt_kit.compiled_inputs_sha256(self.root)
        (crate / "build/ios").mkdir(parents=True)
        (crate / "build/ios/libclover_wgsl.a").write_bytes(b"local build")
        self.assertEqual(prebuilt_kit.compiled_inputs_sha256(self.root), before)
        source.write_text("pub fn translate() -> bool { true }")
        self.assertNotEqual(prebuilt_kit.compiled_inputs_sha256(self.root), before)


class CompatibilityTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.kit = Path(tmp.name) / "kit"
        self.kit.mkdir()
        self.ipa = Path(tmp.name) / "input.ipa"
        self.write_ipa("9.9.9", "999", bytes([2]) * 16, bytes([6]) * 16)
        self.manifest = {"format_version": 1, "compiled_inputs_sha256": "0"*64, "pixie_companions": [], "files": {}}
        self.add("tweak/standard/spotihoe.dylib", b"abc")

    def write_ipa(self, version, build, main, shared):
        info = {"CFBundleShortVersionString": version, "CFBundleVersion": build,
                "CFBundleIdentifier": "com.spotify.client", "CFBundleExecutable": "Spotify"}
        with zipfile.ZipFile(self.ipa, "w") as archive:
            archive.writestr("Payload/Spotify.app/Info.plist", plistlib.dumps(info))
            for name, kind, uuid in (("Spotify", 2, main), ("Frameworks/SpotifyShared.framework/SpotifyShared", 6, shared)):
                image = struct.pack("<10I", 0xFEEDFACF, 0x100000C, 0, kind, 1, 24, 0, 0, 0x1B, 24) + uuid
                archive.writestr("Payload/Spotify.app/" + name, image)

    def add(self, name, data, companion=None):
        path = self.kit / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        path.chmod(0o755)
        self.manifest["files"][name] = {"mode": 0o755, "size": len(data), "sha256": hashlib.sha256(data).hexdigest()}
        if companion:
            self.manifest["pixie_companions"].append({"path": name, **companion})
        (self.kit / "manifest.json").write_text(json.dumps(self.manifest))

    def test_source_only_clover_opt_out_rejected_before_assembly(self):
        run = subprocess.run(["bash", prebuilt_kit.ROOT / "scripts/pipeline.sh", self.ipa,
                              "--prebuilt", self.kit, "--no-flex"], capture_output=True, text=True,
                             env={**os.environ, "CLOVER": "0", "WIREGUARD": "0"})
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("prebuilt kits include Clover; CLOVER=0 requires building from source", run.stdout + run.stderr)

    def test_new_identity_needs_source_only_for_profiled_build(self):
        self.assertEqual(prebuilt_kit.check_ipa(self.ipa, self.kit, True, False), "source_required")
        self.assertEqual(prebuilt_kit.check_ipa(self.ipa, self.kit, False, False), "ready")

    def test_built_companions_serve_the_matching_ipa(self):
        target = Target("9.9.9", "999", bytes([2]) * 16, bytes([6]) * 16, True, "")
        for lyrics in (0, 1):
            self.add(f"pixie/companions/lyrics{lyrics}.dylib", b"companion%d" % lyrics, companion_identity(target, lyrics))
        self.assertEqual(prebuilt_kit.check_ipa(self.ipa, self.kit, True, False), "ready")
        copy_prebuilt_companion(self.ipa.with_name("out.dylib"), self.kit, target, offline_lyrics_patched=True)
        self.assertEqual(self.ipa.with_name("out.dylib").read_bytes(), b"companion1")

    def test_altered_extracted_file_is_rejected(self):
        (self.kit / "tweak/standard/spotihoe.dylib").write_bytes(b"abd")
        with self.assertRaises(ValueError):
            prebuilt_kit.check_ipa(self.ipa, self.kit, False, False)

    def test_leftover_unlisted_variant_is_rejected(self):
        leftover = self.kit / "tweak/standard-driver/spotihoe.dylib"
        leftover.parent.mkdir(parents=True)
        leftover.write_bytes(b"old")
        with self.assertRaises(ValueError):
            prebuilt_kit.check_ipa(self.ipa, self.kit, False, False)

    def test_checked_in_profile_without_companions_is_an_incomplete_kit(self):
        profile = PROFILES[0]
        self.write_ipa(profile.version, profile.build, profile.main_uuid, profile.shared_uuid)
        with self.assertRaises(ValueError):
            prebuilt_kit.check_ipa(self.ipa, self.kit, True, False)

    def test_invalid_ipa_is_not_a_missing_profile(self):
        self.ipa.write_bytes(b"not a zip")
        with self.assertRaises(ValueError):
            prebuilt_kit.check_ipa(self.ipa, self.kit, True, False)


if __name__ == "__main__":
    unittest.main()
