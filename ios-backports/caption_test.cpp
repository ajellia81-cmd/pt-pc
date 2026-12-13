#include "game/sound_captions.h"
#include "engine/core/korean_text.h"
#include <cassert>
#include <iostream>
int main(){using pt::game::SoundCaptions;SoundCaptions c;c.Post(0xBA6F9BBE,{});assert(c.Lines().empty());c.SetEnabled(true);c.Post(0xBA6F9BBE,{});assert(c.Lines().size()==1);c.Update(1,{0,0,0},{0,0,-1});c.Post(0xBA6F9BBE,{});assert(c.Lines().size()==1 && c.Lines()[0].age==0);c.Update(5,{0,0,0},{0,0,-1});assert(c.Lines().empty());for(const auto&r:SoundCaptions::Rules()){assert(!pt::korean::Menu(r.key).empty());c.Post(r.event,{});assert(c.Lines().size()<=3);}c.SetEnabled(false);assert(c.Lines().empty());std::cout<<"PASS: captions disabled, duplicate refresh, expiry, three-line limit and Korean rule coverage\n";}
