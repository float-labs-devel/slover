#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Compile po/pt_BR.po -> packaging/slover-magic/usr/share/locale/pt_BR/LC_MESSAGES/slover.mo"""
import os, struct

def parse_po(path):
    entries = []
    blocks = []
    buf = []
    for line in open(path, encoding='utf-8').read().splitlines():
        if line.strip() == '':
            if buf:
                blocks.append(buf); buf = []
        else:
            buf.append(line)
    if buf:
        blocks.append(buf)
    for block in blocks:
        msgid = []; msgstr = []; target = None
        for line in block:
            line = line.strip()
            if line.startswith('msgid '):
                target = msgid
                val = line[6:].strip()
                msgid.append('' if val == '""' else val.strip('"'))
            elif line.startswith('msgstr '):
                target = msgstr
                val = line[7:].strip()
                msgstr.append('' if val == '""' else val.strip('"'))
            elif line.startswith('"') and target is not None:
                target.append(line.strip().strip('"'))
        def unescape(parts):
            return ''.join(parts).replace('\\n','\n').replace('\\t','\t').replace('\\\\','\\').replace('\\"','"')
        m_id = unescape(msgid); m_str = unescape(msgstr)
        if m_id == '' and m_str == '':
            continue
        entries.append((m_id, m_str))
    return entries

def write_mo(entries, outpath):
    entries = sorted(entries, key=lambda e: e[0].encode('utf-8'))
    n = len(entries)
    orig = [e[0].encode('utf-8')+b'\x00' for e in entries]
    trans = [e[1].encode('utf-8')+b'\x00' for e in entries]
    header_size = 28
    orig_table = header_size
    trans_table = orig_table + 8*n
    hash_size = 0
    hash_off = trans_table + 8*n
    pool = hash_off
    orig_off = []; trans_off = []
    pos = pool
    for s in orig:
        orig_off.append((len(s)-1, pos)); pos += len(s)
    for s in trans:
        trans_off.append((len(s)-1, pos)); pos += len(s)
    os.makedirs(os.path.dirname(outpath), exist_ok=True)
    with open(outpath, 'wb') as f:
        f.write(struct.pack('<I', 0x950412de))
        f.write(struct.pack('<I', 0))
        f.write(struct.pack('<I', n))
        f.write(struct.pack('<I', orig_table))
        f.write(struct.pack('<I', trans_table))
        f.write(struct.pack('<I', hash_size))
        f.write(struct.pack('<I', hash_off))
        f.seek(orig_table)
        for l, o in orig_off: f.write(struct.pack('<II', l, o))
        f.seek(trans_table)
        for l, o in trans_off: f.write(struct.pack('<II', l, o))
        f.seek(pool)
        for s in orig: f.write(s)
        for s in trans: f.write(s)
    print('wrote', outpath, n)

entries = parse_po('po/pt_BR.po')
write_mo(entries, 'packaging/slover-magic/usr/share/locale/pt_BR/LC_MESSAGES/slover.mo')