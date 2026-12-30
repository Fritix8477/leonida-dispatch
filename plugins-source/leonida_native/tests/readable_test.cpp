// readable() / read_cached() must say the same as VirtualQuery did, and must not get slow in a big region.
#include "../src/give_request.hpp"
#include "../src/scarlett.cpp"
#include <cstdlib>
#define CHECK(x) do { if (!(x)) { std::printf("FAILED line %d: %s\n", __LINE__, #x); std::exit(1); } } while (0)
int main()
{
    using namespace ln;
    const std::string ped = "0102030405060708090a0b0c0d0e0f10";
    GiveRequest r;
    CHECK(parse_give("\"7 " + ped + " 9B877501 swap 0 -\"", r));
    CHECK(r.seq == 7 && r.ped == ped && r.item == 0x9B877501u && r.fit == "swap" && r.qty == 0u && !r.inventory);
    CHECK(parse_give("8 " + ped + " F591E1D5 keep 20 inv", r) && r.fit == "keep" && r.qty == 20u && r.inventory);
    for (const std::string& bad : {std::string(), std::string("\"\""), std::string("9 12 9B877501 swap 0 -"), "9 " + ped + " zz swap 0 -", "9 " + ped + " 9B877501 swap"})
        CHECK(!parse_give(bad, r));

    auto* p = static_cast<std::uint8_t*>(VirtualAlloc(nullptr, 0x6000, MEM_RESERVE, PAGE_NOACCESS));
    const auto a = reinterpret_cast<std::uintptr_t>(p);
    VirtualAlloc(p, 0x3000, MEM_COMMIT, PAGE_READWRITE);
    CHECK(readable(a + 0x1000, 8)); // committed, never touched
    std::memset(p, 7, 0x3000);
    CHECK(readable(a, 8) && readable(a + 0xFFC, 8) && readable(a, 0x3000));
    CHECK(!readable(a + 0x2FFC, 8)); // runs into the reserved page
    CHECK(!readable(a + 0x4000, 8) && !readable(0, 8) && !readable(a, 0));
    DWORD old = 0;
    VirtualProtect(p + 0x1000, 0x1000, PAGE_NOACCESS, &old);
    CHECK(!readable(a + 0x1000, 8) && !readable(a + 0xFFC, 8));
    VirtualProtect(p + 0x1000, 0x1000, PAGE_READWRITE | PAGE_GUARD, &old);
    CHECK(!readable(a + 0x1000, 8));
    MEMORY_BASIC_INFORMATION mbi{};
    VirtualQuery(p + 0x1000, &mbi, sizeof(mbi));
    CHECK((mbi.Protect & PAGE_GUARD) != 0); // the check does not use the guard up
    VirtualProtect(p + 0x1000, 0x1000, PAGE_READWRITE, &old);
    VirtualProtect(p + 0x2000, 0x1000, PAGE_NOACCESS, &old);
    RegionCache c{};
    std::uint8_t out[16]{};
    CHECK(read_cached(a + 0x10, out, 16, c) && out[0] == 7 && read_cached(a + 0xFF8, out, 16, c));
    CHECK(!read_cached(a + 0x1FF8, out, 16, c) && !read_cached(a + 0x2000, out, 16, c));
    CHECK(pages_have(reinterpret_cast<std::uintptr_t>(&main), 1, kExecMask) && !pages_have(a, 1, kExecMask));

    auto* z = static_cast<std::uint8_t*>(VirtualAlloc(nullptr, 0x2000, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE));
    const std::atomic<bool> stop{false};
    std::string report;
    // liveries from files, in the place of unused ones: nothing happens while one record is missing, then all of it
    OwnLivery own;
    const std::string head = "# test\r\ncar 2349C98F\r\npart 7F80805F\r\n", one = "sticker B9732075 40203 455E3D5E B680AA7F 3EE0 25 26\r\n";
    CHECK(!parse_livery("", own) && !parse_livery(head, own) && !parse_livery("car 2349C98F\npart 12345678\n" + one, own));
    CHECK(!parse_livery(head + "sticker 1 1 1 1 1\n", own) && !parse_livery(head + "sticker 1 1 1 1 1 25 300\n", own));
    CHECK(!parse_livery(head + "sticker 1 1 1 1 1 25 x\n", own));
    std::string many = head;
    for (int i = 0; i < 11; ++i) many += one;
    CHECK(!parse_livery(many, own) && parse_livery(head + one, own));
    CHECK(own.car == 0x2349C98Fu && own.stickers.size() == 1 && own.stickers[0].other[3] == 0x3EE0u && own.stickers[0].zones[1] == 26);
    const FreePart& part = *free_part(own.part);
    auto* lay = reinterpret_cast<ZoneLayout*>(z + 0x600);
    auto* fea = reinterpret_cast<FeatureRecord*>(z + 0x1100);
    for (std::uint32_t i = 0; i < part.count; ++i) {
        const FreeSticker& s = part.stickers[i];
        lay[i] = {s.layout, s.location, {}, s.zones, s.zones, reinterpret_cast<std::uintptr_t>(z + 0x1000)};
        std::memcpy(lay[i].other, s.other, 16);
        fea[i] = {s.feature, 0, s.group, s.layout, s.sticker, kZoneLocation};
    }
    auto* entry = reinterpret_cast<PartEntry*>(z + 0x1300);
    *entry = {own.part, 0, {10, 10, 0}, {0, 0, 0}, {10, 10, 0}, {}, 0x221, 0x10000};
    auto* first = reinterpret_cast<std::uint64_t*>(z + 0x1300 - 32);
    first[0] = reinterpret_cast<std::uintptr_t>(&main);
    first[1] = 0xFFFFu;
    first[3] = 0x100u;
    auto* sticker = reinterpret_cast<std::uint64_t*>(z + 0x1400); // type, name, two pictures
    sticker[1] = 0xB9732075u;
    sticker[2] = 0x42DB13BBCD58ACBCu;
    sticker[3] = 0xFFAD4FA9E155C431u;
    std::vector<OwnLivery> all{own};
    fea[6].sticker = 1;
    CHECK(!patch_liveries(stop, all, report) && !all[0].done && fea[0].sticker == part.stickers[0].sticker && lay[0].count == part.stickers[0].zones);
    fea[6].sticker = part.stickers[6].sticker;
    CHECK(!patch_liveries(stop, all, report) && entry->textures.count == 0 && fea[0].sticker == part.stickers[0].sticker); // no type
    sticker[0] = reinterpret_cast<std::uintptr_t>(&main);
    CHECK(patch_liveries(stop, all, report) && all[0].done && report.find("entries 1, pictures 2, changed") != std::string::npos && fea[0].sticker == 0xB9732075u && fea[0].layout == lay[0].name);
    CHECK(lay[0].count == 2 && reinterpret_cast<const std::uint8_t*>(lay[0].zones)[1] == 26 && lay[0].other[1] == 0x455E3D5Eu);
    CHECK(lay[9].count == 1 && *reinterpret_cast<const std::uint8_t*>(lay[9].zones) == 200 && patch_liveries(stop, all, report));

    CHECK(entry->textures.count == 2 && entry->textures.capacity == 2 && entry->kind == 0x02000221u);
    CHECK(std::memcmp(reinterpret_cast<const void*>(entry->textures.items), sticker + 2, 16) == 0);

    // the pool: a part with one sticker of its own shows two, the second from another part; nothing happens without the layout list
    auto* q = static_cast<std::uint8_t*>(VirtualAlloc(nullptr, 0x3000, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE));
    const PoolPart& giver = kPoolGivers[0];
    const PoolPart& shown = kPoolLiveries[0];
    CHECK(giver.count == 6 && shown.count == 1);
    std::uint32_t next = 0;
    auto* records = reinterpret_cast<FeatureRecord*>(q + 0x1000);
    const auto put = [&](std::uint8_t* where, const PoolPart& p) { // the loaded part at +0x20, what it points to behind
        auto* source = reinterpret_cast<PartSource*>(where + 0x100);
        auto* objects = reinterpret_cast<std::uintptr_t*>(where + 0x180);
        auto* types = reinterpret_cast<std::uint32_t*>(where + 0x1C0);
        std::fill_n(types, p.count, kStickerType);
        *source = {1, p.part, 0x805D8F10u, {}, {}, {p.count, p.count, 0}};
        const std::uint64_t start[4] = {reinterpret_cast<std::uintptr_t>(&main), 0x2748FFFF, reinterpret_cast<std::uintptr_t>(source), 0x24F8CC0000000100};
        std::memcpy(where, start, sizeof(start));
        *reinterpret_cast<PartEntry*>(where + 0x20) = {p.part, 0x00CDF824, {p.count, p.count, reinterpret_cast<std::uintptr_t>(objects)}, {}, {p.count, p.count, reinterpret_cast<std::uintptr_t>(types)}, {}, 0x221, 0x10000};
        for (std::uint32_t i = 0; i < p.count; ++i, ++next) {
            records[next] = {0x1000u + next, 0, 7, 8, 9, 10};
            auto* object = reinterpret_cast<std::uint64_t*>(where + 0x200 + i * 0x30);
            object[2] = reinterpret_cast<std::uintptr_t>(records + next) - 8u; // as seen in the game
            object[4] = 0x1000u + next;
            objects[i] = reinterpret_cast<std::uintptr_t>(object);
        }
        return reinterpret_cast<PartEntry*>(where + 0x20);
    };
    PartEntry* given = put(q, giver);
    PartEntry* entry2 = put(q + 0x800, shown);
    char pool_head[64];
    std::snprintf(pool_head, sizeof(pool_head), "car 2349C98F\npart %08X\n", shown.part);
    std::string too_many = pool_head;
    for (std::size_t i = 0; i <= kMaxStickers; ++i) too_many += one;
    CHECK(!parse_livery(too_many, own) && parse_livery(pool_head + one + "sticker B9732075 1 2 3 4 71\n", own));
    all.push_back(own);
    CHECK(!patch_liveries(stop, all, report) && !all[1].done && entry2->features.count == 1);
    auto* listed = reinterpret_cast<ZoneLayout*>(q + 0x2000);
    listed[0].name = kPoolGroupFirst;
    auto* group = reinterpret_cast<LayoutGroup*>(q + 0x2100);
    *group = {kPoolGroup, {3, 3, reinterpret_cast<std::uintptr_t>(listed)}};
    report.clear();
    CHECK(patch_liveries(stop, all, report) && all[1].done && report.find("parts 2 of 154, stickers 2 of 7") != std::string::npos);
    const auto* now = reinterpret_cast<const ZoneLayout*>(group->layouts.items);
    CHECK(group->layouts.count == 5 && now[0].name == kPoolGroupFirst && now[4].other[3] == 4 && now[4].count == 1);
    CHECK(reinterpret_cast<const std::uint8_t*>(now[3].zones)[1] == 26 && reinterpret_cast<const std::uint8_t*>(now[4].zones)[0] == 71);
    CHECK(entry2->features.count == 2 && entry2->types.count == 2 && entry2->textures.count == 2 && entry2->kind == 0x02000221u);
    CHECK(reinterpret_cast<const std::uint64_t*>(entry2->textures.items)[1] == 0xFFAD4FA9E155C431u);
    const auto* types2 = reinterpret_cast<const std::uint32_t*>(entry2->types.items);
    CHECK(types2[0] == kStickerType && types2[1] == kStickerType); // zeros here = the game shows an empty car
    const auto& source2 = *reinterpret_cast<const PartSource*>(q + 0x900);
    CHECK(source2.features.count == 2 && reinterpret_cast<const std::uint32_t*>(source2.features.items)[1] == 0x1001u);
    CHECK(reinterpret_cast<const std::uintptr_t*>(entry2->features.items)[1] == reinterpret_cast<const std::uintptr_t*>(given->features.items)[1]);
    CHECK(records[1].group == kPoolGroup && records[1].layout == now[4].name && records[1].sticker == 0xB9732075u && records[2].group == 7);
    CHECK(patch_liveries(stop, all, report));

    // a sticker in our own colours: a spare one becomes its copy, and only that one goes on the car
    CHECK(!parse_livery(pool_head + std::string("tint 1 2 3\n") + one, own) && !parse_livery(pool_head + one + "tint 1 2\n", own));
    PartEntry* entry3 = put(q + 0x1800, kPoolLiveries[1]);
    std::snprintf(pool_head, sizeof(pool_head), "car 2349C98F\npart %08X\n", kPoolLiveries[1].part);
    CHECK(parse_livery(pool_head + one + "tint FF0000C8 FF000064 FF000000\n", own) && own.stickers[0].dyed && own.stickers[0].colours[1] == 0xFF000064u);
    all.push_back(own);
    auto* spare = reinterpret_cast<StickerRecord*>(q + 0x2300);
    *spare = {reinterpret_cast<std::uintptr_t>(&main), kSpareStickers[0], {5, 6, 7}, 8, {9, 9, 9}};
    auto* loaded = reinterpret_cast<std::uint64_t*>(q + 0x2400);
    loaded[2] = reinterpret_cast<std::uintptr_t>(spare);
    loaded[4] = kSpareStickers[0];
    group->layouts = {3, 3, reinterpret_cast<std::uintptr_t>(listed)};
    auto* source = reinterpret_cast<StickerRecord*>(sticker);
    CHECK(!write_dye({1, {}, 1, true, false, *source, {1}})); // no mask
    source->mask = 1;
    source->more[0] = 77;
    report.clear();
    CHECK(patch_liveries(stop, all, report) && all[2].done && report.find("own colours 1 of 1") != std::string::npos);
    CHECK(spare->name == kSpareStickers[0] && spare->textures[0] == 0x42DB13BBCD58ACBCu && spare->mask == 1 && spare->more[0] == 77);
    CHECK(spare->colours[0] == 0xFF0000C8u && spare->colours[2] == 0xFF000000u && source->colours[0] == 0u);
    CHECK(entry3->features.count == 1 && entry3->textures.count == 2 && records[0].sticker == kSpareStickers[0]);

    const std::size_t big = 512u << 20;
    auto* b = static_cast<std::uint8_t*>(VirtualAlloc(nullptr, big, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE));
    CHECK(b != nullptr);
    for (std::size_t i = 0; i < big; i += 0x1000) b[i] = 1;
    LARGE_INTEGER f, t0, t1, t2;
    QueryPerformanceFrequency(&f);
    QueryPerformanceCounter(&t0);
    for (int i = 0; i < 100; ++i) VirtualQuery(b, &mbi, sizeof(mbi));
    QueryPerformanceCounter(&t1);
    for (int i = 0; i < 100; ++i) CHECK(readable(reinterpret_cast<std::uintptr_t>(b) + i * 64, 8));
    QueryPerformanceCounter(&t2);
    const double k = 1e6 / 100 / static_cast<double>(f.QuadPart);
    std::printf("OK. per call in a 512 MB region: VirtualQuery %.1f us, readable %.1f us\n",
                static_cast<double>(t1.QuadPart - t0.QuadPart) * k, static_cast<double>(t2.QuadPart - t1.QuadPart) * k);
}
