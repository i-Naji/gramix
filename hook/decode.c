// Turns the frames of a song into samples. MP3 with the decoder that also
// plays it, AAC with the one of the phone.

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define API __attribute__((visibility("default")))

#define DRMP3_API static
#define DRMP3_PRIVATE static
#define DR_MP3_IMPLEMENTATION
#define DR_MP3_FLOAT_OUTPUT
#define DR_MP3_NO_STDIO
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#include "dr_mp3.h"
#pragma GCC diagnostic pop

typedef struct {
    float *x;
    int64_t count, room; // In samples of all channels.
    int32_t rate, channels;
} Out;

// Room for [n] more samples. Null without memory.
static float *more(Out *o, int64_t n) {
    if (o->count + n > o->room) {
        int64_t room = o->room ? o->room * 2 : 1 << 20;
        while (room < o->count + n) room *= 2;
        float *x = realloc(o->x, room * sizeof(float));
        if (!x) return NULL;
        o->x = x;
        o->room = room;
    }
    return o->x + o->count;
}

// Gives how many samples each channel has, or 0. The caller frees [out].
static int64_t finish(Out *o, int ok, float **out, int32_t *rate, int32_t *channels) {
    if (!ok || o->count == 0 || o->rate <= 0) {
        free(o->x);
        return 0;
    }
    *out = o->x;
    *rate = o->rate;
    *channels = o->channels;
    return o->count / o->channels;
}

API int64_t decode_mp3(const uint8_t *b, int64_t size, float **out, int32_t *rate, int32_t *channels) {
    drmp3dec *d = malloc(sizeof(drmp3dec));
    Out o = {0};
    if (!d) return 0;
    drmp3dec_init(d);
    int ok = 1;
    while (size > 0) {
        float *x = more(&o, DRMP3_MAX_SAMPLES_PER_FRAME);
        if (!x) {
            ok = 0;
            break;
        }
        drmp3dec_frame_info f;
        const int n = drmp3dec_decode_frame(d, b, size > 1 << 20 ? 1 << 20 : (int)size, x, &f);
        if (f.frame_bytes <= 0) break;
        b += f.frame_bytes;
        size -= f.frame_bytes;
        if (n <= 0) continue;
        if (o.channels == 0) {
            o.channels = f.channels;
            o.rate = (int32_t)f.sample_rate;
        }
        if (f.channels == 1 && o.channels == 2) {
            for (int i = n - 1; i >= 0; i--) x[2 * i] = x[2 * i + 1] = x[i];
        } else if (f.channels == 2 && o.channels == 1) {
            for (int i = 0; i < n; i++) x[i] = (x[2 * i] + x[2 * i + 1]) / 2;
        }
        o.count += (int64_t)n * o.channels;
    }
    free(d);
    return finish(&o, ok, out, rate, channels);
}

#if defined(__ANDROID__)
#include <media/NdkMediaCodec.h>
#include <media/NdkMediaFormat.h>

typedef struct {
    AMediaCodec *codec;
    int wide; // It gives floats and not 16 bits.
    int over, bad;
} Codec;

static void drain(Codec *c, Out *o, int64_t wait) {
    while (!c->over && !c->bad) {
        AMediaCodecBufferInfo info;
        const ssize_t i = AMediaCodec_dequeueOutputBuffer(c->codec, &info, wait);
        wait = 0;
        if (i == AMEDIACODEC_INFO_TRY_AGAIN_LATER) return;
        if (i == AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED) continue;
        if (i == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED) {
            AMediaFormat *f = AMediaCodec_getOutputFormat(c->codec);
            int32_t rate = 0, channels = 0, kind = 2;
            AMediaFormat_getInt32(f, AMEDIAFORMAT_KEY_SAMPLE_RATE, &rate);
            AMediaFormat_getInt32(f, AMEDIAFORMAT_KEY_CHANNEL_COUNT, &channels);
            AMediaFormat_getInt32(f, "pcm-encoding", &kind);
            AMediaFormat_delete(f);
            // Another format in the middle would need another list.
            if (channels < 1 || channels > 2 || (kind != 2 && kind != 4) ||
                (o->count > 0 && (rate != o->rate || channels != o->channels))) {
                c->bad = 1;
                return;
            }
            c->wide = kind == 4;
            o->rate = rate;
            o->channels = channels;
            continue;
        }
        if (i < 0) {
            c->bad = 1;
            return;
        }
        size_t room = 0;
        const uint8_t *b = AMediaCodec_getOutputBuffer(c->codec, i, &room);
        if (info.size > 0 && o->channels > 0) {
            const int64_t n = info.size / (c->wide ? 4 : 2);
            float *x = more(o, n);
            if (!b || !x || info.offset < 0 || (size_t)info.offset + info.size > room) {
                c->bad = 1;
            } else if (c->wide) {
                memcpy(x, b + info.offset, n * 4);
            } else {
                int16_t v;
                for (int64_t k = 0; k < n; k++) {
                    memcpy(&v, b + info.offset + 2 * k, 2);
                    x[k] = v / 32768.f;
                }
            }
            if (!c->bad) o->count += n;
        }
        if (info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM) c->over = 1;
        AMediaCodec_releaseOutputBuffer(c->codec, i, false);
    }
}

// [b] has frames with ADTS headers.
API int64_t decode_aac(const uint8_t *b, int64_t size, float **out, int32_t *rate, int32_t *channels) {
    static const int32_t rates[] = {96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350};
    if (size < 7) return 0;
    const int kind = (b[2] >> 6) + 1, index = b[2] >> 2 & 15, ch = (b[2] & 1) << 2 | b[3] >> 6;
    if (index > 12 || ch < 1 || ch > 2) return 0;
    Codec c = {AMediaCodec_createDecoderByType("audio/mp4a-latm"), 0, 0, 0};
    if (!c.codec) return 0;
    AMediaFormat *f = AMediaFormat_new();
    const uint8_t about[2] = {(uint8_t)(kind << 3 | index >> 1), (uint8_t)((index & 1) << 7 | ch << 3)};
    AMediaFormat_setString(f, AMEDIAFORMAT_KEY_MIME, "audio/mp4a-latm");
    AMediaFormat_setInt32(f, AMEDIAFORMAT_KEY_SAMPLE_RATE, rates[index]);
    AMediaFormat_setInt32(f, AMEDIAFORMAT_KEY_CHANNEL_COUNT, ch);
    AMediaFormat_setBuffer(f, "csd-0", about, 2);
    media_status_t s = AMediaCodec_configure(c.codec, f, NULL, NULL, 0);
    AMediaFormat_delete(f);
    if (s == AMEDIA_OK) s = AMediaCodec_start(c.codec);
    Out o = {0};
    int64_t at = 0, n = 0;
    int ended = 0, idle = 0;
    // Two seconds without anything means that it hangs.
    while (s == AMEDIA_OK && !c.over && !c.bad && idle < 200) {
        const int64_t before = o.count, was = at;
        if (!ended) {
            const ssize_t i = AMediaCodec_dequeueInputBuffer(c.codec, 0);
            if (i >= 0) {
                int64_t all = 0;
                if (at + 7 <= size) all = (b[at + 3] & 3) << 11 | b[at + 4] << 3 | b[at + 5] >> 5;
                const int head = at + 7 <= size && !(b[at + 1] & 1) ? 9 : 7;
                if (all > head && at + all <= size && b[at] == 0xff) {
                    size_t room = 0;
                    uint8_t *to = AMediaCodec_getInputBuffer(c.codec, i, &room);
                    if (!to || (int64_t)room < all - head) break;
                    memcpy(to, b + at + head, all - head);
                    s = AMediaCodec_queueInputBuffer(c.codec, i, 0, all - head, n++ * 1024000000LL / rates[index], 0);
                    at += all;
                } else {
                    s = AMediaCodec_queueInputBuffer(c.codec, i, 0, 0, 0, AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM);
                    ended = 1;
                }
            } else if (i != AMEDIACODEC_INFO_TRY_AGAIN_LATER) {
                break;
            }
        }
        drain(&c, &o, at == was ? 10000 : 0);
        idle = at == was && o.count == before ? idle + 1 : 0;
    }
    AMediaCodec_stop(c.codec);
    AMediaCodec_delete(c.codec);
    return finish(&o, c.over && !c.bad, out, rate, channels);
}

#elif defined(__APPLE__)
#include <AudioToolbox/AudioToolbox.h>

typedef struct {
    const uint8_t *b;
    int64_t size;
} Memory;

static OSStatus read_memory(void *to, SInt64 at, UInt32 want, void *out, UInt32 *got) {
    const Memory *m = to;
    const int64_t left = m->size - at;
    *got = left <= 0 ? 0 : left < want ? (UInt32)left : want;
    if (*got) memcpy(out, m->b + at, *got);
    return noErr;
}

static SInt64 size_memory(void *of) { return ((Memory *)of)->size; }

// [b] has frames with ADTS headers.
API int64_t decode_aac(const uint8_t *b, int64_t size, float **out, int32_t *rate, int32_t *channels) {
    Memory m = {b, size};
    AudioFileID file = NULL;
    ExtAudioFileRef reader = NULL;
    Out o = {0};
    int ok = 0;
    if (AudioFileOpenWithCallbacks(&m, read_memory, NULL, size_memory, NULL, kAudioFileAAC_ADTSType, &file) != noErr) return 0;
    if (ExtAudioFileWrapAudioFileID(file, false, &reader) == noErr) {
        AudioStreamBasicDescription in;
        UInt32 n = sizeof(in);
        if (ExtAudioFileGetProperty(reader, kExtAudioFileProperty_FileDataFormat, &n, &in) == noErr && in.mChannelsPerFrame >= 1 && in.mChannelsPerFrame <= 2) {
            o.rate = (int32_t)in.mSampleRate;
            o.channels = (int32_t)in.mChannelsPerFrame;
            const UInt32 each = 4 * in.mChannelsPerFrame;
            const AudioStreamBasicDescription want = {in.mSampleRate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, each, 1, each, in.mChannelsPerFrame, 32, 0};
            ok = ExtAudioFileSetProperty(reader, kExtAudioFileProperty_ClientDataFormat, sizeof(want), &want) == noErr;
            while (ok) {
                UInt32 frames = 8192;
                float *x = more(&o, (int64_t)frames * o.channels);
                if (!x) {
                    ok = 0;
                    break;
                }
                AudioBufferList l = {1, {{in.mChannelsPerFrame, frames * each, x}}};
                ok = ExtAudioFileRead(reader, &frames, &l) == noErr;
                if (!frames) break;
                o.count += (int64_t)frames * o.channels;
            }
        }
        ExtAudioFileDispose(reader);
    }
    AudioFileClose(file);
    return finish(&o, ok, out, rate, channels);
}

#else
API int64_t decode_aac(const uint8_t *b, int64_t size, float **out, int32_t *rate, int32_t *channels) { return 0; }
#endif
