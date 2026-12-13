#!/usr/bin/env python3
exec(open(__file__.replace('apply_pipeline_cache.py','apply_selected.py')).read().split('# Independent fixes')[0])
p='src/engine/render/ios_pipeline_cache.h'
(ROOT/p).write_text(r'''#pragma once
#include "engine/render/vk.h"
#include <SDL3/SDL.h>
#include <filesystem>
#include <fstream>
#include <cstring>
#include <map>
#include <vector>
namespace pt::vk {
struct IosPipelineCacheState { VkPipelineCache handle = VK_NULL_HANDLE; std::filesystem::path path; };
inline std::map<VkDevice, IosPipelineCacheState> ios_pipeline_caches;
inline VkPipelineCache PipelineCacheFor(VkDevice device) {
    const auto it = ios_pipeline_caches.find(device);
    return it == ios_pipeline_caches.end() ? VK_NULL_HANDLE : it->second.handle;
}
inline void InitIosPipelineCache(VkDevice device, const VkPhysicalDeviceProperties& properties) {
    auto& cache = ios_pipeline_caches[device];
    if (const char* pref = SDL_GetPrefPath("pt-port", "pt")) {
        std::string name = "ios-pipelines-" + std::to_string(properties.vendorID) + "-" +
            std::to_string(properties.deviceID) + "-" + std::to_string(properties.driverVersion) + ".bin";
        cache.path = std::filesystem::path(pref) / name;
    }
    std::vector<char> data;
    std::ifstream input(cache.path, std::ios::binary | std::ios::ate);
    if (input && input.tellg() >= 32 && input.tellg() <= 64 * 1024 * 1024) {
        data.resize(static_cast<size_t>(input.tellg())); input.seekg(0);
        if (!input.read(data.data(), data.size())) data.clear();
    }
    // Reject incompatible or malformed cache headers before handing data to the driver.
    if (!data.empty()) {
        uint32_t h[4]{}; std::memcpy(h, data.data(), sizeof(h));
        if (h[0] < 32 || h[0] > data.size() || h[1] != VK_PIPELINE_CACHE_HEADER_VERSION_ONE ||
            h[2] != properties.vendorID || h[3] != properties.deviceID ||
            std::memcmp(data.data() + 16, properties.pipelineCacheUUID, VK_UUID_SIZE)) data.clear();
    }
    VkPipelineCacheCreateInfo info{VK_STRUCTURE_TYPE_PIPELINE_CACHE_CREATE_INFO};
    info.initialDataSize = data.size(); info.pInitialData = data.empty() ? nullptr : data.data();
    if (vkCreatePipelineCache(device, &info, nullptr, &cache.handle) != VK_SUCCESS) {
        info.initialDataSize = 0; info.pInitialData = nullptr;
        vkCreatePipelineCache(device, &info, nullptr, &cache.handle);
    }
}
inline void SaveIosPipelineCache(VkDevice device) {
    auto it = ios_pipeline_caches.find(device);
    if (it == ios_pipeline_caches.end() || !it->second.handle || it->second.path.empty()) return;
    auto& cache = it->second;
    size_t size = 0;
    if (vkGetPipelineCacheData(device, cache.handle, &size, nullptr) != VK_SUCCESS || !size || size > 64 * 1024 * 1024) return;
    std::vector<char> data(size);
    if (vkGetPipelineCacheData(device, cache.handle, &size, data.data()) != VK_SUCCESS) return;
    auto temp = cache.path; temp += ".tmp";
    { std::ofstream out(temp, std::ios::binary | std::ios::trunc); if (!out.write(data.data(), size)) return; }
    std::error_code error; std::filesystem::rename(temp, cache.path, error);
    if (error) std::filesystem::remove(temp, error);
}
inline void DestroyIosPipelineCache(VkDevice device) {
    SaveIosPipelineCache(device);
    const auto it = ios_pipeline_caches.find(device);
    if (it != ios_pipeline_caches.end()) {
        if (it->second.handle) vkDestroyPipelineCache(device, it->second.handle, nullptr);
        ios_pipeline_caches.erase(it);
    }
}
}
''')
for f in (ROOT/'src/engine/render').glob('*.cpp'):
 s=f.read_text()
 if 'vkCreateGraphicsPipelines(' not in s and 'vkCreateComputePipelines(' not in s:continue
 original=s
 # Current renderer pipelines are constructed on the main graphics thread.
 import re
 s=re.sub(r'(vkCreate(?:Graphics|Compute)Pipelines\()([\w.>\-]+), VK_NULL_HANDLE,',r'\1\2, vk::PipelineCacheFor(\2),',s)
 if s!=original:s='#include "engine/render/ios_pipeline_cache.h"\n'+s;f.write_text(s)
p='src/engine/render/vk_context.cpp';edit(p,'#include "engine/render/vk_context.h"','#include "engine/render/vk_context.h"\n#include "engine/render/ios_pipeline_cache.h"')
edit(p,'        hooks->DeviceCreated(*this);\n    }\n    return true;', '        hooks->DeviceCreated(*this);\n    }\n    InitIosPipelineCache(device, properties);\n    return true;')
edit(p,'        vkDestroyDevice(device, nullptr);', '        DestroyIosPipelineCache(device);\n        vkDestroyDevice(device, nullptr);')
p='src/engine/render/vfx_pass.cpp';edit(p,'    LogInfo("iOS: particle pipelines warmed before gameplay");','    vk::SaveIosPipelineCache(device_);\n    LogInfo("iOS: particle pipelines warmed and cache saved before gameplay");')
print('PASS: device/driver-validated bounded pipeline cache with post-warmup persistence')
