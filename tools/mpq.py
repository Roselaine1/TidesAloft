"""Minimal read-only MPQ (Blizzard archive) reader, standard library only.

Supports what 1990s Blizzard archives use: v1 hash/block tables, file and
table encryption, single-unit and sectored files, PKWARE DCL "implode",
Blizzard adaptive Huffman, IMA ADPCM (mono/stereo), zlib and bzip2.

The decompressors are ports of zlib's contrib/blast.c (Mark Adler) and of
StormLib (Ladislav Zezula, MIT licence).
"""
import bz2
import json
import os
import struct
import zlib

# ---------------------------------------------------------------- crypto
_CRYPT = []


def _init_crypt():
    seed = 0x00100001
    table = [0] * 0x500
    for i in range(0x100):
        idx = i
        for _ in range(5):
            seed = (seed * 125 + 3) % 0x2AAAAB
            t1 = (seed & 0xFFFF) << 16
            seed = (seed * 125 + 3) % 0x2AAAAB
            t2 = seed & 0xFFFF
            table[idx] = t1 | t2
            idx += 0x100
    return table


def hash_string(s, kind):
    if not _CRYPT:
        _CRYPT.extend(_init_crypt())
    seed1, seed2 = 0x7FED7FED, 0xEEEEEEEE
    for ch in s.upper().replace('/', '\\'):
        c = ord(ch)
        seed1 = _CRYPT[(kind << 8) + c] ^ ((seed1 + seed2) & 0xFFFFFFFF)
        seed2 = (c + seed1 + seed2 + (seed2 << 5) + 3) & 0xFFFFFFFF
    return seed1


def decrypt(data, key):
    if not _CRYPT:
        _CRYPT.extend(_init_crypt())
    n = len(data) // 4
    vals = list(struct.unpack('<%dI' % n, data[:n * 4]))
    seed = 0xEEEEEEEE
    for i in range(n):
        seed = (seed + _CRYPT[0x400 + (key & 0xFF)]) & 0xFFFFFFFF
        v = vals[i] ^ ((key + seed) & 0xFFFFFFFF)
        key = ((((~key) << 0x15) + 0x11111111) & 0xFFFFFFFF) | (key >> 0x0B)
        seed = (v + seed + (seed << 5) + 3) & 0xFFFFFFFF
        vals[i] = v
    return struct.pack('<%dI' % n, *vals) + data[n * 4:]


# ---------------------------------------------------------------- PKWARE DCL explode (blast.c)
MAXBITS, MAXWIN = 13, 4096


def _construct(rep):
    length = []
    for r in rep:
        length += [r & 15] * ((r >> 4) + 1)
    count = [0] * (MAXBITS + 1)
    for l in length:
        count[l] += 1
    offs = [0] * (MAXBITS + 1)
    for l in range(1, MAXBITS):
        offs[l + 1] = offs[l] + count[l]
    symbol = [0] * len(length)
    for s, l in enumerate(length):
        if l:
            symbol[offs[l]] = s
            offs[l] += 1
    return count, symbol


_LIT = _construct([11, 124, 8, 7, 28, 7, 188, 13, 76, 4, 10, 8, 12, 10, 12, 10, 8, 23, 8,
                   9, 7, 6, 7, 8, 7, 6, 55, 8, 23, 24, 12, 11, 7, 9, 11, 12, 6, 7, 22, 5,
                   7, 24, 6, 11, 9, 6, 7, 22, 7, 11, 38, 7, 9, 8, 25, 11, 8, 11, 9, 12,
                   8, 12, 5, 38, 5, 38, 5, 11, 7, 5, 6, 21, 6, 10, 53, 8, 7, 24, 10, 27,
                   44, 253, 253, 253, 252, 252, 252, 13, 12, 45, 12, 45, 12, 61, 12, 45,
                   44, 173])
_LEN = _construct([2, 35, 36, 53, 38, 23])
_DIST = _construct([2, 20, 53, 230, 247, 151, 248])
_BASE = [3, 2, 4, 5, 6, 7, 8, 9, 10, 12, 16, 24, 40, 72, 136, 264]
_EXTRA = [0, 0, 0, 0, 0, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8]


class _Bits:
    def __init__(self, data):
        self.d, self.p, self.buf, self.cnt = data, 0, 0, 0

    def bits(self, need):
        val = self.buf
        while self.cnt < need:
            if self.p >= len(self.d):
                raise EOFError
            val |= self.d[self.p] << self.cnt
            self.p += 1
            self.cnt += 8
        self.buf = val >> need
        self.cnt -= need
        return val & ((1 << need) - 1)

    def decode(self, h):
        count, symbol = h
        code = first = index = 0
        for l in range(1, MAXBITS + 1):
            code |= self.bits(1) ^ 1
            c = count[l]
            if code < first + c:
                return symbol[index + (code - first)]
            index += c
            first += c
            first <<= 1
            code <<= 1
        raise ValueError('bad code')


def explode(data):
    s = _Bits(data)
    out = bytearray()
    lit = s.bits(8)
    dict_ = s.bits(8)
    if lit > 1 or not 4 <= dict_ <= 6:
        raise ValueError('not PKWARE data')
    try:
        while True:
            if s.bits(1):
                sym = s.decode(_LEN)
                ln = _BASE[sym] + s.bits(_EXTRA[sym])
                if ln == 519:
                    break
                sym = 2 if ln == 2 else dict_
                dist = (s.decode(_DIST) << sym) + s.bits(sym) + 1
                start = len(out) - dist
                for k in range(ln):
                    out.append(out[start + k])
            else:
                out.append(s.decode(_LIT) if lit else s.bits(8))
    except EOFError:
        pass
    return bytes(out)


# ---------------------------------------------------------------- Blizzard adaptive Huffman (StormLib)
_HUFF = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'huff_tables.json')))


class _Item:
    __slots__ = ('next', 'prev', 'value', 'weight', 'parent', 'child')

    def __init__(self):
        self.next = self.prev = self.parent = self.child = None
        self.value = self.weight = 0


class _Huff:
    def __init__(self):
        self.head = _Item()
        self.head.next = self.head.prev = self.head
        self.by_byte = [None] * 258

    @staticmethod
    def remove(it):
        if it.next is not None:
            it.prev.next = it.next
            it.next.prev = it.prev
            it.next = it.prev = None

    @staticmethod
    def link(a, b):  # put b right after a
        b.next = a.next
        b.prev = a.next.prev
        a.next.prev = b
        a.next = b

    def insert(self, it, after, point=None):
        self.remove(it)
        if point is None:
            point = self.head
        if after:
            self.link(point, it)
        else:
            self.link(point.prev, it)

    def higher_or_equal(self, it, weight):
        if it is not None:
            while it is not self.head:
                if it.weight >= weight:
                    return it
                it = it.prev
        return self.head

    def new(self, value, weight, after):
        it = _Item()
        self.insert(it, after)
        it.value, it.weight = value, weight
        return it

    def fixup(self, it, maxw):
        if it.weight < maxw:
            hi = self.higher_or_equal(self.head.prev, it.weight)
            self.remove(it)
            self.link(hi, it)
        else:
            maxw = it.weight
        return maxw

    def build(self, dtype):
        table = _HUFF[dtype & 0x0F]
        maxw = 0
        for i in range(0x100):
            if table[i]:
                self.by_byte[i] = it = self.new(i, table[i], True)
                maxw = self.fixup(it, maxw)
        self.by_byte[0x100] = self.new(0x100, 1, False)
        self.by_byte[0x101] = self.new(0x101, 1, False)
        lo = self.head.prev
        while lo is not self.head:
            hi = lo.prev
            if hi is self.head:
                break
            p = self.new(0, hi.weight + lo.weight, True)
            lo.parent = hi.parent = p
            p.child = lo
            maxw = self.fixup(p, maxw)
            lo = hi.prev

    def inc(self, it):
        while it is not None:
            it.weight += 1
            higher = self.higher_or_equal(it.prev, it.weight)
            chi = higher.next
            if chi is not it:
                self.remove(chi)
                self.link(it, chi)
                self.remove(it)
                self.link(higher, it)
                clo = chi.parent.child
                parent = it.parent
                if parent.child is it:
                    parent.child = chi
                if clo is chi:
                    chi.parent.child = it
                parent = it.parent
                it.parent = chi.parent
                chi.parent = parent
            it = it.parent

    def new_branch(self, v1, v2):
        last = self.head.prev
        hi = self.new(v1, last.weight, False)
        hi.parent = last
        self.by_byte[v1] = hi
        lo = self.new(v2, 0, False)
        lo.parent = last
        last.child = lo
        self.by_byte[v2] = lo
        self.inc(lo)


class _HuffBits:
    def __init__(self, d):
        self.d, self.p, self.buf, self.cnt = d, 0, 0, 0

    def bit(self):
        if self.cnt == 0:
            if self.p >= len(self.d):
                raise EOFError
            self.buf = self.d[self.p]
            self.p += 1
            self.cnt = 8
        v = self.buf & 1
        self.buf >>= 1
        self.cnt -= 1
        return v

    def byte(self):
        if self.cnt < 8:
            if self.p >= len(self.d):
                raise EOFError
            self.buf |= self.d[self.p] << self.cnt
            self.p += 1
            self.cnt += 8
        v = self.buf & 0xFF
        self.buf >>= 8
        self.cnt -= 8
        return v


def huffman(data, outlen):
    s = _HuffBits(data)
    out = bytearray()
    dtype = s.byte()
    sparse = dtype == 0
    t = _Huff()
    t.build(dtype)
    try:
        while len(out) < outlen:
            it = t.head.next
            while it.child is not None:
                it = it.child.prev if s.bit() else it.child
            v = it.value
            if v == 0x100:
                break
            if v == 0x101:
                v = s.byte()
                t.new_branch(t.head.prev.value, v)
                if not sparse:
                    t.inc(t.by_byte[v])
            out.append(v)
            if sparse:
                t.inc(t.by_byte[v])
    except EOFError:
        pass
    return bytes(out)


# ---------------------------------------------------------------- IMA ADPCM (StormLib)
_NEXT = [-1, 0, -1, 4, -1, 2, -1, 6, -1, 1, -1, 5, -1, 3, -1, 7,
         -1, 1, -1, 5, -1, 3, -1, 7, -1, 2, -1, 4, -1, 6, -1, 8]
_STEP = [7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66,
         73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449,
         494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272,
         2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493,
         10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767]


def _s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def adpcm(data, outlen, channels):
    out = bytearray()
    pos = 2
    shift = data[1]
    pred = [0, 0]
    step = [0x2C, 0x2C]
    for c in range(channels):
        if pos + 2 > len(data):
            return bytes(out)
        v = _s16(data[pos] | (data[pos + 1] << 8))
        pos += 2
        pred[c] = v
        out += struct.pack('<h', v)
    ch = channels - 1
    while pos < len(data) and len(out) + 2 <= outlen:
        e = data[pos]
        pos += 1
        ch = (ch + 1) % channels
        if e == 0x80:
            if step[ch]:
                step[ch] -= 1
            out += struct.pack('<h', pred[ch])
        elif e == 0x81:
            step[ch] = min(0x58, step[ch] + 8)
            ch = (ch + 1) % channels
        else:
            si = step[ch]
            ss = _STEP[si]
            diff = ss >> shift
            for b in range(6):
                if e & (1 << b):
                    diff += ss >> b
            p = pred[ch]
            if e & 0x40:
                p = max(-32768, p - diff)
            else:
                p = min(32767, p + diff)
            pred[ch] = _s16(p)
            out += struct.pack('<h', pred[ch])
            step[ch] = max(0, min(88, si + _NEXT[e & 0x1F]))
    return bytes(out)


def decompress_multi(data, outlen):
    """sector compressed with the 'mask byte' scheme"""
    if len(data) >= outlen:
        return data[:outlen]
    mask = data[0]
    buf = data[1:]
    # same order as StormLib's dcmp_table
    if mask & 0x10:
        buf = bz2.decompress(buf)
    if mask & 0x08:
        buf = explode(buf)
    if mask & 0x02:
        buf = zlib.decompress(buf)
    if mask & 0x01:
        buf = huffman(buf, outlen)
    if mask & 0x80:
        buf = adpcm(buf, outlen, 2)
    if mask & 0x40:
        buf = adpcm(buf, outlen, 1)
    if mask & ~0xDB:
        raise ValueError('unsupported MPQ compression %02x' % mask)
    return buf


# ---------------------------------------------------------------- archive
class MPQ:
    IMPLODE, COMPRESS, ENCRYPTED, FIX_KEY, SINGLE, CRC, EXISTS = (
        0x100, 0x200, 0x10000, 0x20000, 0x1000000, 0x4000000, 0x80000000)

    def __init__(self, path):
        self.f = open(path, 'rb')
        data = self.f.read(0x100000)
        off = 0
        while True:
            i = data.find(b'MPQ\x1a', off)
            if i < 0:
                raise ValueError('not an MPQ archive')
            if i % 512 == 0:
                break
            off = i + 1
        self.base = i
        hdr = struct.unpack_from('<4sIIHHIIII', data, i)
        _, self.hsize, _, self.version, shift, hpos, bpos, hcount, bcount = hdr
        self.sector = 512 << shift
        self.f.seek(self.base + hpos)
        self.hashes = struct.unpack('<%dI' % (hcount * 4), decrypt(self.f.read(hcount * 16), hash_string('(hash table)', 3)))
        self.f.seek(self.base + bpos)
        self.blocks = struct.unpack('<%dI' % (bcount * 4), decrypt(self.f.read(bcount * 16), hash_string('(block table)', 3)))
        self.hcount = hcount

    def find(self, name):
        a, b = hash_string(name, 1), hash_string(name, 2)
        start = hash_string(name, 0) & (self.hcount - 1)
        i = start
        while True:
            ha, hb, _, blk = self.hashes[i * 4:i * 4 + 4]
            if blk == 0xFFFFFFFF:
                return None
            if ha == a and hb == b and blk != 0xFFFFFFFE:
                return blk
            i = (i + 1) & (self.hcount - 1)
            if i == start:
                return None

    def has(self, name):
        return self.find(name) is not None

    def read(self, name):
        blk = self.find(name)
        if blk is None:
            raise KeyError(name)
        pos, csize, fsize, flags = self.blocks[blk * 4:blk * 4 + 4]
        self.f.seek(self.base + pos)
        raw = self.f.read(csize)
        key = 0
        if flags & self.ENCRYPTED:
            key = hash_string(name.replace('/', '\\').split('\\')[-1], 3)
            if flags & self.FIX_KEY:
                key = ((key + pos) ^ fsize) & 0xFFFFFFFF
        if flags & self.SINGLE:
            if flags & self.ENCRYPTED:
                raw = decrypt(raw, key)
            if flags & self.IMPLODE and csize < fsize:
                return explode(raw)[:fsize]
            if flags & self.COMPRESS and csize < fsize:
                return decompress_multi(raw, fsize)
            return raw[:fsize]
        nsec = (fsize + self.sector - 1) // self.sector
        if flags & (self.IMPLODE | self.COMPRESS):
            n = nsec + 1 + (1 if flags & self.CRC else 0)
            table = raw[:n * 4]
            if flags & self.ENCRYPTED:
                table = decrypt(table, (key - 1) & 0xFFFFFFFF)
            offs = struct.unpack('<%dI' % n, table)
        else:
            offs = [min(i * self.sector, csize) for i in range(nsec + 1)]
        out = bytearray()
        for i in range(nsec):
            sec = raw[offs[i]:offs[i + 1]]
            want = min(self.sector, fsize - i * self.sector)
            if flags & self.ENCRYPTED:
                sec = decrypt(sec, (key + i) & 0xFFFFFFFF)
            if len(sec) < want:
                if flags & self.IMPLODE:
                    sec = explode(sec)
                else:
                    sec = decompress_multi(sec, want)
            out += sec[:want]
        return bytes(out[:fsize])
