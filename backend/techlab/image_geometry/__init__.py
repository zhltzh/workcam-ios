"""TM-06 E02: original<->thumbnail coordinate transforms."""

from .thumb_coords import (
    CoordinateError,
    thumbnail_size,
    to_original,
    to_thumbnail,
)

__all__ = [
    "CoordinateError",
    "thumbnail_size",
    "to_original",
    "to_thumbnail",
]
