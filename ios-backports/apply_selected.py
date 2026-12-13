#!/usr/bin/env python3
"""Apply reviewed, source-only backports after the verified iPhone configuration.
Upstream functions retain their original license. See PROGRESS.md for scope.
"""
from pathlib import Path
import subprocess,sys
ROOT=Path(sys.argv[1]); UPSTREAM=Path(sys.argv[2])
def source(path,tag='v1.0.3'):
 return subprocess.check_output(['git','show',f'{tag}:{path}'],cwd=UPSTREAM,text=True)
def edit(path,old,new):
 p=ROOT/path;s=p.read_text();assert s.count(old)==1,(path,old[:80],s.count(old));p.write_text(s.replace(old,new,1))
def function(s,signature):
 a=s.index(signature);return s[a:s.index('\n}',a)+2]
def copy_function(path,signature,tag='v1.0.3'):
 p=ROOT/path;s=p.read_text();p.write_text(s.replace(function(s,signature),function(source(path,tag),signature),1))
def apply_diff(path,tag='v1.0.3'):
 diff=subprocess.check_output(['git','diff','v1.0.1..'+tag,'--',path],cwd=UPSTREAM,text=True)
 subprocess.run(['git','apply','--3way','-'],cwd=ROOT,input=diff,text=True,check=True)
# Independent fixes from original v1.0.2/v1.0.3. Do not pull newer menus/modes/backend architecture.
for p in ['src/game/nazo.cpp','src/game/nazo.h','src/game/game_objects.cpp','src/game/floor_level.cpp','src/game/trap_system.cpp']:
 apply_diff(p)
edit('src/game/game.cpp','kStreetSceneryFrame = 5760.0','kStreetSceneryFrame = 2900.0')
for sig in ['bool Game::InViewNdc(','uint32_t Game::SurfaceMaterial(']:copy_function('src/game/game.cpp',sig,'v1.0.8')
p='src/game/game.cpp';f=ROOT/p;s=f.read_text();s=s.replace('if (index >= 9) nazo_.ForceClear(NazoId::XMark);','if (index >= BrowseIndexOf("f070", 1)) nazo_.ForceClear(NazoId::XMark);').replace('if (browse_loop_ >= 9) nazo_.ForceClear(NazoId::XMark);','if (browse_loop_ >= BrowseIndexOf("f070", 1)) nazo_.ForceClear(NazoId::XMark);');s=s.replace('    browse_waiting_entry_ = false;\n    browse_arrived_ = true;','    nazo_.DeactivateUnset();\n    browse_waiting_entry_ = false;\n    browse_arrived_ = true;',1);f.write_text(s)
# Persist finish immediately, before the player can quit from credits/street walk.
edit('src/game/game_controller.cpp','        game_.EnableGamePlus();\n    }\n    if (current_ == 28)', '        game_.EnableGamePlus();\n        game_.RequestSave();\n    }\n    if (current_ == 28)')
# Keep standing/idle state across scripted camera handback.
p='src/game/player.cpp';edit(p,'void Player::Warp(',function(source(p,'v1.0.8'),'void Player::DemoWarp(')+'\n\nvoid Player::Warp(')
edit('src/game/player.h','    void Warp(', '    void DemoWarp(const glm::vec3& position, float fox_yaw);\n    void Warp(')
p='src/game/demo_system.cpp';f=ROOT/p;s=f.read_text().replace('game_.GetPlayer().Warp(position, FoxYawOf(rotation));','game_.GetPlayer().DemoWarp(position, FoxYawOf(rotation));');f.write_text(s)
# PS4-style fixed 32x32 shifted logarithmic luminance meter, independent of render resolution.
(ROOT/'shaders/luminance.comp').write_text(source('shaders/luminance.comp','v1.0.4'))
p='src/engine/render/scene_renderer.cpp';f=ROOT/p;s=f.read_text();s=s.replace('void SceneRenderer::ReadMeasurements(',function(source(p,'v1.0.4'),'float SceneRenderer::MeterLuminance(')+'\n\nvoid SceneRenderer::ReadMeasurements(',1)
a=s.index('    const glm::vec2* partial =',s.index('void SceneRenderer::ReadMeasurements'));b=s.index('    stats_.luminance = measured;',a)
s=s[:a]+'''    const float measured = MeterLuminance(static_cast<const glm::vec2*>(slot.luminance.mapped), slot.luminance_groups);
    slot.measured = false;
    if (measured < 0.0f) return;
'''+s[b:];s=s.replace('    ev_ += step;','    if (std::isfinite(step)) ev_ += step;',1);f.write_text(s)
edit('src/engine/render/scene_renderer.h','    void ReadMeasurements(', '    static float MeterLuminance(const glm::vec2* texels, uint32_t count);\n    void ReadMeasurements(')
p='src/engine/render/scene_frame.cpp';f=ROOT/p;s=f.read_text();s=s.replace('const uint32_t gx = (extent_.width + 31) / 32;\n    const uint32_t gy = (extent_.height + 31) / 32;','const uint32_t gx = 2;\n    const uint32_t gy = 2;',1).replace('slot.luminance_groups = gx * gy;','slot.luminance_groups = 32 * 32;',1)
a=s.index('    const glm::vec2* partial =',s.index('void SceneRenderer::SettleExposure'));b=s.index('    float ev = ev_;',a)
s=s[:a]+'''    const float measured = MeterLuminance(static_cast<const glm::vec2*>(slot.luminance.mapped), slot.luminance_groups);
    adaptation_valid_ = true;
    if (measured < 0.0f) return;
    const float raw = measured / std::max(exposure_, 1.0e-12f);
'''+s[b:];f.write_text(s)
print('PASS: selected gameplay, street lighting, finish persistence and exposure backports')
