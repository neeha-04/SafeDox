"""
Local IPFS CIDv0 computation for files up to one chunk (<= 256 KiB), the
size range of every document the evaluation uses. Lets the tamper-detection
experiment run offline. For larger files IPFS builds a multi-chunk DAG, so use
the --live mode (which asks Pinata itself) instead.

CIDv0 = base58btc( 0x12 0x20 || sha256( dag-pb node wrapping a UnixFS file ) )
"""

import hashlib

_B58 = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz"
MAX_SINGLE_CHUNK = 256 * 1024


def _varint(n: int) -> bytes:
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        out.append(b | (0x80 if n else 0))
        if not n:
            return bytes(out)


def _b58encode(data: bytes) -> str:
    n = int.from_bytes(data, "big")
    out = ""
    while n:
        n, r = divmod(n, 58)
        out = _B58[r] + out
    return "1" * (len(data) - len(data.lstrip(b"\0"))) + out


def cid_v0(data: bytes) -> str:
    if not data:
        raise ValueError("empty input")
    if len(data) > MAX_SINGLE_CHUNK:
        raise ValueError("local CID supports single-chunk files only (<= 256 KiB); use --live")
    unixfs = b"\x08\x02" + b"\x12" + _varint(len(data)) + data + b"\x18" + _varint(len(data))  # Type=File, Data, filesize
    node = b"\x0a" + _varint(len(unixfs)) + unixfs                                              # PBNode.Data (field 1)
    return _b58encode(b"\x12\x20" + hashlib.sha256(node).digest())


if __name__ == "__main__":
    # Reference value: `echo "hello world" | ipfs add` prints this CID.
    expected = "QmT78zSuBmuS4z925WZfrqQ1qHaJ56DQaTfyMUF7F8ff5o"
    got = cid_v0(b"hello world\n")
    print(got, "OK" if got == expected else f"MISMATCH (expected {expected})")
