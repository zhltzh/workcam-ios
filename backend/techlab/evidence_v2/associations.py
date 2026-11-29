"""TM-06 A13: cross-device / cross-project WRONG-ASSOCIATION
detection.

The scenario: evidence, photos, links and attest state can each
name a device or a project. A package is INTERNALLY CONSISTENT
when every cross-reference agrees:
  - the photo's project matches the link's project
  - the signature's device matches the photo's capturing device
  - an attestation binds the key of the SAME device that owns
    the evidence

Wrong associations happen through:
  - copy-paste of manifests between photos
  - a device signing another device's photos (key confusion)
  - stale links after project moves

This module DETECTS them (read-only, named findings); it never
rewrites, and the finding names exactly WHAT disagrees.
"""

from __future__ import annotations

from dataclasses import dataclass, field


class AssociationError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


@dataclass(frozen=True)
class PackagePhoto:
    photo_id: str
    project_id: str
    capturing_device_id: str


@dataclass(frozen=True)
class PackageLink:
    link_id: str
    photo_id: str
    project_id: str           # the link's OWN project claim


@dataclass(frozen=True)
class PackageSignature:
    record_id: str
    photo_id: str
    signing_device_id: str    # from the manifest's device_id


@dataclass(frozen=True)
class PackageAttestation:
    key_hash: str
    device_id: str            # the device the attestation belongs to


@dataclass(frozen=True)
class AssociationFinding:
    kind: str                 # project_mismatch | device_mismatch | key_mismatch
    subject: str
    detail: str


@dataclass
class ConsistencyReport:
    findings: list[AssociationFinding] = field(
        default_factory=list)

    @property
    def is_consistent(self) -> bool:
        return not self.findings


def check_associations(photos: list[PackagePhoto],
                       links: list[PackageLink],
                       signatures: list[PackageSignature],
                       attestations: list[PackageAttestation]
                       ) -> ConsistencyReport:
    """Read-only cross-reference check over one evidence package.
    Every mismatch is a NAMED finding; nothing is repaired."""
    report = ConsistencyReport()
    by_photo = {p.photo_id: p for p in photos}
    if len(by_photo) != len(photos):
        report.findings.append(AssociationFinding(
            "duplicate_photo", "package",
            "the same photo_id appears twice with different "
            "metadata"))

    # 1. link vs photo project
    for link in links:
        photo = by_photo.get(link.photo_id)
        if photo is None:
            continue               # dangling: F04's domain
        if link.project_id != photo.project_id:
            report.findings.append(AssociationFinding(
                "project_mismatch", link.link_id,
                f"link claims project {link.project_id} but the "
                f"photo {link.photo_id} belongs to "
                f"{photo.project_id}"))

    # 2. signature device vs capturing device
    for sig in signatures:
        photo = by_photo.get(sig.photo_id)
        if photo is None:
            continue
        if sig.signing_device_id != photo.capturing_device_id:
            report.findings.append(AssociationFinding(
                "device_mismatch", sig.record_id,
                f"signature by {sig.signing_device_id} over a "
                f"photo captured by "
                f"{photo.capturing_device_id} - key confusion or "
                f"copied manifest"))

    # 3. attestation: the key hash must be 64 hex chars; and a
    #    given key must map to exactly ONE device in the package
    key_owner: dict[str, str] = {}
    for att in attestations:
        if len(att.key_hash) != 64 or any(
                c not in "0123456789abcdef"
                for c in att.key_hash):
            report.findings.append(AssociationFinding(
                "key_mismatch", att.device_id,
                f"malformed key hash {att.key_hash[:16]}.."))
            continue
        prior = key_owner.get(att.key_hash)
        if prior is not None and prior != att.device_id:
            report.findings.append(AssociationFinding(
                "key_mismatch", att.key_hash[:16],
                f"the same key claimed by {prior} AND "
                f"{att.device_id} - one device is impersonating"))
        key_owner[att.key_hash] = att.device_id

    return report
