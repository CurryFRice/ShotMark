#ifndef SHOTMARK_OCRCORE_H
#define SHOTMARK_OCRCORE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct OCRRecHandle OCRRecHandle;

OCRRecHandle *ocr_rec_create(
    const char *runtime_library_path,
    const char *model_path,
    const char *dict_path,
    char **error
);

char *ocr_rec_recognize(
    OCRRecHandle *handle,
    const uint8_t *rgba,
    int width,
    int height,
    float *confidence,
    char **error
);

void ocr_rec_free_string(char *string);

void ocr_rec_destroy(OCRRecHandle *handle);

#ifdef __cplusplus
}
#endif

#endif
