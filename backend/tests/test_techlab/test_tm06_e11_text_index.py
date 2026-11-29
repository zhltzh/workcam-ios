"""TM-06 E11 tests: photo-text index + offline search - the B08
ingest-gate contract made structural (unconfirmed text CANNOT
enter the index; the type is the gate)."""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from techlab.photo_text_index import (  # noqa: E402
    ConfirmedTextEntry,
    PhotoTextIndex,
    TextIndexError,
    VALID_FIELD_TYPES,
    normalize,
)


def entry(ft: str = "serial_number", text: str = "SN-4021"
          ) -> ConfirmedTextEntry:
    return ConfirmedTextEntry(field_type=ft, text=text)


class TestIngestGate:
    def test_confirmed_text_enters(self):
        idx = PhotoTextIndex()
        idx.add_confirmed("ph-1", entry())
        assert idx.total_photos() == 1
        assert idx.entries_for("ph-1")[0].text == "SN-4021"

    def test_the_type_is_the_gate(self):
        """The structural pin: there is NO API that could ingest
        an unconfirmed OCR candidate. The only ingest parameter is
        a CONFIRMED entry; the caller's unconfirmed candidates
        are OCRFieldCandidate objects (state='unconfirmed') which
        are never constructed into ConfirmedTextEntry without the
        human confirm() step on the Swift side (tested in
        OCRContractTests). Here: passing raw dict-like state
        carries no weight - a stray state key is NOT part of the
        frozen entry."""
        idx = PhotoTextIndex()
        e = entry()
        # a ConfirmedTextEntry has no state field AT ALL
        assert not hasattr(e, "state")
        idx.add_confirmed("ph-1", e)
        ingested, refused = idx.ingest_counts
        assert (ingested, refused) == (1, 0)

    def test_refused_counter_tracks_the_gate(self):
        idx = PhotoTextIndex()
        idx.add_confirmed("ph-1", entry())
        idx.refuse_unconfirmed()     # a candidate was rejected
        idx.refuse_unconfirmed()
        assert idx.ingest_counts == (1, 2)

    def test_unknown_field_type_refused(self):
        idx = PhotoTextIndex()
        with pytest.raises(TextIndexError) as ei:
            idx.add_confirmed("ph-1", entry(ft="voodoo"))
        assert ei.value.reason == "unknown_field_type"

    def test_empty_text_refused(self):
        idx = PhotoTextIndex()
        with pytest.raises(TextIndexError):
            idx.add_confirmed("ph-1", entry(text="   "))
        with pytest.raises(TextIndexError):
            idx.add_confirmed("ph-1", entry(text=""))

    def test_empty_photo_id_refused(self):
        idx = PhotoTextIndex()
        with pytest.raises(TextIndexError) as ei:
            idx.add_confirmed("", entry())
        assert ei.value.reason == "empty_photo_id"


class TestSearch:
    def _filled(self) -> PhotoTextIndex:
        idx = PhotoTextIndex()
        idx.add_confirmed("ph-1", entry(text="SN-4021-A"))
        idx.add_confirmed("ph-1", ConfirmedTextEntry(
            "location_label", "Level 3 - Room 12"))
        idx.add_confirmed("ph-2", entry(text="SN-7734-C"))
        idx.add_confirmed("ph-2", ConfirmedTextEntry(
            "model_plate", "PUMP P2"))
        idx.add_confirmed("ph-3", ConfirmedTextEntry(
            "serial_number", "sn  4021  a"))  # case/space variant:
        # normalize collapses whitespace but does NOT equate
        # spaces with hyphens - "SN 4021 A" != "SN-4021-A" (the
        # comparison key is exact over the normalized form)
        return idx

    def test_exact_search_case_insensitive(self):
        idx = self._filled()
        assert idx.search("sn-4021-a") == ["ph-1"]
        # the space variant matches only its own key
        assert idx.search("sn 4021 a") == ["ph-3"]

    def test_normalization_collapses_whitespace(self):
        idx = self._filled()
        assert idx.search("sn  4021  a") == ["ph-3"]

    def test_location_label_search(self):
        idx = self._filled()
        assert idx.search("level 3 - room 12") == ["ph-1"]

    def test_no_match_is_empty_not_error(self):
        idx = self._filled()
        assert idx.search("nothing-matches") == []

    def test_prefix_search(self):
        idx = self._filled()
        assert idx.search_prefix("SN-40") == ["ph-1"]
        assert idx.search_prefix("PUMP") == ["ph-2"]
        assert idx.search_prefix("SN-4021-A-XX") == []

    def test_field_restricted_search(self):
        idx = self._filled()
        assert idx.search_field("serial_number",
                                "sn-4021-a") == ["ph-1"]
        assert idx.search_field("serial_number",
                                "sn 4021 a") == ["ph-3"]
        # the same TEXT under a different field: no hit
        assert idx.search_field("model_plate",
                                "sn-4021-a") == []

    def test_empty_needle_refused(self):
        idx = self._filled()
        with pytest.raises(TextIndexError):
            idx.search("")
        with pytest.raises(TextIndexError):
            idx.search_prefix("   ")
        with pytest.raises(TextIndexError):
            idx.search_field("serial_number", "")


class TestHonesty:
    def test_results_are_confirmed_matches_only(self):
        """The B08 boundary: everything the search returns was
        CONFIRMED by a human. There is no confidence-based path
        into this index (the entry has no confidence field at
        all)."""
        e = entry()
        assert not hasattr(e, "confidence")
        idx = PhotoTextIndex()
        idx.add_confirmed("ph-1", e)
        assert idx.search("SN-4021") == ["ph-1"]
        # and the audit pair proves only confirmed ingests happen
        assert idx.ingest_counts[0] == 1


class TestNormalization:
    def test_matches_the_ocr_contract(self):
        """The comparison key equals the OCR contract's normalize
        (Swift OCRCandidate.normalize / Python parity twin)."""
        assert normalize("sn   4021") == "SN 4021"
        assert normalize("  Level\t3  ") == "LEVEL 3"

    def test_vocabulary_is_the_ocr_taxonomy(self):
        assert VALID_FIELD_TYPES == {
            "serial_number", "model_plate", "measurement_reading",
            "location_label", "date_code", "barcode_text",
            "other",
        }
