// leonida_native: own native VISE plugin for Leonida Dispatch.
//
// Step 3 adds op \"call\" (any native by hash, see run_call). Step 2: give an item (weapon) to any ped. Luau cannot do this itself (the give native needs a script task
// token that only native code can fetch), so the Luau mod writes a command into its own storage file
//   scripts/.data/leonida_dispatch.json   key "native_cmd"
//   { "seq": 7, "op": "give", "ped": "<32 hex chars, V.hex of the 16-byte handle>", "item": "5875B5DC", "fit": "swap" }
// and this plugin picks it up (polls the file every ~100 ms, executes each new seq once).
// The result is visible in game state (HAS_PED_GOT_WEAPON) and in vise.log (lines "leonida_native: ...").
#include <vise.hpp>

#include <vise_game.hpp>

#include "give_request.hpp"
#include "scarlett.hpp"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <Windows.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <string>
#include <thread>
#include <vector>

namespace {

vise::Host g_host(nullptr);
vise_handle_t g_tick{};

// ---- logging -------------------------------------------------------------------------------------------

void logf(vise_log_level_t lvl, const char* fmt, ...)
{
    char buf[256];
    va_list ap;
    va_start(ap, fmt);
    std::vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    g_host.log(lvl, buf);
}

// ---- command file --------------------------------------------------------------------------------------

std::wstring g_cmd_path;
std::wstring g_bin_dir;
FILETIME g_last_write{};
ULONGLONG g_last_size = 0;
double g_poll_accum = 0.0;
bool g_seq_primed = false;
double g_last_seq = -1.0;

void resolve_paths()
{
    HMODULE self = nullptr;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            reinterpret_cast<LPCWSTR>(&resolve_paths), &self))
        return;
    wchar_t path[MAX_PATH * 2]{};
    const DWORD n = GetModuleFileNameW(self, path, static_cast<DWORD>(sizeof(path) / sizeof(path[0])));
    if (n == 0 || n >= sizeof(path) / sizeof(path[0])) return;
    std::wstring p(path, n);                         // ...\bin\plugins\leonida_native.asi
    for (int i = 0; i < 2; ++i) {                    // strip file name, then "plugins"
        const auto cut = p.find_last_of(L"\\/");
        if (cut == std::wstring::npos) return;
        p.resize(cut);
    }
    g_bin_dir = p;
    g_cmd_path = p + L"\\scripts\\.data\\leonida_dispatch.json";
}

bool read_file(const std::wstring& path, std::string& out)
{
    HANDLE h = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER sz{};
    bool ok = GetFileSizeEx(h, &sz) && sz.QuadPart >= 0 && sz.QuadPart <= (1 << 20);
    if (ok) {
        out.resize(static_cast<std::size_t>(sz.QuadPart));
        DWORD got = 0;
        ok = ReadFile(h, out.data(), static_cast<DWORD>(out.size()), &got, nullptr) != 0;
        if (ok) out.resize(got);
    }
    CloseHandle(h);
    return ok;
}

// Finds the flat JSON object after "key": and returns its text (between the braces), or empty.
std::string find_object(const std::string& json, const char* key)
{
    const std::string needle = std::string("\"") + key + "\"";
    const auto k = json.find(needle);
    if (k == std::string::npos) return {};
    const auto open = json.find('{', k + needle.size());
    if (open == std::string::npos) return {};
    const auto close = json.find('}', open);
    if (close == std::string::npos) return {};
    return json.substr(open + 1, close - open - 1);
}

// Raw value text of "key": inside an object body (string without quotes, or number token).
std::string field(const std::string& obj, const char* key)
{
    const std::string needle = std::string("\"") + key + "\"";
    auto k = obj.find(needle);
    if (k == std::string::npos) return {};
    k = obj.find(':', k + needle.size());
    if (k == std::string::npos) return {};
    ++k;
    while (k < obj.size() && (obj[k] == ' ' || obj[k] == '\t' || obj[k] == '\n' || obj[k] == '\r')) ++k;
    if (k >= obj.size()) return {};
    if (obj[k] == '"') {
        const auto e = obj.find('"', k + 1);
        return e == std::string::npos ? std::string{} : obj.substr(k + 1, e - k - 1);
    }
    std::size_t e = k;
    while (e < obj.size() && obj[e] != ',' && obj[e] != '}' && obj[e] != ' ' && obj[e] != '\n') ++e;
    return obj.substr(k, e - k);
}

bool unhex_handle(const std::string& s, vise::NativeHandle& out)
{
    if (s.size() != 32) return false;
    unsigned char b[16];
    for (int i = 0; i < 16; ++i) {
        char tmp[3] = {s[static_cast<std::size_t>(i) * 2], s[static_cast<std::size_t>(i) * 2 + 1], 0};
        char* end = nullptr;
        const long v = std::strtol(tmp, &end, 16);
        if (end != tmp + 2 || v < 0 || v > 255) return false;
        b[i] = static_cast<unsigned char>(v);
    }
    std::memcpy(&out.lo, b, 8);
    std::memcpy(&out.hi, b + 8, 8);
    return true;
}

// ---- give queue ----------------------------------------------------------------------------------------

struct Pending {
    double seq = 0.0;
    vise::NativeHandle ped{};
    std::uint32_t item = 0;
    ln::Fit fit = ln::Fit::SwapRemove;
    std::uint32_t quantity = 0xFFFFFFFFu; // "qty", consumables only
    ln::GiveTask task{};
    bool submitted = false;
    double waited = 0.0;
    bool inv = false; // give through the inventory (the script give refuses the item)
};

std::deque<Pending> g_queue;
constexpr std::size_t kMaxQueue = 32;
constexpr double kSubmitTimeoutSec = 5.0;

void queue_give(const Pending& p)
{
    if (g_queue.size() >= kMaxQueue) {
        logf(VISE_LOG_WARN, "leonida_native: give seq %.0f dropped (queue full)", p.seq);
        return;
    }
    logf(VISE_LOG_INFO, "leonida_native: give seq %.0f item %08X queued", p.seq, p.item);
    g_queue.push_back(p);
}

ln::Fit fit_of(const std::string& name)
{
    return name == "keep" ? ln::Fit::Keep : name == "drop" ? ln::Fit::SwapDrop : name == "store" ? ln::Fit::Store : ln::Fit::SwapRemove;
}

// ---- generic native call ----------------------------------------------------------------------------------
// {"seq":9,"op":"call","hash":"0x1234ABCD1234ABCD","args":"h:<32 hex> i:-1 u:7 f:1.5 b:1"}
// Arguments are separated by spaces, type letter first: h handle (32 hex chars), i int32, u uint32, f float,
// b bool, q uint64 (hex). No pointer/buffer arguments. The return value is logged ("call seq N ... ret 0x...").
// Same invoke_native path as the give native. Unverified natives can crash the game: the Luau side only sends
// what the user approved.
void run_call(const std::string& obj, double seq)
{
    const std::string hash_text = field(obj, "hash");
    const std::uint64_t hash = std::strtoull(hash_text.c_str(), nullptr, 16);
    if (hash == 0ull) {
        logf(VISE_LOG_WARN, "leonida_native: call seq %.0f: bad hash", seq);
        return;
    }
    vise::NativeCall nc{};
    const std::string args = field(obj, "args");
    std::size_t i = 0;
    int n = 0;
    while (i < args.size()) {
        while (i < args.size() && args[i] == ' ') ++i;
        if (i >= args.size()) break;
        std::size_t e = args.find(' ', i);
        if (e == std::string::npos) e = args.size();
        const std::string tok = args.substr(i, e - i);
        i = e;
        if (tok.size() < 3 || tok[1] != ':') {
            logf(VISE_LOG_WARN, "leonida_native: call seq %.0f: bad argument '%s'", seq, tok.c_str());
            return;
        }
        const std::string v = tok.substr(2);
        bool ok = true;
        switch (tok[0]) {
        case 'h': {
            vise::NativeHandle h{};
            ok = unhex_handle(v, h) && nc.push_handle(h);
            break;
        }
        case 'i': ok = nc.push_i32(static_cast<std::int32_t>(std::strtol(v.c_str(), nullptr, 10))); break;
        case 'u': ok = nc.push_u32(static_cast<std::uint32_t>(std::strtoul(v.c_str(), nullptr, 10))); break;
        case 'f': ok = nc.push_f32(static_cast<float>(std::atof(v.c_str()))); break;
        case 'b': ok = nc.push_bool(v == "1" || v == "true"); break;
        case 'q': ok = nc.push_u64(std::strtoull(v.c_str(), nullptr, 16)); break;
        default: ok = false; break;
        }
        if (!ok) {
            logf(VISE_LOG_WARN, "leonida_native: call seq %.0f: cannot use argument '%s'", seq, tok.c_str());
            return;
        }
        ++n;
    }
    const auto st = g_host.invoke_native(hash, nc);
    if (st != VISE_OK) {
        logf(VISE_LOG_WARN, "leonida_native: call seq %.0f hash %016llX failed (status %d)", seq,
             static_cast<unsigned long long>(hash), static_cast<int>(st));
        return;
    }
    logf(VISE_LOG_INFO, "leonida_native: call seq %.0f hash %016llX (%d args) ret 0x%llX", seq,
         static_cast<unsigned long long>(hash), n, static_cast<unsigned long long>(nc.return_u64()));
}

// ---- uniform with the player's own head --------------------------------------------------------------------
// {"seq":9,"op":"uniform","own":<collection>,"dst":<copy of the player>,"src":<copy of an officer>}
// saved 0: dst is a copy of an officer. His body parts (head, hair, ...) go out, the ones of "own" go in, and his clothes are
// written to .data/leonida_native_uniform_<sex>.txt. saved 1: dst is a copy of the player, his clothes go out and the saved
// ones go in (no officer needed). Nothing is put on here: the Luau side loads dst afterwards.
// Every item and the raw collection records go to .data/leonida_native_uniform_list.txt.
// Natives: MISC::_INSERT_OUTFIT_COLLECTION_ITEM "u32,u64->b", _REMOVE_OUTFIT_COLLECTION_ITEM "u32,u32->b" (as vise-menu).

constexpr std::uint64_t kRemoveOutfitItem = 0x015459341C6A1F83ULL;
constexpr std::uint64_t kInsertOutfitItem = 0x702229C7017811F7ULL;

std::string g_uniform_list; // every item of both outfits, written to a file (the log drops lines when many come at once)

std::wstring uniform_path(const wchar_t* name)
{
    const auto slash = g_cmd_path.find_last_of(L'\\');
    return slash == std::wstring::npos ? std::wstring{} : g_cmd_path.substr(0, slash + 1) + name;
}

bool insert_item(std::uint32_t coll, std::uint32_t item, std::uint32_t variant)
{
    vise::NativeCall nc{};
    if (!nc.push_u32(coll) || !nc.push_u64((static_cast<std::uint64_t>(variant) << 32u) | item)) return false;
    return g_host.invoke_native(kInsertOutfitItem, nc) == VISE_OK && (nc.return_u64() & 0xFFu) != 0u;
}

bool remove_item(std::uint32_t coll, std::uint32_t item)
{
    vise::NativeCall nc{};
    if (!nc.push_u32(coll) || !nc.push_u32(item)) return false;
    return g_host.invoke_native(kRemoveOutfitItem, nc) == VISE_OK && (nc.return_u64() & 0xFFu) != 0u;
}

void log_item(const char* who, const ln::OutfitItem& it, const char* name, const char* what)
{
    char tags[64]{};
    int at = 0;
    for (std::uint32_t i = 0u; i < it.tag_count && i < 4u; ++i)
        at += std::snprintf(tags + at, sizeof(tags) - static_cast<std::size_t>(at), " %08X", it.tags[i]);
    char line[200];
    std::snprintf(line, sizeof(line), "%s %08X:%08X slot %08X tags%s  %s -> %s\n", who, it.item, it.variant, it.slot, tags,
                  name[0] != 0 ? name : "?", what);
    g_uniform_list += line;
}

void write_text(const std::wstring& path, const std::string& text)
{
    HANDLE h = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return;
    DWORD put = 0;
    (void)WriteFile(h, text.data(), static_cast<DWORD>(text.size()), &put, nullptr);
    CloseHandle(h);
}

void list_outfit(const char* who, std::uint32_t coll, std::vector<ln::OutfitItem>& items)
{
    char line[96];
    const bool ok = ln::read_outfit(coll, items);
    std::snprintf(line, sizeof(line), "== %s: collection %08X, %s, %u items\n", who, coll, ok ? "readable" : "NOT readable",
                  static_cast<unsigned>(items.size()));
    g_uniform_list += line;
    std::uint8_t raw[0x80]{};
    if (ln::read_outfit_record(coll, raw)) {
        for (int i = 0; i < 0x80; ++i) {
            std::snprintf(line, sizeof(line), i % 16 == 0 ? "\n   +%02X  %02X" : " %02X", i % 16 == 0 ? i : raw[i], raw[i]);
            g_uniform_list += i == 0 ? line + 1 : line;
        }
        g_uniform_list += '\n';
    }
    for (const auto& it : items) {
        const char* name = "";
        const ln::Kind k = ln::item_kind(it, &name);
        log_item(who, it, name, k == ln::Kind::Body ? "body" : k == ln::Kind::Clothing ? "clothes" : "unknown");
    }
}

// "item variant slot" in hex, one line per item
void run_uniform(const std::string& obj, double seq)
{
    const ULONGLONG t0 = GetTickCount64();
    g_uniform_list.clear();
    const auto num = [&obj](const char* key) {
        return static_cast<std::uint32_t>(std::strtoll(field(obj, key).c_str(), nullptr, 10));
    };
    // own = the player's own clothes, dst = a copy of the player as they are now, src = a copy of an officer
    const std::uint32_t own_c = num("own"), dst = num("dst"), src_base = num("src");
    const std::wstring list_path = uniform_path(L"leonida_native_uniform_list.txt");
    if (!ln::game_ready()) {
        logf(VISE_LOG_WARN, "leonida_native: uniform seq %.0f: game build does not match", seq);
        return;
    }
    const auto kind = [](const ln::OutfitItem& it) {
        const char* name = "";
        return ln::item_kind(it, &name);
    };
    std::vector<ln::OutfitItem> own, base, officer;
    list_outfit("player", own_c, own);
    list_outfit("copy", dst, base);
    list_outfit("officer", src_base, officer);
    // written first: if the game goes down in the next step, the file is there
    write_text(list_path, g_uniform_list);

    // The player keeps their own body: everything in their own outfit that is not a known piece of clothing,
    // and only known clothing comes over from the officer (an unknown item made the player fat).
    std::vector<ln::OutfitItem> body;
    for (const auto& it : own) {
        if (kind(it) == ln::Kind::Clothing || it.slot == 0u) continue;
        body.push_back(it);
    }
    const auto has = [](const std::vector<ln::OutfitItem>& list, std::uint32_t item) {
        return std::any_of(list.begin(), list.end(), [item](const auto& it) { return it.item == item; });
    };
    if (body.empty() || base.empty() || officer.empty()) {
        logf(VISE_LOG_WARN, "leonida_native: uniform seq %.0f: %u body parts, %u current, %u officer items, nothing changed", seq,
             static_cast<unsigned>(body.size()), static_cast<unsigned>(base.size()), static_cast<unsigned>(officer.size()));
        return;
    }

    int in = 0, out = 0, refused = 0;
    std::vector<ln::OutfitItem> removed; // the clothes taken off
    for (const auto& it : base) {
        if (has(body, it.item) || !remove_item(dst, it.item)) continue;
        ++out;
        if (kind(it) == ln::Kind::Clothing) removed.push_back(it);
    }
    for (const auto& it : body)
        if (!has(base, it.item) && !insert_item(dst, it.item, it.variant)) ++refused;
    std::vector<std::uint32_t> filled;
    bool core_refused = false; // shirt, trousers or shoes
    for (const auto& it : officer) {
        if (kind(it) != ln::Kind::Clothing) {
            if (kind(it) != ln::Kind::Body)
                logf(VISE_LOG_INFO, "leonida_native: uniform seq %.0f: left out item %08X slot %08X", seq, it.item, it.slot);
            continue;
        }
        if (insert_item(dst, it.item, it.variant)) {
            ++in;
            filled.push_back(it.slot);
            continue;
        }
        ++refused;
        const std::uint32_t s = it.slot;
        core_refused |= s == 0x1B3E549Cu || s == 0xB7174333u || s == 0x1D4C528Au || s == 0x917311A8u || s == 0x777EC6EFu ||
                        s == 0xD7C6BADDu;
        logf(VISE_LOG_WARN, "leonida_native: uniform seq %.0f: refused item %08X slot %08X", seq, it.item, it.slot);
    }
    if (core_refused) // never a bare player: their own clothes come back wherever nothing went on
        for (const auto& it : removed)
            if (std::find(filled.begin(), filled.end(), it.slot) == filled.end()) insert_item(dst, it.item, it.variant);
    // shop parts: "pieces": "<src collection>:<slot>,<slot>;..." (collection 0 = leave that part off)
    const std::string pieces = field(obj, "pieces");
    for (std::size_t at = 0; at < pieces.size();) {
        const std::size_t end = (std::min)(pieces.find(';', at), pieces.size());
        const std::string part = pieces.substr(at, end - at);
        at = end + 1;
        const std::size_t colon = part.find(':');
        if (colon == std::string::npos) continue;
        const std::uint32_t src_c = static_cast<std::uint32_t>(std::strtoul(part.c_str(), nullptr, 10));
        std::vector<std::uint32_t> slots;
        for (const char* s = part.c_str() + colon + 1; *s != '\0';) {
            char* next = nullptr;
            slots.push_back(static_cast<std::uint32_t>(std::strtoul(s, &next, 16)));
            s = *next == ',' ? next + 1 : next;
            if (next == nullptr || (*next != ',' && *next != '\0')) break;
        }
        const auto wanted = [&slots](const ln::OutfitItem& it) {
            return std::find(slots.begin(), slots.end(), it.slot) != slots.end();
        };
        std::vector<ln::OutfitItem> src, now;
        if (src_c != 0u && !ln::read_outfit(src_c, src)) continue;
        src.erase(std::remove_if(src.begin(), src.end(), [&wanted](const auto& it) { return !wanted(it); }), src.end());
        if ((src_c != 0u && src.empty()) || !ln::read_outfit(dst, now)) continue; // nothing to take: keep ours
        std::vector<ln::OutfitItem> old;
        for (const auto& it : now)
            if (wanted(it) && remove_item(dst, it.item)) { old.push_back(it); ++out; }
        bool ok = true;
        for (const auto& it : src) {
            if (insert_item(dst, it.item, it.variant)) ++in; else { ++refused; ok = false; }
        }
        if (!ok) // refused: the old part comes back, never a bare player
            for (const auto& it : old) insert_item(dst, it.item, it.variant);
    }
    list_outfit("result", dst, base);
    write_text(list_path, g_uniform_list);
    logf(VISE_LOG_INFO, "leonida_native: uniform seq %.0f ready (own body): %d in, %d refused, %d out, %llu ms", seq, in, refused, out,
         GetTickCount64() - t0);
}

// ---- ped spawn ----------------------------------------------------------------------------------------------
// "native_spawn0".."3": {"seq":3,"model":"0x48FA43A3052A9F80","x":..,"y":..,"z":..,"h":..}. Four slots, so that
// spawns asked in the same poll do not overwrite each other.
constexpr std::size_t kSpawnSlots = 4;
constexpr std::size_t kMaxSpawns = 16;
double g_spawn_seq[kSpawnSlots]{};
bool g_spawn_primed = false;
std::vector<std::pair<double, ln::GiveTask>> g_spawns; // seq, pinned task

void handle_spawns(const std::string& text)
{
    for (std::size_t i = 0; i < kSpawnSlots; ++i) {
        const std::string obj = find_object(text, ("native_spawn" + std::to_string(i)).c_str());
        if (obj.empty()) continue;
        const double seq = std::atof(field(obj, "seq").c_str());
        if (seq == g_spawn_seq[i]) continue;
        g_spawn_seq[i] = seq;
        if (!g_spawn_primed) continue; // left over from before the load
        const std::uint64_t model = std::strtoull(field(obj, "model").c_str(), nullptr, 16);
        const auto num = [&obj](const char* key) { return static_cast<float>(std::atof(field(obj, key).c_str())); };
        const float x = num("x"), y = num("y"), z = num("z"), h = num("h");
        if (model == 0u || !std::isfinite(x) || !std::isfinite(y) || !std::isfinite(z) || !std::isfinite(h) ||
            std::fabs(x) >= 32768.0f || std::fabs(y) >= 32768.0f) {
            logf(VISE_LOG_WARN, "leonida_native: spawn seq %.0f: bad model or position", seq);
            continue;
        }
        if (g_spawns.size() >= kMaxSpawns) {
            logf(VISE_LOG_WARN, "leonida_native: spawn seq %.0f: too many unfinished spawns", seq);
            continue;
        }
        ln::GiveTask task{};
        const char* reason = "";
        if (ln::submit_ped(g_host, model, x, y, z, h, task, &reason)) {
            g_spawns.emplace_back(seq, task);
            logf(VISE_LOG_INFO, "leonida_native: spawn seq %.0f model %016llX submitted", seq,
                 static_cast<unsigned long long>(model));
        } else {
            logf(VISE_LOG_WARN, "leonida_native: spawn seq %.0f failed: %s", seq, reason);
        }
    }
    g_spawn_primed = true;
}

// Measurement log (op "logappend"): appends one line to <game>\logs\leonida_dispatch_measure.log.
// The file name is fixed, so the Luau side can only add text, never choose a path.
void append_measure_line(const std::string& text)
{
    if (g_bin_dir.empty()) return;
    const std::wstring dir = g_bin_dir + L"\\logs";
    CreateDirectoryW(dir.c_str(), nullptr);
    const std::wstring path = dir + L"\\leonida_dispatch_measure.log";
    HANDLE h = CreateFileW(path.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_ALWAYS,
                           FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return;
    const std::string line = text + "\r\n";
    DWORD put = 0;
    (void)WriteFile(h, line.data(), static_cast<DWORD>(line.size()), &put, nullptr);
    CloseHandle(h);
}

void handle_command(const std::string& obj)
{
    const double seq = std::atof(field(obj, "seq").c_str());
    if (!g_seq_primed) { // first look after load: whatever is in the file is old, do not replay it
        g_seq_primed = true;
        g_last_seq = seq;
        logf(VISE_LOG_INFO, "leonida_native: command channel ready (last seq %.0f ignored)", seq);
        return;
    }
    if (seq == g_last_seq) return;
    g_last_seq = seq;

    const std::string op = field(obj, "op");
    if (op == "ping") {
        logf(VISE_LOG_INFO, "leonida_native: ping seq %.0f (game build %s)", seq, ln::game_ready() ? "ok" : "NOT matching");
        return;
    }
    if (op == "logappend") { // measurement: {"op":"logappend","text":"..."} (no quotes or backslashes in text)
        append_measure_line(field(obj, "text"));
        return;
    }
    if (op == "give") {
        Pending p;
        p.seq = seq;
        if (!unhex_handle(field(obj, "ped"), p.ped)) {
            logf(VISE_LOG_WARN, "leonida_native: give seq %.0f: bad ped handle", seq);
            return;
        }
        p.item = static_cast<std::uint32_t>(std::strtoul(field(obj, "item").c_str(), nullptr, 16));
        if (p.item == 0u) {
            logf(VISE_LOG_WARN, "leonida_native: give seq %.0f: bad item", seq);
            return;
        }
        const std::uint32_t qty = static_cast<std::uint32_t>(std::strtoul(field(obj, "qty").c_str(), nullptr, 10));
        if (qty > 0u) p.quantity = qty;
        p.fit = fit_of(field(obj, "fit"));
        p.inv = field(obj, "via") == "inv";
        queue_give(p);
        return;
    }
    if (op == "tokenscan") {
        const ln::TokenScan r = ln::scan_object_token();
        logf(VISE_LOG_INFO, "leonida_native: tokenscan seq %.0f: program %s (slot %d), object token %u, ped token %u",
             seq, r.program ? "found" : "none", r.slot, r.object, r.ped);
        return;
    }
    if (op == "object") {
        const std::uint64_t model = std::strtoull(field(obj, "model").c_str(), nullptr, 16);
        const auto num = [&obj](const char* key) { return static_cast<float>(std::atof(field(obj, key).c_str())); };
        const float x = num("x"), y = num("y"), z = num("z");
        if (model == 0u || !std::isfinite(x) || !std::isfinite(y) || !std::isfinite(z) || std::fabs(x) >= 32768.0f ||
            std::fabs(y) >= 32768.0f || g_spawns.size() >= kMaxSpawns) {
            logf(VISE_LOG_WARN, "leonida_native: object seq %.0f: bad model or position", seq);
            return;
        }
        ln::GiveTask task{};
        const char* reason = "";
        if (ln::submit_object(g_host, model, x, y, z, task, &reason)) {
            g_spawns.emplace_back(seq, task);
            logf(VISE_LOG_INFO, "leonida_native: object seq %.0f model %016llX submitted", seq,
                 static_cast<unsigned long long>(model));
        } else {
            logf(VISE_LOG_WARN, "leonida_native: object seq %.0f failed: %s", seq, reason);
        }
        return;
    }
    if (op == "wparts") { // diagnosis: {"op":"wparts","weapon":"<32 hex>","ask":"3B2DA1A8 ..","tag":"before"}
        vise::NativeHandle weapon{};
        if (!unhex_handle(field(obj, "weapon"), weapon)) {
            logf(VISE_LOG_WARN, "leonida_native: wparts seq %.0f: bad weapon handle", seq);
            return;
        }
        const std::string tag = field(obj, "tag");
        const std::string ask = field(obj, "ask");
        for (const char* at = ask.c_str(); *at != '\0';) {
            char* end = nullptr;
            const auto name = static_cast<std::uint32_t>(std::strtoul(at, &end, 16));
            if (end == at) break;
            at = end;
            logf(VISE_LOG_INFO, "leonida_native: wparts %s: component %08X state %d", tag.c_str(), name,
                 ln::component_state(name));
        }
        ln::WeaponParts parts{};
        const char* reason = "";
        if (!ln::read_weapon_parts(weapon, parts, &reason)) {
            logf(VISE_LOG_WARN, "leonida_native: wparts %s failed: %s", tag.c_str(), reason);
            return;
        }
        std::string list;
        for (std::uint32_t i = 0u; i < parts.count; ++i) {
            char one[24];
            std::snprintf(one, sizeof(one), " %08X@%08X", parts.part[i].id, parts.part[i].slot);
            list += one;
        }
        logf(VISE_LOG_INFO, "leonida_native: wparts %s: %u parts (id@slot):%s", tag.c_str(), parts.count, list.c_str());
        return;
    }
    if (op == "uniform") {
        run_uniform(obj, seq);
        return;
    }
    if (op == "call") {
        run_call(obj, seq);
        return;
    }
    logf(VISE_LOG_WARN, "leonida_native: unknown op '%s' (seq %.0f)", op.c_str(), seq);
}

void poll_command_file(double dt)
{
    g_poll_accum += dt;
    if (g_poll_accum < 0.1 || g_cmd_path.empty()) return;
    g_poll_accum = 0.0;

    WIN32_FILE_ATTRIBUTE_DATA info{};
    if (!GetFileAttributesExW(g_cmd_path.c_str(), GetFileExInfoStandard, &info)) return;
    const ULONGLONG size = (static_cast<ULONGLONG>(info.nFileSizeHigh) << 32) | info.nFileSizeLow;
    if (std::memcmp(&info.ftLastWriteTime, &g_last_write, sizeof(FILETIME)) == 0 && size == g_last_size) return;

    std::string text;
    if (!read_file(g_cmd_path, text)) return; // try again next poll (file may be mid-replace)
    g_last_write = info.ftLastWriteTime;
    g_last_size = size;

    handle_spawns(text);
    const std::string obj = find_object(text, "native_cmd");
    if (obj.empty()) {
        if (!g_seq_primed) g_seq_primed = true; // no command stored yet: everything that appears later is new
        return;
    }
    handle_command(obj);
}

void advance_queue(double dt)
{
    for (auto it = g_spawns.begin(); it != g_spawns.end();) {
        const int rc = ln::poll_give(it->second); // releases the pin once the game is done
        if (rc == 0) {
            ++it;
            continue;
        }
        logf(rc > 0 ? VISE_LOG_INFO : VISE_LOG_WARN, "leonida_native: spawn seq %.0f %s", it->first,
             rc > 0 ? "done (released)" : "ended without success");
        it = g_spawns.erase(it);
    }
    bool gave = false; // one new give per tick: several of them in the same tick are untested
    for (auto it = g_queue.begin(); it != g_queue.end();) {
        Pending& p = *it;
        if (!p.submitted) {
            if (gave) {
                ++it;
                continue;
            }
            gave = true;
            p.waited += dt;
            const char* reason = "";
            if (p.inv) { // done in one call, nothing to poll; the Luau side checks that the item arrived
                if (ln::give_inventory(p.ped, p.item, p.quantity == 0xFFFFFFFFu ? 1u : p.quantity, &reason))
                    logf(VISE_LOG_INFO, "leonida_native: give seq %.0f inventory done", p.seq);
                else
                    logf(VISE_LOG_WARN, "leonida_native: give seq %.0f inventory failed: %s", p.seq, reason);
                it = g_queue.erase(it);
                continue;
            }
            const ln::Submit r = ln::submit_give(g_host, p.ped, p.item, 1, p.fit, p.task, &reason, p.quantity);
            if (r == ln::Submit::Ok) {
                p.submitted = true;
                logf(VISE_LOG_INFO, "leonida_native: give seq %.0f submitted", p.seq);
            } else if (r == ln::Submit::Failed || p.waited >= kSubmitTimeoutSec) {
                logf(VISE_LOG_WARN, "leonida_native: give seq %.0f failed: %s", p.seq, reason);
                it = g_queue.erase(it);
                continue;
            }
        } else {
            const int rc = ln::poll_give(p.task);
            if (rc != 0) {
                logf(rc > 0 ? VISE_LOG_INFO : VISE_LOG_WARN, "leonida_native: give seq %.0f %s", p.seq,
                     rc > 0 ? "done" : "refused or timed out");
                it = g_queue.erase(it);
                continue;
            }
        }
        ++it;
    }
}

// The mod asks with "lp.plate.ask" "<32 hex>" and gets "lp.plate" "<32 hex>|<text>" back.
vise_handle_t g_plate_sub{};

void VISE_CALL on_plate_ask(void*, vise_str_view_t, vise_str_view_t payload)
{
    std::string hex(payload.data ? payload.data : "", payload.len);
    if (hex.size() >= 2 && hex.front() == '"') hex = hex.substr(1, hex.size() - 2);
    vise::NativeHandle veh{};
    char text[9]{};
    if (!unhex_handle(hex, veh) || !ln::read_plate(veh, text)) return;
    const std::string reply = "\"" + hex + "|" + text + "\"";
    const vise_host_api_v1* h = g_host.get();
    (void)h->emit_event(h->ctx, {"lp.plate", 8}, {reply.data(), reply.size()}, VISE_EVENT_EMIT_DEFERRED);
}

// A give without the command file, which only holds the newest one: "lp.give" (give_request.hpp).
// An empty payload asks whether this channel exists; the answer is "lp.give.ready".
vise_handle_t g_give_sub{};

void VISE_CALL on_give(void*, vise_str_view_t, vise_str_view_t payload)
{
    const std::string text(payload.data ? payload.data : "", payload.len);
    if (text.size() < 8) {
        const vise_host_api_v1* h = g_host.get();
        (void)h->emit_event(h->ctx, {"lp.give.ready", 13}, {"\"1\"", 3}, VISE_EVENT_EMIT_DEFERRED);
        return;
    }
    GiveRequest r;
    Pending p;
    if (!parse_give(text, r) || !unhex_handle(r.ped, p.ped)) {
        logf(VISE_LOG_WARN, "leonida_native: bad give request");
        return;
    }
    p.seq = r.seq;
    p.item = r.item;
    p.fit = fit_of(r.fit);
    if (r.qty > 0u) p.quantity = r.qty;
    p.inv = r.inventory;
    queue_give(p);
}

// Puts our own liveries into the game's data once it is loaded; the log lines come from the tick. The mod asks with "lp.zones"
// and gets "lp.zones.ready" once they are there: only then the shop shows them. Its text: CAR:PART for every livery.
constexpr int kZoneTries = 6;
vise_handle_t g_zone_sub{};
bool g_zones_ok = false;
std::atomic<bool> g_zone_changed{false};
std::thread& g_zone_thread = *new std::thread; // never destroyed: a game that ends without shutdown would abort on it
std::atomic<bool> g_zone_stop{false};
std::atomic<bool> g_zone_done{false};
std::string g_zone_report; // the tick reads it after g_zone_done
std::string g_zone_ready;  // same

// The liveries that come with the mod.
std::vector<ln::OwnLivery> read_liveries(std::string& report)
{
    std::vector<ln::OwnLivery> all;
    const std::wstring folder = g_bin_dir + L"\\scripts\\leonida_dispatch\\liveries\\";
    WIN32_FIND_DATAW entry{};
    const HANDLE find = FindFirstFileW((folder + L"*.livery").c_str(), &entry);
    if (find == INVALID_HANDLE_VALUE) return all;
    do {
        std::string text;
        ln::OwnLivery l;
        const bool ok = read_file(folder + entry.cFileName, text) && ln::parse_livery(text, l) &&
                        std::none_of(all.begin(), all.end(), [&](const ln::OwnLivery& o) { return o.part == l.part; });
        if (ok) {
            all.push_back(std::move(l));
        } else {
            char line[96];
            std::snprintf(line, sizeof(line), "liveries: file for part %08X left out: damaged or part used twice\n", l.part);
            report += line;
        }
    } while (FindNextFileW(find, &entry));
    FindClose(find);
    return all;
}

void zone_worker()
{
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
    const ULONGLONG t0 = GetTickCount64();
    bool changed = false;
    int tries = 0;
    std::string report, files;
    std::vector<ln::OwnLivery> own = read_liveries(files);
    const auto some = [&] { return std::any_of(own.begin(), own.end(), [](const ln::OwnLivery& l) { return l.done; }); };
    // once one is there the data is loaded: one more look, then the shop must not wait for the others
    while (!changed && tries < kZoneTries && !(tries > 1 && some()) && !g_zone_stop) {
        for (int i = 0; i < 50 && tries > 0 && !g_zone_stop; ++i) Sleep(200);
        ++tries;
        changed = ln::patch_liveries(g_zone_stop, own, report);
    }
    // the Stanier's full-picture design: only when a picture for it is installed
    if (GetFileAttributesW((g_bin_dir + L"\\mods\\textures\\leonida_livery_stanierg2.dgtex").c_str()) != INVALID_FILE_ATTRIBUTES)
        g_zone_ready = "2349C98F:6C182936 ";
    for (const ln::OwnLivery& l : own) {
        if (!l.done) continue;
        char item[24];
        std::snprintf(item, sizeof(item), "%08X:%08X ", l.car, l.part);
        g_zone_ready += item;
    }
    g_zone_report = files + report + "liveries: look " + std::to_string(tries) + ", after " + std::to_string((GetTickCount64() - t0) / 1000u) + " s\n";
    g_zone_changed = !g_zone_ready.empty();
    g_zone_done = true;
}

void start_zones()
{
    g_zone_thread = std::thread(zone_worker);
    logf(VISE_LOG_INFO, "leonida_native: liveries: looking for the sticker layouts");
}

void VISE_CALL on_zones_ask(void*, vise_str_view_t, vise_str_view_t)
{
    if (!g_zones_ok) return;
    const vise_host_api_v1* h = g_host.get();
    const std::string text = '"' + g_zone_ready + '"';
    (void)h->emit_event(h->ctx, {"lp.zones.ready", 14}, {text.data(), text.size()}, VISE_EVENT_EMIT_DEFERRED);
}

void report_zones()
{
    if (!g_zone_done.exchange(false)) return;
    for (std::size_t a = 0, b; (b = g_zone_report.find('\n', a)) != std::string::npos; a = b + 1u)
        logf(VISE_LOG_INFO, "leonida_native: %s", g_zone_report.substr(a, b - a).c_str());
    g_zones_ok = g_zone_changed;
    on_zones_ask(nullptr, {}, {});
}

void VISE_CALL on_tick(void*, double dt_seconds)
{
    if (dt_seconds < 0.0 || dt_seconds > 1.0) dt_seconds = 0.0;
    static bool looked = false;
    if (!looked) { // the search for the game image is slow under a launcher: now, on the loading screen, not mid-game
        looked = true;
        const ULONGLONG t0 = GetTickCount64();
        const bool ok = ln::game_ready();
        logf(VISE_LOG_INFO, "leonida_native: game build %s, found in %llu ms", ok ? "ok" : "NOT matching", GetTickCount64() - t0);
        if (ok) start_zones();
    }
    report_zones();
    poll_command_file(dt_seconds);
    advance_queue(dt_seconds);
}

} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    const vise::Host api(host);
    if (const auto st = api.check(); st != VISE_OK)
        return st;
    if (g_host)
        return VISE_ERR_ALREADY_REGISTERED;
    if (const auto st = vise::fill_info(info, "leonida_native", "0.4.36", "Leonida Dispatch"); st != VISE_OK)
        return st;
    g_host = api;
    resolve_paths();
    if (const auto st = api.register_tick(on_tick, nullptr, &g_tick); st != VISE_OK) {
        g_host = vise::Host(nullptr);
        return st;
    }
    if (api.subscribe_event("lp.plate.ask", on_plate_ask, nullptr, &g_plate_sub) != VISE_OK)
        g_host.log(VISE_LOG_WARN, "leonida_native: no plate channel");
    if (api.subscribe_event("lp.give", on_give, nullptr, &g_give_sub) != VISE_OK)
        g_host.log(VISE_LOG_WARN, "leonida_native: no give channel");
    if (api.subscribe_event("lp.zones", on_zones_ask, nullptr, &g_zone_sub) != VISE_OK)
        g_host.log(VISE_LOG_WARN, "leonida_native: no zones channel");
    g_host.log(VISE_LOG_INFO, "leonida_native: loaded (give-item + generic call channel)");
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host)
{
    if (g_host.get() != host)
        return;
    g_zone_stop = true;
    if (g_zone_thread.joinable()) g_zone_thread.join();
    (void)g_host.unregister_tick(g_tick);
    (void)g_host.unsubscribe_event(g_plate_sub);
    (void)g_host.unsubscribe_event(g_give_sub);
    (void)g_host.unsubscribe_event(g_zone_sub);
    g_host.log(VISE_LOG_INFO, "leonida_native: shutdown");
    g_queue.clear();
    g_host = vise::Host(nullptr);
}
