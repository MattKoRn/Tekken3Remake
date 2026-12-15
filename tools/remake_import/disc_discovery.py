"""Find a supported PlayStation disc in a folder, regardless of its basename."""

from __future__ import annotations

import logging
import struct
from pathlib import Path
from typing import Callable, TypeVar

T = TypeVar("T")
log = logging.getLogger("remake_import")
# Prefer descriptors with their original audio tracks; never discard the other
# candidates just because an unrelated or broken CUE exists.
FORMAT_ORDER = {".cue": 0, ".chd": 1, ".iso": 2, ".bin": 3, ".ecm": 4}


def candidates(folder: Path) -> list[Path]:
    """Case-insensitive extensions, recursive search, deterministic order."""
    return sorted(
        (p for p in folder.rglob("*") if p.is_file() and p.suffix.lower() in FORMAT_ORDER),
        key=lambda p: (FORMAT_ORDER[p.suffix.lower()], str(p).casefold(), str(p)),
    )


def discover(folder: Path, probe: Callable[[Path], T],
             image_errors: tuple[type[Exception], ...]) -> T:
    """Return the first image accepted by the real converter's content probe.

    Continue past unrelated games, individual audio tracks, invalid descriptors,
    missing CHD tooling and corrupt images. Do not suppress unexpected code bugs.
    """
    if not folder.is_dir():
        raise ValueError(f"Disc folder not found: {folder}")
    paths = candidates(folder)
    if not paths:
        raise ValueError(f"No CUE, CHD, ISO, BIN or ECM files found in {folder}. "
                         "Extract ZIP/7z archives first.")
    errors = []
    for path in paths:
        log.info("Checking disc contents: %s", path)
        try:
            result = probe(path)
        except (OSError, ValueError, EOFError, struct.error) + image_errors as exc:
            errors.append(f"{path.name}: {exc}")
            log.warning("Skipping %s: %s", path, exc)
            continue
        log.info("Detected Tekken 3 image: %s", path)
        return result
    raise ValueError(f"No supported Tekken 3 PlayStation disc in {folder}. "
                     "Supported releases: Japan Rev.1, Japan original, USA. "
                     "For CUE files, keep the referenced tracks alongside the sheet; "
                     "CHD needs chdman on PATH. Candidate errors: " + "; ".join(errors))
