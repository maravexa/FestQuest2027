#!/usr/bin/env python3
"""Read ordinary Godot 4.7.2 format-4 exports without extracting or loading the pack.

This deliberately rejects encryption, sparse bundles, and patch/removal entries.
Only index metadata is retained; SHA-256 and MD5 verification stream payloads.
Offsets follow the pinned engine implementation:
https://github.com/godotengine/godot/blob/4.7.2-stable/core/io/file_access_pack.cpp
https://github.com/godotengine/godot/blob/4.7.2-stable/editor/export/editor_export_platform.cpp
"""

from __future__ import annotations

from dataclasses import dataclass
import hashlib
from pathlib import Path
import struct
from types import MappingProxyType
from typing import Iterator, Mapping


MAGIC = b"GDPC"
HEADER_SIZE = 104
CHUNK_SIZE = 1024 * 1024
MAX_PATH_BYTES = 65536


class PackError(ValueError):
    """Unsupported, malformed, truncated, or corrupt pack data."""


@dataclass(frozen=True)
class PackEntry:
    path: str
    offset: int  # Absolute byte offset in the artifact, not the pack-relative offset.
    size: int
    md5: bytes
    flags: int


def _canonical_path(path: str) -> str:
    if path.startswith("res://"):
        path = path[6:]
    if (not path or "\\" in path or ":" in path
            or any(ord(char) < 32 or ord(char) == 127 for char in path)
            or any(part in ("", ".", "..") for part in path.split("/"))):
        raise PackError(f"invalid pack path: {path!r}")
    return path


class Pack:
    """Context-managed read-only standalone PCK or footer-embedded executable.

    ``entries`` maps canonical paths (without ``res://``) to immutable metadata.
    ``read_bytes`` is intended for small manifests/remaps; ``sha256`` keeps memory
    bounded for arbitrary payload sizes. Both verify the directory's MD5 by default.
    The caller must keep the artifact unchanged while this object is open.
    """

    entries: Mapping[str, PackEntry]

    def __init__(self, path: str | Path):
        self.path = Path(path)
        self._file = self.path.open("rb")
        try:
            self._parse()
        except BaseException:
            self._file.close()
            raise

    def __enter__(self) -> Pack:
        return self

    def __exit__(self, *_exc: object) -> None:
        self.close()

    def close(self) -> None:
        self._file.close()

    def _read_exact(self, size: int, limit: int) -> bytes:
        position = self._file.tell()
        if size < 0 or position < self.pack_start or size > limit - position:
            raise PackError(f"read outside pack bounds at {position}, size {size}")
        data = self._file.read(size)
        if len(data) != size:
            raise PackError(f"truncated pack at {position}, expected {size} bytes")
        return data

    def _parse(self) -> None:
        self._file.seek(0, 2)
        self.artifact_size = self._file.tell()
        self._file.seek(0)
        self.pack_start = 0
        self.pack_end = self.artifact_size
        self.embedded = self._file.read(4) != MAGIC
        if self.embedded:
            if self.artifact_size < 12:
                raise PackError("not a Godot pack: missing header/footer")
            self._file.seek(-12, 2)
            pack_size, magic = struct.unpack("<Q4s", self._file.read(12))
            if magic != MAGIC or pack_size < HEADER_SIZE + 4 or pack_size > self.artifact_size - 12:
                raise PackError("not a Godot pack: invalid embedded footer")
            self.pack_end = self.artifact_size - 12
            self.pack_start = self.pack_end - pack_size
        self._file.seek(self.pack_start)
        header = self._read_exact(HEADER_SIZE, self.pack_end)
        magic, fmt, major, minor, patch, flags, file_base, directory = struct.unpack("<4sIIIIIQQ", header[:40])
        if magic != MAGIC:
            raise PackError("embedded footer does not point to a Godot pack header")
        if fmt != 4:
            raise PackError(f"unsupported pack format {fmt}; expected Godot format 4")
        if flags & 1:
            raise PackError("encrypted pack directory is unsupported")
        if flags & 4:
            raise PackError("sparse bundle is unsupported")
        if flags & ~2:
            raise PackError(f"unsupported pack flags: {flags:#x}")
        self.format_version = fmt
        self.engine_version = (major, minor, patch)
        self.pack_flags = flags
        # Format 4 always uses a relative file base, even without REL_FILEBASE.
        self.file_base = self.pack_start + file_base
        self.directory_offset = self.pack_start + directory
        if not (self.pack_start + HEADER_SIZE <= self.file_base <= self.directory_offset <= self.pack_end - 4):
            raise PackError("invalid file base or directory offset")
        self._file.seek(self.directory_offset)
        count, = struct.unpack("<I", self._read_exact(4, self.pack_end))
        # Each nonempty, padded path entry occupies at least 44 bytes.
        if count > (self.pack_end - self._file.tell()) // 44:
            raise PackError("file count exceeds directory bounds")
        entries: dict[str, PackEntry] = {}
        for _ in range(count):
            length, = struct.unpack("<I", self._read_exact(4, self.pack_end))
            if length == 0 or length % 4 or length > MAX_PATH_BYTES:
                raise PackError(f"invalid padded path length: {length}")
            raw_path = self._read_exact(length, self.pack_end)
            unpadded = raw_path.rstrip(b"\0")
            if length - len(unpadded) > 3:
                raise PackError("invalid path padding")
            try:
                path = _canonical_path(unpadded.decode("utf-8", errors="strict"))
            except UnicodeDecodeError as exc:
                raise PackError("pack path is not UTF-8") from exc
            relative, size, md5, entry_flags = struct.unpack("<QQ16sI", self._read_exact(36, self.pack_end))
            if entry_flags:
                raise PackError(f"unsupported entry flags {entry_flags:#x}: {path}")
            offset = self.file_base + relative
            if offset > self.directory_offset or size > self.directory_offset - offset:
                raise PackError(f"payload outside data region: {path}")
            if path in entries:
                raise PackError(f"duplicate pack path: {path}")
            entries[path] = PackEntry(path, offset, size, md5, entry_flags)
        # The engine adds at most seven zero bytes before an executable footer.
        remaining = self.pack_end - self._file.tell()
        if remaining > 7 or self._read_exact(remaining, self.pack_end).strip(b"\0"):
            raise PackError("unexpected data after pack directory")
        self.entries = MappingProxyType(entries)

    def _chunks(self, entry: PackEntry) -> Iterator[bytes]:
        self._file.seek(entry.offset)
        remaining = entry.size
        while remaining:
            chunk = self._read_exact(min(CHUNK_SIZE, remaining), self.directory_offset)
            remaining -= len(chunk)
            yield chunk

    def _consume(self, path: str, *, verify_md5: bool, collect: bool) -> bytes | str:
        entry = self.entries[_canonical_path(path)]
        md5 = hashlib.md5(usedforsecurity=False) if verify_md5 else None
        sha256 = hashlib.sha256()
        parts = [] if collect else None
        for chunk in self._chunks(entry):
            sha256.update(chunk)
            if md5 is not None:
                md5.update(chunk)
            if parts is not None:
                parts.append(chunk)
        if md5 is not None and md5.digest() != entry.md5:
            raise PackError(f"payload MD5 mismatch: {entry.path}")
        return b"".join(parts) if parts is not None else sha256.hexdigest()

    def read_bytes(self, path: str, *, verify_md5: bool = True) -> bytes:
        """Read one payload, validating its stored MD5 unless explicitly disabled."""
        return self._consume(path, verify_md5=verify_md5, collect=True)  # type: ignore[return-value]

    def sha256(self, path: str, *, verify_md5: bool = True) -> str:
        """Hash one payload with bounded memory and optional stored-MD5 verification."""
        return self._consume(path, verify_md5=verify_md5, collect=False)  # type: ignore[return-value]
