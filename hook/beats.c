// Finds the beats of a song with the small "Beat This!" model.
//
// The model and its weights are from https://github.com/CPJKU/beat_this,
// MIT licence, copyright 2024 Institute of Computational Perception,
// JKU Linz, Austria. See assets/beats.txt.
//
// Nothing here is shared between calls, so each isolate can have its own.

#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define API __attribute__((visibility("default"), used))

typedef float v4 __attribute__((vector_size(16)));
typedef int32_t i4 __attribute__((vector_size(16)));

static inline v4 get(const float *p) {
  v4 v;
  memcpy(&v, p, 16);
  return v;
}
static inline void put(float *p, v4 v) { memcpy(p, &v, 16); }
static inline v4 all(float x) { return (v4){x, x, x, x}; }

// Memory is asked for once and then handed out in pieces.
static float *room(size_t n) {
  void *p = NULL;
  return posix_memalign(&p, 64, (n + 16) * sizeof(float)) ? NULL : p;
}

// Matrices. The second one is kept in strips of 16 columns.

#define STRIP 16
static size_t packed(int rows, int cols) { return (size_t)rows * ((cols + STRIP - 1) / STRIP) * STRIP; }

// [step] is the distance between rows, or with [turned] between columns.
static void pack(const float *b, int rows, int cols, int step, int turned, float *to) {
  for (int c = 0; c < cols; c += STRIP)
    for (int r = 0; r < rows; r++)
      for (int i = 0; i < STRIP; i++, to++)
        *to = c + i >= cols ? 0 : turned ? b[(size_t)(c + i) * step + r] : b[(size_t)r * step + c + i];
}

static inline __attribute__((always_inline)) void strip(int rows, const float *a, int astep, const float *b, int n, float *out, int ostep, int cols) {
  v4 s[4][4];
  for (int r = 0; r < rows; r++)
    for (int i = 0; i < 4; i++) s[r][i] = all(0);
  for (int k = 0; k < n; k++, b += STRIP) {
    v4 b0 = get(b), b1 = get(b + 4), b2 = get(b + 8), b3 = get(b + 12);
    for (int r = 0; r < rows; r++) {
      v4 x = all(a[r * astep + k]);
      s[r][0] += x * b0;
      s[r][1] += x * b1;
      s[r][2] += x * b2;
      s[r][3] += x * b3;
    }
  }
  for (int r = 0; r < rows; r++) {
    if (cols == STRIP) {
      for (int i = 0; i < 4; i++) put(out + r * ostep + i * 4, s[r][i]);
    } else {
      float t[STRIP];
      for (int i = 0; i < 4; i++) put(t + i * 4, s[r][i]);
      memcpy(out + r * ostep, t, cols * sizeof(float));
    }
  }
}

// out = a times b, with a of m rows and n columns.
static void times(const float *a, int m, int n, int astep, const float *b, int cols, float *out, int ostep) {
  for (int c = 0; c < cols; c += STRIP, b += (size_t)n * STRIP) {
    int wide = cols - c < STRIP ? cols - c : STRIP;
    int r = 0;
    for (; r + 4 <= m; r += 4) strip(4, a + (size_t)r * astep, astep, b, n, out + (size_t)r * ostep + c, ostep, wide);
    for (; r < m; r++) strip(1, a + (size_t)r * astep, astep, b, n, out + (size_t)r * ostep + c, ostep, wide);
  }
}

static inline v4 exp4(v4 x) {
  i4 low = x < all(-87.0f);
  v4 z = x * all(1.44269504f);
  // Rounds to the next whole number.
  i4 n = __builtin_convertvector(z + (v4)(((i4)z & (int32_t)0x80000000) | (i4)all(0.5f)), i4);
  v4 f = __builtin_convertvector(n, v4);
  v4 r = x - f * all(0.693359375f) + f * all(2.12194440e-4f);
  v4 p = all(1.9875691500e-4f);
  p = p * r + all(1.3981999507e-3f);
  p = p * r + all(8.3334519073e-3f);
  p = p * r + all(4.1665795894e-2f);
  p = p * r + all(1.6666665459e-1f);
  p = p * r + all(5.0000001201e-1f);
  p = p * r * r + r + all(1);
  v4 y = p * (v4)((n + 127) << 23);
  return (v4)((i4)y & ~low);
}

static void gelu(float *x, size_t n) {
  // The last ones can go past n: there is always room behind.
  for (size_t i = 0; i < n; i += 4) {
    v4 v = get(x + i);
    v4 a = (v4)((i4)v & 0x7fffffff) * all(0.70710678f);
    v4 t = all(1) / (all(1) + all(0.3275911f) * a);
    v4 p = all(1.061405429f);
    p = p * t - all(1.453152027f);
    p = p * t + all(1.421413741f);
    p = p * t - all(0.284496736f);
    p = p * t + all(0.254829592f);
    // Half of what is missing to 1.
    v4 rest = all(0.5f) * p * t * exp4(-a * a);
    i4 neg = v < all(0);
    v4 share = (v4)(((i4)rest & neg) | ((i4)(all(1) - rest) & ~neg));
    put(x + i, v * share);
  }
}

static void softmax(float *x, int n) {
  float top = x[0];
  for (int i = 1; i < n; i++) top = x[i] > top ? x[i] : top;
  for (int i = n; i < ((n + 3) & ~3); i++) x[i] = -1e9f;
  v4 sum = all(0);
  for (int i = 0; i < n; i += 4) {
    v4 e = exp4(get(x + i) - all(top));
    put(x + i, e);
    sum += e;
  }
  v4 by = all(1 / (sum[0] + sum[1] + sum[2] + sum[3]));
  for (int i = 0; i < n; i += 4) put(x + i, get(x + i) * by);
}

// The model

#define MELS 128
#define HEAD 32
#define WIDE 128

typedef struct {
  int dim, heads;
  const float *norm, *qkv, *gates, *gates0, *out, *norm2, *up, *up0, *down, *down0;
} Layer;

typedef struct {
  float *mem;
  const float *scale, *shift;
  const float *conv[4], *conv0[4];
  Layer front[3][2], back[6];
  const float *linear, *linear0, *norm, *last, *last0;
} Net;

static float half(uint16_t h) {
  uint32_t s = (uint32_t)(h & 0x8000) << 16, e = (h >> 10) & 31, m = h & 1023;
  if (!e) return (s ? -1.0f : 1.0f) * m * 5.9604644775390625e-8f;
  uint32_t v = s | (e + 112) << 23 | m << 13;
  float f;
  memcpy(&f, &v, 4);
  return f;
}

typedef struct {
  const uint8_t *in;
  float *to, *tmp;
} Reader;

static const float *vector(Reader *r, int n) {
  float *at = r->to;
  for (int i = 0; i < n; i++, r->in += 2) at[i] = half((uint16_t)(r->in[0] | r->in[1] << 8));
  r->to += (n + 15) & ~15;
  return at;
}

static const float *matrix(Reader *r, int rows, int cols) {
  float *at = r->to;
  r->to = r->tmp;
  vector(r, rows * cols);
  pack(r->tmp, rows, cols, cols, 0, at);
  r->to = at + packed(rows, cols);
  return at;
}

static Layer layer(Reader *r, int dim) {
  Layer l = {.dim = dim, .heads = dim / HEAD};
  l.norm = vector(r, dim);
  l.qkv = matrix(r, dim, 3 * dim);
  l.gates = matrix(r, dim, l.heads);
  l.gates0 = vector(r, l.heads);
  l.out = matrix(r, dim, dim);
  l.norm2 = vector(r, dim);
  l.up = matrix(r, dim, 4 * dim);
  l.up0 = vector(r, 4 * dim);
  l.down = matrix(r, 4 * dim, dim);
  l.down0 = vector(r, dim);
  return l;
}

#define NUMBERS 2099464

API void beats_free(Net *net) {
  if (net) free(net->mem);
  free(net);
}

// [bytes] is the file with the weights. Null if it is not the right one.
API Net *beats_new(const uint8_t *bytes, int64_t size) {
  if (size != (int64_t)NUMBERS * 2) return NULL;
  Net *net = calloc(1, sizeof(Net));
  float *tmp = room(1 << 18);
  if (net) net->mem = room(NUMBERS + (1 << 16));
  if (!net || !net->mem || !tmp) {
    free(tmp);
    beats_free(net);
    return NULL;
  }
  Reader r = {bytes, net->mem, tmp};
  net->scale = vector(&r, MELS);
  net->shift = vector(&r, MELS);
  net->conv[0] = matrix(&r, 12, 32);
  net->conv0[0] = vector(&r, 32);
  for (int i = 0; i < 3; i++) {
    int dim = 32 << i;
    for (int k = 0; k < 2; k++) net->front[i][k] = layer(&r, dim);
    net->conv[i + 1] = matrix(&r, 6 * dim, 2 * dim);
    net->conv0[i + 1] = vector(&r, 2 * dim);
  }
  net->linear = matrix(&r, 1024, WIDE);
  net->linear0 = vector(&r, WIDE);
  for (int i = 0; i < 6; i++) net->back[i] = layer(&r, WIDE);
  net->norm = vector(&r, WIDE);
  net->last = matrix(&r, WIDE, 2);
  net->last0 = vector(&r, 2);
  free(tmp);
  if (r.in != bytes + size) {
    beats_free(net);
    return NULL;
  }
  return net;
}

static void norm(const float *x, int dim, const float *gamma, float *out) {
  v4 s = all(1e-24f);
  for (int i = 0; i < dim; i += 4) s += get(x + i) * get(x + i);
  v4 by = all(sqrtf(dim / (s[0] + s[1] + s[2] + s[3])));
  for (int i = 0; i < dim; i += 4) put(out + i, get(x + i) * by * get(gamma + i));
}

static void add(float *x, const float *y, int n) {
  for (int i = 0; i < n; i++) x[i] += y[i];
}

#define BLOCK 32

// Room for one call.
typedef struct {
  float *norm, *qkv, *gates, *q, *k, *v, *score, *out, *up, *turn;
} Desk;

// Each group is [n] tokens with [step] numbers from one to the next.
static void attend(const Layer *l, float *x, int n, int step, const Desk *d) {
  int dim = l->dim, h = l->heads;
  for (int i = 0; i < n; i += BLOCK) {
    int m = n - i < BLOCK ? n - i : BLOCK;
    for (int j = 0; j < m; j++) norm(x + (size_t)(i + j) * step, dim, l->norm, d->norm + j * dim);
    times(d->norm, m, dim, dim, l->qkv, 3 * dim, d->qkv + (size_t)i * 3 * dim, 3 * dim);
    times(d->norm, m, dim, dim, l->gates, h, d->gates + (size_t)i * h, h);
  }
  for (int e = 0; e < h; e++) {
    // The place in time turns pairs of numbers.
    for (int i = 0; i < n; i++) {
      const float *q = d->qkv + (size_t)i * 3 * dim + e * HEAD, *k = q + dim;
      const float *turn = d->turn + (size_t)i * HEAD;
      float *a = d->q + (size_t)i * HEAD, *b = d->norm + BLOCK * WIDE + (size_t)i * HEAD;
      for (int j = 0; j < HEAD; j += 2) {
        float c = turn[j], s = turn[j + 1];
        a[j] = q[j] * c - q[j + 1] * s;
        a[j + 1] = q[j + 1] * c + q[j] * s;
        b[j] = k[j] * c - k[j + 1] * s;
        b[j + 1] = k[j + 1] * c + k[j] * s;
      }
      for (int j = 0; j < HEAD; j++) a[j] *= 0.17677669529663687f;
    }
    pack(d->norm + BLOCK * WIDE, HEAD, n, HEAD, 1, d->k);
    pack(d->qkv + 2 * dim + e * HEAD, n, HEAD, 3 * dim, 0, d->v);
    int wide = (n + 15) & ~15;
    for (int i = 0; i < n; i += 4) {
      int m = n - i < 4 ? n - i : 4;
      times(d->q + (size_t)i * HEAD, m, HEAD, HEAD, d->k, n, d->score, wide);
      for (int j = 0; j < m; j++) softmax(d->score + (size_t)j * wide, n);
      times(d->score, m, n, wide, d->v, HEAD, d->out + (size_t)i * dim + e * HEAD, dim);
      for (int j = 0; j < m; j++) {
        float open = 1 / (1 + expf(-d->gates[(size_t)(i + j) * h + e] - l->gates0[e]));
        float *o = d->out + (size_t)(i + j) * dim + e * HEAD;
        for (int z = 0; z < HEAD; z++) o[z] *= open;
      }
    }
  }
  for (int i = 0; i < n; i += BLOCK) {
    int m = n - i < BLOCK ? n - i : BLOCK;
    times(d->out + (size_t)i * dim, m, dim, dim, l->out, dim, d->norm, dim);
    for (int j = 0; j < m; j++) add(x + (size_t)(i + j) * step, d->norm + j * dim, dim);
  }
}

static void forward(const Layer *l, float *x, size_t n, const Desk *d) {
  int dim = l->dim, up = 4 * dim;
  for (size_t i = 0; i < n; i += BLOCK) {
    int m = n - i < BLOCK ? (int)(n - i) : BLOCK;
    for (int j = 0; j < m; j++) norm(x + (i + j) * dim, dim, l->norm2, d->norm + j * dim);
    times(d->norm, m, dim, dim, l->up, up, d->up, up);
    for (int j = 0; j < m; j++) add(d->up + j * up, l->up0, up);
    gelu(d->up, (size_t)m * up);
    times(d->up, m, up, up, l->down, dim, d->norm, dim);
    for (int j = 0; j < m; j++) {
      add(d->norm + j * dim, l->down0, dim);
      add(x + (i + j) * dim, d->norm + j * dim, dim);
    }
  }
}

// [mel] has [n] rows. Gives how sure a beat and a first beat is in each row.
static int run(const Net *net, const float *mel, int n, float *beat, float *down) {
  // Rows of one block for each frequency, then time, then channel.
  size_t most = (size_t)n * 32 * 32 + 64, line = (size_t)n * WIDE + 64;
  float *mem = room(2 * most + 9 * line + (size_t)n * (3 * HEAD + 32) + BLOCK * WIDE * 8 + 8192);
  if (!mem) return 0;
  float *at = mem, *x = at, *y = at += most;
  at += most;
  Desk d;
  d.qkv = at, at += 3 * line;
  d.out = at, at += line;
  d.v = at, at += line;
  d.k = at, at += line;
  d.q = at, at += line;
  d.norm = at, at += line + BLOCK * WIDE;
  d.gates = at, at += (size_t)n * 4 + 16;
  d.score = at, at += 4 * ((size_t)n + 16);
  d.turn = at, at += (size_t)n * HEAD;
  d.up = at;
  for (int i = 0; i < n; i++)
    for (int j = 0; j < HEAD; j += 2) {
      double a = i * pow(10000, -(double)j / HEAD);
      d.turn[(size_t)i * HEAD + j] = (float)cos(a);
      d.turn[(size_t)i * HEAD + j + 1] = (float)sin(a);
    }

  int rows = 32, dim = 32;
  float in[6 * 128];
  for (int f = 0; f < rows; f++)
    for (int t = 0; t < n; t++) {
      for (int a = 0; a < 4; a++)
        for (int b = -1; b < 2; b++) {
          int m = f * 4 + a;
          in[a * 3 + b + 1] = t + b < 0 || t + b >= n ? 0 : mel[(size_t)(t + b) * MELS + m] * net->scale[m] + net->shift[m];
        }
      float *o = x + ((size_t)f * n + t) * dim;
      times(in, 1, 12, 12, net->conv[0], dim, o, dim);
      add(o, net->conv0[0], dim);
    }
  gelu(x, (size_t)rows * n * dim);
  for (int i = 0; i < 3; i++) {
    for (int t = 0; t < n; t++) attend(&net->front[i][0], x + (size_t)t * dim, rows, n * dim, &d);
    forward(&net->front[i][0], x, (size_t)rows * n, &d);
    for (int f = 0; f < rows; f++) attend(&net->front[i][1], x + (size_t)f * n * dim, n, dim, &d);
    forward(&net->front[i][1], x, (size_t)rows * n, &d);
    for (int f = 0; f < rows / 2; f++)
      for (int t = 0; t < n; t++) {
        for (int a = 0; a < 2; a++)
          for (int b = -1; b < 2; b++) {
            float *to = in + (a * 3 + b + 1) * dim;
            if (t + b < 0 || t + b >= n)
              memset(to, 0, dim * sizeof(float));
            else
              memcpy(to, x + ((size_t)(2 * f + a) * n + t + b) * dim, dim * sizeof(float));
          }
        float *o = y + ((size_t)f * n + t) * 2 * dim;
        times(in, 1, 6 * dim, 6 * dim, net->conv[i + 1], 2 * dim, o, 2 * dim);
        add(o, net->conv0[i + 1], 2 * dim);
      }
    rows /= 2;
    dim *= 2;
    gelu(y, (size_t)rows * n * dim);
    float *z = x;
    x = y;
    y = z;
  }
  // All channels of all frequencies side by side.
  for (int t = 0; t < n; t++) {
    float row[1024];
    for (int f = 0; f < 4; f++)
      for (int c = 0; c < 256; c++) row[c * 4 + f] = x[((size_t)f * n + t) * 256 + c];
    float *o = y + (size_t)t * WIDE;
    times(row, 1, 1024, 1024, net->linear, WIDE, o, WIDE);
    add(o, net->linear0, WIDE);
  }
  for (int i = 0; i < 6; i++) {
    attend(&net->back[i], y, n, WIDE, &d);
    forward(&net->back[i], y, n, &d);
  }
  for (int t = 0; t < n; t++) {
    float row[WIDE], o[2];
    norm(y + (size_t)t * WIDE, WIDE, net->norm, row);
    times(row, 1, WIDE, WIDE, net->last, 2, o, 2);
    down[t] = o[1] + net->last0[1];
    beat[t] = o[0] + net->last0[0] + down[t];
  }
  free(mem);
  return 1;
}

// Sound

// A Fourier transform in place. [n] is a power of two, [turn] has room for
// 2 n numbers and is filled by turns().
static void turns(double *turn, int n) {
  for (int h = 1; h < n; h *= 2)
    for (int k = 0; k < h; k++) {
      turn[h + k] = cos(M_PI * k / h);
      turn[n + h + k] = -sin(M_PI * k / h);
    }
}

static void fourier(double *restrict re, double *restrict im, const double *restrict turn, int n) {
  for (int i = 1, j = 0; i < n; i++) {
    int bit = n >> 1;
    for (; j & bit; bit >>= 1) j ^= bit;
    j ^= bit;
    if (i < j) {
      double t = re[i];
      re[i] = re[j], re[j] = t;
      t = im[i];
      im[i] = im[j], im[j] = t;
    }
  }
  for (int h = 1; h < n; h *= 2) {
    const double *c = turn + h, *s = turn + n + h;
    for (int i = 0; i < n; i += 2 * h) {
      double *restrict r0 = re + i, *restrict i0 = im + i, *restrict r1 = r0 + h, *restrict i1 = i0 + h;
      for (int k = 0; k < h; k++) {
        double r = r1[k] * c[k] - i1[k] * s[k], m = r1[k] * s[k] + i1[k] * c[k];
        r1[k] = r0[k] - r, i1[k] = i0[k] - m;
        r0[k] += r, i0[k] += m;
      }
    }
  }
}

#define FFT 1024
#define HOP 441

static double to_hz(double m) { return m >= 15 ? 1000 * exp(log(6.4) / 27 * (m - 15)) : m * 200 / 3; }
static double to_mel(double f) { return f >= 1000 ? 15 + log(f / 1000) / (log(6.4) / 27) : f * 3 / 200; }

// The sound mirrored at both ends.
static float mirrored(const float *x, int n, int i) {
  if (i < 0) i = -i;
  if (i >= n) i = 2 * n - 2 - i;
  return i < 0 || i >= n ? 0 : x[i];
}

// What the model listens to: 50 rows a second.
static int mels(const float *x, int n, float *out) {
  int rows = n / HOP + 1, bins = FFT / 2 + 1;
  double pts[MELS + 2], win[FFT], *mem = malloc((4 * FFT + 2 * bins) * sizeof(double));
  if (!mem) return 0;
  double *re = mem, *im = re + FFT, *ma = im + FFT, *mb = ma + bins, *turn = mb + bins;
  turns(turn, FFT);
  double lo = to_mel(30), hi = to_mel(11000);
  for (int i = 0; i < MELS + 2; i++) pts[i] = to_hz(lo + (hi - lo) * i / (MELS + 1));
  for (int i = 0; i < FFT; i++) win[i] = 0.5 - 0.5 * cos(2 * M_PI * i / FFT);
  // Two rows at once, one in each half of the complex numbers.
  for (int r = 0; r < rows; r += 2) {
    for (int i = 0; i < FFT; i++) {
      re[i] = mirrored(x, n, r * HOP - FFT / 2 + i) * win[i];
      im[i] = r + 1 < rows ? mirrored(x, n, (r + 1) * HOP - FFT / 2 + i) * win[i] : 0;
    }
    fourier(re, im, turn, FFT);
    for (int k = 0; k < bins; k++) {
      int m = (FFT - k) % FFT;
      ma[k] = hypot(re[k] + re[m], im[k] - im[m]) / 2;
      mb[k] = hypot(im[k] + im[m], re[k] - re[m]) / 2;
    }
    for (int j = 0; j < MELS; j++) {
      double a = 0, b = 0, step = 22050.0 / FFT;
      for (int k = (int)ceil(pts[j] / step); k < bins && k * step < pts[j + 2]; k++) {
        double f = k * step, up = (f - pts[j]) / (pts[j + 1] - pts[j]), dn = (pts[j + 2] - f) / (pts[j + 2] - pts[j + 1]);
        double w = up < dn ? up : dn;
        a += w * ma[k];
        b += w * mb[k];
      }
      out[(size_t)r * MELS + j] = (float)log1p(1000 / sqrt(FFT) * a);
      if (r + 1 < rows) out[(size_t)(r + 1) * MELS + j] = (float)log1p(1000 / sqrt(FFT) * b);
    }
  }
  free(mem);
  return 1;
}

#define EDGE 6
#define LONGEST 1500

// [x] is one channel at 22050 Hz. [beat] and [down] get 50 values a second,
// n / 441 + 1 in all. Above 0 there is a beat. 0 if there is no memory.
API int beats_of(const Net *net, const float *x, int32_t n, float *beat, float *down) {
  int rows = n / HOP + 1, ok = 0;
  if (n < FFT) return 0;
  // Long sound goes in parts that overlap. Shorter ones find fewer beats.
  int parts = rows <= LONGEST ? 1 : (rows - 2 * EDGE + LONGEST - 2 * EDGE - 1) / (LONGEST - 2 * EDGE);
  int size = rows < LONGEST ? rows : LONGEST, step = size - 2 * EDGE;
  float *mel = room((size_t)rows * MELS), *b = room(2 * (size_t)size + 32), *w = b ? b + size + 16 : NULL;
  if (mel && b && mels(x, n, mel)) {
    ok = 1;
    for (int p = parts - 1; p >= 0 && ok; p--) {
      int at = p == parts - 1 ? rows - size : p * step;
      ok = run(net, mel + (size_t)at * MELS, size, b, w);
      int from = at ? EDGE : 0, to = at + size < rows ? size - EDGE : size;
      memcpy(beat + at + from, b + from, (to - from) * sizeof(float));
      memcpy(down + at + from, w + from, (to - from) * sizeof(float));
    }
  }
  free(mel);
  free(b);
  return ok;
}

// Measuring sound. [ch] is 1 or 2 channels, side by side in [x].

static inline float mono(const float *x, int ch, int64_t i) { return ch == 2 ? (x[2 * i] + x[2 * i + 1]) / 2 : x[i]; }

static int64_t divisor(int64_t a, int64_t b) { return b ? divisor(b, a % b) : a; }

// Makes one channel at 22050 Hz. Gives how many samples it wrote, at most
// [most], or -1 without memory.
API int32_t sound_half(const float *x, int32_t n, int32_t ch, int32_t rate, float *out, int32_t most) {
  int64_t g = divisor(rate, 22050), up = 22050 / g, by = rate / g;
  double cut = rate > 22050 ? 0.97 * 22050 / rate : 0.97;
  int side = (int)ceil(32 / cut), taps = 2 * side;
  float *table = room((size_t)up * taps);
  if (!table) return -1;
  for (int64_t p = 0; p < up; p++) {
    double sum = 0;
    for (int i = 0; i < taps; i++) {
      double d = i - side + 1 - (double)p / up, w = 0.5 + 0.5 * cos(M_PI * d / side);
      double v = fabs(d) < 1e-9 ? cut : sin(M_PI * cut * d) / (M_PI * d);
      table[p * taps + i] = (float)(v * w);
      sum += v * w;
    }
    for (int i = 0; i < taps; i++) table[p * taps + i] /= (float)sum;
  }
  int32_t count = 0;
  for (; count < most; count++) {
    int64_t at = count * by, whole = at / up;
    if (whole >= n) break;
    const float *t = table + (at % up) * taps;
    int64_t from = whole - side + 1;
    float s = 0;
    if (from >= 0 && from + taps <= n) {
      if (ch == 2)
        for (int i = 0; i < taps; i++) s += t[i] * (x[2 * (from + i)] + x[2 * (from + i) + 1]) / 2;
      else
        for (int i = 0; i < taps; i++) s += t[i] * x[from + i];
    } else {
      for (int i = 0; i < taps; i++)
        if (from + i >= 0 && from + i < n) s += t[i] * mono(x, ch, from + i);
    }
    out[count] = s;
  }
  free(table);
  return count;
}

typedef struct {
  double b0, b1, b2, a1, a2;
} Filter;

static double smooth(double x) { return x <= 0 ? 0 : x >= 1 ? 1 : x * x * (3 - 2 * x); }
static double below(double f, double at) { return 1 - smooth((log2((f > 1 ? f : 1) / at) + 0.6) / 1.2); }

#define LONG 4096

// The power in each second of both channels together: as loud as it is heard
// (BS.1770), below 180 Hz, and from there to 2500 Hz. Each list gets
// n / rate values. 0 without memory.
API int sound_levels(const float *x, int32_t n, int32_t ch, int32_t rate, float *heard, float *low, float *mid) {
  int seconds = n / rate;
  double k = tan(M_PI * 1681.974450955533 / rate), q = 0.7071752369554196, vh = pow(10, 3.999843853973347 / 20), vb = pow(vh, 0.4996667741545416);
  double a0 = 1 + k / q + k * k;
  Filter f[2];
  f[0] = (Filter){(vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0};
  k = tan(M_PI * 38.13547087602444 / rate), q = 0.5003270373238773, a0 = 1 + k / q + k * k;
  f[1] = (Filter){1, -2, 1, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0};
  for (int i = 0; i < seconds; i++) heard[i] = low[i] = mid[i] = 0;
  for (int c = 0; c < ch; c++) {
    double z[2][2] = {{0, 0}, {0, 0}};
    for (int s = 0; s < seconds; s++) {
      double sum = 0;
      for (int64_t i = (int64_t)s * rate; i < (int64_t)(s + 1) * rate; i++) {
        double v = x[i * ch + c];
        for (int j = 0; j < 2; j++) {
          double y = f[j].b0 * v + z[j][0];
          z[j][0] = f[j].b1 * v - f[j].a1 * y + z[j][1];
          z[j][1] = f[j].b2 * v - f[j].a2 * y;
          v = y;
        }
        sum += v * v;
      }
      heard[s] += (float)(sum / rate * (ch == 1 ? 2 : 1));
    }
  }
  double *mem = malloc(7 * LONG * sizeof(double));
  if (!mem) return 0;
  double *re = mem, *im = re + LONG, *win = im + LONG, *lo = win + LONG, *mi = lo + LONG, *turn = mi + LONG, all2 = 0;
  turns(turn, LONG);
  for (int i = 0; i < LONG; i++) {
    win[i] = 0.5 - 0.5 * cos(2 * M_PI * i / LONG);
    all2 += win[i] * win[i];
    double hz = (double)(i <= LONG / 2 ? i : LONG - i) * rate / LONG, a = below(hz, 180), b = below(hz, 2500);
    lo[i] = a * a;
    mi[i] = (b - a) * (b - a);
  }
  for (int s = 0; s < seconds; s++) {
    double a = 0, b = 0;
    int parts = 16;
    for (int p = 0; p < parts; p++) {
      int64_t from = (int64_t)((s + (p + 0.5) / parts) * rate) - LONG / 2;
      for (int i = 0; i < LONG; i++) {
        int64_t at = from + i;
        int in = at >= 0 && at < n;
        re[i] = in ? x[at * ch] * win[i] : 0;
        im[i] = in ? x[at * ch + ch - 1] * win[i] : 0;
      }
      fourier(re, im, turn, LONG);
      for (int i = 0; i < LONG; i++) {
        double e = re[i] * re[i] + im[i] * im[i];
        a += e * lo[i];
        b += e * mi[i];
      }
    }
    low[s] = (float)(a / parts / LONG / all2);
    mid[s] = (float)(b / parts / LONG / all2);
  }
  free(mem);
  return 1;
}

#define TONE 8192

static int upwards(const void *a, const void *b) {
  double d = *(const double *)a - *(const double *)b;
  return (d > 0) - (d < 0);
}

// How strong each of the 12 notes is, from C on. [x] is one channel at
// 22050 Hz.
API int sound_notes(const float *x, int32_t n, double *out) {
  int first = (int)floor(100 / (22050.0 / TONE)) + 1, last = (int)ceil(1500 / (22050.0 / TONE)) - 1, bins = last - first + 1;
  double *mem = calloc(5 * TONE + 3 * (size_t)bins, sizeof(double));
  if (!mem) return 0;
  double *re = mem, *im = re + TONE, *win = im + TONE, *ma = win + TONE, *mb = ma + bins, *sum = mb + bins, *turn = sum + bins;
  turns(turn, TONE);
  for (int i = 0; i < TONE; i++) win[i] = 0.5 - 0.5 * cos(2 * M_PI * i / TONE);
  int rows = n / (TONE / 2) + 1;
  for (int r = 0; r < rows; r += 2) {
    for (int i = 0; i < TONE; i++) {
      re[i] = mirrored(x, n, r * (TONE / 2) - TONE / 2 + i) * win[i];
      im[i] = r + 1 < rows ? mirrored(x, n, (r + 1) * (TONE / 2) - TONE / 2 + i) * win[i] : 0;
    }
    fourier(re, im, turn, TONE);
    for (int k = 0; k < bins; k++) {
      int a = first + k, b = TONE - a;
      ma[k] = hypot(re[a] + re[b], im[a] - im[b]) / 2;
      mb[k] = hypot(im[a] + im[b], re[a] - re[b]) / 2;
    }
    // Only what stands out from the bins around it.
    for (int w = 0; w < 2; w++) {
      const double *m = w ? mb : ma;
      for (int k = 0; k < bins; k++) {
        double near[25];
        for (int j = -12; j <= 12; j++) near[j + 12] = m[k + j < 0 ? 0 : k + j >= bins ? bins - 1 : k + j];
        qsort(near, 25, sizeof(double), upwards);
        if (m[k] > near[12]) sum[k] += sqrt(m[k] - near[12]);
      }
    }
  }
  int count[12] = {0};
  for (int i = 0; i < 12; i++) out[i] = 0;
  for (int k = 0; k < bins; k++) {
    int note = (int)lround(69 + 12 * log2((first + k) * (22050.0 / TONE) / 440)) % 12;
    out[note] += sum[k];
    count[note]++;
  }
  for (int i = 0; i < 12; i++) out[i] /= count[i] ? count[i] : 1;
  free(mem);
  return 1;
}

// How much louder it gets every 64 samples. Gives n / 64 values, or 0.
API int32_t sound_attacks(const float *x, int32_t n, int32_t ch, float *out) {
  int32_t m = n / 64;
  double *e = malloc((m + 1) * sizeof(double)), last = n ? mono(x, ch, 0) : 0, sum = 0, before = 0;
  if (!e) return 0;
  for (int32_t i = 0; i < m; i++) {
    double s = 0;
    for (int j = 0; j < 64; j++) {
      double v = mono(x, ch, (int64_t)i * 64 + j), d = v - last;
      s += d * d;
      last = v;
    }
    e[i] = sqrt(s / 64);
  }
  for (int32_t i = 0; i < m; i++) {
    double s = 0;
    for (int j = -2; j < 2; j++)
      if (i + j >= 0 && i + j < m) s += e[i + j];
    double v = log1p(200 * s / 4);
    out[i] = (float)(i && v > before ? v - before : 0);
    sum += out[i];
    before = v;
  }
  for (int32_t i = 0; i < m; i++) out[i] -= (float)(sum / m);
  free(e);
  return m;
}

// For tests: the rows for the model, and the model alone.
API int beats_mels(const float *x, int32_t n, float *out) { return mels(x, n, out); }
API int beats_run(const Net *net, const float *mel, int32_t rows, float *beat, float *down) { return run(net, mel, rows, beat, down); }
