# `libagro_whisper.so`: whisper.cpp más el puente JNI de la segunda pasada.
#
# Derivado del CMakeLists del banco híbrido y del ejemplo Android de whisper.cpp
# (MIT). No lo invoca Gradle: lo invoca `tool/voice_local/build_whisper_libs.sh`,
# que obtiene whisper.cpp en el commit fijado y pasa su ruta en `WHISPER_SRC`.
# Sin esas librerías la app compila igual y el reconocimiento de voz queda
# «no disponible»; el formulario admite entrada manual.

cmake_minimum_required(VERSION 3.10)
project(agro_whisper C CXX)
set(CMAKE_CXX_STANDARD 17)

if (NOT DEFINED WHISPER_SRC)
    message(FATAL_ERROR "Falta -DWHISPER_SRC=<ruta a whisper.cpp>")
endif ()

file(READ "${WHISPER_SRC}/CMakeLists.txt" _whisper_root_cmake)
string(REGEX MATCH "project\(\"whisper\.cpp\" VERSION ([0-9]+\.[0-9]+\.[0-9]+)\)"
        _unused "${_whisper_root_cmake}")
set(WHISPER_UPSTREAM_VERSION ${CMAKE_MATCH_1})

add_library(agro_whisper SHARED
        ${CMAKE_CURRENT_SOURCE_DIR}/whisper_backend.cpp
        ${CMAKE_CURRENT_SOURCE_DIR}/whisper_jni.c)
target_compile_definitions(agro_whisper PUBLIC GGML_USE_CPU)
target_compile_definitions(agro_whisper PRIVATE WHISPER_VERSION="${WHISPER_UPSTREAM_VERSION}")
option(AGRO_EVAL_SHORT_CONTEXT "Scale the purchase encoder context in isolated voice evaluation" OFF)
if (AGRO_EVAL_SHORT_CONTEXT)
    target_compile_definitions(agro_whisper PRIVATE AGRO_EVAL_SHORT_CONTEXT)
endif ()
target_include_directories(agro_whisper PRIVATE
        ${WHISPER_SRC} ${WHISPER_SRC}/src ${WHISPER_SRC}/include
        ${WHISPER_SRC}/ggml/include ${WHISPER_SRC}/ggml/src ${WHISPER_SRC}/ggml/src/ggml-cpu)
target_compile_options(agro_whisper PRIVATE -O3 -fvisibility=hidden
        -fvisibility-inlines-hidden -ffunction-sections -fdata-sections)
target_link_options(agro_whisper PRIVATE -Wl,--gc-sections -Wl,-z,max-page-size=16384)

# Sin OpenMP: el NDK no empaqueta `libomp.so` y la carga fallaría en el teléfono
# (hallazgo del banco). ggml usa su propio pool de hilos.
set(GGML_OPENMP OFF CACHE BOOL "" FORCE)
include(FetchContent)
FetchContent_Declare(ggml SOURCE_DIR ${WHISPER_SRC}/ggml)
FetchContent_MakeAvailable(ggml)
if (GGML_VULKAN)
    target_compile_definitions(agro_whisper PRIVATE AGRO_VULKAN)
    # No enumerar el controlador de GPU cuando se pide CPU. ggml registraría
    # Vulkan en el primer acceso al registro, antes del guard persistente.
    get_target_property(_ggml_definitions ggml COMPILE_DEFINITIONS)
    list(REMOVE_ITEM _ggml_definitions GGML_USE_VULKAN)
    set_property(TARGET ggml PROPERTY COMPILE_DEFINITIONS "${_ggml_definitions}")
    if (TARGET SPIRV-Headers::SPIRV-Headers)
        target_link_libraries(ggml-vulkan PRIVATE SPIRV-Headers::SPIRV-Headers)
    elseif (DEFINED AGRO_SPIRV_INCLUDE)
        target_include_directories(ggml-vulkan PRIVATE "${AGRO_SPIRV_INCLUDE}")
    endif ()
    if (ANDROID)
        # Vulkan 1.1 no se puede enlazar directamente con el mínimo API 24.
        # Usa el mismo despachador por instancia que el resto del backend.
        set(_vk_source "${WHISPER_SRC}/ggml/src/ggml-vulkan/ggml-vulkan.cpp")
        file(READ "${_vk_source}" _vk_code)
        string(REGEX MATCHALL "[ ]vkGetPhysicalDeviceFeatures2\\(" _vk_calls "${_vk_code}")
        list(LENGTH _vk_calls _vk_call_count)
        if (NOT _vk_call_count EQUAL 3)
            message(FATAL_ERROR "Revisar la resolución dinámica de Vulkan en la revisión de ggml")
        endif ()
        string(REPLACE " vkGetPhysicalDeviceFeatures2(" " agro_vk_get_features2()(" _vk_code "${_vk_code}")
        string(REPLACE "#include <vulkan/vulkan.hpp>" [=[
#include <vulkan/vulkan.hpp>
#include <stdexcept>
static PFN_vkGetPhysicalDeviceFeatures2 agro_vk_get_features2() {
    auto fn = VULKAN_HPP_DEFAULT_DISPATCHER.vkGetPhysicalDeviceFeatures2;
    if (!fn) throw std::runtime_error("Vulkan 1.1 features2 unavailable");
    return fn;
}
]=] _vk_code "${_vk_code}")
        set(_vk_android_source "${CMAKE_CURRENT_BINARY_DIR}/agro-ggml-vulkan.cpp")
        file(CONFIGURE OUTPUT "${_vk_android_source}" CONTENT "${_vk_code}" @ONLY)
        get_target_property(_vk_sources ggml-vulkan SOURCES)
        list(REMOVE_ITEM _vk_sources ggml-vulkan.cpp)
        list(APPEND _vk_sources "${_vk_android_source}")
        set_property(TARGET ggml-vulkan PROPERTY SOURCES "${_vk_sources}")
    endif ()
endif ()

find_library(LOG_LIB log)
target_link_libraries(agro_whisper ${LOG_LIB} android ggml)
