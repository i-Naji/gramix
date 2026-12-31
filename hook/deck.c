// The filter of one deck: volume curves for bass, voices and air, and an echo
// that rings on after the song has stopped. All times are on the audio clock.
#include <math.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define API __attribute__((visibility("default"))) __attribute__((used))
#define LANES 4
#define POINTS 32
#define PLANS 4
#define RING 131072
#define STEP 16

enum { LOW, MID, HIGH, SEND };

typedef struct {
  int count[LANES];
  double time[LANES][POINTS];
  float value[LANES][POINTS];
  double delay;
  float feedback, level;
} Plan;

typedef struct { float b0, b1, b2, a1, a2; } Coef;
typedef struct { float x, y; } Mem;

typedef struct {
  Plan plans[PLANS];
  _Atomic int live;
  int next;
  double clock, seen, block;
  int started;
  float rate;
  float gain[LANES];
  Coef low, high, lowAll, topLow, topHigh, sendHigh, sendLow;
  Mem mem[2][12];
  float *ring[2];
  unsigned at;
} Deck;

static Coef pass(float f, float rate, int high) {
  const double w = 2 * M_PI * f / rate, c = cos(w), al = sin(w) * M_SQRT1_2, a0 = 1 + al;
  Coef k;
  const double b = high ? (1 + c) / 2 : (1 - c) / 2;
  k.b0 = k.b2 = (float)(b / a0);
  k.b1 = (float)((high ? -2 : 2) * b / a0);
  k.a1 = (float)(-2 * c / a0);
  k.a2 = (float)((1 - al) / a0);
  return k;
}

static Coef all(float f, float rate) {
  const double w = 2 * M_PI * f / rate, al = sin(w) * M_SQRT1_2, a0 = 1 + al;
  Coef k;
  k.b0 = k.a2 = (float)((1 - al) / a0);
  k.b1 = k.a1 = (float)(-2 * cos(w) / a0);
  k.b2 = 1;
  return k;
}

static inline float run(const Coef *k, Mem *m, float x) {
  const float y = k->b0 * x + m->x;
  m->x = k->b1 * x - k->a1 * y + m->y;
  m->y = k->b2 * x - k->a2 * y;
  return y;
}

API Deck *deck_new(void) {
  Deck *d = calloc(1, sizeof(Deck));
  if (!d) return NULL;
  for (int c = 0; c < 2; c++) d->ring[c] = calloc(RING, sizeof(float));
  if (!d->ring[0] || !d->ring[1]) {
    free(d->ring[0]);
    free(d->ring[1]);
    free(d);
    return NULL;
  }
  for (int l = 0; l < LANES; l++) d->gain[l] = l == SEND ? 0 : 1;
  return d;
}

// Only after the filter is off.
API void deck_free(Deck *d) {
  if (!d) return;
  free(d->ring[0]);
  free(d->ring[1]);
  free(d);
}

// [counts] has the points of each lane, then come their times and values.
API int deck_plan(Deck *d, const int *counts, const double *times, const double *values, double delay, double feedback, double level) {
  d->next = (d->next + 1) % PLANS;
  if (d->next == atomic_load(&d->live)) d->next = (d->next + 1) % PLANS;
  Plan *p = &d->plans[d->next];
  int at = 0;
  for (int l = 0; l < LANES; l++) {
    if (counts[l] < 0 || counts[l] > POINTS) return 0;
    p->count[l] = counts[l];
    for (int i = 0; i < counts[l]; i++, at++) {
      p->time[l][i] = times[at];
      p->value[l][i] = (float)values[at];
    }
  }
  p->delay = delay;
  p->feedback = (float)feedback;
  p->level = (float)level;
  atomic_store_explicit(&d->live, d->next, memory_order_release);
  return 1;
}

static float value(const Plan *p, int l, double t) {
  const int n = p->count[l];
  if (n == 0) return l == SEND ? 0 : 1;
  if (t <= p->time[l][0]) return p->value[l][0];
  for (int i = 1; i < n; i++) {
    if (t < p->time[l][i]) {
      const double s = p->time[l][i] - p->time[l][i - 1];
      const float f = s > 0 ? (float)((t - p->time[l][i - 1]) / s) : 1;
      return p->value[l][i - 1] + f * (p->value[l][i] - p->value[l][i - 1]);
    }
  }
  return p->value[l][n - 1];
}

static void deck_run(float *buf, unsigned n, unsigned stride, unsigned channels, float rate, double time,
                     const float *params, uint64_t changed, unsigned count, void *user) {
  (void)params, (void)changed, (void)count;
  Deck *d = user;
  if (!d || rate < 8000) return;
  if (d->rate != rate) {
    d->rate = rate;
    d->low = pass(180, rate, 0);
    d->high = pass(180, rate, 1);
    d->lowAll = all(2500, rate);
    d->topLow = pass(2500, rate, 0);
    d->topHigh = pass(2500, rate, 1);
    d->sendHigh = pass(350, rate, 1);
    d->sendLow = pass(5000, rate, 0);
  }
  // The given time is the end of a block that comes in parts, so the samples
  // are counted from where the block before it ended.
  if (!d->started || time != d->seen) {
    const double past = time - d->seen;
    const int next = d->started && past > 0 && past < 0.25;
    if (next) d->block = past;
    const double start = time - d->block;
    if (!next || d->started == 1 || fabs(start - d->clock) > 0.02) d->clock = start;
    d->started = next ? 2 : 1;
    d->seen = time;
  }
  const Plan *p = &d->plans[atomic_load_explicit(&d->live, memory_order_acquire)];
  unsigned delay = (unsigned)(p->delay * rate);
  if (delay < 1) delay = 1;
  if (delay > RING - 1) delay = RING - 1;
  const unsigned used = channels < 2 ? channels : 2;
  for (unsigned i = 0; i < n; i += STEP) {
    const unsigned m = n - i < STEP ? n - i : STEP;
    const double end = d->clock + m / (double)rate;
    float g[LANES], s[LANES];
    for (int l = 0; l < LANES; l++) {
      const float to = value(p, l, end);
      g[l] = d->gain[l];
      s[l] = (to - g[l]) / m;
      d->gain[l] = to;
    }
    for (unsigned j = 0; j < m; j++) {
      for (int l = 0; l < LANES; l++) g[l] += s[l];
      for (unsigned c = 0; c < used; c++) {
        float *x = buf + c * stride + i + j;
        Mem *k = d->mem[c];
        const float in = *x;
        const float lo = run(&d->lowAll, k + 2, run(&d->low, k + 1, run(&d->low, k, in)));
        const float up = run(&d->high, k + 4, run(&d->high, k + 3, in));
        const float mid = run(&d->topLow, k + 6, run(&d->topLow, k + 5, up));
        const float top = run(&d->topHigh, k + 8, run(&d->topHigh, k + 7, up));
        const float send = run(&d->sendLow, k + 10, run(&d->sendHigh, k + 9, in));
        const float back = d->ring[c][(d->at - delay) & (RING - 1)];
        float w = send * g[SEND] + back * p->feedback;
        if (fabsf(w) < 1e-9f) w = 0;
        d->ring[c][d->at & (RING - 1)] = w;
        *x = lo * g[LOW] + mid * g[MID] + top * g[HIGH] + back * p->level;
      }
      d->at++;
    }
    d->clock = end;
  }
}

API void *deck_callback(void) { return (void *)deck_run; }

// For tests without the player.
API void deck_test(Deck *d, float *buf, unsigned n, double time) {
  deck_run(buf, n, n, 2, 44100, time, NULL, 0, 0, d);
}
