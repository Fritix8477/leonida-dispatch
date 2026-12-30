// Minimal subset of the game-side helpers needed to hand an item (weapon) to a ped.
// The approach (script task token + async give native + strong-handle polling) is the one vise-menu uses
// for its weapon menu; ported here so our own plugin can do it for any ped, not only the player.
// Credits: VISE (MIT, letilav0), ACDevkit/Kerosene (MIT). Game build: GTA VI 1.0.2.1 (Xbox/scarlett image).
#pragma once

#include <vise.hpp>

#include <atomic>
#include <cstdint>
#include <string>
#include <vector>

namespace ln {

struct GiveTask {
    bool active = false;
    std::uint64_t holder[4]{};
    std::uint32_t strong_handle = 0u;
    std::int32_t tls_slot = -1;
    std::int32_t frames = 0;
    std::int32_t max_frames = 90;
    std::uintptr_t owner = 0u; // spawns: the script heap the pin belongs to, polled only while it is current
};

enum class Fit : std::uint64_t {
    Keep       = 0ULL,
    SwapDrop   = 1ULL | (1ULL << 32u),
    SwapRemove = 1ULL | (2ULL << 32u),
    Store      = 2ULL,
};

struct TokenScan {
    bool program = false;
    std::int32_t slot = -1;
    std::uint32_t object = 0u, ped = 0u; // 0 = not found
};
TokenScan scan_object_token() noexcept;

// true when the game image matches the verified build and the pin/unpin helpers are executable.
[[nodiscard]] bool game_ready() noexcept;

enum class Submit { Ok, Retry, Failed };

// Submit the async give-item native. Retry = the script task token is not found yet (cold scan resumes next tick).
[[nodiscard]] Submit submit_give(const vise::Host& host, vise::NativeHandle ped, std::uint32_t item_hash,
                                 int count, Fit fit, GiveTask& out, const char** reason,
                                 std::uint32_t quantity = 0xFFFFFFFFu) noexcept;

// 0 = still running, 1 = finished ok, -1 = failed/refused/timed out
[[nodiscard]] int poll_give(GiveTask& task) noexcept;

// ---- outfits (read-only views of the game's data; layouts from VISE docs/re-deep/wardrobe-ped-models-1.0.2.1.md) ----

struct OutfitItem {
    std::uint32_t item = 0u;
    std::uint32_t variant = 0u;
    std::uint32_t slot = 0u;       // category hash (joaat of "shirts", "hair", ...), 0 = not in the catalog
    std::uint32_t tags[8]{};       // further category hashes
    std::uint32_t tag_count = 0u;
};

// The items of a live outfit collection, categories filled in. False when the handle or the layout does not check out.
[[nodiscard]] bool read_outfit(std::uint32_t collection, std::vector<OutfitItem>& out) noexcept;

// The raw 0x80-byte record of a collection, for analysis.
[[nodiscard]] bool read_outfit_record(std::uint32_t collection, std::uint8_t (&out)[0x80]) noexcept;

enum class Kind { Unknown, Clothing, Body };
// Clothing / body part by category name; name is "" when the hash is not in our list.
[[nodiscard]] Kind category_kind(std::uint32_t hash, const char** name) noexcept;
[[nodiscard]] Kind item_kind(const OutfitItem& item, const char** name) noexcept;

// Put an item straight into a ped's inventory through the game's own inventory request (no script native, no
// task token). The script give refuses the taser for Jason and Lucia; this path takes it. Returns false with a
// reason; a fault turns it off until the game restarts. Takes a free place only (no swap).
bool give_inventory(const vise::NativeHandle& ped, std::uint32_t item_hash, std::uint32_t rounds,
                    const char** reason) noexcept;

// Ask the game for one ped (what VISE::_CREATE_PED does). `out` is polled with poll_give until it is not 0.
[[nodiscard]] bool submit_ped(const vise::Host& host, std::uint64_t model, float x, float y, float z, float heading,
                              GiveTask& out, const char** reason) noexcept;

// One static object of `model` at x,y,z (what VISE::_CREATE_OBJECT tries). `out` is polled with poll_give.
[[nodiscard]] bool submit_object(const vise::Host& host, std::uint64_t model, float x, float y, float z, GiveTask& out,
                                 const char** reason) noexcept;

// Diagnosis, read only: the parts in a weapon object's list, and whether each asked component name is registered.
struct WeaponPart {
    std::uint32_t id = 0u;   // item+0x20
    std::uint32_t slot = 0u; // *(item+0x10)+0x0C, the list's sort key
};
struct WeaponParts {
    std::uint32_t count = 0u;
    WeaponPart part[40]{};
};
[[nodiscard]] bool read_weapon_parts(const vise::NativeHandle& weapon, WeaponParts& out, const char** reason) noexcept;
// -1 not found, 0 found but flagged off (the game drops it), 1 usable
[[nodiscard]] int component_state(std::uint32_t name) noexcept;

// Read only: the text on a vehicle's licence plate. false = not a vehicle or nothing readable.
[[nodiscard]] bool read_plate(const vise::NativeHandle& vehicle, char (&text)[9]) noexcept;

// Liveries of our own, by changing records in the game's memory: each takes the place of a livery no vehicle uses
// (free_parts.hpp) and is made of the game's own stickers. All but one take their stickers from a pool of unused ones.
// Walks the whole memory (seconds): own thread only. Writes only when every record holds exactly the expected values.
struct OwnLivery {
    struct Sticker {
        std::uint32_t sticker;
        std::uint32_t other[4]; // flags, size, position, turn as the game stores them
        std::vector<std::uint8_t> zones;
        bool dyed = false;           // in our own colours: a spare sticker is shown instead
        std::uint32_t colours[3]{};  // of the picture's red, green and blue, 0xAABBGGRR
        std::uint32_t shown = 0u;    // the sticker the car gets, set by patch_liveries
    };
    std::uint32_t car = 0u; // short model hash, only passed on to the shop
    std::uint32_t part = 0u;
    std::vector<Sticker> stickers;
    bool done = false; // changed in the game
};
// A livery file of the mod. false = damaged, or more than its part can hold.
[[nodiscard]] bool parse_livery(const std::string& text, OwnLivery& out);
// Changes what is not done yet, true = all done. `report` = lines for the log.
[[nodiscard]] bool patch_liveries(const std::atomic<bool>& stop, std::vector<OwnLivery>& own, std::string& report);

} // namespace ln
