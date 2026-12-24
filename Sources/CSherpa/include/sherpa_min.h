// The subset of sherpa-onnx v2.0.4's C interface (Apache-2.0) that this app uses.
// Struct layouts must match that exact version; the libraries in Vendor/lib are v2.0.4.
#pragma once
#include <stdint.h>

typedef struct { const char *encoder, *decoder, *joiner; } SherpaOnnxOnlineTransducerModelConfig;
typedef struct { const char *encoder, *decoder; } SherpaOnnxOnlineParaformerModelConfig;
typedef struct { const char *model; } SherpaOnnxOnlineZipformer2CtcModelConfig;
typedef struct { const char *model; } SherpaOnnxOnlineNemoCtcModelConfig;
typedef struct { const char *model; } SherpaOnnxOnlineToneCtcModelConfig;
typedef struct { const char *model_dir; } SherpaOnnxKaldiModelConfig;

typedef struct {
  SherpaOnnxOnlineTransducerModelConfig transducer;
  SherpaOnnxOnlineParaformerModelConfig paraformer;
  SherpaOnnxOnlineZipformer2CtcModelConfig zipformer2_ctc;
  const char *tokens;
  int32_t num_threads;
  const char *provider;
  int32_t debug;
  const char *model_type;
  const char *modeling_unit;
  const char *bpe_vocab;
  const char *tokens_buf;
  int32_t tokens_buf_size;
  SherpaOnnxOnlineNemoCtcModelConfig nemo_ctc;
  SherpaOnnxOnlineToneCtcModelConfig t_one_ctc;
  SherpaOnnxKaldiModelConfig kaldi;
} SherpaOnnxOnlineModelConfig;

typedef struct { int32_t sample_rate, feature_dim; } SherpaOnnxFeatureConfig;

typedef struct {
  const char *keyword;
  const char *tokens;
  const char *const *tokens_arr;
  int32_t count;
  float *timestamps;
  float start_time;
  const char *json;
} SherpaOnnxKeywordResult;

typedef struct {
  SherpaOnnxFeatureConfig feat_config;
  SherpaOnnxOnlineModelConfig model_config;
  int32_t max_active_paths;
  int32_t num_trailing_blanks;
  float keywords_score;
  float keywords_threshold;
  const char *keywords_file;
  const char *keywords_buf;
  int32_t keywords_buf_size;
} SherpaOnnxKeywordSpotterConfig;

typedef struct {
  const char *model;
  int32_t num_threads;
  int32_t debug;
  const char *provider;
} SherpaOnnxSpeakerEmbeddingExtractorConfig;

typedef struct SherpaOnnxOnlineStream SherpaOnnxOnlineStream;
typedef struct SherpaOnnxKeywordSpotter SherpaOnnxKeywordSpotter;
typedef struct SherpaOnnxSpeakerEmbeddingExtractor SherpaOnnxSpeakerEmbeddingExtractor;

const char *SherpaOnnxGetVersionStr(void);
void SherpaOnnxDestroyOnlineStream(const SherpaOnnxOnlineStream *);
void SherpaOnnxOnlineStreamAcceptWaveform(const SherpaOnnxOnlineStream *, int32_t rate, const float *samples, int32_t n);
void SherpaOnnxOnlineStreamInputFinished(const SherpaOnnxOnlineStream *);
const SherpaOnnxKeywordSpotter *SherpaOnnxCreateKeywordSpotter(const SherpaOnnxKeywordSpotterConfig *);
void SherpaOnnxDestroyKeywordSpotter(const SherpaOnnxKeywordSpotter *);
const SherpaOnnxOnlineStream *SherpaOnnxCreateKeywordStream(const SherpaOnnxKeywordSpotter *);
int32_t SherpaOnnxIsKeywordStreamReady(const SherpaOnnxKeywordSpotter *, const SherpaOnnxOnlineStream *);
void SherpaOnnxDecodeKeywordStream(const SherpaOnnxKeywordSpotter *, const SherpaOnnxOnlineStream *);
void SherpaOnnxResetKeywordStream(const SherpaOnnxKeywordSpotter *, const SherpaOnnxOnlineStream *);
const SherpaOnnxKeywordResult *SherpaOnnxGetKeywordResult(const SherpaOnnxKeywordSpotter *, const SherpaOnnxOnlineStream *);
void SherpaOnnxDestroyKeywordResult(const SherpaOnnxKeywordResult *);
const SherpaOnnxSpeakerEmbeddingExtractor *SherpaOnnxCreateSpeakerEmbeddingExtractor(const SherpaOnnxSpeakerEmbeddingExtractorConfig *);
void SherpaOnnxDestroySpeakerEmbeddingExtractor(const SherpaOnnxSpeakerEmbeddingExtractor *);
int32_t SherpaOnnxSpeakerEmbeddingExtractorDim(const SherpaOnnxSpeakerEmbeddingExtractor *);
const SherpaOnnxOnlineStream *SherpaOnnxSpeakerEmbeddingExtractorCreateStream(const SherpaOnnxSpeakerEmbeddingExtractor *);
int32_t SherpaOnnxSpeakerEmbeddingExtractorIsReady(const SherpaOnnxSpeakerEmbeddingExtractor *, const SherpaOnnxOnlineStream *);
const float *SherpaOnnxSpeakerEmbeddingExtractorComputeEmbedding(const SherpaOnnxSpeakerEmbeddingExtractor *, const SherpaOnnxOnlineStream *);
void SherpaOnnxSpeakerEmbeddingExtractorDestroyEmbedding(const float *);
