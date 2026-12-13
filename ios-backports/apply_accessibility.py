#!/usr/bin/env python3
exec(open(__file__.replace('apply_accessibility.py','apply_selected.py')).read().split('# Independent fixes')[0])
for p in ['src/game/sound_captions.h','src/game/sound_captions.cpp']:(ROOT/p).write_text(source(p,'v1.0.4'))
edit('src/game/game.h','#include "game/screen_effects.h"','#include "game/screen_effects.h"\n#include "game/sound_captions.h"')
edit('src/game/game.h','    ScreenEffects& Effects()', '    SoundCaptions sound_captions;\n    ScreenEffects& Effects()')
edit('src/game/game.cpp','void Game::ClearPendingSubtitles() {','void Game::ClearPendingSubtitles() {\n    sound_captions.Clear();')
edit('src/game/game.cpp','void Game::Update(float dt, const InputState& pad_input) {','void Game::Update(float dt, const InputState& pad_input) {\n    if (!Paused()) sound_captions.Update(dt, GetCamera().position, GetCamera().Forward());')
edit('src/game/game_sound.cpp','    NoteArchiveEvent(name);','''    NoteArchiveEvent(name);
    for (const auto& rule : SoundCaptions::Rules()) if (rule.name && name == rule.name) {
        game_.sound_captions.Post(rule.event, position ? std::optional<glm::vec3>(*position) : std::nullopt); break;
    }''')
edit('src/game/game_sound.cpp','    return system_.PostEventId(id, position ?', '    game_.sound_captions.Post(id, position ? std::optional<glm::vec3>(*position) : std::nullopt);\n    return system_.PostEventId(id, position ?')
edit('src/game/ui/game_ui.h','    void DrawSubtitle(', '    std::vector<std::string> sound_caption_lines_;\n    void DrawSoundCaptions(ui::UiBatch& batch, const UiCanvas& canvas);\n    void DrawSubtitle(')
edit('src/game/ui/game_ui.cpp','    language_ = std::clamp(game.Options().subtitle_language,', '''    sound_caption_lines_.clear();
    if (!game.Paused()) for (const auto& line : game.sound_captions.Lines())
        sound_caption_lines_.push_back(std::string(PcText(line.rule->key, game.Options().subtitle_language)));
    language_ = std::clamp(game.Options().subtitle_language,''')
edit('src/game/ui/game_ui.cpp','void GameUi::DrawSubtitle(','''void GameUi::DrawSoundCaptions(ui::UiBatch& batch, const UiCanvas& canvas) {
    UiFont* font = assets_.Font(UiFontType::PcSystem, language_);
    if (!font) return;
    float y = UiCanvas::kHeight - 160.0f;
    for (const auto& text : sound_caption_lines_) {
        ui::TextStyle style; style.font = &font->font; style.font_width = style.font_height = 20.0f;
        auto layout = ui::LayoutText(text, style, UiCanvas::kWidth * 0.8f);
        ui::PlaceText(layout, {UiCanvas::kWidth * .1f, y}, {UiCanvas::kWidth * .9f, y + 34},
                      ui::TextAlign::Center, ui::TextAlign::Center, ui::TextAlign::Center, true);
        DrawText(batch, canvas, *font, layout, glm::vec4(1.0f), ui::UiBlend::Alpha, ui::UiShade::Border);
        y -= 36;
    }
}

void GameUi::DrawSubtitle(''')
edit('src/game/ui/game_ui.cpp','    layers.push_back({strong_subtitles_ ?', '    layers.push_back({kSubtitlePriority, [&] { DrawSoundCaptions(batch, canvas); }});\n    layers.push_back({strong_subtitles_ ?')
p='src/engine/platform/settings.h'
edit(p,'        bool rumble = true;', '        bool rumble = true;\n        float gamepad_sensitivity = 1.0f;')
edit(p,'        float volume = 1.0f;', '        float volume = 1.0f;\n        bool sound_captions = false;')
edit(p,'        int letterbox = 0;', '        int letterbox = 0;\n        bool fps_counter = false;')
p='src/engine/platform/settings.cpp'
edit(p,'    Read(v, "voice.key", out.voice.key);','''    Read(v, "voice.key", out.voice.key);
    Read(v, "audio.sound_captions", out.audio.sound_captions);
    Read(v, "display.fps_counter", out.display.fps_counter);
    Read(v, "input.gamepad_sensitivity", out.input.gamepad_sensitivity);
    out.input.gamepad_sensitivity = std::clamp(out.input.gamepad_sensitivity, 0.1f, 5.0f);''')
for section,key,field in [('input','gamepad_sensitivity','input.gamepad_sensitivity'),('audio','sound_captions','audio.sound_captions'),('display','fps_counter','display.fps_counter')]:
 edit(p,'         << "['+section+']\\n"','         << "['+section+']\\n"\n         << "'+key+' = " << s.'+field+' << "\\n"')
p='src/main.cpp'
edit(p,'        kFrameLimit,','        kFrameLimit, kSoundCaptions, kFpsCounter, kMicButton, kPadSensitivity,')
edit(p,'        sound.rows.push_back(std::move(microphone_test));','''        sound.rows.push_back(std::move(microphone_test));
        sound.rows.push_back(Row(kMicButton, "pc_microphone_trigger_assign", OffOn(), s.voice.key.empty() ? 0 : 1, "pc_note_microphone_trigger"));
        sound.rows.push_back(Row(kSoundCaptions, "pc_sound_captions", OffOn(), s.audio.sound_captions, "pc_note_sound_captions"));''')
edit(p,'        controls.rows.push_back(Row(kVibration,','''        controls.rows.push_back(Row(kFpsCounter, "pc_fps_counter", OffOn(), s.display.fps_counter, "pc_note_fps_counter"));
        controls.rows.push_back(Row(kPadSensitivity, "pc_gamepad_sensitivity", {"0.5", "1.0", "1.5", "2.0", "2.5", "3.0"}, std::clamp(int(s.input.gamepad_sensitivity * 2) - 1, 0, 5), "pc_note_gamepad_sensitivity"));
        controls.rows.push_back(Row(kVibration,''')
edit(p,'        case kVolume:','''        case kSoundCaptions: s.audio.sound_captions = value != 0; break;
        case kFpsCounter: s.display.fps_counter = value != 0; break;
        case kMicButton: s.voice.key = value ? "J" : ""; break;
        case kPadSensitivity: s.input.gamepad_sensitivity = 0.5f * (std::clamp(value, 0, 5) + 1); break;
        case kVolume:''')
edit(p,'    const SDL_Scancode voice_key =','    SDL_Scancode voice_key =')
edit(p,'    bool voice_key_down = false;', '    bool voice_key_down = false;\n    bool voice_triggers_down = false;')
edit(p,'        if (app.window && voice_key != SDL_SCANCODE_UNKNOWN) {','''        game.GetPlayer().gamepad_sensitivity = app.settings.input.gamepad_sensitivity;
        game.sound_captions.SetEnabled(app.settings.audio.sound_captions);
        voice_key = app.settings.voice.key.empty() ? SDL_SCANCODE_UNKNOWN : SDL_GetScancodeFromName(app.settings.voice.key.c_str());
        const bool both_voice_triggers = (polled.raw_held & (pt::kRawL2 | pt::kRawR2)) == (pt::kRawL2 | pt::kRawR2);
        if (voice_key != SDL_SCANCODE_UNKNOWN && both_voice_triggers && !voice_triggers_down && game.VoiceListening() && !game.Paused() && !app.microphone_test)
            game.OnVoiceKeyword("jack");
        voice_triggers_down = both_voice_triggers;
        if (app.window && voice_key != SDL_SCANCODE_UNKNOWN) {''')
edit(p,'            ImGui::Render();\n        }\n        if (photo_mode) {','''            if (app.settings.display.fps_counter) {
                const auto size = ImGui::GetIO().DisplaySize;
                const auto text = std::format("{:.0f} FPS", ImGui::GetIO().Framerate);
                ImGui::GetForegroundDrawList()->AddText(ImVec2(std::max(0.0f, size.x - 125.0f), 15), IM_COL32_WHITE, text.c_str());
            }
            ImGui::Render();
        }
        if (photo_mode) {''')
edit('src/game/player.h','    void DemoWarp(', '    float gamepad_sensitivity = 1.0f;\n    void DemoWarp(')
for axis in ['x','y']:
 edit('src/game/player.cpp',f'PadAxis(input.right_stick.{axis});',f'PadAxis(input.right_stick.{axis}) * gamepad_sensitivity;')
# English fallbacks and all reviewed Korean entries; retain the previous font/atlas routing.
p='src/game/ui/pc_settings.cpp';s=(ROOT/p).read_text();up=source(p,'v1.0.6')
keys=['pc_sound_captions','pc_note_sound_captions','pc_fps_counter','pc_note_fps_counter','pc_microphone_trigger_assign','pc_note_microphone_trigger','pc_gamepad_sensitivity','pc_note_gamepad_sensitivity']
rows=[l for l in up.splitlines() if l.lstrip().startswith('{"pc_cap_') or any(l.lstrip().startswith('{"'+k+'"') for k in keys)]
assert len(rows)>20
s=s.replace('constexpr Entry kTexts[] = {','constexpr Entry kTexts[] = {\n'+'\n'.join(rows),1);(ROOT/p).write_text(s)
print('PASS: opt-in sound captions, FPS, microphone triggers and saved controller sensitivity')
