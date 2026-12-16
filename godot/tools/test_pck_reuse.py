import gzip
import hashlib
from http.client import IncompleteRead
import io
import json
from pathlib import Path
import struct
import tempfile
import unittest
from unittest.mock import patch

from pck_catalog import emit, read_pck
from pck_reuse import PackReuse


class PackageReuseTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.source = "assets/models-optimized/campfire.glb"
        self.scene = ".godot/imported/campfire.glb-a0b1.scn"
        self.import_file = self.root / (self.source + ".import")
        self.import_file.parent.mkdir(parents=True)
        self.write_model(b"old model")
        self.config = (f'importer="scene"\ntype="PackedScene"\npath="res://{self.scene}"\n'
                       f'source_file="res://{self.source}"\nnodes/root_script=null\n'
                       'import_script/path=""\nmaterials/extract=0\n')
        self.import_file.write_text(self.config, encoding="utf-8")
        self.base = self.make_dir("base")
        self.next = self.make_dir("next")
        self.identity = ["linux", "test-exporter"]
        self.initial = self.records(b"random import session A")
        first = PackReuse(self.root, toolchain=self.identity)
        self.original = emit(self.base, "campfire", self.initial, 2, reuse=first)
        self.original_phone = emit(self.base, "campfire", self.records(b"old mobile scene", b"mobile"), 2,
                                   variant="etc2", reuse=first)
        (self.base / "manifest.json").write_text(json.dumps({"reuse": first.manifest}), encoding="utf-8")

    def make_dir(self, name):
        path = self.root / name
        (path / "packs").mkdir(parents=True)
        return path

    def write_model(self, binary, uri=None):
        data = {"asset": {"version": "2.0"}}
        if uri is not None:
            data["images"] = [{"uri": uri}]
        chunk = json.dumps(data).encode()
        chunk += b" " * (-len(chunk) % 4)
        binary += b"\0" * (-len(binary) % 4)
        glb = struct.pack("<4sIII4s", b"glTF", 2, 28 + len(chunk) + len(binary), len(chunk), b"JSON")
        glb += chunk + struct.pack("<I4s", len(binary), b"BIN\0") + binary
        (self.root / self.source).write_bytes(glb)

    def records(self, scene, texture=b"desktop"):
        contents = {self.source + ".import": self.config.encode(), self.scene: scene,
                    ".godot/imported/fire.s3tc.ctex": texture}
        return {name: (data, hashlib.md5(data).digest()) for name, data in contents.items()}

    def rebuild(self, entries, variant="s3tc", identity=None, patch=2):
        reuse = PackReuse(self.root, self.base, self.identity if identity is None else identity)
        spec = emit(self.next, "campfire", entries, patch, variant=variant, reuse=reuse)
        return spec, reuse

    def test_reimport_and_camera_change_preserve_exact_old_assets(self):
        camera = self.root / "scripts/camera.gd"
        camera.parent.mkdir()
        camera.write_text("camera moved", encoding="utf-8")
        fresh = self.records(b"random import session B: new internal ID")
        self.assertNotEqual(self.initial, fresh)
        spec, reuse = self.rebuild(fresh)
        self.assertEqual(spec, self.original)
        self.assertEqual(len(reuse.reused), 1)
        for field in ("url", "gz"):
            self.assertEqual((self.next / spec[field]).read_bytes(), (self.base / spec[field]).read_bytes())
        old_files, _ = read_pck(self.next / spec["url"])
        self.assertEqual(bytes(old_files[self.scene][0]), b"random import session A")

    def test_variants_are_independent(self):
        spec, reuse = self.rebuild(self.records(b"new mobile import", b"mobile"), "etc2")
        self.assertEqual(spec, self.original_phone)
        self.assertNotEqual(spec["rev"], self.original["rev"])
        self.assertEqual(len(reuse.reused), 1)

    def test_content_and_toolchain_changes_are_never_reused(self):
        fresh = self.records(b"new imported scene")
        for entries, identity, patch in ((self.records(b"new scene", b"new texture"), None, 2),
                                         (fresh, ["different engine"], 2), (fresh, None, 3)):
            spec, reuse = self.rebuild(entries, identity=identity, patch=patch)
            self.assertNotEqual(spec["rev"], self.original["rev"])
            self.assertEqual(reuse.reused, [])
        self.write_model(b"changed GLB")
        spec, reuse = self.rebuild(fresh)
        self.assertNotEqual(spec["rev"], self.original["rev"])
        self.assertEqual(reuse.reused, [])

    def test_custom_and_external_sources_do_not_get_a_fingerprint(self):
        self.write_model(b"old model", uri="shared.png")
        _, reuse = self.rebuild(self.records(b"new scene"))
        self.assertEqual(reuse.manifest["entries"], {})
        self.write_model(b"old model")
        self.import_file.write_text(self.config.replace('import_script/path=""', 'import_script/path="res://custom.gd"'),
                                    encoding="utf-8")
        _, reuse = self.rebuild(self.records(b"new scene"))
        self.assertEqual(reuse.manifest["entries"], {})

    def test_import_settings_invalidate(self):
        self.import_file.write_text(self.config + "nodes/root_scale=0.8\n", encoding="utf-8")
        spec, reuse = self.rebuild(self.records(b"new scene"))
        self.assertNotEqual(spec["rev"], self.original["rev"])
        self.assertEqual(reuse.reused, [])

    def test_corrupt_and_missing_previous_package_rebuild(self):
        path = self.base / self.original["gz"]
        older = gzip.decompress(path.read_bytes())
        for broken in (b"\0" * self.original["download"],
                       gzip.compress(b"x" + older[1:], mtime=0), None):
            if broken is None:
                path.unlink()
            else:
                path.write_bytes(broken)
            spec, reuse = self.rebuild(self.records(b"new scene"))
            self.assertNotEqual(spec["rev"], self.original["rev"])
            self.assertEqual(reuse.reused, [])

    def test_https_previous_release_and_interrupted_download(self):
        base_url = "https://example.test/camp-z/"
        manifest = (self.base / "manifest.json").read_bytes()
        archived = (self.base / self.original["gz"]).read_bytes()
        with patch("pck_reuse.urlopen", side_effect=[io.BytesIO(manifest), io.BytesIO(archived)]) as http:
            reuse = PackReuse(self.root, base_url, self.identity)
            spec = emit(self.next, "campfire", self.records(b"fresh import"), 2, reuse=reuse)
            self.assertEqual(spec, self.original)
            self.assertEqual([call.args[0] for call in http.call_args_list],
                             [base_url + "manifest.json", base_url + spec["gz"]])
        with patch("pck_reuse.urlopen", side_effect=[io.BytesIO(manifest), IncompleteRead(b"")]):
            reuse = PackReuse(self.root, base_url, self.identity)
            spec = emit(self.next, "campfire", self.records(b"fresh import"), 2, reuse=reuse)
            self.assertNotEqual(spec["rev"], self.original["rev"])
            self.assertTrue(reuse.disabled.is_set())

    def test_legacy_manifest_rebuilds_and_seeds(self):
        (self.base / "manifest.json").write_text('{"packs":[]}', encoding="utf-8")
        spec, reuse = self.rebuild(self.records(b"new scene"))
        self.assertNotEqual(spec["rev"], self.original["rev"])
        self.assertIn("campfire/s3tc", reuse.manifest["entries"])


if __name__ == "__main__":
    unittest.main()
