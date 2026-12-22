// SPDX-License-Identifier: AGPL-3.0-only
// "Telefonda oyna" (#1922): oyun görüntüsünün telefon ekranına çizilmesi ve oyun sesinin çalınması.
//
// Görüntü: okuma hattının çözücüsü (video-decoder.c) yüzeysizdir; kareleri işlemciye kopyalar. Ekrana çizmek için aynı
// H.264 örnekleri ikinci bir MediaCodec'e verilir; bu çözücü SurfaceView'in yüzeyine bağlıdır, kare doğrudan ekrana gider
// (kopya ve renk dönüşümü yok). Yüzey yokken ikinci çözücü hiç kurulmaz.
//
// Ses: libchiaki PS5 sesini Opus olarak verir (audio sink). Çalma açıkken Opus MediaCodec ile çözülür, AAudio ile çalınır.
// Kapalıyken paketler hemen atılır. Opus başlığı chiaki-ng android/app/src/main/cpp/audio-decoder.c ile aynı.

#ifndef COUCHSUBS_PLAY_OUTPUT_H
#define COUCHSUBS_PLAY_OUTPUT_H

#include <jni.h>

#include <chiaki/audio.h>
#include <chiaki/log.h>
#include <chiaki/thread.h>

#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>

typedef struct AMediaCodec AMediaCodec;
typedef struct ANativeWindow ANativeWindow;
typedef struct AAudioStreamStruct AAudioStream;

typedef struct couchsubs_display_decoder_t
{
	ChiakiLog *log;
	ChiakiMutex mutex;
	AMediaCodec *codec;
	ANativeWindow *window;
	ChiakiThread output_thread;
	atomic_bool shutdown;
	uint64_t timestamp_cur;
	/* Akış başlığı (SPS/PPS) yeni çözücüye ilk iş verilir. */
	uint8_t *header;
	size_t header_size;
	bool header_pending;
	/* Yüzey yeni bağlandı: bir sonraki anahtar kareye kadar örnek verilmez (öncesi çözülemez). */
	bool waiting_for_key;
	int32_t width;
	int32_t height;
} CouchSubsDisplayDecoder;

ChiakiErrorCode couchsubs_display_decoder_init(CouchSubsDisplayDecoder *decoder, ChiakiLog *log, int32_t width, int32_t height);
void couchsubs_display_decoder_fini(CouchSubsDisplayDecoder *decoder);
/* Yüzeyi bağlar (surface NULL ise çözücü kapatılır). Yeni yüzeyde anahtar kare beklenir; çağıran libchiaki'den istemeli. */
bool couchsubs_display_decoder_set_surface(CouchSubsDisplayDecoder *decoder, JNIEnv *env, jobject surface);
/* Okuma hattıyla aynı örnek (libchiaki görüntü geri çağrısından). */
void couchsubs_display_decoder_sample(CouchSubsDisplayDecoder *decoder, const uint8_t *buf, size_t buf_size);

typedef struct couchsubs_audio_player_t
{
	ChiakiLog *log;
	ChiakiMutex mutex;
	/* Çalma açık mı (kilitsiz de okunur: kapalıyken paket kilit alınmadan atılır). */
	atomic_bool enabled;
	ChiakiAudioHeader header;
	bool header_known;
	AMediaCodec *codec;
	AAudioStream *stream;
	ChiakiThread output_thread;
	atomic_bool shutdown;
	uint64_t timestamp_cur;
	/* Gecikme sınırı aşıldığı için atılan çıkış (tanı). */
	uint64_t dropped;
} CouchSubsAudioPlayer;

ChiakiErrorCode couchsubs_audio_player_init(CouchSubsAudioPlayer *player, ChiakiLog *log);
void couchsubs_audio_player_fini(CouchSubsAudioPlayer *player);
void couchsubs_audio_player_set_enabled(CouchSubsAudioPlayer *player, bool enabled);
/* libchiaki ses alıcısının geri çağrıları (ChiakiAudioSink). */
void couchsubs_audio_player_header(ChiakiAudioHeader *header, void *user);
void couchsubs_audio_player_frame(uint8_t *buf, size_t buf_size, void *user);

#endif
