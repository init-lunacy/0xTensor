#include <stdint.h>
#include <stdbool.h>
typedef struct TensorVoice TensorVoice;
TensorVoice * _Nullable tensor_voice_load(const char * _Nonnull path);
bool tensor_voice_start(TensorVoice * _Nonnull voice, const char * _Nonnull text);
// Samples are borrowed until the next call. Zero means EOF, negative means error.
int32_t tensor_voice_next(TensorVoice * _Nonnull voice, const int16_t * _Nullable * _Nonnull data);
void tensor_voice_stop(TensorVoice * _Nonnull voice);
void tensor_voice_free(TensorVoice * _Nonnull voice);
