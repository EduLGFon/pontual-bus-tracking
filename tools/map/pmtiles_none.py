#!/usr/bin/env python3
"""Rewrite a PMTiles v3 archive with internal_compression = none.

Workaround for MapLibre Native issue 4462: gzip internal compression makes the
native renderer load every tile as an empty map. Directories and metadata are
written uncompressed; tile payloads keep their original compression.
"""
import gzip
import io
import json
import sys
from contextlib import contextmanager

import pmtiles.writer as W
from pmtiles.reader import MmapSource, Reader, all_tiles
from pmtiles.tile import Compression, Entry, serialize_header, tileid_to_zxy, zxy_to_tileid, write_varint


def serialize_directory_none(entries):
    b_io = io.BytesIO()
    write_varint(b_io, len(entries))
    last_id = 0
    for e in entries:
        write_varint(b_io, e.tile_id - last_id)
        last_id = e.tile_id
    for e in entries:
        write_varint(b_io, e.run_length)
    for e in entries:
        write_varint(b_io, e.length)
    for i, e in enumerate(entries):
        if i > 0 and e.offset == entries[i - 1].offset + entries[i - 1].length:
            write_varint(b_io, 0)
        else:
            write_varint(b_io, e.offset + 1)
    return b_io.getvalue()


def finalize_none(header, addressed_tiles_count, tile_entries, tile_contents_count, metadata, clustered, tile_data_length):
    header["addressed_tiles_count"] = addressed_tiles_count
    header["tile_entries_count"] = len(tile_entries)
    header["tile_contents_count"] = tile_contents_count
    tile_entries = sorted(tile_entries, key=lambda e: e.tile_id)
    header["min_zoom"] = tileid_to_zxy(tile_entries[0].tile_id)[0]
    header["max_zoom"] = tileid_to_zxy(tile_entries[-1].tile_id)[0]
    root_bytes, leaves_bytes, _ = W.optimize_directories(tile_entries, 16384 - 127)
    metadata_bytes = json.dumps(metadata).encode()
    header["clustered"] = clustered
    header["internal_compression"] = Compression.NONE
    header["root_offset"] = 127
    header["root_length"] = len(root_bytes)
    header["metadata_offset"] = header["root_offset"] + header["root_length"]
    header["metadata_length"] = len(metadata_bytes)
    header["leaf_directory_offset"] = header["metadata_offset"] + header["metadata_length"]
    header["leaf_directory_length"] = len(leaves_bytes)
    header["tile_data_offset"] = header["leaf_directory_offset"] + header["leaf_directory_length"]
    header["tile_data_length"] = tile_data_length
    return serialize_header(header), root_bytes, metadata_bytes, leaves_bytes


W.serialize_directory = serialize_directory_none
W.finalize_header = finalize_none


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: rewrite_none.py in.pmtiles out.pmtiles", file=sys.stderr)
        return 2
    src_path, out_path = sys.argv[1], sys.argv[2]
    with open(src_path, "rb") as src:
        get_bytes = MmapSource(src)
        header = Reader(get_bytes).header()
        metadata = Reader(get_bytes).metadata()
        entries = [(zxy_to_tileid(z, x, y), data) for (z, x, y), data in all_tiles(get_bytes)]
        with W.write(out_path) as w:
            for tile_id, data in entries:
                w.write_tile(tile_id, data)
            w.finalize(header, metadata)
    print(f"wrote {out_path}: {len(entries)} addressed tiles")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
