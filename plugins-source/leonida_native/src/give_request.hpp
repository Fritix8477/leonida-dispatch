// The payload of "lp.give": "<seq> <ped, 32 hex> <item, hex> <fit> <qty> <inv|->", as a JSON string or plain.
#pragma once

#include <cstdint>
#include <cstdlib>
#include <sstream>
#include <string>

struct GiveRequest {
    double seq = 0.0;
    std::string ped;
    std::uint32_t item = 0u;
    std::string fit;
    std::uint32_t qty = 0u; // 0 = the item's own
    bool inventory = false;
};

inline bool parse_give(std::string text, GiveRequest& out)
{
    if (text.size() >= 2 && text.front() == '"') text = text.substr(1, text.size() - 2);
    std::istringstream in(text);
    std::string item, via;
    if (!(in >> out.seq >> out.ped >> item >> out.fit >> out.qty >> via)) return false;
    out.item = static_cast<std::uint32_t>(std::strtoul(item.c_str(), nullptr, 16));
    out.inventory = via == "inv";
    return out.ped.size() == 32 && out.item != 0u;
}
