"""Exercise release guards without publishing or invoking external workflows."""

import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import release


class ReleaseContracts(unittest.TestCase):
    def test_explicit_tag_publication(self):
        release.validate_request("v0.2.0", "refs/heads/development", "false")
        release.validate_request("v0.2.0", "refs/tags/v0.2.0", "true")
        with self.assertRaisesRegex(ValueError, "matching version-tag"):
            release.validate_request("v0.2.0", "refs/heads/development", "true")
        with self.assertRaises(ValueError):
            release.validate_request("v0.2.0", "", "")

    def test_community_rejects_dirty_or_different_commit(self):
        with patch.object(release, "run", return_value=" M README.md"):
            with self.assertRaisesRegex(ValueError, "clean committed"):
                release.community(Path("unused"))
        with (
            patch.object(release, "run", return_value=""),
            patch.object(release, "head", return_value="a" * 40),
        ):
            with self.assertRaisesRegex(ValueError, "checked-out recipe"):
                release.community(Path("unused"), commit="b" * 40)

    def test_publish_requires_matching_fresh_install(self):
        recipe = release.spec()
        name = recipe["package"]["name"]
        version = recipe["package"]["version"]
        filename = f"{name}-{version}-{recipe['build']['string']}.conda"
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "osx-arm64").mkdir()
            artifact = root / "osx-arm64" / filename
            artifact.write_bytes(b"fixture")
            digest = hashlib.sha256(artifact.read_bytes()).hexdigest()
            report = {
                "name": name,
                "version": version,
                "subdir": "osx-arm64",
                "source_commit": "a" * 40,
                "recipe_sha256": hashlib.sha256(
                    release.RECIPE.read_bytes()
                ).hexdigest(),
                "artifact": filename,
                "sha256": digest,
                "installed_tests": "passed",
                "privacy_scan": "passed",
                "licenses": "unchanged",
            }
            (root / "release.json").write_text(json.dumps(report))
            with (
                patch.object(release, "OUTPUT", root),
                patch.object(release, "head", return_value="a" * 40),
                patch.object(release, "native_subdir", return_value="osx-arm64"),
            ):
                self.assertEqual(release.checked_artifact()[0], artifact)
                with self.assertRaises(FileNotFoundError):
                    release.checked_artifact(require_installed=True)
                receipt = {
                    "status": "passed",
                    "fresh_environment": True,
                    **{
                        k: report[k]
                        for k in ("sha256", "source_commit", "recipe_sha256")
                    },
                }
                (root / "installed.json").write_text(json.dumps(receipt))
                self.assertEqual(
                    release.checked_artifact(require_installed=True)[0], artifact
                )
                receipt["sha256"] = "0" * 64
                (root / "installed.json").write_text(json.dumps(receipt))
                with self.assertRaisesRegex(ValueError, "stale fresh"):
                    release.checked_artifact(require_installed=True)


if __name__ == "__main__":
    unittest.main()
