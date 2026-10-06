"""
ipfs_cid.py — compute the IPFS CID (v0) of a byte string locally.

Why: to detect tampering the backend must re-derive the CID of a downloaded file
and compare it with the CID recorded on-chain. The original code did this by
re-uploading the whole file to Pinata on EVERY open, which is slow and re-pins
files. Computing it here takes milliseconds.

This reproduces the default IPFS "add" layout used by Pinata's pinFileToIPFS:
256 KiB fixed-size chunks, UnixFS file nodes (no raw leaves), a balanced tree with
at most 174 children per node, CIDv0 (base58 sha2-256 multihash). It was checked
against the reference JavaScript importer (ipfs-unixfs-importer) on files from
1 byte to 60 MB, including multi-level trees.

Safety net: app.py only trusts a MATCH from this module. If the local CID differs
from the on-chain CID it falls back to asking Pinata, so an unexpected layout can
never produce a false "tampered" verdict.
"""

import hashlib

CHUNK_SIZE = 262144
MAX_CHILDREN = 174
_B58 = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz"


def _varint(n: int) -> bytes:
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        out.append(b | (0x80 if n else 0))
        if not n:
            return bytes(out)


def _b58(data: bytes) -> str:
    n = int.from_bytes(data, "big")
    out = ""
    while n:
        n, r = divmod(n, 58)
        out = _B58[r] + out
    return "1" * (len(data) - len(data.lstrip(b"\0"))) + out


def _ld(tag: int, payload: bytes) -> bytes:  # length-delimited protobuf field
    return bytes([tag]) + _varint(len(payload)) + payload


def _unixfs_file(data: bytes | None, filesize: int, blocksizes: list[int]) -> bytes:
    msg = b"\x08\x02"                       # Type = File
    if data is not None:
        msg += _ld(0x12, data)              # Data
    msg += b"\x18" + _varint(filesize)      # filesize
    for bs in blocksizes:
        msg += b"\x20" + _varint(bs)        # blocksizes
    return msg


def _pb_node(unixfs: bytes, links: list[tuple[bytes, int]]) -> bytes:
    out = b""
    for mh, tsize in links:                 # Links are encoded first (canonical dag-pb)
        out += _ld(0x12, _ld(0x0A, mh) + _ld(0x12, b"") + b"\x18" + _varint(tsize))
    return out + _ld(0x0A, unixfs)          # then Data


def _mh(block: bytes) -> bytes:
    return b"\x12\x20" + hashlib.sha256(block).digest()


def cid_v0(data: bytes) -> str:
    """CIDv0 of `data` as `ipfs add` / Pinata would produce it."""
    if not data:
        raise ValueError("empty input")

    # leaves: (multihash, tsize, filesize)
    nodes = []
    for i in range(0, len(data), CHUNK_SIZE):
        chunk = data[i:i + CHUNK_SIZE]
        block = _pb_node(_unixfs_file(chunk, len(chunk), []), [])
        nodes.append((_mh(block), len(block), len(chunk)))

    if len(nodes) == 1:                     # whole file fits in one chunk: the leaf is the root
        return _b58(nodes[0][0])

    while len(nodes) > 1:                   # balanced layout, 174 children per parent
        parents = []
        for i in range(0, len(nodes), MAX_CHILDREN):
            group = nodes[i:i + MAX_CHILDREN]
            sizes = [fs for _, _, fs in group]
            block = _pb_node(_unixfs_file(None, sum(sizes), sizes), [(mh, ts) for mh, ts, _ in group])
            parents.append((_mh(block), len(block) + sum(ts for _, ts, _ in group), sum(sizes)))
        nodes = parents
    return _b58(nodes[0][0])
