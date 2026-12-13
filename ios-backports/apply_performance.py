#!/usr/bin/env python3
exec(open(__file__.replace('apply_performance.py','apply_selected.py')).read().split('# Independent fixes')[0])
# Keep ownership for stage models. Dynamic actor/UI models remain pinned.
p='src/engine/render/model_cache.h';edit(p,'    bool skinned = false;','    bool skinned = false;\n    uint32_t stage_refs = 0;\n    bool pinned = false;')
edit(p,'    void Clear();','''    void Clear();
    class StageScope {
    public:
        explicit StageScope(ModelCache& c) : cache(c) { ++cache.stage_scope_; }
        ~StageScope() { --cache.stage_scope_; }
        StageScope(const StageScope&) = delete;
    private: ModelCache& cache;
    };
    void AddStageRef(const std::string& path);
    void ReleaseStageRef(const std::string& path);
    void ReleaseUnused();''')
edit(p,'    uint32_t loaded_ = 0;','    int stage_scope_ = 0;\n    uint32_t loaded_ = 0;')
p='src/engine/render/model_cache.cpp';edit(p,'    if (it != entries_.end()) {\n        return it->second.mesh','    if (it != entries_.end()) {\n        if (stage_scope_ == 0) it->second.pinned = true;\n        return it->second.mesh')
edit(p,'    ModelEntry entry;\n    FmdlModel read;','    ModelEntry entry;\n    entry.pinned = stage_scope_ == 0 || keep || transform;\n    FmdlModel read;')
new='\n'.join(function(source(p,'v1.0.4'),sig) for sig in ['void ModelCache::AddStageRef(','void ModelCache::ReleaseStageRef('])
edit(p,'void ModelCache::Clear()',new+'''
void ModelCache::ReleaseUnused() {
    scene_.WaitIdle();
    uint32_t released = 0;
    for (auto it = entries_.begin(); it != entries_.end();) {
        auto& e = it->second;
        if (e.pinned || e.stage_refs) { ++it; continue; }
        if (e.mesh) scene_.Destroy(*e.mesh);
        it = entries_.erase(it); ++released;
    }
    LogInfo("iOS ending: released {} unused stage meshes; shared textures retained", released);
}

void ModelCache::Clear()''')
edit('src/engine/render/scene_renderer.h','    bool Init(', '    void WaitIdle();\n    bool Init(')
edit('src/engine/render/scene_renderer.cpp','bool SceneRenderer::Init(', 'void SceneRenderer::WaitIdle() { vkDeviceWaitIdle(device_); }\n\nbool SceneRenderer::Init(')
edit('src/game/stage_manager.h','    std::vector<CollisionPiece> collision;', '    std::vector<CollisionPiece> collision;\n    std::vector<std::string> model_refs;')
edit('src/game/stage_manager.cpp','    double models_ms = 0.0;','    const ModelCache::StageScope stage_models(models_);\n    double models_ms = 0.0;')
edit('src/game/stage_manager.cpp','            const auto model_done = clock::now();','            if (model) { models_.AddStageRef(placement.model_file); stage->model_refs.push_back(placement.model_file); }\n            const auto model_done = clock::now();')
edit('src/game/stage_manager.cpp','    stage.reset();\n    MarkVisualsDirty();','    for (const auto& path : stage->model_refs) models_.ReleaseStageRef(path);\n    stage.reset();\n    MarkVisualsDirty();')
edit('src/game/game.h','    void EnableGamePlus();','    void EnableGamePlus();\n    void ReleaseUnusedAssets();')
edit('src/game/game.cpp','void Game::EnableGamePlus()','''void Game::ReleaseUnusedAssets() {
    if (tub_lisa_mesh_) {
        stages_.ForEachStage([&](Stage& stage) {
            std::erase_if(stage.draws, [&](const Stage::Draw& d) { return d.entity == nullptr && d.mesh == tub_lisa_mesh_; });
        });
        stages_.MarkVisualsDirty();
        tub_lisa_mesh_ = nullptr;
    }
    models_.ReleaseUnused();
}

void Game::EnableGamePlus()''')
edit('src/game/game_controller.cpp','    case 25:\n        g.Scripts()', '    case 25:\n        g.ReleaseUnusedAssets();\n        g.Scripts()')
# Particle blend/culling permutations are prepared on the loading screen.
p='src/engine/render/vfx_pass.cpp';f=ROOT/p;s=f.read_text();a=s.index('bool VfxPass::Init(');b=s.index('\n}',a);c=s.rfind('    return true;',a,b)
s=s[:c]+'''    for (uint8_t blend = 0; blend <= static_cast<uint8_t>(vfx::BlendMode::Opaque); ++blend) {
        for (bool cull : {false, true}) {
            if (!Pipeline({VK_FORMAT_R16G16B16A16_SFLOAT, VK_FORMAT_D32_SFLOAT, blend, true, cull, false})) return false;
            const auto mode = static_cast<vfx::BlendMode>(blend);
            if (mode == vfx::BlendMode::Alpha || mode == vfx::BlendMode::Add || mode == vfx::BlendMode::Sub)
                if (!Pipeline({VK_FORMAT_R16G16B16A16_SFLOAT, VK_FORMAT_D32_SFLOAT, blend, true, cull, true})) return false;
            if (!Pipeline({VK_FORMAT_R16G16B16A16_SFLOAT, VK_FORMAT_UNDEFINED, blend, false, cull, false})) return false;
        }
    }
    LogInfo("iOS: particle pipelines warmed before gameplay");
'''+s[c:];f.write_text(s)
# Source-only v1.0.3 museum camera, lighting, transcript layout and navigation groundwork.
for p in ['src/game/archive.cpp','src/game/archive.h','src/game/archive_model_camera.h','src/game/archive_theater.cpp','src/game/archive_theater.h','src/game/ui/archive_view.cpp','src/game/ui/archive_view.h']:
 apply_diff(p)
print('PASS: ownership-safe ending mesh release, particle warmup and museum backports')
