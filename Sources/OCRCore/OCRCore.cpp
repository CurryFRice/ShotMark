#include "OCRCore.h"

#include "onnxruntime/onnxruntime_c_api.h"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <fstream>
#include <string>
#include <vector>

struct OCRRecHandle {
    void *runtimeHandle = nullptr;
    const OrtApi *api = nullptr;
    OrtEnv *env = nullptr;
    OrtSession *session = nullptr;
    OrtMemoryInfo *memoryInfo = nullptr;
    std::vector<std::string> characters;
};

namespace {

constexpr int kTargetHeight = 48;
constexpr int kMaximumWidth = 2048;

void set_error(char **error, const std::string &message) {
    if (error) {
        *error = strdup(message.c_str());
    }
}

std::string ort_error(const OrtApi *api, OrtStatus *status) {
    if (!status) {
        return {};
    }
    std::string message = api ? api->GetErrorMessage(status) : "ONNX Runtime error";
    if (api) {
        api->ReleaseStatus(status);
    }
    return message;
}

bool read_characters(const char *path, std::vector<std::string> &characters) {
    std::ifstream file(path);
    if (!file) {
        return false;
    }
    std::string line;
    while (std::getline(file, line)) {
        if (!line.empty() && line.back() == '\r') {
            line.pop_back();
        }
        characters.push_back(line);
    }
    if (characters.empty()) {
        return false;
    }
    characters.insert(characters.begin(), "blank");
    characters.push_back(" ");
    return true;
}

float normalize_component(uint8_t value) {
    return (static_cast<float>(value) / 255.0f - 0.5f) / 0.5f;
}

}  // namespace

extern "C" OCRRecHandle *ocr_rec_create(
    const char *runtime_library_path,
    const char *model_path,
    const char *dict_path,
    char **error
) {
    if (error) {
        *error = nullptr;
    }
    if (!runtime_library_path || !model_path || !dict_path) {
        set_error(error, "missing OCR runtime/model/dictionary path");
        return nullptr;
    }

    auto *handle = new OCRRecHandle();
    handle->runtimeHandle = dlopen(runtime_library_path, RTLD_NOW | RTLD_LOCAL);
    if (!handle->runtimeHandle) {
        set_error(error, std::string("cannot load ONNX Runtime: ") + dlerror());
        delete handle;
        return nullptr;
    }

    auto getAPIBase = reinterpret_cast<const OrtApiBase *(*)()>(
        dlsym(handle->runtimeHandle, "OrtGetApiBase")
    );
    if (!getAPIBase) {
        set_error(error, "ONNX Runtime does not export OrtGetApiBase");
        ocr_rec_destroy(handle);
        return nullptr;
    }

    const OrtApiBase *apiBase = getAPIBase();
    handle->api = apiBase ? apiBase->GetApi(ORT_API_VERSION) : nullptr;
    if (!handle->api) {
        set_error(error, "unsupported ONNX Runtime API version");
        ocr_rec_destroy(handle);
        return nullptr;
    }

    const OrtApi *api = handle->api;
    std::string message = ort_error(api, api->CreateEnv(
        ORT_LOGGING_LEVEL_WARNING,
        "ShotMarkOCR",
        &handle->env
    ));
    if (!message.empty()) {
        set_error(error, message);
        ocr_rec_destroy(handle);
        return nullptr;
    }

    OrtSessionOptions *options = nullptr;
    message = ort_error(api, api->CreateSessionOptions(&options));
    if (!message.empty()) {
        set_error(error, message);
        ocr_rec_destroy(handle);
        return nullptr;
    }
    (void)api->SetIntraOpNumThreads(options, 2);
    (void)api->SetSessionGraphOptimizationLevel(options, ORT_ENABLE_ALL);
    message = ort_error(api, api->CreateSession(handle->env, model_path, options, &handle->session));
    api->ReleaseSessionOptions(options);
    if (!message.empty()) {
        set_error(error, message);
        ocr_rec_destroy(handle);
        return nullptr;
    }

    message = ort_error(api, api->CreateCpuMemoryInfo(
        OrtArenaAllocator,
        OrtMemTypeDefault,
        &handle->memoryInfo
    ));
    if (!message.empty()) {
        set_error(error, message);
        ocr_rec_destroy(handle);
        return nullptr;
    }

    if (!read_characters(dict_path, handle->characters)) {
        set_error(error, "cannot read OCR dictionary");
        ocr_rec_destroy(handle);
        return nullptr;
    }

    return handle;
}

extern "C" char *ocr_rec_recognize(
    OCRRecHandle *handle,
    const uint8_t *rgba,
    int width,
    int height,
    float *confidence,
    char **error
) {
    if (error) {
        *error = nullptr;
    }
    if (confidence) {
        *confidence = 0;
    }
    if (!handle || !handle->session || !handle->memoryInfo || !rgba) {
        set_error(error, "OCR recognizer is not initialized");
        return nullptr;
    }
    if (width <= 0 || height <= 0) {
        set_error(error, "invalid OCR image size");
        return nullptr;
    }

    const OrtApi *api = handle->api;

    int targetWidth = static_cast<int>(std::lround(
        static_cast<double>(width) * kTargetHeight / static_cast<double>(height)
    ));
    targetWidth = std::max(1, std::min(targetWidth, kMaximumWidth));

    std::vector<float> input(
        static_cast<size_t>(3) * kTargetHeight * targetWidth,
        0.0f
    );

    for (int y = 0; y < kTargetHeight; ++y) {
        const float sourceY = (static_cast<float>(y) + 0.5f) * height / kTargetHeight - 0.5f;
        const int y0 = std::max(0, std::min(height - 1, static_cast<int>(std::floor(sourceY))));
        const int y1 = std::max(0, std::min(height - 1, y0 + 1));
        const float fy = sourceY - std::floor(sourceY);

        for (int x = 0; x < targetWidth; ++x) {
            const float sourceX = (static_cast<float>(x) + 0.5f) * width / targetWidth - 0.5f;
            const int x0 = std::max(0, std::min(width - 1, static_cast<int>(std::floor(sourceX))));
            const int x1 = std::max(0, std::min(width - 1, x0 + 1));
            const float fx = sourceX - std::floor(sourceX);

            float red = 0;
            float green = 0;
            float blue = 0;
            for (int dy = 0; dy < 2; ++dy) {
                for (int dx = 0; dx < 2; ++dx) {
                    const int xx = dx ? x1 : x0;
                    const int yy = dy ? y1 : y0;
                    const float weight = (dx ? fx : 1.0f - fx) * (dy ? fy : 1.0f - fy);
                    const uint8_t *pixel = rgba + (static_cast<size_t>(yy) * width + xx) * 4;
                    red += static_cast<float>(pixel[0]) * weight;
                    green += static_cast<float>(pixel[1]) * weight;
                    blue += static_cast<float>(pixel[2]) * weight;
                }
            }

            const size_t planeSize = static_cast<size_t>(kTargetHeight) * targetWidth;
            const size_t pixelIndex = static_cast<size_t>(y) * targetWidth + x;
            input[0 * planeSize + pixelIndex] = normalize_component(static_cast<uint8_t>(blue));
            input[1 * planeSize + pixelIndex] = normalize_component(static_cast<uint8_t>(green));
            input[2 * planeSize + pixelIndex] = normalize_component(static_cast<uint8_t>(red));
        }
    }

    const int64_t shape[4] = {1, 3, kTargetHeight, targetWidth};
    OrtValue *inputValue = nullptr;
    std::string message = ort_error(api, api->CreateTensorWithDataAsOrtValue(
        handle->memoryInfo,
        input.data(),
        input.size() * sizeof(float),
        shape,
        4,
        ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,
        &inputValue
    ));
    if (!message.empty()) {
        set_error(error, message);
        return nullptr;
    }

    const char *inputNames[] = {"x"};
    const char *outputNames[] = {"fetch_name_0"};
    const OrtValue *inputValues[] = {inputValue};
    OrtValue *outputValue = nullptr;
    message = ort_error(api, api->Run(
        handle->session,
        nullptr,
        inputNames,
        inputValues,
        1,
        outputNames,
        1,
        &outputValue
    ));
    api->ReleaseValue(inputValue);
    if (!message.empty()) {
        set_error(error, message);
        return nullptr;
    }

    OrtTensorTypeAndShapeInfo *tensorInfo = nullptr;
    message = ort_error(api, api->GetTensorTypeAndShape(outputValue, &tensorInfo));
    if (!message.empty()) {
        api->ReleaseValue(outputValue);
        set_error(error, message);
        return nullptr;
    }

    size_t dimensionsCount = 0;
    (void)api->GetDimensionsCount(tensorInfo, &dimensionsCount);
    std::vector<int64_t> dimensions(dimensionsCount, 0);
    (void)api->GetDimensions(tensorInfo, dimensions.data(), dimensionsCount);
    if (dimensions.size() < 3) {
        api->ReleaseTensorTypeAndShapeInfo(tensorInfo);
        api->ReleaseValue(outputValue);
        set_error(error, "unexpected OCR output shape");
        return nullptr;
    }

    const int timeSteps = static_cast<int>(dimensions[1]);
    const int classCount = static_cast<int>(dimensions[2]);
    if (timeSteps <= 0 || classCount <= 0 ||
        static_cast<size_t>(classCount) > handle->characters.size()) {
        api->ReleaseTensorTypeAndShapeInfo(tensorInfo);
        api->ReleaseValue(outputValue);
        set_error(error, "OCR output class count does not match dictionary");
        return nullptr;
    }

    float *outputData = nullptr;
    message = ort_error(api, api->GetTensorMutableData(
        outputValue,
        reinterpret_cast<void **>(&outputData)
    ));
    if (!message.empty() || !outputData) {
        api->ReleaseTensorTypeAndShapeInfo(tensorInfo);
        api->ReleaseValue(outputValue);
        set_error(error, message.empty() ? "cannot access OCR output" : message);
        return nullptr;
    }

    std::string text;
    double confidenceSum = 0;
    int confidenceCount = 0;
    int previousClass = -1;

    for (int t = 0; t < timeSteps; ++t) {
        const float *row = outputData + static_cast<size_t>(t) * classCount;
        int bestClass = 0;
        float bestScore = row[0];
        for (int c = 1; c < classCount; ++c) {
            if (row[c] > bestScore) {
                bestScore = row[c];
                bestClass = c;
            }
        }
        if (bestClass != 0 && bestClass != previousClass) {
            text += handle->characters[static_cast<size_t>(bestClass)];
            confidenceSum += bestScore;
            confidenceCount += 1;
        }
        previousClass = bestClass;
    }

    api->ReleaseTensorTypeAndShapeInfo(tensorInfo);
    api->ReleaseValue(outputValue);

    if (confidence) {
        *confidence = confidenceCount > 0
            ? static_cast<float>(confidenceSum / confidenceCount)
            : 0.0f;
    }
    return strdup(text.c_str());
}

extern "C" void ocr_rec_free_string(char *string) {
    free(string);
}

extern "C" void ocr_rec_destroy(OCRRecHandle *handle) {
    if (!handle) {
        return;
    }
    if (handle->session && handle->api) {
        handle->api->ReleaseSession(handle->session);
    }
    if (handle->memoryInfo && handle->api) {
        handle->api->ReleaseMemoryInfo(handle->memoryInfo);
    }
    if (handle->env && handle->api) {
        handle->api->ReleaseEnv(handle->env);
    }
    if (handle->runtimeHandle) {
        dlclose(handle->runtimeHandle);
    }
    delete handle;
}
