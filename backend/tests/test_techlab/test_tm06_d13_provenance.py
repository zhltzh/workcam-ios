"""TM-06 D13 tests: measurement provenance records - raw points,
reference planes, algorithm versions + the honesty contract."""

from __future__ import annotations

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pytest  # noqa: E402

from techlab.measurement_provenance import (  # noqa: E402
    MeasurementProvenanceRecord,
    PlaneDefinition,
    ProvenanceError,
    ProvenanceStore,
    create_record,
)


PTS = [(0.0, 0.0, 0.0), (1.0, 0.0, 0.0), (1.0, 1.0, 0.0),
       (0.0, 1.0, 0.0)]


class TestRecordCreation:
    def test_distance_record_freezes_provenance(self):
        r = create_record(
            photo_ref="ph-1", measurement_type="distance_3d",
            value=1.414, units="m", raw_points=PTS,
            algorithm_version="geometry/1.2",
            created_at="2026-11-29T12:00:00+00:00")
        assert r.calibration_version == "uncalibrated"
        assert r.uncertainty is None        # honest absence
        assert r.plane is None
        assert len(r.raw_points_digest) == 64

    def test_area_requires_a_plane(self):
        with pytest.raises(ProvenanceError) as ei:
            create_record(
                photo_ref="ph", measurement_type="area",
                value=1.0, units="m2", raw_points=PTS,
                algorithm_version="g/1", created_at="t")
        assert ei.value.reason == "plane_required"

    def test_plane_binds_into_the_record(self):
        plane = PlaneDefinition(origin=(0, 0, 0),
                                normal=(0, 0, 1), method="ransac")
        r = create_record(
            photo_ref="ph", measurement_type="area",
            value=1.0, units="m2", raw_points=PTS,
            algorithm_version="g/1", created_at="t",
            plane=plane)
        assert r.plane.method == "ransac"
        # the plane geometry is usable from the record
        assert math.isclose(
            r.plane.point_distance((0.5, 0.5, 2.0)), 2.0)

    def test_point_set_identity_order_independent(self):
        r1 = create_record(
            photo_ref="", measurement_type="distance_3d",
            value=1.0, units="m", raw_points=PTS,
            algorithm_version="g", created_at="t")
        r2 = create_record(
            photo_ref="", measurement_type="distance_3d",
            value=1.0, units="m",
            raw_points=list(reversed(PTS)),   # same SET
            algorithm_version="g", created_at="t")
        assert r1.raw_points_digest == r2.raw_points_digest

    def test_different_points_different_digest(self):
        other = PTS + [(2.0, 2.0, 0.0)]
        r1 = create_record(
            photo_ref="", measurement_type="distance_3d",
            value=1.0, units="m", raw_points=PTS,
            algorithm_version="g", created_at="t")
        r2 = create_record(
            photo_ref="", measurement_type="distance_3d",
            value=1.0, units="m", raw_points=other,
            algorithm_version="g", created_at="t")
        assert r1.raw_points_digest != r2.raw_points_digest


class TestHonestyContract:
    def test_calibrated_without_uncertainty_refused(self):
        with pytest.raises(ProvenanceError) as ei:
            create_record(
                photo_ref="", measurement_type="distance_3d",
                value=1.0, units="m", raw_points=PTS,
                algorithm_version="g", created_at="t",
                calibration_version="lidar-cal-2026-11")
        assert ei.value.reason == "calibrated_without_uncertainty"

    def test_uncalibrated_with_uncertainty_is_fabrication(
            self):
        with pytest.raises(ProvenanceError) as ei:
            create_record(
                photo_ref="", measurement_type="distance_3d",
                value=1.0, units="m", raw_points=PTS,
                algorithm_version="g", created_at="t",
                calibration_version="uncalibrated",
                uncertainty=0.02)     # invented number
        assert ei.value.reason == "uncalibrated_with_uncertainty"

    def test_calibrated_with_uncertainty_is_legal(self):
        r = create_record(
            photo_ref="", measurement_type="distance_3d",
            value=1.0, units="m", raw_points=PTS,
            algorithm_version="g", created_at="t",
            calibration_version="lidar-cal-2026-11",
            uncertainty=0.019)
        assert r.uncertainty == 0.019

    def test_non_finite_value_refused(self):
        with pytest.raises(ProvenanceError):
            create_record(
                photo_ref="", measurement_type="distance_3d",
                value=float("nan"), units="m", raw_points=PTS,
                algorithm_version="g", created_at="t")

    def test_empty_points_refused(self):
        with pytest.raises(ProvenanceError):
            create_record(
                photo_ref="", measurement_type="distance_3d",
                value=1.0, units="m", raw_points=[],
                algorithm_version="g", created_at="t")


class TestStore:
    def test_append_load_roundtrip_preserves_everything(self,
                                                        tmp_path):
        store = ProvenanceStore(tmp_path / "prov.jsonl")
        plane = PlaneDefinition((0, 0, 0), (0, 0, 1), "ransac")
        r = create_record(
            photo_ref="ph-9", measurement_type="area",
            value=4.0, units="m2", raw_points=PTS,
            algorithm_version="geometry/1.2", created_at="t",
            plane=plane, calibration_version="lidar-cal-2026-11",
            uncertainty=0.05)
        store.append(r)
        back = store.load_all()
        assert len(back) == 1
        assert back[0] == r
        assert back[0].plane.normal == (0, 0, 1)
        assert back[0].uncertainty == 0.05

    def test_supersession_chain_persists(self, tmp_path):
        store = ProvenanceStore(tmp_path / "prov.jsonl")
        v1 = create_record(
            photo_ref="ph", measurement_type="distance_3d",
            value=1.0, units="m", raw_points=PTS,
            algorithm_version="g/1.1", created_at="t1")
        store.append(v1)
        v2 = create_record(
            photo_ref="ph", measurement_type="distance_3d",
            value=1.05, units="m", raw_points=PTS,
            algorithm_version="g/1.2", created_at="t2",
            supersedes=v1.record_id)          # the correction
        store.append(v2)
        records = store.load_all()
        assert records[1].supersedes == records[0].record_id
        # the ORIGINAL is still there - provenance never rewrites
        assert records[0].value == 1.0

    def test_integrity_check_detects_duplicates(self, tmp_path):
        store = ProvenanceStore(tmp_path / "prov.jsonl")
        r = create_record(
            photo_ref="", measurement_type="distance_3d",
            value=1.0, units="m", raw_points=PTS,
            algorithm_version="g", created_at="t")
        store.append(r)
        store.append(r)        # dishonest duplicate append
        assert store.verify_integrity() == [
            f"duplicate:{r.record_id}"]

    def test_clean_store_has_no_problems(self, tmp_path):
        store = ProvenanceStore(tmp_path / "prov.jsonl")
        for i in range(5):
            store.append(create_record(
                photo_ref=f"ph-{i}",
                measurement_type="distance_3d",
                value=float(i), units="m",
                raw_points=[(p[0] + i, p[1], p[2]) for p in PTS],
                algorithm_version="g", created_at=f"t{i}"))
        assert store.verify_integrity() == []
