from pathlib import Path
import subprocess,sys
root=Path(sys.argv[1]);s=(root/'src/game/game.cpp').read_text();a=s.index('void Game::PersistGamePlusFinish(');f=s[a:s.index('\n}',a)+2]
pre='''#include "game/save_data.h"
#include <optional>
#include <cassert>
#include <iostream>
using namespace pt::game;
template<class...T> void LogInfo(const char*,T&&...){}
struct Floor {std::string save="f120";void SetSaveFloorName(const char*p){save=p;}};
struct Store {bool enabled=true,ok=true;int writes=0;SaveFile last;bool Enabled(){return enabled;}bool Save(const SaveFile&f){last=f;++writes;return ok;}};
struct Game {bool browse_save_suppressed_=false;Floor floor_;decltype(SaveFile{}.options) options_;bool game_plus_=true;unsigned finishes_=2;std::optional<SaveProgress> saved_progress_;double time_=10,last_save_request_=0;int save_io_count_=0;bool save_io_loading_=true;Store save_store_;bool result=true;void OnSaveWritten(bool x){result=x;}void PersistGamePlusFinish();};
'''
post='''
int main(){Game g;g.options_.subtitle_language=12;g.PersistGamePlusFinish();assert(g.save_store_.writes==1 && g.saved_progress_->floor=="f000");assert(g.saved_progress_->game_plus && g.saved_progress_->finishes==2);assert(g.save_store_.last.options.subtitle_language==12);for(auto c:g.saved_progress_->cleared)assert(c==0);assert(g.saved_progress_->photo_word==0);g.browse_save_suppressed_=true;g.PersistGamePlusFinish();assert(g.save_store_.writes==1);g.browse_save_suppressed_=false;g.save_store_.ok=false;g.PersistGamePlusFinish();assert(!g.result);g.save_store_.enabled=false;g.PersistGamePlusFinish();assert(g.save_store_.writes==2);std::cout<<"PASS: actual finish-save method resets resume floor, preserves Korean options and finish count, respects browse suppression and write failure\\n";}
'''
Path('save_probe.cpp').write_text(pre+f+post)
subprocess.run(['clang++','-std=c++23','-I'+sys.argv[2],'-I'+str(root/'src'),'save_probe.cpp','-o','save_probe'],check=True)
subprocess.run(['./save_probe'],check=True)
