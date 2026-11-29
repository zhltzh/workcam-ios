"""TM-06 E11: photo-text INDEX + offline search.

The data model binding OCR text into the searchable index, under
the B08 contract (inherited from TM-03 B08 / E09): OCR text
becomes searchable ONLY after HUMAN CONFIRMATION. The index
mirrors the Swift side's isSearchable gate - the Python model
pins the same semantics for cross-language parity.

Model:
  PhotoTextIndex: photo_id -> confirmed entries
    each entry: field_type (the closed OCR taxonomy), text (the
    CONFIRMED text - user-corrected values allowed), normalized
    (uppercase, whitespace-collapsed comparison key)
  search: exact / prefix (case-insensitive) over confirmed
    entries ONLY - unconfirmed candidates are structurally
    ABSENT from the index (they never enter), not filtered at
    query time (the gate is at INGEST, provable by counts)

Honesty: search results are PHOTOS MATCHING CONFIRMED TEXT -
nothing about correctness of the OCR or the photo's content.
"""

from __future__ import annotations

from dataclasses import dataclass, field


class TextIndexError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


VALID_FIELD_TYPES = {
    "serial_number", "model_plate", "measurement_reading",
    "location_label", "date_code", "barcode_text", "other",
}


def normalize(s: str) -> str:
    """The comparison key: uppercase + single-space collapse."""
    return " ".join(s.upper().split())


@dataclass(frozen=True)
class ConfirmedTextEntry:
    field_type: str
    text: str                    # the confirmed (possibly corrected) text

    @property
    def normalized(self) -> str:
        return normalize(self.text)


@dataclass
class PhotoTextIndex:
    """photo_id -> confirmed entries. The ONLY ingest path is
    add_confirmed(); the index structurally cannot contain
    unconfirmed text."""
    _by_photo: dict[str, list[ConfirmedTextEntry]] = field(
        default_factory=dict)
    _ingest_count: int = 0
    _refused_count: int = 0

    def add_confirmed(self, photo_id: str, entry: ConfirmedTextEntry
                      ) -> None:
        """Ingest gate: only CONFIRMED entries. The entry carries
        no state flag by design - unconfirmed candidates are the
        caller's OCRFieldCandidate objects which MUST NOT be
        passed here; passing a state-carrying dict-like is
        refused (the type IS the gate)."""
        if not photo_id:
            raise TextIndexError("empty_photo_id")
        if entry.field_type not in VALID_FIELD_TYPES:
            raise TextIndexError("unknown_field_type",
                                entry.field_type)
        if not entry.text or not entry.text.strip():
            raise TextIndexError("empty_text")
        self._by_photo.setdefault(photo_id, []).append(entry)
        self._ingest_count += 1

    def refuse_unconfirmed(self) -> None:
        """Audit counter for callers that correctly REJECTED an
        unconfirmed candidate (the B08 gate working as designed -
        the parity suite asserts the refused count)."""
        self._refused_count += 1

    @property
    def ingest_counts(self) -> tuple[int, int]:
        """(ingested, refused) - the ingest-gate audit pair."""
        return self._ingest_count, self._refused_count

    def entries_for(self, photo_id: str
                    ) -> list[ConfirmedTextEntry]:
        return list(self._by_photo.get(photo_id, []))

    def search(self, needle: str) -> list[str]:
        """Case-insensitive exact-over-normalized search. Returns
        the photo ids whose CONFIRMED entries contain the exact
        normalized needle (word-boundary semantics via the
        collapsed-space key)."""
        key = normalize(needle)
        if not key:
            raise TextIndexError("empty_needle")
        out = []
        for photo_id, entries in self._by_photo.items():
            if any(e.normalized == key for e in entries):
                out.append(photo_id)
        return sorted(out)

    def search_prefix(self, needle: str) -> list[str]:
        """Prefix search (start-of-entry match on the normalized
        key) - for the offline autocomplete use case."""
        key = normalize(needle)
        if not key:
            raise TextIndexError("empty_needle")
        out = []
        for photo_id, entries in self._by_photo.items():
            if any(e.normalized.startswith(key) for e in entries):
                out.append(photo_id)
        return sorted(out)

    def search_field(self, field_type: str, needle: str
                     ) -> list[str]:
        """Search restricted to one taxonomy field."""
        if field_type not in VALID_FIELD_TYPES:
            raise TextIndexError("unknown_field_type",
                                field_type)
        key = normalize(needle)
        if not key:
            raise TextIndexError("empty_needle")
        out = []
        for photo_id, entries in self._by_photo.items():
            if any(e.field_type == field_type
                   and e.normalized == key for e in entries):
                out.append(photo_id)
        return sorted(out)

    def total_photos(self) -> int:
        return len(self._by_photo)
