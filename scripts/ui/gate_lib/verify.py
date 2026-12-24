#!/usr/bin/env python3
# 视觉证据核验：manifest.json、measure.json、双宽截图与可选盲比回执 pair.json。
import json
import os
import re
import struct
import zlib
from pathlib import Path

from . import common

MIN_IMAGE_W = 300
MIN_IMAGE_H = 200
MAX_IMAGE_RAW = 64 * 1024 * 1024
MAX_IMAGE_SIDE = 32768
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
ADAM7 = ((0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2))
PNG_CHANNELS = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}
PNG_DEPTHS = {0: (1, 2, 4, 8, 16), 2: (8, 16), 3: (1, 2, 4, 8), 4: (8, 16), 6: (8, 16)}


def _img_err(reason):
    return None, "不是合法图像文件（%s）" % reason


def _read_exact(f, n):
    data = f.read(n)
    return data if len(data) == n else None


def _skip_exact(f, n):
    while n > 0:
        part = f.read(min(n, 65536))
        if not part:
            return False
        n -= len(part)
    return True


def _png_passes(w, h, interlace):
    if interlace == 0:
        return [(w, h)]
    out = []
    for x0, y0, dx, dy in ADAM7:
        pw = 0 if w <= x0 else (w - x0 + dx - 1) // dx
        ph = 0 if h <= y0 else (h - y0 + dy - 1) // dy
        if pw and ph:
            out.append((pw, ph))
    return out


def _png_expected_raw(w, h, bpp_bits, interlace):
    total = 0
    for pw, ph in _png_passes(w, h, interlace):
        total += ph * (1 + (pw * bpp_bits + 7) // 8)
    return total


def _unfilter_row(filt, row, prev, bpp):
    if filt == 0:
        return row
    out = bytearray(row)
    n = len(out)
    if filt == 1:
        for i in range(bpp, n):
            out[i] = (out[i] + out[i - bpp]) & 255
    elif filt == 2:
        if prev is not None:
            for i in range(n):
                out[i] = (out[i] + prev[i]) & 255
    elif filt == 3:
        for i in range(n):
            left = out[i - bpp] if i >= bpp else 0
            up = prev[i] if prev is not None else 0
            out[i] = (out[i] + ((left + up) >> 1)) & 255
    elif filt == 4:
        for i in range(n):
            a = out[i - bpp] if i >= bpp else 0
            b = prev[i] if prev is not None else 0
            c = prev[i - bpp] if prev is not None and i >= bpp else 0
            p = a + b - c
            pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
            pr = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
            out[i] = (out[i] + pr) & 255
    else:
        raise ValueError("不支持的 PNG 滤波器 %d" % filt)
    return bytes(out)


def _row_all_same(row, pw, bit_depth, channels, ref):
    if bit_depth >= 8:
        stride = channels * bit_depth // 8
        cur = row[:stride]
        if ref is None:
            ref = cur
        if cur != ref or (pw > 1 and row != ref * pw):
            return False, ref
        return True, ref
    mask = (1 << bit_depth) - 1
    per = 8 // bit_depth
    if ref is None:
        ref = (row[0] >> (8 - bit_depth)) & mask
    rep = 0
    for _ in range(per):
        rep = (rep << bit_depth) | ref
    full, rem = divmod(pw, per)
    if full and row[:full] != bytes([rep]) * full:
        return False, ref
    if rem:
        b = row[full]
        shift = 8 - bit_depth * rem
        if (b >> shift) & ((1 << (bit_depth * rem)) - 1) != rep >> shift:
            return False, ref
    return True, ref


TRANSPARENT = ("T",)


def _png_palette_entries(plte):
    if plte is None:
        return []
    if isinstance(plte, (bytes, bytearray)):
        if len(plte) % 3:
            raise ValueError("PNG 调色板不合法")
        return [(plte[i], plte[i + 1], plte[i + 2]) for i in range(0, len(plte), 3)]
    out = []
    for ent in plte:
        if len(ent) < 3:
            raise ValueError("PNG 调色板不合法")
        out.append((int(ent[0]), int(ent[1]), int(ent[2])))
    return out


def _png_palette_same(row, pw, bit_depth, palette, trns, ref):
    n = len(palette)
    tlen = len(trns) if trns is not None else 0
    if bit_depth == 8:
        indices = row[:pw]
    else:
        per = 8 // bit_depth
        mask = (1 << bit_depth) - 1
        indices = (((row[x // per] >> (8 - bit_depth * (x % per + 1))) & mask) for x in range(pw))
    for idx in indices:
        if idx >= n:
            raise ValueError("PNG 调色板索引越界")
        r, g, b = palette[idx]
        a = trns[idx] if idx < tlen else 255
        key = TRANSPARENT if a == 0 else (r, g, b, a)
        if ref is None:
            ref = key
        elif key != ref:
            return False, ref
    return True, ref


def _png_alpha_same(row, pw, bit_depth, color_type, ref):
    if bit_depth == 8:
        step = 2 if color_type == 4 else 4
        for i in range(0, pw * step, step):
            a = row[i + step - 1]
            if a == 0:
                key = TRANSPARENT
            elif color_type == 4:
                key = (row[i], a)
            else:
                key = (row[i], row[i + 1], row[i + 2], a)
            if ref is None:
                ref = key
            elif key != ref:
                return False, ref
        return True, ref
    step = 4 if color_type == 4 else 8
    for i in range(0, pw * step, step):
        a = (row[i + step - 2] << 8) | row[i + step - 1]
        if a == 0:
            key = TRANSPARENT
        elif color_type == 4:
            key = ((row[i] << 8) | row[i + 1], a)
        else:
            key = ((row[i] << 8) | row[i + 1], (row[i + 2] << 8) | row[i + 3],
                   (row[i + 4] << 8) | row[i + 5], a)
        if ref is None:
            ref = key
        elif key != ref:
            return False, ref
    return True, ref


def _png_trns_same(row, pw, bit_depth, color_type, trns_val, ref):
    if color_type == 0:
        if bit_depth < 8:
            per = 8 // bit_depth
            mask = (1 << bit_depth) - 1
            samples = (((row[x // per] >> (8 - bit_depth * (x % per + 1))) & mask) for x in range(pw))
        elif bit_depth == 8:
            samples = row[:pw]
        else:
            samples = (((row[i] << 8) | row[i + 1]) for i in range(0, pw * 2, 2))
        for v in samples:
            key = TRANSPARENT if v == trns_val else (v,)
            if ref is None:
                ref = key
            elif key != ref:
                return False, ref
        return True, ref
    if bit_depth == 8:
        for i in range(0, pw * 3, 3):
            rgb = (row[i], row[i + 1], row[i + 2])
            key = TRANSPARENT if rgb == trns_val else rgb
            if ref is None:
                ref = key
            elif key != ref:
                return False, ref
        return True, ref
    for i in range(0, pw * 6, 6):
        rgb = ((row[i] << 8) | row[i + 1], (row[i + 2] << 8) | row[i + 3], (row[i + 4] << 8) | row[i + 5])
        key = TRANSPARENT if rgb == trns_val else rgb
        if ref is None:
            ref = key
        elif key != ref:
            return False, ref
    return True, ref


def _png_is_solid(raw, w, h, bit_depth, color_type, interlace, plte=None, trns=None):
    channels = PNG_CHANNELS[color_type]
    bpp_bits = channels * bit_depth
    bpp_bytes = max(1, (bpp_bits + 7) // 8)
    palette = _png_palette_entries(plte) if color_type == 3 else None
    if color_type == 3 and not palette:
        raise ValueError("PNG 索引色缺少合法 PLTE 块")
    trns_gray = trns_rgb = None
    if trns is not None:
        if color_type == 0 and isinstance(trns, (bytes, bytearray)) and len(trns) == 2:
            trns_gray = (trns[0] << 8) | trns[1]
        elif color_type == 2 and isinstance(trns, (bytes, bytearray)) and len(trns) == 6:
            trns_rgb = ((trns[0] << 8) | trns[1], (trns[2] << 8) | trns[3], (trns[4] << 8) | trns[5])
    fast = color_type in (0, 2) and trns_gray is None and trns_rgb is None
    offset = 0
    ref = None
    for pw, ph in _png_passes(w, h, interlace):
        row_bytes = (pw * bpp_bits + 7) // 8
        prev = None
        for _ in range(ph):
            if offset + 1 + row_bytes > len(raw):
                raise ValueError("PNG 解压数据不足")
            filt = raw[offset]
            row = bytes(raw[offset + 1:offset + 1 + row_bytes])
            offset += 1 + row_bytes
            unf = _unfilter_row(filt, row, prev, bpp_bytes)
            prev = unf
            if fast:
                same, ref = _row_all_same(unf, pw, bit_depth, channels, ref)
            elif color_type == 3:
                same, ref = _png_palette_same(unf, pw, bit_depth, palette, trns, ref)
            elif color_type in (4, 6):
                same, ref = _png_alpha_same(unf, pw, bit_depth, color_type, ref)
            elif color_type == 0:
                same, ref = _png_trns_same(unf, pw, bit_depth, 0, trns_gray, ref)
            else:
                same, ref = _png_trns_same(unf, pw, bit_depth, 2, trns_rgb, ref)
            if not same:
                return False
    if offset != len(raw):
        raise ValueError("PNG 解压数据有多余字节")
    return True


def _inspect_png(f):
    f.seek(8)
    raw = bytearray()
    decomp = None
    expected = None
    saw_ihdr = saw_idat = saw_iend = False
    saw_plte = saw_trns = False
    plte = trns = None
    w = h = bit_depth = color_type = interlace = 0
    chunk_no = 0
    while True:
        head = f.read(8)
        if not head:
            break
        if len(head) < 8:
            return _img_err("PNG 文件被截断")
        length, ctype = struct.unpack(">I4s", head)
        chunk_no += 1
        if length > MAX_IMAGE_RAW:
            return _img_err("PNG 块长度异常（%d 字节）" % length)
        if ctype == b"IHDR":
            if saw_ihdr or chunk_no != 1 or length != 13:
                return _img_err("PNG 首块不是长度 13 的 IHDR")
            data = _read_exact(f, 13)
            crc = _read_exact(f, 4)
            if data is None or crc is None:
                return _img_err("PNG 文件被截断")
            if zlib.crc32(ctype + data) & 0xffffffff != struct.unpack(">I", crc)[0]:
                return _img_err("PNG IHDR 校验和不对")
            saw_ihdr = True
            w, h, bit_depth, color_type, comp, filt, interlace = struct.unpack(">IIBBBBB", data)
            if (w == 0 or h == 0 or w > MAX_IMAGE_SIDE or h > MAX_IMAGE_SIDE
                    or color_type not in PNG_CHANNELS or bit_depth not in PNG_DEPTHS[color_type]
                    or comp != 0 or filt != 0 or interlace not in (0, 1)):
                return _img_err("PNG IHDR 参数不合法")
            bpp_bits = PNG_CHANNELS[color_type] * bit_depth
            expected = _png_expected_raw(w, h, bpp_bits, interlace)
            if expected > MAX_IMAGE_RAW:
                return _img_err("PNG 图像数据过大（%dx%d，疑似 decompression bomb）" % (w, h))
            decomp = zlib.decompressobj()
            continue
        if ctype == b"PLTE":
            if not saw_ihdr:
                return _img_err("PNG 缺少 IHDR")
            if saw_idat:
                return _img_err("PNG 索引色缺少合法 PLTE 块（PLTE 出现在 IDAT 之后）")
            if saw_plte:
                return _img_err("PNG 索引色缺少合法 PLTE 块（PLTE 重复）")
            if length == 0 or length % 3 != 0 or length > 768:
                return _img_err("PNG 索引色缺少合法 PLTE 块（PLTE 长度 %d 不合法）" % length)
            data = _read_exact(f, length)
            crc = _read_exact(f, 4)
            if data is None or crc is None:
                return _img_err("PNG 文件被截断")
            if zlib.crc32(ctype + data) & 0xffffffff != struct.unpack(">I", crc)[0]:
                return _img_err("PNG PLTE 校验和不对")
            plte = data
            saw_plte = True
            continue
        if ctype == b"tRNS":
            if not saw_ihdr:
                return _img_err("PNG 缺少 IHDR")
            if saw_idat:
                return _img_err("PNG tRNS 块出现在 IDAT 之后")
            if saw_trns:
                return _img_err("PNG tRNS 块重复")
            data = _read_exact(f, length)
            crc = _read_exact(f, 4)
            if data is None or crc is None:
                return _img_err("PNG 文件被截断")
            if zlib.crc32(ctype + data) & 0xffffffff != struct.unpack(">I", crc)[0]:
                return _img_err("PNG tRNS 校验和不对")
            if color_type == 3:
                if not saw_plte or length == 0 or length > len(plte) // 3:
                    return _img_err("PNG tRNS 长度不合法")
            elif color_type in (0, 2):
                if length != (2 if color_type == 0 else 6):
                    return _img_err("PNG tRNS 长度不合法")
            else:
                return _img_err("PNG tRNS 不适用于带 Alpha 的颜色类型")
            trns = data
            saw_trns = True
            continue
        if ctype == b"IDAT":
            if not saw_ihdr:
                return _img_err("PNG 缺少 IHDR")
            if color_type == 3 and not saw_plte:
                return _img_err("PNG 索引色缺少合法 PLTE 块")
            data = _read_exact(f, length)
            crc = _read_exact(f, 4)
            if data is None or crc is None:
                return _img_err("PNG 文件被截断")
            if zlib.crc32(ctype + data) & 0xffffffff != struct.unpack(">I", crc)[0]:
                return _img_err("PNG IDAT 校验和不对")
            saw_idat = True
            pending = data
            prev_len = -1
            while pending:
                room = MAX_IMAGE_RAW + 1 - len(raw)
                if room <= 0:
                    return _img_err("IDAT 解压后数据过大（疑似 decompression bomb）")
                try:
                    out = decomp.decompress(pending, min(room, 65536) if room > 0 else 1)
                except zlib.error:
                    return _img_err("PNG IDAT 解压失败")
                raw.extend(out)
                pending = decomp.unconsumed_tail
                if expected is not None and len(raw) > expected:
                    return _img_err("IDAT 解压后数据超过声明尺寸（疑似 decompression bomb）")
                if len(raw) > MAX_IMAGE_RAW:
                    return _img_err("IDAT 解压后数据过大（疑似 decompression bomb）")
                if not out and len(pending) == prev_len:
                    return _img_err("PNG IDAT 解压失败")
                prev_len = len(pending)
            continue
        if ctype == b"IEND":
            if length != 0:
                return _img_err("PNG IEND 长度不是 0")
            crc = _read_exact(f, 4)
            if crc is None:
                return _img_err("PNG 文件被截断")
            if zlib.crc32(ctype) & 0xffffffff != struct.unpack(">I", crc)[0]:
                return _img_err("PNG IEND 校验和不对")
            if f.read(1):
                return _img_err("PNG IEND 后存在多余尾部数据")
            saw_iend = True
            break
        if not _skip_exact(f, length + 4):
            return _img_err("PNG 文件被截断")
    if not saw_ihdr or not saw_idat or not saw_iend or decomp is None:
        return _img_err("PNG 缺少 IHDR、IDAT 或 IEND")
    try:
        while True:
            room = MAX_IMAGE_RAW + 1 - len(raw)
            if room <= 0:
                return _img_err("IDAT 解压后数据过大（疑似 decompression bomb）")
            tail = decomp.decompress(b"", min(room, 65536))
            if not tail:
                break
            raw.extend(tail)
            if expected is not None and len(raw) > expected:
                return _img_err("IDAT 解压后数据超过声明尺寸（疑似 decompression bomb）")
        if len(raw) > MAX_IMAGE_RAW:
            return _img_err("IDAT 解压后数据过大（疑似 decompression bomb）")
        raw.extend(decomp.flush())
    except zlib.error:
        return _img_err("PNG IDAT 压缩流损坏或截断")
    if not decomp.eof or len(raw) != expected:
        return _img_err("PNG IDAT 压缩流损坏或截断")
    try:
        solid = _png_is_solid(raw, w, h, bit_depth, color_type, interlace, plte=plte, trns=trns)
    except ValueError as e:
        return _img_err(str(e))
    return {"format": "PNG", "width": w, "height": h, "solid": solid}, None


def _inspect_jpeg(f):
    f.seek(0)
    if f.read(2) != b"\xff\xd8":
        return _img_err("JPEG 文件头不对")
    saw_sof = saw_sos = False
    scan_data = 0
    w = h = 0
    while True:
        b = f.read(1)
        if not b:
            if not saw_sof:
                return _img_err("JPEG 缺少 SOF 尺寸段")
            if not saw_sos:
                return _img_err("JPEG 缺少 SOS 段")
            return _img_err("JPEG 缺少 EOI 结束标记")
        if b != b"\xff":
            continue
        while True:
            m = f.read(1)
            if not m:
                return _img_err("JPEG 文件被截断")
            if m != b"\xff":
                break
        code = m[0]
        if code == 0xD8 or code == 0x01 or 0xD0 <= code <= 0xD7:
            continue
        if code == 0xD9:
            if not saw_sof:
                return _img_err("JPEG 缺少 SOF 尺寸段")
            if not saw_sos:
                return _img_err("JPEG 缺少 SOS 段")
            if scan_data < 1:
                return _img_err("JPEG 缺少扫描数据")
            return {"format": "JPEG", "width": w, "height": h, "solid": None}, None
        if code == 0xDA:
            if not saw_sof:
                return _img_err("JPEG 在 SOF 前遇到 SOS")
            lb = f.read(2)
            if len(lb) < 2:
                return _img_err("JPEG 文件被截断")
            seg_len = struct.unpack(">H", lb)[0]
            if seg_len < 6:
                return _img_err("JPEG SOS 段不完整")
            if not _skip_exact(f, seg_len - 2):
                return _img_err("JPEG 文件被截断")
            saw_sos = True
            scan_data = 0
            while True:
                b = f.read(1)
                if not b:
                    return _img_err("JPEG 缺少 EOI 结束标记")
                if b != b"\xff":
                    scan_data += 1
                    continue
                while True:
                    m = f.read(1)
                    if not m:
                        return _img_err("JPEG 缺少 EOI 结束标记")
                    if m != b"\xff":
                        break
                mc = m[0]
                if mc == 0x00:
                    scan_data += 1
                    continue
                if 0xD0 <= mc <= 0xD7:
                    continue
                if mc == 0xD9:
                    if scan_data < 1:
                        return _img_err("JPEG 缺少扫描数据")
                    return {"format": "JPEG", "width": w, "height": h, "solid": None}, None
                if mc == 0xDA:
                    lb = f.read(2)
                    if len(lb) < 2:
                        return _img_err("JPEG 文件被截断")
                    seg_len = struct.unpack(">H", lb)[0]
                    if seg_len < 6:
                        return _img_err("JPEG SOS 段不完整")
                    if not _skip_exact(f, seg_len - 2):
                        return _img_err("JPEG 文件被截断")
                    continue
                if mc == 0xD8 or mc == 0x01:
                    continue
                lb = f.read(2)
                if len(lb) < 2:
                    return _img_err("JPEG 文件被截断")
                seg_len = struct.unpack(">H", lb)[0]
                if seg_len < 2:
                    return _img_err("JPEG 段长度不合法")
                if not _skip_exact(f, seg_len - 2):
                    return _img_err("JPEG 文件被截断")
        lb = f.read(2)
        if len(lb) < 2:
            return _img_err("JPEG 文件被截断")
        seg_len = struct.unpack(">H", lb)[0]
        if seg_len < 2:
            return _img_err("JPEG 段长度不合法")
        payload = seg_len - 2
        if 0xC0 <= code <= 0xCF and code not in (0xC4, 0xC8, 0xCC):
            if payload < 6:
                return _img_err("JPEG SOF 段不完整")
            data = _read_exact(f, 6)
            if data is None:
                return _img_err("JPEG 文件被截断")
            _prec, h, w = struct.unpack(">BHH", data[:5])
            if w == 0 or h == 0 or data[5] == 0:
                return _img_err("JPEG SOF 宽高不合法")
            if not _skip_exact(f, payload - 6):
                return _img_err("JPEG 文件被截断")
            saw_sof = True
            continue
        if not _skip_exact(f, payload):
            return _img_err("JPEG 文件被截断")


def _webp_vp8_dims(data):
    if len(data) <= 10 or data[3:6] != b"\x9d\x01\x2a":
        return None
    w = struct.unpack("<H", data[6:8])[0] & 0x3FFF
    h = struct.unpack("<H", data[8:10])[0] & 0x3FFF
    if w == 0 or h == 0:
        return None
    return w, h


def _webp_vp8l_dims(data):
    if len(data) <= 5 or data[0] != 0x2F:
        return None
    bits = struct.unpack("<I", data[1:5])[0]
    w = (bits & 0x3FFF) + 1
    h = ((bits >> 14) & 0x3FFF) + 1
    if w <= 0 or h <= 0:
        return None
    return w, h


def _webp_anmf_ok(data):
    if len(data) <= 16:
        return "WebP ANMF 块缺少帧数据"
    pos = 16
    found = False
    while pos < len(data):
        if pos + 8 > len(data):
            return "WebP ANMF 帧块被截断"
        fourcc = data[pos:pos + 4]
        size = struct.unpack("<I", data[pos + 4:pos + 8])[0]
        start = pos + 8
        end = start + size
        if end > len(data):
            return "WebP ANMF 帧块被截断"
        chunk = data[start:end]
        if fourcc == b"VP8 ":
            if _webp_vp8_dims(chunk) is None:
                return "WebP ANMF 内嵌 VP8 块头不合法"
            found = True
        elif fourcc == b"VP8L":
            if _webp_vp8l_dims(chunk) is None:
                return "WebP ANMF 内嵌 VP8L 块头不合法"
            found = True
        pos = end + (size & 1)
    if not found:
        return "WebP ANMF 缺少内嵌 VP8/VP8L 帧块"
    return None


def _inspect_webp(f):
    f.seek(0)
    hdr = f.read(12)
    if len(hdr) < 12 or hdr[:4] != b"RIFF" or hdr[8:12] != b"WEBP":
        return _img_err("WebP 文件头不对")
    riff_size = struct.unpack("<I", hdr[4:8])[0]
    if riff_size < 12:
        return _img_err("WebP RIFF 声明长度不合法")
    try:
        file_size = os.fstat(f.fileno()).st_size
    except OSError:
        file_size = 0
    if file_size < 8 + riff_size:
        return _img_err("WebP 文件被截断（RIFF 声明 %d 字节）" % riff_size)
    limit = 8 + riff_size
    vp8x_dims = None
    frame_dims = None
    saw_frame = False
    while f.tell() < limit:
        if limit - f.tell() < 8:
            return _img_err("WebP 文件被截断")
        ch = f.read(8)
        if len(ch) < 8:
            return _img_err("WebP 文件被截断")
        fourcc, size = struct.unpack("<4sI", ch)
        if size > MAX_IMAGE_RAW:
            return _img_err("WebP 块长度异常（%d 字节）" % size)
        if f.tell() + size > limit:
            return _img_err("WebP 文件被截断")
        data = _read_exact(f, size)
        if data is None:
            return _img_err("WebP 文件被截断")
        if size % 2 and f.tell() < limit:
            f.read(1)
        if fourcc == b"VP8 ":
            dims = _webp_vp8_dims(data)
            if dims is None:
                return _img_err("WebP VP8 块头不合法")
            if frame_dims is None:
                frame_dims = dims
            saw_frame = True
        elif fourcc == b"VP8L":
            dims = _webp_vp8l_dims(data)
            if dims is None:
                return _img_err("WebP VP8L 块头不合法")
            if frame_dims is None:
                frame_dims = dims
            saw_frame = True
        elif fourcc == b"VP8X":
            if size < 10:
                return _img_err("WebP VP8X 块头不合法")
            w = int.from_bytes(data[4:7], "little") + 1
            h = int.from_bytes(data[7:10], "little") + 1
            if w <= 0 or h <= 0:
                return _img_err("WebP VP8X 宽高不合法")
            vp8x_dims = (w, h)
        elif fourcc == b"ANMF":
            if size <= 16:
                return _img_err("WebP ANMF 块缺少帧数据")
            err = _webp_anmf_ok(data)
            if err:
                return _img_err(err)
            saw_frame = True
    if vp8x_dims is not None:
        if not saw_frame:
            return _img_err("WebP VP8X 容器缺少合法图像帧块（VP8/VP8L/ANMF）")
        return {"format": "WebP", "width": vp8x_dims[0], "height": vp8x_dims[1], "solid": None}, None
    if frame_dims is not None:
        return {"format": "WebP", "width": frame_dims[0], "height": frame_dims[1], "solid": None}, None
    return _img_err("WebP 缺少 VP8/VP8L/VP8X 块")


def inspect_image(path):
    """按扩展名强一致校验文件头，并流式核验 PNG/JPEG/WebP 真实尺寸与结构。返回 (info, err)。"""
    ext = os.path.splitext(str(path))[1].lower()
    try:
        with open(path, "rb") as f:
            head = f.read(16)
            if ext == ".png":
                if not head.startswith(PNG_SIGNATURE):
                    return _img_err("扩展名 .png 与文件头格式不符")
                return _inspect_png(f)
            if ext in (".jpg", ".jpeg"):
                if head[:2] != b"\xff\xd8":
                    return _img_err("扩展名 %s 与文件头格式不符" % ext)
                return _inspect_jpeg(f)
            if ext == ".webp":
                if not (len(head) >= 12 and head[:4] == b"RIFF" and head[8:12] == b"WEBP"):
                    return _img_err("扩展名 .webp 与文件头格式不符")
                return _inspect_webp(f)
            if head.startswith(PNG_SIGNATURE):
                return _inspect_png(f)
            if head[:2] == b"\xff\xd8":
                return _inspect_jpeg(f)
            if len(head) >= 12 and head[:4] == b"RIFF" and head[8:12] == b"WEBP":
                return _inspect_webp(f)
    except OSError as e:
        return _img_err("读不了：%s" % e)
    return _img_err("文件头不是 PNG/JPEG/WebP")


BLOCK_KINDS = ("overlap", "overflow", "console-error", "page-error", "contrast")
BLOCK_LABELS = {
    "overlap": "重叠", "overflow": "溢出", "console-error": "控制台报错",
    "page-error": "页面报错", "contrast": "对比度违规",
    "clipped": "截断", "tap-size": "点击区域过小", "misaligned": "对齐不一",
    "broken-img": "破图", "placeholder": "占位残渣",
}


def resolve_verify_root(explicit, evidence):
    if explicit:
        return Path(explicit).resolve()
    p = Path(evidence)
    if not p.is_dir():
        p = p.parent
    base = p.resolve()
    for d in [base] + list(base.parents):
        if common.has_marker(d):
            return d
    return base


def load_json_file(path):
    try:
        with path.open(encoding="utf-8-sig") as f:
            return json.load(f), None
    except FileNotFoundError:
        return None, "文件不存在"
    except Exception as e:
        return None, "不是合法的 JSON：%s" % e


def widths_from_name(name):
    base = os.path.basename(str(name))
    stem = os.path.splitext(base)[0]
    for pat in (r"__(\d{3,4})(?:px)?$", r"(?:[_-])(\d{3,4})(?:px|x\d{3,4})?$", r"^(\d{3,4})(?:px|x\d{3,4})$"):
        m = re.search(pat, stem)
        if m:
            w = int(m.group(1))
            return [w] if w > 0 else []
    m = re.search(r"(?<=[_-])(\d{3,4})(?:px|x\d{3,4})?(?=[_-])", stem)
    if m:
        w = int(m.group(1))
        return [w] if w > 0 else []
    return []


def width_value(v):
    if isinstance(v, bool):
        return []
    if isinstance(v, (list, tuple)):
        out = []
        for x in v:
            out.extend(width_value(x))
        return out
    if isinstance(v, (int, float)):
        w = int(v)
        return [w] if w > 0 else []
    s = str(v).strip()
    m = re.search(r"(\d+(?:\.\d+)?)", s)
    if not m:
        return []
    try:
        w = int(float(m.group(1)))
    except (TypeError, ValueError):
        return []
    return [w] if w > 0 else []


def nonempty_value(v):
    if v is None:
        return False
    if isinstance(v, str):
        return bool(v.strip())
    if isinstance(v, (list, tuple, dict, set)):
        return len(v) > 0
    return bool(v)


def short_value(v, limit=120):
    if isinstance(v, str):
        s = v.strip()
    else:
        try:
            s = json.dumps(v, ensure_ascii=False)
        except (TypeError, ValueError):
            s = str(v)
    s = re.sub(r"\s+", " ", s)
    return s if len(s) <= limit else s[:limit - 1] + "…"


def manifest_entries(data):
    """manifest.json 只认非空 JSON 列表，或含非空列表的对象。返回 (entries, err)。"""
    if isinstance(data, list):
        if not data:
            return None, "manifest.json 是空列表，需要至少一张截图的条目"
        return data, None
    if isinstance(data, dict):
        for k in ("shots", "items", "files", "entries"):
            v = data.get(k)
            if isinstance(v, list):
                if not v:
                    return None, "manifest.json 的 %s 是空列表，需要至少一张截图的条目" % k
                return v, None
        for k, v in data.items():
            if isinstance(v, list):
                if not v:
                    return None, "manifest.json 的 %s 是空列表，需要至少一张截图的条目" % k
                return v, None
        return None, "manifest.json 不是 JSON 列表，也不是含列表的对象"
    kind = "null" if data is None else type(data).__name__
    return None, "manifest.json 必须是合法非空 JSON 列表或含列表的对象（现在是 %s）" % kind


def validate_manifest(evidence, entries):
    """逐条核验 manifest 条目与截图文件，只从通过校验且文件真实存在的条目取宽度。"""
    problems = []
    widths = set()
    desktop_files = set()
    mobile_files = set()
    base = evidence.resolve()
    for idx, raw in enumerate(entries, 1):
        if isinstance(raw, str):
            ent = {"file": raw}
        elif isinstance(raw, dict):
            ent = raw
        else:
            problems.append("manifest.json 第 %d 条不是对象或文件路径：%s" % (idx, short_value(raw)))
            continue
        file_val = ent.get("file")
        if file_val is None:
            file_val = ent.get("文件")
        file_s = str(file_val).strip() if file_val is not None else ""
        label = "manifest.json 第 %d 条" % idx
        if file_s:
            label += "（%s）" % file_s
        bad = False
        for key in ("error", "measureError"):
            if nonempty_value(ent.get(key)):
                problems.append("%s 的 %s 非空：%s" % (label, key, short_value(ent.get(key))))
                bad = True
        for key in ("consoleErrors", "failedRequests"):
            val = ent.get(key)
            if nonempty_value(val):
                if isinstance(val, list):
                    problems.append("%s 的 %s 非空（%d 条）" % (label, key, len(val)))
                else:
                    problems.append("%s 的 %s 非空：%s" % (label, key, short_value(val)))
                bad = True
        if not file_s:
            problems.append("%s 的 file 为空，没有指向截图文件" % label)
            bad = True
        else:
            fpath = Path(file_s)
            cand = fpath if fpath.is_absolute() else base / file_s
            try:
                cand_res = cand.resolve()
                cand_res.relative_to(base)
            except (OSError, ValueError):
                problems.append("%s 的 file 指向证据目录之外：%s" % (label, file_s))
                bad = True
            else:
                if not cand_res.is_file():
                    problems.append("%s 的截图文件不存在：%s" % (label, file_s))
                    bad = True
                else:
                    try:
                        size = cand_res.stat().st_size
                    except OSError:
                        size = 0
                    if size <= 0:
                        problems.append("%s 的截图文件是 0 字节：%s" % (label, file_s))
                        bad = True
        if bad:
            continue
        ent_widths = set()
        for k in ("width", "宽", "viewport", "vw", "widths"):
            if k in ent and ent[k] is not None:
                ent_widths.update(width_value(ent[k]))
        if not ent_widths:
            for k in ("file", "文件", "path", "文件名", "name"):
                if ent.get(k):
                    guessed = widths_from_name(ent[k])
                    if guessed:
                        ent_widths.update(guessed)
                        break
        ent_widths = {w for w in ent_widths if w > 0}
        info, ierr = inspect_image(cand_res)
        real_w = real_h = None
        if ierr:
            problems.append("%s %s" % (label, ierr))
        else:
            real_w, real_h = info["width"], info["height"]
            if real_w < MIN_IMAGE_W or real_h < MIN_IMAGE_H:
                problems.append("%s 真实尺寸 %dx%d 过小（截图宽至少 %dpx、高至少 %dpx）" % (
                    label, real_w, real_h, MIN_IMAGE_W, MIN_IMAGE_H))
            if info.get("solid"):
                problems.append("%s 是纯单色空白假图（真实尺寸 %dx%d，整张纯色/空白，全部像素同色）" % (
                    label, real_w, real_h))
            for dw in sorted(ent_widths):
                if not any(abs(real_w - dw * k) <= 4 * k for k in (1, 2, 3)):
                    problems.append("%s 真实尺寸 %dx%d 与声明宽度 %d 不符（需为声明宽度的 1×/2×/3× 整数倍缩放）" % (
                        label, real_w, real_h, dw))
        if ent_widths:
            widths.update(ent_widths)
        elif real_w is not None:
            ent_widths = {real_w}
            widths.add(real_w)
        norm_file = os.path.realpath(str(cand))
        if any(w >= common.DESKTOP_MIN for w in ent_widths):
            desktop_files.add(norm_file)
        if any(w <= common.MOBILE_MAX for w in ent_widths):
            mobile_files.add(norm_file)
    return problems, sorted(widths), desktop_files, mobile_files


def kind_group(kind):
    k = str(kind or "").strip().lower().replace("_", "-")
    if k == "overlap":
        return "overlap"
    if k.startswith("overflow"):
        return "overflow"
    if k in ("console-error", "console", "consoleerror", "consoleerr") or k.startswith("console-"):
        return "console-error"
    if k in ("page-error", "pageerror", "pagecrash") or k.startswith("page-error"):
        return "page-error"
    if k == "contrast":
        return "contrast"
    if k in ("clipped", "clip"):
        return "clipped"
    if k in ("tap-size", "tap", "tap-target"):
        return "tap-size"
    if k in ("misaligned", "misalign"):
        return "misaligned"
    if k == "broken-img":
        return "broken-img"
    if k == "placeholder":
        return "placeholder"
    return ""


def count_blockers(obj, blockers):
    if not isinstance(obj, dict):
        return
    for k, v in obj.items():
        grp = kind_group(k)
        if grp:
            if isinstance(v, bool):
                if v:
                    blockers.append({"group": grp, "kind": k, "detail": "%s 违规计数 > 0（%s）" % (BLOCK_LABELS[grp], v)})
            elif isinstance(v, (int, float)):
                if v > 0:
                    blockers.append({"group": grp, "kind": k, "detail": "%s 违规数 %s" % (BLOCK_LABELS[grp], v)})
            elif isinstance(v, list) and v:
                blockers.append({"group": grp, "kind": k, "detail": "%s 违规数 %d" % (BLOCK_LABELS[grp], len(v))})
            elif isinstance(v, dict):
                cnt = None
                for ck in ("count", "n", "total", "违规数", "数量"):
                    if ck in v:
                        try:
                            cnt = float(v[ck])
                        except (TypeError, ValueError):
                            cnt = None
                        break
                if cnt is not None:
                    if cnt > 0:
                        blockers.append({"group": grp, "kind": k, "detail": "%s 违规数 %g" % (BLOCK_LABELS[grp], cnt)})
                elif v:
                    blockers.append({"group": grp, "kind": k, "detail": "%s 有违规记录" % BLOCK_LABELS[grp]})
    for sub in ("counts", "summary", "totals", "violations"):
        if isinstance(obj.get(sub), dict):
            count_blockers(obj[sub], blockers)


MEASURE_LIST_KEYS = ("items", "violations", "results", "issues")


def _count_value_ok(v):
    if isinstance(v, bool):
        return True
    if isinstance(v, (int, float)):
        return v >= 0
    if isinstance(v, (list, dict)):
        return True
    return False


def measure_format_error(data):
    """measure.json 只认：列表；含明确列表键的 dict；含规范 counts dict 的 dict。"""
    if isinstance(data, list):
        for i, it in enumerate(data, 1):
            if not isinstance(it, dict):
                return "第 %d 条不是对象（%s）" % (i, short_value(it))
        return None
    if not isinstance(data, dict):
        kind = "null" if data is None else type(data).__name__
        return "顶层不是 JSON 列表或对象（现在是 %s：%s）" % (kind, short_value(data))
    recognized = False
    for key in MEASURE_LIST_KEYS:
        if key in data:
            if not isinstance(data[key], list):
                return "%s 不是列表（%s）" % (key, short_value(data[key]))
            for i, it in enumerate(data[key], 1):
                if not isinstance(it, dict):
                    return "%s 第 %d 条不是对象（%s）" % (key, i, short_value(it))
            recognized = True
    if "counts" in data:
        counts = data["counts"]
        if not isinstance(counts, dict):
            return "counts 不是对象（%s）" % short_value(counts)
        if not counts:
            return "counts 是空对象"
        for k, v in counts.items():
            if not kind_group(k):
                return "counts 里有不认识的键 %s" % short_value(k)
            if not _count_value_ok(v):
                return "counts.%s 的值不规范（%s）" % (short_value(k), short_value(v))
        recognized = True
    if not recognized:
        return "对象里没有列表键（%s）也没有规范 counts 对象" % "/".join(MEASURE_LIST_KEYS)
    return None


def measure_items(data):
    if isinstance(data, list):
        return data
    if isinstance(data, dict):
        out = []
        for k in MEASURE_LIST_KEYS:
            items = data.get(k)
            if isinstance(items, list):
                out.extend(items)
        return out
    return []


FORCED_BLOCK_GROUPS = ("overflow", "console-error", "page-error", "broken-img")
# placeholder 里这两样是 100% 客观漏出（与 measure.js 的 PH_HARD 同一套写法）：条目手改成 level="改善" 也不放行
PLACEHOLDER_HARD = (re.compile(r"\blorem\s+ipsum\b", re.I), re.compile(r"\[object Object\]"))
PLACEHOLDER_HARD_NOTE = "lorem ipsum/[object Object] 是客观占位漏出，level 写改善也不放行"


def _text_of(v):
    return "" if v is None else str(v)


def placeholder_hard_hit(*parts):
    # detail 和 text 合在一起找；读不出（None、非字符串）当空串，退回按 level 分层
    joined = "\n".join(_text_of(p) for p in parts)
    return any(rx.search(joined) for rx in PLACEHOLDER_HARD)


def collect_measure_blockers(data):
    blockers = []
    count_blockers(data, blockers)
    for it in measure_items(data):
        if not isinstance(it, dict):
            continue
        kind = it.get("kind")
        missing_kind = kind is None or not str(kind).strip()
        grp = kind_group(kind)
        level = it.get("level")
        level_s = str(level).strip() if level is not None else ""
        forced = grp in FORCED_BLOCK_GROUPS or missing_kind
        hard_ph = grp == "placeholder" and placeholder_hard_hit(it.get("detail"), it.get("text"))
        forced = forced or hard_ph
        if not forced and level_s == "改善":
            continue
        is_ka = (level_s == "卡点") or (not forced and level_s != "改善")
        detail = it.get("detail", "")
        if hard_ph:
            detail = "%s（%s）" % (_text_of(detail), PLACEHOLDER_HARD_NOTE)
        if missing_kind:
            detail = "若要写 counts 汇总，应把 counts 放在顶层对象里" + ("；原 detail：%s" % detail if detail not in (None, "") else "")
        info = {
            "group": grp or (str(kind).strip() if kind is not None and str(kind).strip() else "卡点"),
            "kind": kind, "level": level_s or "（未写 level，按卡点）",
            "item": True, "is_ka": is_ka, "missing_kind": missing_kind,
            "page": it.get("page"), "state": it.get("state"), "width": it.get("width"),
            "selector": it.get("selector"), "detail": detail,
        }
        blockers.append(info)
    return blockers


def classify_pair(s):
    low = str(s).strip().lower()
    if not low:
        return ""
    if low in ("输", "退回旧版", "旧版赢", "lose", "loss", "lost", "fail", "failed", "reject", "old", "worse"):
        return "输"
    if low in ("赢", "胜", "留新版", "新版赢", "win", "won", "new", "better", "pass", "ok"):
        return "赢"
    if low in ("平", "分不出", "tie", "draw", "equal", "same"):
        return "平"
    if any(x in low for x in ("输", "退回旧版", "旧版赢")):
        return "输"
    if any(x in low.lower() for x in ("lose", "loss", "lost", "fail", "reject", "worse")):
        return "输"
    if "赢" in low or "留新版" in low or "win" in low:
        return "赢"
    if any(x in low for x in ("平", "分不出", "tie", "draw")):
        return "平"
    return ""


def pair_conclusion(data):
    if isinstance(data, str):
        c = classify_pair(data)
        return c, ("" if c else "pair.json 读不出结论：%s" % data)
    if not isinstance(data, dict):
        return "", "pair.json 不是 JSON 对象"
    for k in ("conclusion", "result", "verdict", "结论", "outcome", "status", "判定", "result_text"):
        if k in data and isinstance(data[k], (str, int, float)) and str(data[k]).strip() != "":
            c = classify_pair(data[k])
            if c:
                return c, ""
        if k in data and isinstance(data[k], dict):
            c, err = pair_conclusion(data[k])
            if c:
                return c, err
    def numv(*keys):
        for key in keys:
            if key in data and data[key] is not None:
                try:
                    return float(data[key])
                except (TypeError, ValueError):
                    pass
        return None
    new = numv("new", "win", "新赢", "赢")
    old = numv("old", "lose", "旧赢", "输")
    if new is not None and old is not None:
        if old > new:
            return "输", ""
        return ("平" if new == old else "赢"), ""
    return "", "pair.json 读不出结论（需要 conclusion/result/结论 等字段）"


def check_package(ev, require_pair=False):
    """核验一个证据场景包（manifest.json、measure.json、双宽截图与可选 pair.json）。"""
    problems = []
    blockers = []
    manifest_valid = False
    widths = []
    desktop_files = set()
    mobile_files = set()
    manifest = ev / "manifest.json"
    if not manifest.is_file():
        problems.append("缺 manifest.json（%s）" % manifest)
    else:
        manifest_data, err = load_json_file(manifest)
        if err:
            problems.append("manifest.json 读不了：%s" % err)
        else:
            entries, merr = manifest_entries(manifest_data)
            if merr:
                problems.append(merr)
            else:
                manifest_valid = True
                mprobs, widths, desktop_files, mobile_files = validate_manifest(ev, entries)
                problems.extend(mprobs)
    measure = ev / "measure.json"
    if not measure.is_file():
        problems.append("缺 measure.json（%s）" % measure)
    else:
        mdata, err = load_json_file(measure)
        if err:
            problems.append("measure.json 读不了：%s" % err)
        else:
            mfmt = measure_format_error(mdata)
            if mfmt:
                problems.append("measure.json 格式错误：%s" % mfmt)
            else:
                blockers = collect_measure_blockers(mdata)
                for b in blockers:
                    if b.get("item"):
                        label = BLOCK_LABELS.get(b.get("group"), b.get("group"))
                        if b.get("missing_kind"):
                            head = "measure.json 列表条目缺少 kind 字段"
                        elif b.get("is_ka"):
                            head = "measure.json 有 %s 卡点（kind=%s）" % (label, b.get("kind"))
                        else:
                            head = "measure.json 有 %s 违规（kind=%s, level=%s）" % (
                                label, b.get("kind"), b.get("level"))
                        tail = "：%s" % b.get("detail", "")
                    else:
                        label = BLOCK_LABELS.get(b.get("group"), b.get("group"))
                        head = "measure.json 有 %s 卡点" % label
                        detail = str(b.get("detail", ""))
                        prefix = str(label) + " "
                        if detail.startswith(prefix):
                            detail = detail[len(prefix):]
                        tail = "：%s" % detail
                    if b.get("page") is not None or b.get("selector") is not None:
                        where = "页 %s / 状态 %s / 宽 %s / %s" % (
                            b.get("page", ""), b.get("state", ""), b.get("width", ""), b.get("selector", "") or "（无选择器）")
                        problems.append("%s%s（%s）" % (head, tail, where))
                    else:
                        problems.append("%s%s" % (head, tail))
    desktop = [w for w in widths if w >= common.DESKTOP_MIN]
    mobile = [w for w in widths if w <= common.MOBILE_MAX]
    if manifest_valid:
        if not desktop_files:
            problems.append("缺桌面宽截图（宽度 >= %dpx；现有宽度：%s）" % (common.DESKTOP_MIN, "、".join(str(w) for w in widths) or "无"))
        if not mobile_files:
            problems.append("缺移动宽截图（宽度 <= %dpx；现有宽度：%s）" % (common.MOBILE_MAX, "、".join(str(w) for w in widths) or "无"))
        if desktop_files and mobile_files and not any(d != m for d in desktop_files for m in mobile_files):
            problems.append("缺桌面宽与移动宽两张独立的非空截图文件（现有：%s）" % "、".join(sorted(desktop_files | mobile_files)))
    pair_info = None
    if require_pair:
        pj = ev / "pair.json"
        if not pj.is_file():
            problems.append("缺盲比回执 pair.json（用了 --require-pair，需给出赢/平结论）")
            pair_info = {"present": False, "conclusion": ""}
        else:
            pdata, err = load_json_file(pj)
            if err:
                problems.append("pair.json 读不了：%s" % err)
                pair_info = {"present": True, "conclusion": "", "error": err}
            else:
                concl, cerr = pair_conclusion(pdata)
                pair_info = {"present": True, "conclusion": concl, "error": cerr}
                if not concl:
                    problems.append("盲比回执 pair.json 无法判定：%s" % cerr)
                elif concl == "输":
                    problems.append("盲比回执结论为输（要求赢或平，不能退回旧版）")
    return {
        "problems": problems, "blockers": blockers, "widths": widths,
        "desktop": desktop, "mobile": mobile, "pair": pair_info,
    }


IMG_SUFFIXES = (".png", ".jpg", ".jpeg", ".webp")


def find_scenario_dirs(ev):
    """顶层没有 manifest.json 时，找直接/嵌套子目录里的场景包：含 manifest/measure，或含 shots 子目录/直接截图文件/pair.json（跳过隐藏目录与 shots 目录本身）。"""
    base = ev.resolve()
    found = []
    for cur, dirs, files in os.walk(base):
        all_dirs = sorted(dirs)
        dirs[:] = [d for d in all_dirs if not d.startswith(".") and d != "shots"]
        cur_path = Path(cur)
        if cur_path == base:
            continue
        has_shots = "shots" in all_dirs or (cur_path / "shots").is_dir()
        has_image = any(Path(f).suffix.lower() in IMG_SUFFIXES for f in files)
        if ("manifest.json" in files or "measure.json" in files or "pair.json" in files
                or has_shots or has_image):
            found.append(cur_path)
            dirs[:] = []
    return found


def emit_scenarios(as_json, ev, root, scenarios, require_pair):
    results = []
    problems = []
    blockers = []
    widths = set()
    desktop = set()
    mobile = set()
    base = ev.resolve()
    for sd in scenarios:
        try:
            rel = sd.resolve().relative_to(base).as_posix()
        except (OSError, ValueError):
            rel = str(sd)
        res = check_package(sd, require_pair)
        for p in res["problems"]:
            problems.append("子场景 %s：%s" % (rel, p))
        for b in res["blockers"]:
            b = dict(b)
            b["scenario"] = rel
            blockers.append(b)
        widths.update(res["widths"])
        desktop.update(res["desktop"])
        mobile.update(res["mobile"])
        results.append({
            "dir": rel, "ok": not res["problems"],
            "widths": {"all": res["widths"], "desktop": res["desktop"], "mobile": res["mobile"]},
            "blockers": res["blockers"], "missing": res["problems"], "pair": res["pair"],
        })
    ok = not problems
    data = {
        "ok": ok, "bypass": None, "root": str(root), "evidence": str(ev),
        "scenarios": results,
        "widths": {"all": sorted(widths), "desktop": sorted(desktop), "mobile": sorted(mobile)},
        "blockers": blockers, "pair": None, "missing": problems,
    }
    if ok:
        lines = ["视觉证据核验通过：%d 个场景子目录双宽截图齐、measure 无卡点（%s）" % (
            len(results), "、".join(r["dir"] for r in results))]
    else:
        lines = ["视觉证据核验未通过："]
        for p in problems:
            lines.append("  - %s" % p)
        lines.append("补救：按上面缺项补齐截图/measure.json/盲比回执后重跑 fac ui gate verify。")
    common.emit(as_json, data, lines)
    return 0 if ok else 2


def cmd_verify(opts, pos):
    as_json = bool(opts.get("--json"))
    if len(pos) != 1:
        return common.usage_error("verify 要写一个 <证据目录>", as_json)
    ev = Path(pos[0]).resolve()
    root = resolve_verify_root(opts.get("--root"), ev)
    why = common.bypass_reason(root)
    if why:
        common.emit(as_json, {"ok": True, "bypass": why, "root": str(root)}, ["放行：" + why])
        return 0
    require_pair = bool(opts.get("--require-pair"))
    scenarios = find_scenario_dirs(ev) if ev.is_dir() and not (ev / "manifest.json").is_file() else []
    if scenarios:
        return emit_scenarios(as_json, ev, root, scenarios, require_pair)
    res = check_package(ev, require_pair)
    problems = res["problems"]
    blockers = res["blockers"]
    widths = res["widths"]
    desktop = res["desktop"]
    mobile = res["mobile"]
    pair_info = res["pair"]
    ok = not problems
    data = {
        "ok": ok, "bypass": None, "root": str(root), "evidence": str(ev),
        "widths": {"all": widths, "desktop": desktop, "mobile": mobile},
        "blockers": blockers, "pair": pair_info, "missing": problems,
    }
    if ok:
        lines = ["视觉证据核验通过：双宽截图齐（桌面 %s / 移动 %s），measure 无卡点%s" % (
            "、".join(str(w) for w in desktop), "、".join(str(w) for w in mobile),
            "，盲比回执为%s" % pair_info["conclusion"] if pair_info else "")]
    else:
        lines = ["视觉证据核验未通过："]
        for p in problems:
            lines.append("  - %s" % p)
        lines.append("补救：按上面缺项补齐截图/measure.json/盲比回执后重跑 fac ui gate verify。")
    common.emit(as_json, data, lines)
    return 0 if ok else 2
