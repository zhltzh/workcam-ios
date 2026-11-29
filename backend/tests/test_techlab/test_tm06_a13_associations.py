"""TM-06 A13 tests: cross-device/project wrong-association
detection - the named-finding matrix over package shapes."""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from techlab.evidence_v2.associations import (  # noqa: E402
    AssociationFinding,
    PackageAttestation,
    PackageLink,
    PackagePhoto,
    PackageSignature,
    check_associations,
)


def photo(pid="ph-1", proj="proj-A", dev="dev-A"
          ) -> PackagePhoto:
    return PackagePhoto(pid, proj, dev)


class TestConsistentPackage:
    def test_fully_agreeing_package_is_clean(self):
        r = check_associations(
            photos=[photo()],
            links=[PackageLink("lnk-1", "ph-1", "proj-A")],
            signatures=[PackageSignature("rec-1", "ph-1",
                                          "dev-A")],
            attestations=[PackageAttestation("ab" * 32, "dev-A")])
        assert r.is_consistent


class TestProjectMismatch:
    def test_link_claiming_the_wrong_project(self):
        r = check_associations(
            photos=[photo()],
            links=[PackageLink("lnk-x", "ph-1", "proj-B")],
            signatures=[], attestations=[])
        assert not r.is_consistent
        f = r.findings[0]
        assert f.kind == "project_mismatch"
        assert f.subject == "lnk-x"
        assert "proj-B" in f.detail and "proj-A" in f.detail


class TestDeviceMismatch:
    def test_signature_by_a_foreign_device(self):
        """The copy-paste attack: a manifest from dev-B signing a
        photo captured by dev-A."""
        r = check_associations(
            photos=[photo(dev="dev-A")],
            links=[],
            signatures=[PackageSignature("rec-1", "ph-1",
                                         "dev-B")],
            attestations=[])
        assert not r.is_consistent
        f = r.findings[0]
        assert f.kind == "device_mismatch"
        assert "dev-B" in f.detail and "dev-A" in f.detail

    def test_matching_device_is_clean(self):
        r = check_associations(
            photos=[photo(dev="dev-A")],
            links=[],
            signatures=[PackageSignature("rec-1", "ph-1",
                                         "dev-A")],
            attestations=[])
        assert r.is_consistent


class TestKeyMismatch:
    def test_malformed_key_hash_detected(self):
        r = check_associations(
            photos=[], links=[], signatures=[],
            attestations=[PackageAttestation("nothex!", "dev-A")])
        assert not r.is_consistent
        assert r.findings[0].kind == "key_mismatch"

    def test_same_key_claimed_by_two_devices(self):
        """The impersonation: one App Attest key claimed by two
        device ids in the same package."""
        r = check_associations(
            photos=[], links=[], signatures=[],
            attestations=[
                PackageAttestation("ab" * 32, "dev-A"),
                PackageAttestation("ab" * 32, "dev-B"),
            ])
        assert not r.is_consistent
        f = r.findings[0]
        assert f.kind == "key_mismatch"
        assert "dev-A" in f.detail and "dev-B" in f.detail

    def test_two_keys_one_device_each_is_fine(self):
        r = check_associations(
            photos=[], links=[], signatures=[],
            attestations=[
                PackageAttestation("ab" * 32, "dev-A"),
                PackageAttestation("cd" * 32, "dev-B"),
            ])
        assert r.is_consistent


class TestDuplicates:
    def test_duplicate_photo_id_flagged(self):
        r = check_associations(
            photos=[photo("ph-1", "proj-A", "dev-A"),
                    photo("ph-1", "proj-B", "dev-B")],
            links=[], signatures=[], attestations=[])
        assert not r.is_consistent
        assert r.findings[0].kind == "duplicate_photo"


class TestDanglingRefsAreNotOurs:
    """Dangling references are F04's domain; the association
    checker must not double-report them (clean separation)."""
    def test_link_to_unknown_photo_is_skipped_here(self):
        r = check_associations(
            photos=[photo()],
            links=[PackageLink("lnk-ghost", "ph-missing",
                               "proj-A")],
            signatures=[],
            attestations=[])
        assert r.is_consistent      # F04 owns that finding


class TestReadOnly:
    def test_no_input_is_modified(self):
        photos = [photo()]
        links = [PackageLink("lnk-x", "ph-1", "proj-B")]
        sigs = [PackageSignature("rec-1", "ph-1", "dev-Z")]
        check_associations(photos, links, sigs, [])
        # frozen dataclasses cannot mutate, but the lists and
        # their contents are exactly what they were
        assert links[0].project_id == "proj-B"
        assert sigs[0].signing_device_id == "dev-Z"
