#!/usr/bin/env python3
exec(open(__file__.replace('apply_uploads.py','apply_selected.py')).read().split('# Independent fixes')[0])
p='src/engine/render/vk_context.h'
edit(p,'    bool Upload(Buffer& dst,','''    void SubmitUpload(const std::function<void(VkCommandBuffer)>& record, Buffer& staging);
    void ReapUploads(bool wait = false);
    bool Upload(Buffer& dst,''')
edit(p,'    VkCommandPool upload_pool_','''    struct PendingUpload { VkCommandBuffer cmd; VkFence fence; Buffer staging; };
    std::vector<PendingUpload> pending_uploads_;
    VkDeviceSize pending_upload_bytes_ = 0;
    VkCommandPool upload_pool_''')
p='src/engine/render/vk_context.cpp'
edit(p,'            vkDestroyCommandPool(device, upload_pool_, nullptr);','            ReapUploads(true);\n            vkDestroyCommandPool(device, upload_pool_, nullptr);')
edit(p,'void Context::Submit(','''void Context::ReapUploads(bool wait) {
    for (auto it = pending_uploads_.begin(); it != pending_uploads_.end();) {
        const VkResult result = wait ? vkWaitForFences(device, 1, &it->fence, VK_TRUE, UINT64_MAX)
                                     : vkGetFenceStatus(device, it->fence);
        if (result == VK_NOT_READY) { ++it; continue; }
        CheckDeviceLost(result, "texture upload retirement");
        if (!Check(result, "texture upload retirement")) FatalError("Texture upload retirement failed", surface != VK_NULL_HANDLE);
        pending_upload_bytes_ -= it->staging.size;
        DestroyBuffer(it->staging);
        vkDestroyFence(device, it->fence, nullptr);
        vkFreeCommandBuffers(device, upload_pool_, 1, &it->cmd);
        it = pending_uploads_.erase(it);
    }
}

void Context::SubmitUpload(const std::function<void(VkCommandBuffer)>& record, Buffer& staging) {
    auto check = [&](VkResult result, const char* where) {
        CheckDeviceLost(result, where);
        if (!Check(result, where)) FatalError(where, surface != VK_NULL_HANDLE);
    };
    ReapUploads(false);
    if (pending_upload_bytes_ + staging.size > 64ull * 1024 * 1024) ReapUploads(true);
    PendingUpload pending{};
    VkCommandBufferAllocateInfo alloc{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
    alloc.commandPool = upload_pool_; alloc.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY; alloc.commandBufferCount = 1;
    check(vkAllocateCommandBuffers(device, &alloc, &pending.cmd), "texture upload command allocation");
    VkCommandBufferBeginInfo begin{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
    begin.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
    check(vkBeginCommandBuffer(pending.cmd, &begin), "texture upload begin");
    record(pending.cmd);
    check(vkEndCommandBuffer(pending.cmd), "texture upload end");
    VkCommandBufferSubmitInfo info{VK_STRUCTURE_TYPE_COMMAND_BUFFER_SUBMIT_INFO}; info.commandBuffer = pending.cmd;
    VkSubmitInfo2 submit{VK_STRUCTURE_TYPE_SUBMIT_INFO_2}; submit.commandBufferInfoCount = 1; submit.pCommandBufferInfos = &info;
    VkFenceCreateInfo fence{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
    check(vkCreateFence(device, &fence, nullptr, &pending.fence), "texture upload fence");
    // Same graphics queue: transfers and barriers precede subsequent draw submissions.
    check(vkQueueSubmit2(queue, 1, &submit, pending.fence), "asynchronous texture upload");
    pending.staging = staging; staging = {};
    pending_upload_bytes_ += pending.staging.size;
    pending_uploads_.push_back(pending);
}

void Context::Submit(''')
p='src/engine/render/texture_manager.cpp';f=ROOT/p;s=f.read_text();a=s.index('uint32_t TextureManager::Create(');b=s.index('\nuint32_t TextureManager::LoadFox',a);part=s[a:b]
assert 'ctx_->Submit([&](VkCommandBuffer cmd)' in part and '    });\n    ctx_->DestroyBuffer(staging);' in part
part=part.replace('ctx_->Submit([&](VkCommandBuffer cmd)','ctx_->SubmitUpload([&](VkCommandBuffer cmd)',1).replace('    });\n    ctx_->DestroyBuffer(staging);','    }, staging);',1);f.write_text(s[:a]+part+s[b:])
edit('src/engine/render/renderer.cpp','bool Renderer::BeginFrame(bool present) {','bool Renderer::BeginFrame(bool present) {\n    ctx_.ReapUploads(false);')
print('PASS: bounded, fence-owned texture upload retirement')
