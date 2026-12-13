#!/usr/bin/env python3
exec(open(__file__.replace('apply_integration.py','apply_selected.py')).read().split('# Independent fixes')[0])
apply_diff('src/game/trap_system.h')
(ROOT/'src/engine/render/free_camera.h').write_text(source('src/engine/render/free_camera.h'))
# The museum still loads the user's original FMDL files; glTF mod support is outside this change.
p='src/game/ui/archive_view.cpp';edit(p,'#include "engine/assets/gltf_model.h"\n','')
edit(p,'    if (!LoadModelFile(assets.Files(), model, fmdl) || fmdl.mesh.vertices.empty()) {','    const auto bytes = assets.Files().ReadFile(model);\n    if (!bytes || !LoadFmdl(*bytes, model, fmdl) || fmdl.mesh.vertices.empty()) {')
p='src/main.cpp';edit(p,'            if (!theater) last_scene_time = game.Time();','            if (theater) theater->theater->ApplyModelLighting(lighting);\n            if (!theater) last_scene_time = game.Time();')
# Same early light rejection as upstream: defer normal/material sampling until a light reaches the pixel.
p='shaders/light_main.glsl';f=ROOT/p;s=f.read_text();s=s.replace('#include "common.glsl"','#include "common.glsl"\n#define PT_LIGHT_GBUFFER_LATE 1',1)
a=s.index('    vec4 g_normal =');b=s.index('    vec3 diffuse;',a);late=s[a:b];s=s[:a]+s[b:];f.write_text(s)
p='shaders/lighting.glsl';f=ROOT/p;s=f.read_text();s=s.replace('    float shadow = 1.0;','#ifdef PT_LIGHT_GBUFFER_LATE\n    ivec2 pixel = ivec2(frag);\n'+late+'#endif\n    float shadow = 1.0;',1);f.write_text(s)
print('PASS: integrated museum lighting, free camera, trap declarations and late G-buffer light sampling')
