"""Offline, pinned-input, clone-only MLX calibration. See Docs/Calibration.md."""
import os
for _name in ('OMP_NUM_THREADS', 'OPENBLAS_NUM_THREADS', 'MKL_NUM_THREADS', 'VECLIB_MAXIMUM_THREADS'):
    os.environ[_name] = '1'
import ctypes
import fcntl
import hashlib
import json
from pathlib import Path
import re
import shutil
import signal
import struct
import sys
import tempfile
import time
import numpy as np

SCHEMA = 1
INDEX = 'model.safetensors.index.json'
PINS = {
  "Heretic M4/Model SHA256.txt": "ec0a2d265e5e51fddf3bbdc28aaa5e3ae43a1cccc82ece1abaa0efc68797c5f9",
  "Heretic Trial/adapter/adapter_config.json": "b875dc3b0ce654411cfb7b22b804039290cc1567dba36becda8d6074f2a6ba2c",
  "Heretic Trial/adapter/adapter_model.safetensors": "c608b501cbe1e55f75cea8d61e617278ad7321132e6cbb3a0261a3cb34cf7f28",
  "Heretic Trial/adapter/provenance.json": "10d0d57645d88bbd3f9427cde53fa11190054238bc4f38f2dd1c5011b6118a70",
  "Swift Local/models/Swift-Qwen4-35B-A3B-MLX-Imprint/config.json": "912f24cee4ff8ba58b52070fb1532e474d4951d1835912d16561fd3667109ead",
  "Swift Local/models/Swift-Qwen4-35B-A3B-MLX-Imprint/model.safetensors.index.json": "2c8a970be113b02acc6bfee6b274527580a20b61fb989504280080da13b38684",
  "../work/tune/raw/model.layers.18.linear_attn.out_proj": "262f540c5d2dfcb70712bb66c8a9edad93338a3533bf471d9a3cd7607146596b",
  "../work/tune/raw/model.layers.18.linear_attn.out_proj.imp": "099c6f0711cdb3385f02f8d81b436bbcc41d4db995a7dcfdbab62271d4024bfe",
  "../work/tune/raw/model.layers.18.mlp.shared_expert.down_proj": "2ca8c3a94b711056177073e11887df65fabf05f6b1308011261135501636d501",
  "../work/tune/raw/model.layers.18.mlp.shared_expert.down_proj.imp": "bf9e4acda88cd4e8581f1eb6568b0ddfd33c272ecb520434b00e9e47c208670f",
  "../work/tune/raw/model.layers.19.mlp.shared_expert.down_proj": "f6a030f0132daed4b7a903bb3e3a02ec4c47ed213abc30a8bc83577de63a06d7",
  "../work/tune/raw/model.layers.19.mlp.shared_expert.down_proj.imp": "ce024a1f940f9ff94f2b7b58d123c0b8f9f976df4a20b10bfb12b23d69d61148",
  "../work/tune/raw/model.layers.19.self_attn.o_proj": "721cb32d45b2a359eabd801faaa05549a28fd9267ec3478dbbbaf850c442480c",
  "../work/tune/raw/model.layers.19.self_attn.o_proj.imp": "08e832bbdb3b842d929b720057565d9d3c4ab56f19f37f81bde98d7e3c0caa67",
  "../work/tune/raw/model.layers.20.linear_attn.out_proj": "055503e69a264f5da3252921482343dd1873ca6ef28eb3bfb5347d469c72a415",
  "../work/tune/raw/model.layers.20.linear_attn.out_proj.imp": "2d37bd858af04d98043eff7dd8eb329f1bb5ad4b004c0908e12e3e23e79b727f",
  "../work/tune/raw/model.layers.20.mlp.shared_expert.down_proj": "ffeb4378f667d3ebe5c1f122de74a42071fbf02cd52620604cf078e91b74d02c",
  "../work/tune/raw/model.layers.20.mlp.shared_expert.down_proj.imp": "33f132e10a6f7094d25cd5cc53e7d017815b92ec487af4d45c59cbd1f7eb01e2",
  "../work/tune/raw/model.layers.21.linear_attn.out_proj": "cdb58429f18930d933c5f34668d3339a5d99ee1ec6e994d1d073eed5312565ef",
  "../work/tune/raw/model.layers.21.linear_attn.out_proj.imp": "b3ad3f4406d4d7ce646c8a2d7972d2056686158efc41ff75787e0860cac02db7",
  "../work/tune/raw/model.layers.21.mlp.shared_expert.down_proj": "28d230eac5a138fe7eb59e8d5a1e316fd4c2b8b24bf6bc4b3328a03def59a7af",
  "../work/tune/raw/model.layers.21.mlp.shared_expert.down_proj.imp": "066fb791bbd082768e561185a69b1a6fa996082a23d53cf69a82a2bdb9749134",
  "../work/tune/raw/model.layers.22.linear_attn.out_proj": "6e6da8f86f63564149ada841221a8d8c3a43ec29b6078add551dbe8b3b3512ef",
  "../work/tune/raw/model.layers.22.linear_attn.out_proj.imp": "43a4836538d4acfcb3199dfeb1685167794f434e36712e4ee85b25198d41e11e",
  "../work/tune/raw/model.layers.22.mlp.shared_expert.down_proj": "98f2e3a43da9051730b0e88b5c2977e0fe8825858bbfe3320a989af2299ac893",
  "../work/tune/raw/model.layers.22.mlp.shared_expert.down_proj.imp": "3360db7d5d6e6092451af69724caa0660fd203422cee1988a7a43bb153752dfb",
  "../work/tune/raw/model.layers.23.mlp.shared_expert.down_proj": "cec125c5ae267afcc2361818fb9ac05de90b2da96ca51dfe2878ed185d33a050",
  "../work/tune/raw/model.layers.23.mlp.shared_expert.down_proj.imp": "e5debf74885078867fa1393f4be751e284ee42a5bef107c268ba7ce91cab72ae",
  "../work/tune/raw/model.layers.23.self_attn.o_proj": "35595ba7cf2fc80591422171930410c89a709d36ebe869da35f19c2a6b128f38",
  "../work/tune/raw/model.layers.23.self_attn.o_proj.imp": "e26f7157590851f4e51e28e5550e3bbf5b93f4a8cacfbc451a1229676cd6d670",
  "../work/tune/raw/model.layers.24.linear_attn.out_proj": "c13c592121a40d8d624a99791ae67102eda9d18515fbbaa43152573ba94ab015",
  "../work/tune/raw/model.layers.24.linear_attn.out_proj.imp": "1d1bcc4c4eb5d719ba78750bf6578bdd4b8cac5ae4e3f005ae1d06f711511a79",
  "../work/tune/raw/model.layers.24.mlp.shared_expert.down_proj": "6fd015aba2f1609b3546ab176f1f7aeda758ff9be366d43190cbcbaab95c72d6",
  "../work/tune/raw/model.layers.24.mlp.shared_expert.down_proj.imp": "b357c86e6a75dc4473153c5f61d0333bfbbf9b6de7f721a3d80b6349059bb881",
  "../work/tune/raw/model.layers.25.linear_attn.out_proj": "fe7dab1359185955f86981aa80c4e85116c7759e0ceebb13cd5cee6090a9b6cd",
  "../work/tune/raw/model.layers.25.linear_attn.out_proj.imp": "262392470568d6b954f4fb1b5cb85d8c42e05e39a820a821b50dd4a26bdb8b34",
  "../work/tune/raw/model.layers.25.mlp.shared_expert.down_proj": "624ce7eab0a8d672cea18ff82e56b331141cc4f1b080171198181ef2f3bcc3a2",
  "../work/tune/raw/model.layers.25.mlp.shared_expert.down_proj.imp": "df5016ee6f4f8b1628186f12a6287ecdab562bcb663dc07fa8cc47c5aaf063b3",
  "../work/tune/raw/model.layers.26.linear_attn.out_proj": "f5ee44ce58ba2f1b41788fe972e6efdd4f0fad7e9900f1f7ef5dccc29566ad33",
  "../work/tune/raw/model.layers.26.linear_attn.out_proj.imp": "d0ffe6c219f948cff490c8edd5e553c49b3880186177ad782d31d622e6e27dd4",
  "../work/tune/raw/model.layers.26.mlp.shared_expert.down_proj": "6e927130a5d9d55e480448eebd0ebea3bd28feb15af5cc6be4ced7cb3a1116a5",
  "../work/tune/raw/model.layers.26.mlp.shared_expert.down_proj.imp": "a42d9cf59234994fba0efb5dd63ba0590a182e77127b8c201b237e53b28c2eca",
  "../work/tune/raw/model.layers.27.mlp.shared_expert.down_proj": "c992a3d827dedbad4dc466668a6268bd8f33bdda7945b2b5fe0d9d07e0f9b8fe",
  "../work/tune/raw/model.layers.27.mlp.shared_expert.down_proj.imp": "cbd8ed472aa16171a577dc67d61a0b8ae62efbfcec86ce585cb5641c94a8a2e7",
  "../work/tune/raw/model.layers.27.self_attn.o_proj": "d93879e3051589ec6b74b0adebef9ab0b928eda9ce507dc7041e0c3884e181e0",
  "../work/tune/raw/model.layers.27.self_attn.o_proj.imp": "81bfaf79c80c22cdaf1b17f4ee29d945d6db1e12c23fa97dc77f568794a225db",
  "../work/tune/raw/model.layers.28.linear_attn.out_proj": "d44e8b1d564b0a8e7e2120873d43df32436a5aeed4dbf553c9c0a724f39e2767",
  "../work/tune/raw/model.layers.28.linear_attn.out_proj.imp": "80ded7a940b5080dcaefdef04f57dba16a3add7fd7bce818c70c96a438139ef3",
  "../work/tune/raw/model.layers.28.mlp.shared_expert.down_proj": "0ecaf032c13241631e72d309e1b877e504567744640cbd72555d3e9d07a02d95",
  "../work/tune/raw/model.layers.28.mlp.shared_expert.down_proj.imp": "6b83bafe1233835e4597fdbf8a0495a2569b9baa32730b41b79bd3fbad7c089e",
  "../work/tune/raw/model.layers.29.linear_attn.out_proj": "72fe63acc6b6ddd1ccd04fd2eb58be328014bb7d54b00f275595727f21a934bc",
  "../work/tune/raw/model.layers.29.linear_attn.out_proj.imp": "ec87b5c91ec6a176064f57a81e4f8699a026ab3bbbfe197e89b00c380ba1c071",
  "../work/tune/raw/model.layers.29.mlp.shared_expert.down_proj": "2e1e2645816b050283e02b1097c9c006bfd5324657644316e68659403ee6bad6",
  "../work/tune/raw/model.layers.29.mlp.shared_expert.down_proj.imp": "58d82e66def696a1164bdedfd87e41a03bf759097ad53bb93d346576499eed2e",
  "../work/tune/raw/model.layers.30.linear_attn.out_proj": "7bd59ca5ff29748713e9326521560a58cf47ffc4322a6e4a85088aaea19cce1b",
  "../work/tune/raw/model.layers.30.linear_attn.out_proj.imp": "813c025990037abc17a4cd5483cd7276a3d6f9a28d2c8c52a5eb0c2be003cd08",
  "../work/tune/raw/model.layers.30.mlp.shared_expert.down_proj": "c7436d41ae288f45e37982fc0d812d7691a90333ea8ef4f8870a29120317d6ab",
  "../work/tune/raw/model.layers.30.mlp.shared_expert.down_proj.imp": "f2e11beb801849f27155d2f9c483a128ec59893c08a3a69b502a726a6cefc480",
  "../work/tune/raw/model.layers.31.mlp.shared_expert.down_proj": "7f3525ab61ec38556a18aabaa824403ee640a21914b6291772d994e5b6151012",
  "../work/tune/raw/model.layers.31.mlp.shared_expert.down_proj.imp": "31f704d2fedbe8991fefcedc577b7ea3354d22fd3dd0cfef0c561d982583cc35",
  "../work/tune/raw/model.layers.31.self_attn.o_proj": "088e6f6f630800cc94f2d293ce3dae7a422f42e6ba576d2b6454c22c2b00cb32",
  "../work/tune/raw/model.layers.31.self_attn.o_proj.imp": "4ad39d16e54656bf7d8b19011122f88ba14f3e66e724393bbb045252d516c78a",
  "../work/tune/raw/model.layers.32.linear_attn.out_proj": "0c794c17ed6b4e3a764fb080300e0bfb31ca7337a34160477b459d9e5d6205a7",
  "../work/tune/raw/model.layers.32.linear_attn.out_proj.imp": "e0ccdacdb7472bbaa0cb3b5e18cc552947fe35dbcc330b6d5aa37828c08cdf05",
  "../work/tune/raw/model.layers.32.mlp.shared_expert.down_proj": "7e7f0f7fd628fe26744704753c28f664a63f65ecb4253b9cc950b8dc57441e61",
  "../work/tune/raw/model.layers.32.mlp.shared_expert.down_proj.imp": "240a724caeaf5cb0fd4a92827166ac843a491e62105d09545dffcf14c79fbfe2",
  "../work/tune/raw/model.layers.33.linear_attn.out_proj": "dd8609c119a160d3cc6739a277fd07adc09626dfe007fd4ff1696be72583505d",
  "../work/tune/raw/model.layers.33.linear_attn.out_proj.imp": "133519704e1c7f2a01304cef941ee947a9d67323b3a6ea1e1d338589f2b2c84d",
  "../work/tune/raw/model.layers.33.mlp.shared_expert.down_proj": "53e6aa37f79df2baa57de9f5cbe480c215506682fca2309f53d9a1e6d11b8163",
  "../work/tune/raw/model.layers.33.mlp.shared_expert.down_proj.imp": "e1ff1bc6ec9e8ae0e0c35eab38198178cf2dfb143f9c6825bb945247f4873a81",
  "../work/tune/raw/model.layers.34.linear_attn.out_proj": "58b29e0d45632fa44a2a64d83e1ecb50cdcfa9ff745a04e2e33fc59b514b91e2",
  "../work/tune/raw/model.layers.34.linear_attn.out_proj.imp": "34683fd1dca591b8dc18955ca33fdb02bdb5bf9c16758ec02fbdc9dc5475ff97",
  "../work/tune/raw/model.layers.34.mlp.shared_expert.down_proj": "6252a16141356238da4a36fcefbd7bb3fb2525c0b4f56d046e5f042dd7d997e6",
  "../work/tune/raw/model.layers.34.mlp.shared_expert.down_proj.imp": "b0630da94cbbcfabbcb3530502843a3fdbbd7875ea5e5043036efd4c9f0928a2",
  "../work/tune/raw/model.layers.35.mlp.shared_expert.down_proj": "9025140046af5f97b28fab6fd9b48b8821ae053369cc792f8e888121673b979c",
  "../work/tune/raw/model.layers.35.mlp.shared_expert.down_proj.imp": "e1472002326608307aedd84880b885d34e802540110bc9037e8a38da5736fe83",
  "../work/tune/raw/model.layers.35.self_attn.o_proj": "535aefdbea4c26f761a6172fcbeb7be7c114e6cda7df22b469990b2386bfb81d",
  "../work/tune/raw/model.layers.35.self_attn.o_proj.imp": "5b8a6aa966a06da02f4af91ba76f65d6deb4c1b45d5d0d6c34753f281c7e7f89",
  "../work/tune/raw/model.layers.36.linear_attn.out_proj": "f7e69cf1d46695783b7ff9eae1d2c237a1983f9fd4f9bad4b4b4da003ff2e706",
  "../work/tune/raw/model.layers.36.linear_attn.out_proj.imp": "ea692826f27fb45a89443b2996855270a05b61da839453a745178909fd53a504",
  "../work/tune/raw/model.layers.36.mlp.shared_expert.down_proj": "b2ccbedbac820d106efe21dd7d722b936c4262ff4cb8f0be5f5c22ac7fdfb2b6",
  "../work/tune/raw/model.layers.36.mlp.shared_expert.down_proj.imp": "d9b2bbcdbd8381ad6aa24f3880e6b1e20d557cd7eee43393005ca14faef2abee",
  "../work/tune/raw/model.layers.37.linear_attn.out_proj": "5a70a0976d0d4eb802eb00315bdae8221cf2d9eb5d5aa478f508fba07012adfe",
  "../work/tune/raw/model.layers.37.linear_attn.out_proj.imp": "2fa45fed725d1af53cba8a49cafc1d1efa1b02f89c9486c4a2c95e06170b89a0",
  "../work/tune/raw/model.layers.37.mlp.shared_expert.down_proj": "48a6119fd93154e12f1294e7b998904c867377a1a23c2d66ec24ab2c327344ac",
  "../work/tune/raw/model.layers.37.mlp.shared_expert.down_proj.imp": "639061f4bc51fbb15a538d06829cba747871624ecb4b9853fc3185ac7384c494",
  "../work/tune/raw/model.layers.38.linear_attn.out_proj": "bfca3cb18814654f55d059508cd5dc24d61c8ae0822fb2659215f8c310651a2a",
  "../work/tune/raw/model.layers.38.linear_attn.out_proj.imp": "a4e3a312b0a4743d0952d7924cace9dd382afea43bb8953ea1f919ce4b34ff71",
  "../work/tune/raw/model.layers.38.mlp.shared_expert.down_proj": "18644fe7d9ba63762bba8808ba12450720ba9a510042bf71a3b70ca341b62bf8",
  "../work/tune/raw/model.layers.38.mlp.shared_expert.down_proj.imp": "91dfe821b32b397292077ff3bdbacfef0de85d7f1c13caa4b7012c117417117b",
  "../work/tune/raw/model.layers.39.mlp.shared_expert.down_proj": "8d72281f6cc0755cf77597a527dbfdd1cc701c6313b692ef21f80e372a43d728",
  "../work/tune/raw/model.layers.39.mlp.shared_expert.down_proj.imp": "d12ddba72ac29a7735b5e5a38276f4d72557ef38df8130e0554757a975f2360b",
  "../work/tune/raw/model.layers.39.self_attn.o_proj": "6684a33ed1ea66b073806e3d107f0727acd150bb2e900079ae61c27444a5d060",
  "../work/tune/raw/model.layers.39.self_attn.o_proj.imp": "9fa4901a3ab821f9f9082341831f9500d3d36a334dbe58d0df08d9532f058d4a"
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def emit(event, **fields):
    print(json.dumps(dict(event=event, **fields), allow_nan=False), flush=True)


def digest(path):
    require(path.is_file() and not path.is_symlink(), 'Missing or symlinked input: ' + str(path))
    h = hashlib.sha256()
    before = path.stat()
    with path.open('rb') as handle:
        while block := handle.read(8 << 20):
            h.update(block)
    after = path.stat()
    require((before.st_ino, before.st_size, before.st_mtime_ns) ==
            (after.st_ino, after.st_size, after.st_mtime_ns), 'Input changed while hashing')
    return h.hexdigest()


def header(path):
    with path.open('rb') as handle:
        raw = handle.read(8)
        require(len(raw) == 8, 'Truncated safetensors')
        size, = struct.unpack('<Q', raw)
        require(0 < size <= 32 << 20, 'Invalid safetensors header')
        data = handle.read(size)
        require(len(data) == size, 'Truncated header')
        return json.loads(data), size + 8


def write_header(handle, value):
    raw = json.dumps(value, separators=(',', ':')).encode()
    size = ((len(raw) + 8 + 63) // 64) * 64 - 8
    handle.write(struct.pack('<Q', size) + raw.ljust(size))


def clone(source, target):
    """No hardlinks and no fallback to an allocating byte copy."""
    require(not target.exists() and not target.is_symlink(), 'Clone target exists')
    function = ctypes.CDLL('/usr/lib/libSystem.B.dylib', use_errno=True).clonefile
    function.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_int]
    function.restype = ctypes.c_int
    if function(os.fsencode(source), os.fsencode(target), 0) != 0:
        code = ctypes.get_errno()
        raise OSError(code, 'APFS clone required: ' + os.strerror(code), str(source))
    require(source.stat().st_ino != target.stat().st_ino, 'Clone unexpectedly shares inode')


def bf(x):
    u = np.ascontiguousarray(x, dtype='f4').view('u4')
    return ((u + 32767 + ((u >> 16) & 1)) & 0xffff0000).view('f4')


def pack(a, bits):
    w = a.astype('<u4').reshape(a.shape[0], -1, 32 // bits)
    return np.bitwise_or.reduce(w << (np.arange(32 // bits, dtype='u4') * bits), axis=2)


def fit_tensor(raw, key, bits, group, x=None):
    if x is None:
        x = (np.fromfile(raw / key, '<u2').astype('u4') << 16).view('f4').reshape(2048, -1)
    h = np.fromfile(raw / (key + '.imp'), '<f4')
    require(x.shape[1] == h.size and h.size % group == 0, 'Importance dimensions mismatch')
    require(np.isfinite(x).all() and np.isfinite(h).all() and h.min() >= 0 and h.max() > 0,
            'Non-finite weights or invalid importance')
    if 'linear_attn' in key:
        h = h.reshape(2, 16, 128).transpose(1, 0, 2).reshape(-1)
    h = np.maximum(h / np.median(h[h > 0]), 1e-4).reshape(1, -1, group)
    vals = []
    err = power = original = 0.
    for slab in np.split(x, 8):
        t = slab.reshape(slab.shape[0], -1, group)
        lo, hi = t.min(2, keepdims=True), t.max(2, keepdims=True)
        n = (1 << bits) - 1
        mid, half = (hi + lo) * .5, (hi - lo) * .5
        def reduce(v): return v.sum(2, keepdims=True)
        def codes(s, b): return np.clip(np.rint((t - b) / s), 0, n)
        def loss(s, b): return reduce(h * (t - (s * codes(s, b) + b)) ** 2)
        best = np.inf
        bs = bb = 0
        for alpha in (1., .95, .88):
            b = mid - half * alpha
            s = np.maximum(2 * half * alpha / n, 1e-8)
            e = loss(s, b)
            bs, bb = np.where(e < best, s, bs), np.where(e < best, b, bb)
            best = np.minimum(e, best)
            if alpha == 1.:
                original += loss(bf(s), bf(b)).sum(dtype='f8')
        s, b = bs, bb
        sh, sx = reduce(h), reduce(h * t)
        for _ in range(4):
            q = codes(s, b)
            hq = h * q
            sq = reduce(hq)
            den = sh * reduce(hq * q) - sq * sq
            s = np.maximum(1e-8, np.where(den > 1e-12,
                           (sh * reduce(hq * t) - sq * sx) / np.where(den > 1e-12, den, 1.), s))
            b = (sx - s * sq) / sh
        best = np.inf
        fs = fb = 0
        for sc, bi in [(bs, bb), (s, b), (-s, b + n * s), (-bs, bb + n * bs)]:
            sc, bi = bf(sc), bf(bi)
            e = loss(sc, bi)
            fs, fb = np.where(e < best, sc, fs), np.where(e < best, bi, fb)
            best = np.minimum(e, best)
        require(np.isfinite(best).all(), 'Non-finite calibration loss')
        vals.append([pack(codes(fs, fb), bits), fs[..., 0], fb[..., 0]])
        err += best.sum(dtype='f8')
        power += reduce(h * t * t).sum(dtype='f8')
    require(err <= original * 1.00001 + 1e-12, 'Calibration worsened weighted error')
    return [np.concatenate(v) for v in zip(*vals)], dict(module=key, weighted_error=float(err),
                uncalibrated=float(original), power=float(power))


def inventory(folder):
    return {p.name: digest(p) for p in sorted(folder.iterdir()) if p.name != 'calibration.json'}


def verify_model(folder, index):
    mapping = index['weight_map']
    seen = set()
    total = 0
    for path in sorted(folder.glob('*.safetensors')):
        h, offset = header(path)
        h.pop('__metadata__', None)
        at = 0
        for key, value in sorted(h.items(), key=lambda item: item[1]['data_offsets'][0]):
            start, end = value['data_offsets']
            require(key not in seen and mapping.get(key) == path.name and start == at,
                    'Invalid tensor map or overlapping offsets')
            size = {'U32': 4, 'BF16': 2, 'F32': 4, 'F16': 2, 'I32': 4, 'I64': 8, 'U8': 1}.get(value['dtype'])
            require(size is not None and end - start == int(np.prod(value['shape'])) * size,
                    'Tensor size mismatch')
            seen.add(key)
            at = end
        require(path.stat().st_size == at + offset, 'Shard length mismatch')
        total += at
    require(seen == set(mapping), 'Missing or extra tensors')
    return total


def validate_inputs(outputs):
    for number, (relative, expected) in enumerate(PINS.items(), 1):
        path = outputs / relative
        require(all(not p.is_symlink() for p in [path, *path.parents]), 'Symlinked input path')
        require(digest(path) == expected, 'Pinned input changed: ' + relative)
        if number % 16 == 0:
            emit('progress', message='Verifying calibration inputs', completed=number, total=len(PINS))
    return hashlib.sha256(json.dumps(PINS, sort_keys=True).encode()).hexdigest()


def build(outputs, bits, group, destination_root=None, recipe=None):
    """destination_root is import-only, for isolated work/native verification."""
    require(bits in (4, 8) and group in (32, 64), 'Only 4/8 bits and groups 32/64 are supported')
    outputs = Path(outputs)
    require(outputs.is_absolute() and outputs.is_dir() and not outputs.is_symlink(), 'Absolute outputs directory required')
    base = outputs / 'Heretic M4/models/Heretic-M4'
    source = outputs / 'Swift Local/models/Swift-Qwen4-35B-A3B-MLX-Imprint'
    adapter = outputs / 'Heretic Trial/adapter'
    raw = outputs.parent / 'work/tune/raw'
    root = Path(destination_root) if destination_root is not None else Path.home() / 'Library/Application Support/Heretic Max Plus/Models'
    require(root.is_absolute(), 'Absolute destination root required')
    require(all(not p.is_symlink() for p in [root, *root.parents]), 'Symlinked destination path')
    root.mkdir(parents=True, exist_ok=True, mode=0o700)
    require(root.stat().st_uid == os.getuid(), 'Destination must belong to current user')
    destination = root / (recipe.name if recipe else f'Calibrated-{bits}-{group}')
    lockpath = root / '.calibration.lock'
    descriptor = os.open(lockpath, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    stage = None
    with os.fdopen(descriptor, 'r+') as lock:
        try:
            fcntl.flock(lock.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise RuntimeError('Another calibration is running') from None
        try:
            pin = validate_inputs(outputs)
            if recipe:
                pin = hashlib.sha256((pin + recipe.name).encode()).hexdigest()
            if destination.exists() or destination.is_symlink():
                require(destination.is_dir() and not destination.is_symlink(), 'Invalid existing destination')
                require((destination / 'calibration.json').is_file() and not (destination / 'calibration.json').is_symlink(), 'Invalid calibration result')
                result = json.loads((destination / 'calibration.json').read_text())
                require(result['schema'] == SCHEMA and (result.get('recipe') == recipe.name if recipe else (result['bits'] == bits and result['group_size'] == group))
                        and result['inputs_sha256'] == pin, 'Existing calibration has incompatible provenance')
                require(inventory(destination) == result['files_sha256'], 'Existing calibrated model failed integrity check')
                verify_model(destination, json.loads((destination / INDEX).read_text()))
                emit('complete', path=str(destination), result=result, reused=True)
                return destination
            require(shutil.disk_usage(root).free > (1536 << 20), 'At least 1.5 GiB free space is required')
            stage = Path(tempfile.mkdtemp(prefix='.calibrating-', dir=root))
            cfg = json.loads((source / 'config.json').read_text())
            index = json.loads((source / INDEX).read_text())
            mapping = index['weight_map']
            pattern = json.loads((adapter / 'adapter_config.json').read_text())
            require(pattern['alpha_pattern'] == pattern['rank_pattern'] and len(pattern['rank_pattern']) == 44,
                    'Unexpected adapter topology or scaling')
            keys = sorted(pattern['rank_pattern'])
            require(all(re.fullmatch(r'model\.layers\.\d+\.(linear_attn\.out_proj|self_attn\.o_proj|mlp\.shared_expert\.down_proj)', k) for k in keys), 'Unsafe module name')
            if recipe:
                recipe.prepare(outputs, source, mapping, keys)
            manifest = {}
            for line in (outputs / 'Heretic M4/Model SHA256.txt').read_text().splitlines():
                sha, name = line.split(None, 1)
                require(Path(name).name == name and len(sha) == 64, 'Unsafe model manifest')
                manifest[name] = sha
            require(set(p.name for p in base.iterdir()) == set(manifest), 'Unexpected base model contents')
            for number, (name, sha) in enumerate(manifest.items(), 1):
                if name in ('config.json', INDEX, 'heretic.safetensors'):
                    continue
                require(not (base / name).is_symlink(), 'Symlinked base file')
                clone(base / name, stage / name)
                require(digest(stage / name) == sha, 'Base model integrity failure: ' + name)
                emit('progress', message='Cloning verified base', completed=number, total=len(manifest))
            tensors = {'__metadata__': {'format': 'mlx'}}
            nbytes = 0
            rows = []
            body = stage / 'body.tmp'
            with body.open('xb') as handle:
                for number, key in enumerate(keys, 1):
                    require(cfg['quantization'][key] == dict(bits=4, group_size=64, mode='affine'), 'Unexpected source quantization')
                    if recipe:
                        layer_bits, layer_group, arrays, metrics = recipe.fit(raw, key)
                    else:
                        layer_bits, layer_group = bits, group
                        arrays, metrics = fit_tensor(raw, key, bits, group)
                    rows.append(metrics)
                    for section in ('quantization', 'quantization_config'):
                        cfg[section][key] = dict(mode='affine', bits=layer_bits, group_size=layer_group)
                    for suffix, value in zip(('weight', 'scales', 'biases'), arrays):
                        name = key + '.' + suffix
                        require(name in mapping, 'Missing source tensor')
                        mapping[name] = 'heretic.safetensors'
                        if value.dtype == 'f4':
                            value = (value.view('u4') >> 16).astype('<u2')
                        tensors[name] = dict(dtype='U32' if value.dtype == 'u4' else 'BF16', shape=list(value.shape), data_offsets=[nbytes, nbytes + value.nbytes])
                        nbytes += value.nbytes
                        handle.write(value.tobytes())
                    emit('progress', message='Calibrating weights', completed=number, total=len(keys), metrics=metrics)
            with (stage / 'heretic.safetensors').open('xb') as handle, body.open('rb') as data:
                write_header(handle, tensors)
                shutil.copyfileobj(data, handle, 8 << 20)
                handle.flush()
                os.fsync(handle.fileno())
            body.unlink()
            index.setdefault('metadata', {})['total_size'] = verify_model(stage, index)
            for name, value in [(INDEX, index), ('config.json', cfg)]:
                (stage / name).write_text(json.dumps(value, indent=2, sort_keys=True) + '\n')
            # Detect accidental changes made during the build before publishing anything.
            checked = validate_inputs(outputs)
            if recipe:
                checked = hashlib.sha256((checked + recipe.name).encode()).hexdigest()
            require(checked == pin, 'Calibration inputs changed during build')
            result = dict(schema=SCHEMA, bits=bits, group_size=group, inputs_sha256=pin,
                          created_unix=time.time(), files_sha256=inventory(stage), tensors=rows,
                          weighted_error=sum(r['weighted_error'] for r in rows),
                          uncalibrated_error=sum(r['uncalibrated'] for r in rows))
            if recipe:
                result.update(recipe=recipe.name, bits='mixed', group_size='per projection')
            (stage / 'calibration.json').write_text(json.dumps(result, indent=2, allow_nan=False) + '\n')
            for path in stage.iterdir():
                os.chmod(path, 0o600)
                with path.open('rb') as handle:
                    os.fsync(handle.fileno())
            directory_fd = os.open(stage, os.O_RDONLY)
            try:
                os.fsync(directory_fd)
            finally:
                os.close(directory_fd)
            publish(stage, destination)
            stage = None
            directory_fd = os.open(root, os.O_RDONLY)
            try:
                os.fsync(directory_fd)
            finally:
                os.close(directory_fd)
            emit('complete', path=str(destination), result=result, reused=False)
            return destination
        finally:
            if stage is not None:
                shutil.rmtree(stage)



def publish(stage, destination):
    # RENAME_EXCL atomically refuses an existing file, directory or symlink.
    rename = ctypes.CDLL('/usr/lib/libSystem.B.dylib', use_errno=True).renamex_np
    rename.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint]
    rename.restype = ctypes.c_int
    if rename(os.fsencode(stage), os.fsencode(destination), 0x00000004) != 0:
        code = ctypes.get_errno()
        raise OSError(code, 'Atomic publication failed: ' + os.strerror(code))


def selftest():
    """Fast numerical/argument checks; never touches real models or Application Support."""
    for bits in (4, 8):
        values = np.arange(256, dtype='<u4').reshape(8, 32) % (1 << bits)
        packed = pack(values, bits)
        decoded = np.stack([(packed >> shift) & ((1 << bits) - 1)
                            for shift in range(0, 32, bits)], axis=-1).reshape(values.shape)
        require(np.array_equal(values, decoded), 'Packed code round-trip failed')
    values = np.array([0., 1., -1., .125], dtype='f4')
    require(np.array_equal(bf(values), values), 'BF16 rounding failed')
    for bits, group in ((3, 64), (4, 16), (16, 64)):
        try:
            build(Path('/nonexistent'), bits, group)
        except ValueError:
            pass
        else:
            raise AssertionError('Unsupported quantization accepted')
    return {'packing': 'passed', 'bf16': 'passed', 'argument_validation': 'passed'}


def main():
    require(len(sys.argv) == 4, 'Usage: Calibrate.py ABSOLUTE_OUTPUTS_DIR BITS GROUP')
    def cancelled(*_):
        raise KeyboardInterrupt()
    signal.signal(signal.SIGTERM, cancelled)
    build(Path(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3]))


if __name__ == '__main__':
    try:
        main()
    except (Exception, KeyboardInterrupt) as error:
        emit('error', message=str(error) or 'Calibration cancelled')
        sys.exit(1)
