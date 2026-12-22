// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
// "Telefonda oyna" (#1922): görüntünün yüzeye çizilmesi ve PS5 sesinin çalınması (bkz. play-output.h).
// Opus çözücü başlığı chiaki-ng android/app/src/main/cpp/audio-decoder.c'den (Florian Märkl ve chiaki-ng katkıcıları).

#include "play-output.h"

#include <aaudio/AAudio.h>
#include <android/native_window_jni.h>
#include <media/NdkMediaCodec.h>
#include <media/NdkMediaFormat.h>

#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define DISPLAY_INPUT_TIMEOUT_MS 10
#define AUDIO_INPUT_TIMEOUT_MS 5
/* Çalınmayı bekleyen ses bu süreyi geçerse yeni çıkış atılır: ses görüntünün gerisinde kalmasın. */
#define AUDIO_MAX_QUEUED_MS 120

/* --- Görüntü --- */

/* Örnekte verilen türde bir NAL birimi var mı (Annex B başlangıç kodlarıyla). 5: anahtar kare (IDR), 7: SPS. */
static bool has_nal(const uint8_t *buf, size_t size, uint8_t type)
{
	for(size_t i = 0; i + 3 < size; i++)
	{
		if(buf[i] == 0 && buf[i + 1] == 0 && buf[i + 2] == 1)
		{
			if((buf[i + 3] & 0x1f) == type)
				return true;
			i += 2;
		}
	}
	return false;
}

ChiakiErrorCode couchsubs_display_decoder_init(CouchSubsDisplayDecoder *decoder, ChiakiLog *log, int32_t width, int32_t height)
{
	memset(decoder, 0, sizeof(*decoder));
	decoder->log = log;
	decoder->width = width;
	decoder->height = height;
	atomic_init(&decoder->shutdown, false);
	return chiaki_mutex_init(&decoder->mutex, false);
}

static void *display_output_func(void *user)
{
	CouchSubsDisplayDecoder *decoder = user;
	while(!atomic_load(&decoder->shutdown))
	{
		AMediaCodecBufferInfo info;
		ssize_t status = AMediaCodec_dequeueOutputBuffer(decoder->codec, &info, 100000);
		if(status >= 0)
		{
			/* render=true: kare yüzeye gider (kopya yok). */
			AMediaCodec_releaseOutputBuffer(decoder->codec, (size_t)status, info.size > 0);
			if(info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM)
				break;
		}
		else if(status < AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED)
			usleep(10000);
	}
	return NULL;
}

/* Kilit tutulurken. */
static void close_display(CouchSubsDisplayDecoder *decoder)
{
	if(decoder->codec)
	{
		atomic_store(&decoder->shutdown, true);
		chiaki_thread_join(&decoder->output_thread, NULL);
		AMediaCodec_stop(decoder->codec);
		AMediaCodec_delete(decoder->codec);
		decoder->codec = NULL;
	}
	if(decoder->window)
	{
		ANativeWindow_release(decoder->window);
		decoder->window = NULL;
	}
}

void couchsubs_display_decoder_fini(CouchSubsDisplayDecoder *decoder)
{
	chiaki_mutex_lock(&decoder->mutex);
	close_display(decoder);
	chiaki_mutex_unlock(&decoder->mutex);
	chiaki_mutex_fini(&decoder->mutex);
	free(decoder->header);
	decoder->header = NULL;
}

bool couchsubs_display_decoder_set_surface(CouchSubsDisplayDecoder *decoder, JNIEnv *env, jobject surface)
{
	chiaki_mutex_lock(&decoder->mutex);
	close_display(decoder);
	bool ok = true;
	if(surface)
	{
		decoder->window = ANativeWindow_fromSurface(env, surface);
		decoder->codec = decoder->window ? AMediaCodec_createDecoderByType("video/avc") : NULL;
		ok = decoder->codec != NULL;
		if(ok)
		{
			AMediaFormat *format = AMediaFormat_new();
			AMediaFormat_setString(format, AMEDIAFORMAT_KEY_MIME, "video/avc");
			AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_WIDTH, decoder->width);
			AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_HEIGHT, decoder->height);
			AMediaFormat_setInt32(format, "low-latency", 1);
			ok = AMediaCodec_configure(decoder->codec, format, decoder->window, NULL, 0) == AMEDIA_OK
				&& AMediaCodec_start(decoder->codec) == AMEDIA_OK;
			AMediaFormat_delete(format);
		}
		if(ok)
		{
			atomic_store(&decoder->shutdown, false);
			ok = chiaki_thread_create(&decoder->output_thread, display_output_func, decoder) == CHIAKI_ERR_SUCCESS;
			if(ok)
				chiaki_thread_set_name(&decoder->output_thread, "CouchSubs display");
			else
				AMediaCodec_stop(decoder->codec);
		}
		if(!ok)
		{
			CHIAKI_LOGE(decoder->log, "Play on phone: display decoder could not be opened");
			if(decoder->codec)
				AMediaCodec_delete(decoder->codec);
			decoder->codec = NULL;
			if(decoder->window)
				ANativeWindow_release(decoder->window);
			decoder->window = NULL;
		}
		else
		{
			decoder->header_pending = decoder->header != NULL;
			decoder->waiting_for_key = true;
			CHIAKI_LOGI(decoder->log, "Play on phone: display decoder started");
		}
	}
	else
		CHIAKI_LOGI(decoder->log, "Play on phone: display decoder closed");
	chiaki_mutex_unlock(&decoder->mutex);
	return ok;
}

static bool display_queue(CouchSubsDisplayDecoder *decoder, const uint8_t *buf, size_t size)
{
	while(size > 0)
	{
		ssize_t index = AMediaCodec_dequeueInputBuffer(decoder->codec, (int64_t)DISPLAY_INPUT_TIMEOUT_MS * 1000);
		if(index < 0)
			return false;
		size_t capacity;
		uint8_t *input = AMediaCodec_getInputBuffer(decoder->codec, (size_t)index, &capacity);
		if(!input || capacity == 0)
		{
			AMediaCodec_queueInputBuffer(decoder->codec, (size_t)index, 0, 0, decoder->timestamp_cur++, 0);
			return false;
		}
		size_t part = size > capacity ? capacity : size;
		memcpy(input, buf, part);
		if(AMediaCodec_queueInputBuffer(decoder->codec, (size_t)index, 0, part, decoder->timestamp_cur++, 0) != AMEDIA_OK)
			return false;
		buf += part;
		size -= part;
	}
	return true;
}

void couchsubs_display_decoder_sample(CouchSubsDisplayDecoder *decoder, const uint8_t *buf, size_t buf_size)
{
	if(!buf || buf_size == 0)
		return;
	chiaki_mutex_lock(&decoder->mutex);
	/* Başlık (SPS/PPS) yüzey olmasa da saklanır: yüzey sonradan bağlanınca ilk iş verilir. */
	if(has_nal(buf, buf_size, 7))
	{
		uint8_t *copy = malloc(buf_size);
		if(copy)
		{
			memcpy(copy, buf, buf_size);
			free(decoder->header);
			decoder->header = copy;
			decoder->header_size = buf_size;
		}
		decoder->header_pending = true;
	}
	if(!decoder->codec)
		goto beach;
	if(decoder->waiting_for_key && !has_nal(buf, buf_size, 5) && !has_nal(buf, buf_size, 7))
		goto beach;
	if(decoder->header_pending && decoder->header)
	{
		if(!display_queue(decoder, decoder->header, decoder->header_size))
			goto beach;
		decoder->header_pending = false;
		if(has_nal(buf, buf_size, 7) && !has_nal(buf, buf_size, 5))
			goto beach;
	}
	/* Giriş arabelleği yoksa kare atlanır; sonraki kareler bozuk görünebilir, bir sonraki anahtar karede düzelir. */
	if(display_queue(decoder, buf, buf_size) && has_nal(buf, buf_size, 5))
		decoder->waiting_for_key = false;
beach:
	chiaki_mutex_unlock(&decoder->mutex);
}

/* --- Ses --- */

ChiakiErrorCode couchsubs_audio_player_init(CouchSubsAudioPlayer *player, ChiakiLog *log)
{
	memset(player, 0, sizeof(*player));
	player->log = log;
	atomic_init(&player->enabled, false);
	atomic_init(&player->shutdown, false);
	return chiaki_mutex_init(&player->mutex, false);
}

static void *audio_output_func(void *user)
{
	CouchSubsAudioPlayer *player = user;
	int32_t channels = player->header.channels ? player->header.channels : 2;
	int32_t rate = player->header.rate ? (int32_t)player->header.rate : 48000;
	int64_t limit = (int64_t)rate * AUDIO_MAX_QUEUED_MS / 1000;
	while(!atomic_load(&player->shutdown))
	{
		AMediaCodecBufferInfo info;
		ssize_t status = AMediaCodec_dequeueOutputBuffer(player->codec, &info, 100000);
		if(status >= 0)
		{
			size_t size = 0;
			uint8_t *pcm = AMediaCodec_getOutputBuffer(player->codec, (size_t)status, &size);
			if(pcm && info.size > 0 && info.offset >= 0 && (size_t)(info.offset + info.size) <= size && player->stream)
			{
				int64_t queued = AAudioStream_getFramesWritten(player->stream) - AAudioStream_getFramesRead(player->stream);
				int32_t frames = info.size / (int32_t)(2 * channels);
				if(queued > limit)
					player->dropped++;
				else
					AAudioStream_write(player->stream, pcm + info.offset, frames, 0);
			}
			AMediaCodec_releaseOutputBuffer(player->codec, (size_t)status, false);
		}
		else if(status < AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED)
			usleep(10000);
	}
	return NULL;
}

/* Kilit tutulurken. */
static void close_audio(CouchSubsAudioPlayer *player)
{
	if(player->codec)
	{
		atomic_store(&player->shutdown, true);
		chiaki_thread_join(&player->output_thread, NULL);
		AMediaCodec_stop(player->codec);
		AMediaCodec_delete(player->codec);
		player->codec = NULL;
	}
	if(player->stream)
	{
		AAudioStream_requestStop(player->stream);
		AAudioStream_close(player->stream);
		player->stream = NULL;
	}
}

static bool audio_queue(CouchSubsAudioPlayer *player, const uint8_t *buf, size_t size)
{
	ssize_t index = AMediaCodec_dequeueInputBuffer(player->codec, (int64_t)AUDIO_INPUT_TIMEOUT_MS * 1000);
	if(index < 0)
		return false;
	size_t capacity;
	uint8_t *input = AMediaCodec_getInputBuffer(player->codec, (size_t)index, &capacity);
	if(!input || capacity < size)
	{
		AMediaCodec_queueInputBuffer(player->codec, (size_t)index, 0, 0, player->timestamp_cur++, 0);
		return false;
	}
	memcpy(input, buf, size);
	return AMediaCodec_queueInputBuffer(player->codec, (size_t)index, 0, size, player->timestamp_cur++, 0) == AMEDIA_OK;
}

/* Kilit tutulurken: başlık biliniyorsa Opus çözücüyü ve AAudio akışını açar. */
static void open_audio(CouchSubsAudioPlayer *player)
{
	if(player->codec || !player->header_known)
		return;
	int32_t channels = player->header.channels ? player->header.channels : 2;
	int32_t rate = player->header.rate ? (int32_t)player->header.rate : 48000;

	AAudioStreamBuilder *builder = NULL;
	if(AAudio_createStreamBuilder(&builder) != AAUDIO_OK)
		return;
	AAudioStreamBuilder_setDirection(builder, AAUDIO_DIRECTION_OUTPUT);
	AAudioStreamBuilder_setFormat(builder, AAUDIO_FORMAT_PCM_I16);
	AAudioStreamBuilder_setChannelCount(builder, channels);
	AAudioStreamBuilder_setSampleRate(builder, rate);
	AAudioStreamBuilder_setPerformanceMode(builder, AAUDIO_PERFORMANCE_MODE_LOW_LATENCY);
	aaudio_result_t opened = AAudioStreamBuilder_openStream(builder, &player->stream);
	AAudioStreamBuilder_delete(builder);
	if(opened != AAUDIO_OK || !player->stream)
	{
		CHIAKI_LOGE(player->log, "Play on phone: audio stream could not be opened (%d)", (int)opened);
		player->stream = NULL;
		return;
	}
	AAudioStream_requestStart(player->stream);

	player->codec = AMediaCodec_createDecoderByType("audio/opus");
	bool ok = player->codec != NULL;
	if(ok)
	{
		AMediaFormat *format = AMediaFormat_new();
		AMediaFormat_setString(format, AMEDIAFORMAT_KEY_MIME, "audio/opus");
		AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_CHANNEL_COUNT, channels);
		AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_SAMPLE_RATE, rate);
		/* csd-0: OpusHead; csd-1/csd-2: ön atlama ve ön sarma 0 ns (canlı yayın, gecikme eklenmez). */
		uint8_t head[19] = { 'O', 'p', 'u', 's', 'H', 'e', 'a', 'd', 1, (uint8_t)channels, 0x00, 0x0f,
			(uint8_t)(rate & 0xff), (uint8_t)((rate >> 8) & 0xff), (uint8_t)((rate >> 16) & 0xff), (uint8_t)((rate >> 24) & 0xff),
			0, 0, 0 };
		uint8_t zero[8] = { 0 };
		AMediaFormat_setBuffer(format, "csd-0", head, sizeof(head));
		AMediaFormat_setBuffer(format, "csd-1", zero, sizeof(zero));
		AMediaFormat_setBuffer(format, "csd-2", zero, sizeof(zero));
		ok = AMediaCodec_configure(player->codec, format, NULL, NULL, 0) == AMEDIA_OK
			&& AMediaCodec_start(player->codec) == AMEDIA_OK;
		AMediaFormat_delete(format);
	}
	if(ok)
	{
		atomic_store(&player->shutdown, false);
		ok = chiaki_thread_create(&player->output_thread, audio_output_func, player) == CHIAKI_ERR_SUCCESS;
		if(ok)
			chiaki_thread_set_name(&player->output_thread, "CouchSubs audio");
		else
			AMediaCodec_stop(player->codec);
	}
	if(!ok)
	{
		CHIAKI_LOGE(player->log, "Play on phone: Opus decoder could not be opened");
		if(player->codec)
			AMediaCodec_delete(player->codec);
		player->codec = NULL;
		AAudioStream_requestStop(player->stream);
		AAudioStream_close(player->stream);
		player->stream = NULL;
		return;
	}
	CHIAKI_LOGI(player->log, "Play on phone: audio started (%d ch, %d Hz)", (int)channels, (int)rate);
}

void couchsubs_audio_player_set_enabled(CouchSubsAudioPlayer *player, bool enabled)
{
	chiaki_mutex_lock(&player->mutex);
	atomic_store(&player->enabled, enabled);
	if(enabled)
		open_audio(player);
	else
		close_audio(player);
	chiaki_mutex_unlock(&player->mutex);
}

void couchsubs_audio_player_fini(CouchSubsAudioPlayer *player)
{
	chiaki_mutex_lock(&player->mutex);
	close_audio(player);
	chiaki_mutex_unlock(&player->mutex);
	chiaki_mutex_fini(&player->mutex);
}

void couchsubs_audio_player_header(ChiakiAudioHeader *header, void *user)
{
	CouchSubsAudioPlayer *player = user;
	chiaki_mutex_lock(&player->mutex);
	bool changed = !player->header_known || header->channels != player->header.channels || header->rate != player->header.rate;
	player->header = *header;
	player->header_known = true;
	if(changed)
		close_audio(player);
	if(atomic_load(&player->enabled))
		open_audio(player);
	chiaki_mutex_unlock(&player->mutex);
}

void couchsubs_audio_player_frame(uint8_t *buf, size_t buf_size, void *user)
{
	CouchSubsAudioPlayer *player = user;
	/* Çalma kapalıyken (olağan durum) kilit alınmadan atılır. */
	if(!atomic_load(&player->enabled) || !buf || buf_size == 0)
		return;
	chiaki_mutex_lock(&player->mutex);
	if(player->codec)
		audio_queue(player, buf, buf_size);
	chiaki_mutex_unlock(&player->mutex);
}
