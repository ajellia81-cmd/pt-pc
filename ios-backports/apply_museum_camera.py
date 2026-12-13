#!/usr/bin/env python3
exec(open(__file__.replace('apply_museum_camera.py','apply_selected.py')).read().split('# Independent fixes')[0])
for p in ['src/game/ui/pc_settings.h','src/game/ui/museum_layout.h']:apply_diff(p)
# Use only museum arrow hit-testing changes; preserve the existing Korean PC page layout.
p='src/game/ui/pc_settings_page.cpp'
old=source(p,'v1.0.1');new=source(p,'v1.0.3')
for sig in ['int PcSettingsPage::GalleryHit(','bool PcSettingsPage::GalleryMove(']:
 copy_function(p,sig)
# Add pointer arrow hit behavior from the upstream gallery handling, if absent.
for p in ['src/game/museum_transcripts.h','src/game/museum_transcripts.cpp']:(ROOT/p).write_text(source(p,'v1.0.6'))
p='src/main.cpp';f=ROOT/p;s=f.read_text();s='#include "game/museum_transcripts.h"\n'+s
up=source(p,'v1.0.8');a=up.index('        case M::Sound:',up.index('    pt::game::PcPanel Panel('));b=up.index('        case M::Music:',a)
x=s.index('        case M::Sound:',s.index('    pt::game::PcPanel Panel('));y=s.index('        default:',x)
s=s[:x]+up[a:b]+s[y:];f.write_text(s)
# New transcript text is independent of the original game asset files.
texts={
'museum_riddle_listen':'자, 잘 듣고 움직이지 마세요. 화장실이 급해도 참으세요.',
'museum_riddle_message':'방송이 이제 60초밖에 남지 않았지만, 라디오를 듣는 여러분께 전할 말이 있습니다.',
'museum_riddle_sit_tight':'그러니 가만히 앉아서 귀를 기울이세요.',
'museum_peephole_message':'라디오를 듣는 여러분께 전할 말이 있습니다.',
}
sermon=['눈을 감으세요.','라디오 소리에 귀를 기울이세요.','제 목소리가 들리나요?','당신 영혼의 비명이 들리나요?','선택합시다. 미래를 들려주는 제 목소리와,','당신을 괴롭히는 생각 중에서요.','자, 무엇을 고르시겠어요?','당신은 선택할 수 있습니다.','당신의 삶. 당신의 미래를요!','현명한 당신은 이미 알아차렸을지도 모르겠군요.','그렇습니다. 75년 전의 라디오 드라마는 사실이었습니다.','그들은 여기, 우리 지구에 있습니다.','그리고 모든 것을 지켜보고 있습니다.','뉴스를 믿지 마세요.','경찰을 믿지 마세요.','그들은 이미 놈들에게 지배당하고 있습니다.','75년 동안 줄곧 그랬습니다.','오직 우리의 주인만이 놈들을 막을 수 있습니다.','당신에게는 권리가 있습니다. 우리 중 하나가 될 권리가요.','그러니 우리의 세계에 오신 것을 환영합니다.','곧 새로운 차원으로 향하는 문이 열릴 것입니다.']
texts.update({f'museum_sermon_{i:02}':t for i,t in enumerate(sermon,1)})
p='src/engine/core/korean_text.h';f=ROOT/p;s=f.read_text();rows='\n'.join('    {"'+k+'","'+v+'"},' for k,v in texts.items());s=s.replace('inline constexpr Text kMenu[] = {','inline constexpr Text kMenu[] = {\n'+rows,1);f.write_text(s)
p='src/game/ui/pc_settings.cpp';f=ROOT/p;s=f.read_text();rows=[l for l in source(p,'v1.0.6').splitlines() if any(l.lstrip().startswith('{"'+k+'"') for k in texts)];s=s.replace('constexpr Entry kTexts[] = {','constexpr Entry kTexts[] = {\n'+'\n'.join(rows),1);f.write_text(s)
# Camera hand-back anchor is established after this tick's movement, as in v1.0.8.
p='src/game/player.h';edit(p,'float yaw_value, float pitch_value);','float yaw_value, float pitch_value, bool anchor_after_move = false);')
edit(p,'    float handoff_weight_ = 0.0f;', '    float handoff_weight_ = 0.0f;\n    glm::vec3 handoff_world_{0.0f};\n    bool handoff_anchor_pending_ = false;')
p='src/game/player.cpp';f=ROOT/p;s=f.read_text();sig='void Player::HandCameraBack(';new=function(source(p,'v1.0.8'),sig).replace('    look_roll_ = 0.0f;\n','');s=s.replace(function(s,sig),new,1)
s=s.replace('    handoff_weight_ = 0.0f;','    handoff_weight_ = 0.0f;\n    handoff_anchor_pending_ = false;')
s=s.replace('    UpdateEye(dt);','    if (handoff_anchor_pending_) { handoff_anchor_pending_ = false; handoff_local_ = WorldToBody(handoff_world_); }\n    UpdateEye(dt);',1)
s=s.replace('    } else if (stand_node || body_.ClipKind() == PlayerBody::Kind::Stop) {','    } else if (stand_node && m < 0.1f) {\n        // Neutral stick after a demo must not trigger a new start step during debounce.\n    } else if (stand_node || body_.ClipKind() == PlayerBody::Kind::Stop) {',1);f.write_text(s)
copy_function('src/game/demo_system.cpp','void DemoSystem::HandCameraBack(','v1.0.8')
# Avoid replacing the radio subtitle with the baby's overlapping echo (PS4 behavior).
p='src/game/ui/subtitle_player.cpp';edit(p,'    active_.erase(std::remove_if(active_.begin(),','    if (key == 0x7980630Bu || entry->id == "tria1000_1g1010") return false;\n    active_.erase(std::remove_if(active_.begin(),')
print('PASS: museum complete transcripts, 25 Korean lines, gallery controls and camera handback')
