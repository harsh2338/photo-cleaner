import io, sys, itertools
import numpy as np, onnxruntime as ort
from PIL import Image, ImageEnhance
from skimage import data

def pil(a): return Image.fromarray(a).convert('RGB')
imgs = {n: pil(getattr(data, n)()) for n in ['astronaut','coffee','chelsea','rocket','hubble_deep_field','immunohistochemistry','cat']}
right = pil(data.stereo_motorcycle()[1])

def jpeg(im, q):
    b = io.BytesIO(); im.save(b, 'JPEG', quality=q); return Image.open(io.BytesIO(b.getvalue())).convert('RGB')
def crop(im, x0, y0, x1, y1):
    w, h = im.size; return im.crop((int(x0*w), int(y0*h), int(x1*w), int(y1*h)))
def prep(im):
    w, h = im.size; s = 256 / min(w, h)
    im = im.resize((round(w*s), round(h*s)), Image.BILINEAR)
    w, h = im.size; x0, y0 = (w-224)//2, (h-224)//2
    a = np.asarray(im.crop((x0, y0, x0+224, y0+224)), dtype=np.float32) / 255
    a = (a - [0.485,0.456,0.406]) / [0.229,0.224,0.225]
    return a.transpose(2,0,1).astype(np.float32)

pairs = {'near': [], 'scene': [], 'unrelated': []}
for n, im in imgs.items():
    w, h = im.size
    pairs['near'] += [(f'{n} resave q60', im, jpeg(im, 60)),
                      (f'{n} half-size q40', im, jpeg(im.resize((w//2, h//2)), 40)),
                      (f'{n} burst shift 3%', crop(im, 0, 0, .97, .97), crop(im, .03, .03, 1, 1)),
                      (f'{n} edit bright+crop', im, ImageEnhance.Brightness(crop(im, .02, .02, .98, .98)).enhance(1.15))]
    pairs['scene'] += [(f'{n} pan 35%', crop(im, 0, 0, .65, 1), crop(im, .35, 0, 1, 1)),
                       (f'{n} zoom 60%', im, crop(im, .2, .2, .8, .8))]
pairs['scene'].append(('motorcycle stereo L/R', pil(data.stereo_motorcycle()[0]), right))
for (a, ia), (b, ib) in itertools.combinations(imgs.items(), 2):
    pairs['unrelated'].append((f'{a} vs {b}', ia, ib))

for path in sys.argv[1:]:
    s = ort.InferenceSession(path)
    def emb(im):
        v = s.run(['embedding'], {'pixel_values': prep(im)[None]})[0][0]
        return v / np.linalg.norm(v)
    print('==', path)
    for k, ps in pairs.items():
        cs = sorted((float(emb(x) @ emb(y)), name) for name, x, y in ps)
        vals = [c for c, _ in cs]
        print(f'{k:10s} n={len(vals):2d} min={min(vals):.3f} p10={np.percentile(vals,10):.3f} median={np.median(vals):.3f} max={max(vals):.3f}')
        for c, name in (cs[:3] if k != 'unrelated' else cs[-3:]):
            print(f'    {c:.3f} {name}')

def dhash(im):
    g = np.asarray(im.convert('RGB').resize((9, 8), Image.BOX), dtype=np.float32)
    g = (0.299*g[...,0] + 0.587*g[...,1] + 0.114*g[...,2]).round()
    return (g[:, :8] > g[:, 1:]).flatten()
print('== dHash hamming')
for k, ps in pairs.items():
    hs = sorted(int((dhash(x) != dhash(y)).sum()) for _, x, y in ps)
    print(f'{k:10s} {hs}')

s = ort.InferenceSession(sys.argv[-1])
def emb(im):
    v = s.run(['embedding'], {'pixel_values': prep(im)[None]})[0][0]; return v / np.linalg.norm(v)
def near(c, h): return c >= .95 or (c >= .90 and h <= 10) or (c >= .80 and h <= 4)
print('== rule check (no burst-time rule)')
for k, ps in pairs.items():
    res = []
    for name, x, y in ps:
        c = float(emb(x) @ emb(y)); h = int((dhash(x) != dhash(y)).sum())
        res.append('near' if near(c, h) else 'scene' if c >= .80 else '-')
        if k == 'near' and res[-1] != 'near': print('   missed near:', name, round(c,3), h)
        if k == 'unrelated' and res[-1] != '-' and 'cat' not in name: print('   false match:', name, round(c,3), h)
    print(k, {r: res.count(r) for r in set(res)})
