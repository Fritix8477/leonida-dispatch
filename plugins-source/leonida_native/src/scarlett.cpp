// See scarlett.hpp. Ported from vise-menu's scarlett_runtime.cpp (MIT). Only the pieces required for the async give.
#include "scarlett.hpp"
#include "free_parts.hpp"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <Windows.h>
#include <Psapi.h>
#include <intrin.h>

#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstring>
#include <iterator>
#include <limits>
#include <memory>
#include <sstream>
#include <string>
#include <vector>

namespace ln {
namespace {

// GTA VI Xbox Series 1.0.2.1 (game_scarlett_master.exe) PE64 fingerprint.
constexpr DWORD kImageSize = 0x0B06D000u;
constexpr DWORD kTimestamp = 0x6AF783D4u;

constexpr std::uintptr_t kRvaTaskPin   = 0x0381A110u; // strong-handle pin helper (holder[4], task*)
constexpr std::uintptr_t kRvaTaskUnpin = 0x0205D410u; // strong-handle unpin helper (holder[4], nullptr)

constexpr std::uint64_t kVehicleTaskTypeHash = 0xB160382E3F59FF92ULL; // token type the give native expects
constexpr std::uint64_t kGiveItemNative      = 0xF6B90B9A3B4F8493ULL; // WEAPON::GIVE_WEAPON_TO_PED (async give)

constexpr std::uintptr_t kMaxUserAddress = 0x00007FFFFFFEFFFFull;
constexpr DWORD kReadMask = PAGE_READONLY | PAGE_READWRITE | PAGE_WRITECOPY | PAGE_EXECUTE_READ |
                            PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY;
constexpr DWORD kExecMask = PAGE_EXECUTE | PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY;
constexpr std::uintptr_t kPage = 0x1000u;

std::atomic<std::uintptr_t> g_base{0};
std::atomic<std::int32_t> g_tls_slot{-1};

bool canonical(std::uintptr_t a) noexcept { return a >= 0x10000u && a <= kMaxUserAddress; }

// True when every page of the range is in memory with one of these protections. VirtualQuery walks the whole region
// around an address: 5-93 ms per call in the game's multi-GB blocks (measured 2026-12-23). This asks for the pages only.
bool pages_have(std::uintptr_t addr, std::size_t bytes, DWORD mask) noexcept
{
    PSAPI_WORKING_SET_EX_INFORMATION info[4]{};
    const std::uintptr_t first = addr & ~(kPage - 1u);
    const std::uintptr_t count = (addr + bytes - 1u - first) / kPage + 1u;
    if (count > std::size(info)) return false;
    for (std::uintptr_t i = 0u; i < count; ++i) info[i].VirtualAddress = reinterpret_cast<void*>(first + i * kPage);
    if (!K32QueryWorkingSetEx(GetCurrentProcess(), info, static_cast<DWORD>(count * sizeof(info[0])))) return false;
    for (std::uintptr_t i = 0u; i < count; ++i) {
        const auto& a = info[i].VirtualAttributes;
        const DWORD prot = static_cast<DWORD>(a.Win32Protection);
        if (!a.Valid || (prot & (PAGE_GUARD | PAGE_NOACCESS)) != 0u || (prot & mask) == 0u) return false;
    }
    return true;
}

bool readable(std::uintptr_t addr, std::size_t bytes) noexcept
{
    if (!canonical(addr) || bytes == 0u) return false;
    if (addr > std::numeric_limits<std::uintptr_t>::max() - bytes || addr + bytes > kMaxUserAddress + 1u)
        return false;
    if (pages_have(addr, bytes, kReadMask)) return true;
    MEMORY_BASIC_INFORMATION mbi{}; // paged out or a long range: the slow way
    if (!VirtualQuery(reinterpret_cast<const void*>(addr), &mbi, sizeof(mbi))) return false;
    if (mbi.State != MEM_COMMIT || (mbi.Protect & (PAGE_GUARD | PAGE_NOACCESS)) != 0u ||
        (mbi.Protect & kReadMask) == 0u)
        return false;
    return addr + bytes <= reinterpret_cast<std::uintptr_t>(mbi.BaseAddress) + mbi.RegionSize;
}

// The pages checked last: a walk over many small records asks once per page.
struct RegionCache {
    std::uintptr_t base = 0u;
    std::uintptr_t end = 0u;
};

bool readable_cached(std::uintptr_t addr, std::size_t bytes, RegionCache& c) noexcept
{
    if (addr >= c.base && addr < c.end && bytes <= c.end - addr) return true;
    if (!readable(addr, bytes)) return false;
    c.base = addr & ~(kPage - 1u);
    c.end = (addr + bytes + kPage - 1u) & ~(kPage - 1u);
    return true;
}

bool read_cached(std::uintptr_t addr, void* dst, std::size_t len, RegionCache& c) noexcept
{
    if (!readable_cached(addr, len, c)) return false;
    __try {
        std::memcpy(dst, reinterpret_cast<const void*>(addr), len);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        c = {};
        return false;
    }
}

bool read_bytes(std::uintptr_t addr, void* dst, std::size_t len) noexcept
{
    if (!readable(addr, len)) return false;
    __try {
        std::memcpy(dst, reinterpret_cast<const void*>(addr), len);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

template <typename T>
bool read_val(std::uintptr_t addr, T& out) noexcept { return read_bytes(addr, &out, sizeof(T)); }

bool pe_matches(std::uintptr_t base) noexcept
{
    IMAGE_DOS_HEADER dos{};
    if (!read_val(base, dos) || dos.e_magic != IMAGE_DOS_SIGNATURE || dos.e_lfanew < 0 || dos.e_lfanew > 0x1000)
        return false;
    IMAGE_NT_HEADERS64 nt{};
    if (!read_val(base + static_cast<std::uintptr_t>(dos.e_lfanew), nt)) return false;
    return nt.Signature == IMAGE_NT_SIGNATURE && nt.OptionalHeader.Magic == IMAGE_NT_OPTIONAL_HDR64_MAGIC &&
           nt.OptionalHeader.SizeOfImage >= kImageSize && nt.FileHeader.TimeDateStamp == kTimestamp;
}

std::uintptr_t image_base() noexcept
{
    const std::uintptr_t cached = g_base.load(std::memory_order_acquire);
    if (cached != 0u && pe_matches(cached)) return cached;

    // The game exe is the main module: no need to walk the whole address space.
    const auto main_mod = reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr));
    if (main_mod != 0u && pe_matches(main_mod)) {
        g_base.store(main_mod, std::memory_order_release);
        return main_mod;
    }
    // Fallback (launcher exe as main module): walk committed regions and match the PE fingerprint.
    // A failed walk is not repeated for 10 s (the walk is slow).
    static std::atomic<ULONGLONG> next_try{0};
    const ULONGLONG now = GetTickCount64();
    if (now < next_try.load(std::memory_order_acquire)) return 0u;
    next_try.store(now + 10000u, std::memory_order_release);
    std::uintptr_t cursor = 0x10000u;
    MEMORY_BASIC_INFORMATION mbi{};
    while (VirtualQuery(reinterpret_cast<const void*>(cursor), &mbi, sizeof(mbi)) != 0u) {
        const auto rb = reinterpret_cast<std::uintptr_t>(mbi.BaseAddress);
        const std::uintptr_t next = rb + mbi.RegionSize;
        if (mbi.State == MEM_COMMIT && mbi.AllocationBase == mbi.BaseAddress &&
            (mbi.Protect & (PAGE_GUARD | PAGE_NOACCESS)) == 0u && mbi.RegionSize >= sizeof(IMAGE_DOS_HEADER) &&
            pe_matches(rb)) {
            g_base.store(rb, std::memory_order_release);
            return rb;
        }
        if (next <= cursor) break;
        cursor = next;
    }
    return 0u;
}

bool exec_rva(std::uintptr_t rva) noexcept
{
    const std::uintptr_t base = image_base();
    if (base == 0u || rva >= kImageSize) return false;
    if (pages_have(base + rva, 1u, kExecMask)) return true;
    MEMORY_BASIC_INFORMATION mbi{};
    if (!VirtualQuery(reinterpret_cast<const void*>(base + rva), &mbi, sizeof(mbi))) return false;
    return mbi.State == MEM_COMMIT && (mbi.Protect & (PAGE_GUARD | PAGE_NOACCESS)) == 0u &&
           (mbi.Protect & kExecMask) != 0u;
}

// ---- TLS / script program -------------------------------------------------------------------------------

std::uintptr_t tls_block(std::int32_t slot) noexcept
{
    if (slot < 0 || slot >= 128) return 0u;
    const auto tls_array = static_cast<std::uintptr_t>(__readgsqword(0x58));
    if (tls_array < 0x10000u) return 0u;
    std::uintptr_t blk = 0u;
    if (!read_val(tls_array + static_cast<std::uintptr_t>(slot) * sizeof(std::uintptr_t), blk) || blk < 0x10000u)
        return 0u;
    return blk;
}

std::uintptr_t call_program_getter(std::uintptr_t fn_addr, std::uintptr_t ctx) noexcept
{
    __try {
        const auto fn = reinterpret_cast<std::uintptr_t (*)(std::uintptr_t)>(fn_addr);
        return fn(ctx);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0u;
    }
}

std::uintptr_t program_via_slot(std::uintptr_t base, std::int32_t slot) noexcept
{
    const std::uintptr_t blk = tls_block(slot);
    if (blk == 0u) return 0u;
    std::uintptr_t ctx = 0u;
    if (!read_val(blk + 0x1478u, ctx) || ctx < 0x10000u) return 0u;
    std::uintptr_t frame_base = 0u, cur_frame = 0u;
    if (!read_val(ctx + 0x40u, frame_base) || !read_val(ctx + 0x48u, cur_frame) || frame_base < 0x10000u ||
        cur_frame < frame_base)
        return 0u;
    std::uintptr_t vtbl = 0u;
    if (!read_val(ctx, vtbl) || vtbl < base || vtbl >= base + kImageSize) return 0u;
    std::uintptr_t fn4 = 0u;
    if (!read_val(vtbl + 0x20u, fn4) || fn4 < base || fn4 >= base + kImageSize) return 0u;
    if (!exec_rva(fn4 - base)) return 0u;
    const std::uintptr_t prog = call_program_getter(fn4, ctx);
    if (prog < 0x10000u) return 0u;
    std::uint32_t count = 0u;
    std::uintptr_t tab = 0u;
    if (!read_val(prog + 0x144u, count) || count == 0u || count > 64u || !read_val(prog + 0x148u, tab) ||
        tab < 0x10000u || !readable(tab, 24u))
        return 0u;
    return prog;
}

std::uintptr_t current_program(std::uintptr_t base, std::int32_t& out_slot) noexcept
{
    out_slot = -1;
    const std::int32_t cached = g_tls_slot.load(std::memory_order_acquire);
    if (cached >= 0 && cached < 128) {
        if (const std::uintptr_t p = program_via_slot(base, cached); p != 0u) {
            out_slot = cached;
            return p;
        }
    }
    for (std::int32_t k = 0; k < 128; ++k) {
        if (const std::uintptr_t p = program_via_slot(base, k); p != 0u) {
            g_tls_slot.store(k, std::memory_order_release);
            out_slot = k;
            return p;
        }
    }
    return 0u;
}

// The script heap of the context running now in this slot, 0 = none.
std::uintptr_t script_heap(std::int32_t slot) noexcept
{
    const std::uintptr_t blk = tls_block(slot);
    std::uintptr_t heap = 0u;
    return blk != 0u && read_val(blk + 0x1470u, heap) && heap >= 0x10000u ? heap : 0u;
}

std::uintptr_t resolve_strong(std::int32_t preferred_slot, std::uint32_t handle) noexcept
{
    if (handle == 0u) return 0u;
    std::int32_t slot = preferred_slot;
    if (slot < 0 || slot >= 128) slot = g_tls_slot.load(std::memory_order_acquire);
    const std::uintptr_t blk = tls_block(slot);
    if (blk == 0u) return 0u;
    std::uintptr_t heap = 0u;
    if (!read_val(blk + 0x1470u, heap) || heap < 0x10000u) return 0u;
    std::uintptr_t slots = 0u;
    std::uint32_t stride = 0u;
    if (!read_val(heap + 0x1610u, slots) || slots < 0x10000u || !read_val(heap + 0x161Cu, stride) ||
        stride < sizeof(std::uint64_t) || stride > 0x1000u)
        return 0u;
    const std::uintptr_t entry =
        slots + static_cast<std::uintptr_t>((handle >> 4u) & 0xFFFFFFu) * static_cast<std::uintptr_t>(stride);
    std::uint64_t tagged = 0u;
    if (!read_val(entry, tagged)) return 0u;
    return static_cast<std::uintptr_t>(tagged & 0x00FFFFFFFFFFFFFFULL);
}

bool pin_task(std::uintptr_t base, std::uint64_t holder[4], std::uintptr_t task) noexcept
{
    std::memset(holder, 0, sizeof(std::uint64_t) * 4u);
    __try {
        const auto fn = reinterpret_cast<void (*)(void*, void*)>(base + kRvaTaskPin);
        fn(holder, reinterpret_cast<void*>(task));
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        std::memset(holder, 0, sizeof(std::uint64_t) * 4u);
        return false;
    }
}

bool unpin_task(std::uintptr_t base, std::uint64_t holder[4]) noexcept
{
    __try {
        const auto fn = reinterpret_cast<void (*)(void*, void*)>(base + kRvaTaskUnpin);
        fn(holder, nullptr);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

// ---- script task token scan (resumable, a few batches per call) ---------------------------------------

constexpr std::uint32_t kBatchesPerCall = 24u;
constexpr std::uint32_t kRecStride = 136u;
constexpr std::uint32_t kBatch = 64u;

struct TypeRange {
    std::uintptr_t mod;
    std::uint64_t reserved;
    std::uint32_t base_token;
    std::uint32_t end_token;
};
static_assert(sizeof(TypeRange) == 24u);

struct TokenState {
    std::uintptr_t prog = 0u, tab = 0u;
    std::uint32_t count = 0u;
    std::uint32_t token = 0u;       // found token (0 = not yet)
    bool absent = false;            // full scan finished without a hit
    std::uint32_t range_index = 0u;
    std::uint32_t next_token = 0u;
    bool resume = false;
};

TokenState g_tok;

// Returns the token, or 0 (not found yet / absent).
std::uint32_t find_token(std::uintptr_t base, std::int32_t& out_slot, std::uintptr_t& out_prog) noexcept
{
    out_prog = current_program(base, out_slot);
    if (out_prog == 0u) return 0u;
    std::uintptr_t tab = 0u;
    std::uint32_t count = 0u;
    if (!read_val(out_prog + 0x148u, tab) || tab < 0x10000u || !read_val(out_prog + 0x144u, count) || count == 0u ||
        count > 64u)
        return 0u;

    if (g_tok.prog != out_prog || g_tok.tab != tab || g_tok.count != count) {
        g_tok = {};
        g_tok.prog = out_prog;
        g_tok.tab = tab;
        g_tok.count = count;
    }
    if (g_tok.token != 0u) return g_tok.token;
    if (g_tok.absent) return 0u;

    RegionCache rc{};
    static std::uint8_t buf[kBatch * kRecStride];
    std::uint32_t batches = 0u;

    for (std::uint32_t i = g_tok.range_index; i < count; ++i) {
        TypeRange e{};
        if (!read_cached(tab + static_cast<std::uintptr_t>(i) * sizeof(TypeRange), &e, sizeof(e), rc) ||
            e.mod < 0x10000u || e.end_token <= e.base_token || e.end_token - e.base_token > 200000u) {
            g_tok.resume = false;
            continue;
        }
        std::uintptr_t recs = 0u;
        if (!read_cached(e.mod + 0x30u, &recs, sizeof(recs), rc) || recs < 0x10000u) {
            g_tok.resume = false;
            continue;
        }
        std::uint32_t first = e.base_token;
        if (g_tok.resume && g_tok.range_index == i && g_tok.next_token >= e.base_token &&
            g_tok.next_token < e.end_token)
            first = g_tok.next_token;
        for (; first < e.end_token; first += kBatch) {
            if (batches >= kBatchesPerCall) {
                g_tok.range_index = i;
                g_tok.next_token = first;
                g_tok.resume = true;
                return 0u;
            }
            ++batches;
            const std::uint32_t n = std::min<std::uint32_t>(kBatch, e.end_token - first);
            const std::uintptr_t blk =
                recs + static_cast<std::uintptr_t>(first - e.base_token) * static_cast<std::uintptr_t>(kRecStride);
            if (!read_cached(blk, buf, static_cast<std::size_t>(n) * kRecStride, rc)) break;
            for (std::uint32_t t = 0u; t < n; ++t) {
                std::uint64_t h = 0u;
                std::memcpy(&h, buf + static_cast<std::size_t>(t) * kRecStride + 0x10u, sizeof(h));
                if (h == kVehicleTaskTypeHash) {
                    g_tok.token = first + t;
                    g_tok.resume = false;
                    return g_tok.token;
                }
            }
        }
        g_tok.resume = false;
        g_tok.range_index = i + 1u;
    }
    g_tok.absent = true;
    return 0u;
}

// ---- ped spawn token -------------------------------------------------------------------------------------

// VISE 0.8.0 looks for it in one TLS slot only and finds no program there (Vodka 2026-12-18), so we look ourselves.
constexpr std::uint64_t kPedTaskTypeHash = 0x50C400F33D4A0D55ULL;
constexpr std::uint64_t kObjectTaskTypeHash = 0x5A67CA801EB43EC7ULL; // as in VISE core_dll.cpp
constexpr std::uint64_t kCreateObjectNative = 0xB5D931480F975EE7ULL; // OBJECT::CREATE_OBJECT_NO_OFFSET
constexpr std::uint64_t kCreatePedNative = 0x84FAC91ED5FE7B56ULL; // PED::_CREATE_PED_OUTFIT_VARIANT

// Token of this type in the program, 0 = none. One full pass (VISE's bound of 8192 batches).
std::uint32_t full_token_scan(std::uintptr_t prog, std::uint64_t type_hash) noexcept
{
    std::uintptr_t tab = 0u;
    std::uint32_t count = 0u;
    if (prog == 0u || !read_val(prog + 0x148u, tab) || !read_val(prog + 0x144u, count) || count > 64u) return 0u;
    RegionCache rc{};
    static std::uint8_t buf[kBatch * kRecStride];
    std::uint32_t batches = 0u;
    for (std::uint32_t i = 0u; i < count; ++i) {
        TypeRange e{};
        std::uintptr_t recs = 0u;
        if (!read_cached(tab + static_cast<std::uintptr_t>(i) * sizeof(TypeRange), &e, sizeof(e), rc) ||
            e.mod < 0x10000u || e.end_token <= e.base_token || e.end_token - e.base_token > 200000u ||
            !read_cached(e.mod + 0x30u, &recs, sizeof(recs), rc) || recs < 0x10000u)
            continue;
        for (std::uint32_t first = e.base_token; first < e.end_token && batches < 8192u; first += kBatch) {
            ++batches;
            const std::uint32_t n = std::min<std::uint32_t>(kBatch, e.end_token - first);
            if (!read_cached(recs + static_cast<std::uintptr_t>(first - e.base_token) * kRecStride, buf,
                             static_cast<std::size_t>(n) * kRecStride, rc))
                break;
            for (std::uint32_t t = 0u; t < n; ++t) {
                std::uint64_t h = 0u;
                std::memcpy(&h, buf + static_cast<std::size_t>(t) * kRecStride + 0x10u, sizeof(h));
                if (h == type_hash) return first + t;
            }
        }
    }
    return 0u;
}

} // namespace

// Read only: is there a task token for script objects? (VISE::_CREATE_OBJECT answers 0, 2026-12-18.)
TokenScan scan_object_token() noexcept
{
    TokenScan r{};
    const std::uintptr_t base = image_base();
    if (base == 0u) return r;
    const std::uintptr_t prog = current_program(base, r.slot);
    r.program = prog != 0u;
    r.object = full_token_scan(prog, kObjectTaskTypeHash);
    r.ped = full_token_scan(prog, kPedTaskTypeHash); // control: this one is known to work
    return r;
}

bool game_ready() noexcept
{
    return image_base() != 0u && exec_rva(kRvaTaskPin) && exec_rva(kRvaTaskUnpin);
}

Submit submit_give(const vise::Host& host, vise::NativeHandle ped, std::uint32_t item_hash, int count, Fit fit,
                   GiveTask& out, const char** reason, std::uint32_t quantity) noexcept
{
    out = {};
    const char* dummy = nullptr;
    if (!reason) reason = &dummy;
    *reason = "";
    if (!ped.valid() || item_hash == 0u || count <= 0) {
        *reason = "invalid_args";
        return Submit::Failed;
    }
    const std::uintptr_t base = image_base();
    if (base == 0u) {
        *reason = "wrong_game_build";
        return Submit::Failed;
    }
    if (!exec_rva(kRvaTaskPin) || !exec_rva(kRvaTaskUnpin)) {
        *reason = "pin_rva_not_exec";
        return Submit::Failed;
    }
    std::int32_t slot = -1;
    std::uintptr_t prog = 0u;
    const std::uint32_t token = find_token(base, slot, prog);
    if (token == 0u) {
        if (prog == 0u) {
            *reason = "no_script_program";
            return Submit::Retry;
        }
        if (g_tok.absent) {
            *reason = "no_task_token";
            return Submit::Failed;
        }
        *reason = "token_scan_running";
        return Submit::Retry;
    }

    // {ped.lo, ped.hi, 0, 0, item, count | quantity<<32, 0xE4DF46D5<<32, fit, 0, token}
    vise::NativeCall nc{};
    nc.push_handle(ped);
    nc.push_u64(0u);
    nc.push_u64(0u);
    nc.push_u64(static_cast<std::uint64_t>(item_hash));
    // low word 1 = exact quantity; -1 suits weapons and clothing, counted items (consumables) need a real number
    nc.push_u64(static_cast<std::uint64_t>(static_cast<std::uint32_t>(count)) |
                (static_cast<std::uint64_t>(quantity) << 32u));
    nc.push_u64(0xE4DF46D5ULL << 32u);
    nc.push_u64(static_cast<std::uint64_t>(fit));
    nc.push_u64(0u);
    nc.push_u64(static_cast<std::uint64_t>(token));

    if (host.invoke_native(kGiveItemNative, nc) != VISE_OK) {
        *reason = "native_call_failed";
        return Submit::Failed;
    }
    const auto task = static_cast<std::uintptr_t>(nc.return_u64());
    if (task < 0x10000u || !readable(task, 0x40u)) {
        *reason = "bad_task_ptr";
        return Submit::Failed;
    }
    if (!pin_task(base, out.holder, task)) {
        out = {};
        *reason = "pin_failed";
        return Submit::Failed;
    }
    out.active = true;
    out.strong_handle = static_cast<std::uint32_t>(out.holder[0]);
    out.tls_slot = (slot >= 0) ? slot : g_tls_slot.load(std::memory_order_acquire);
    out.frames = 0;
    out.max_frames = 90;
    return Submit::Ok;
}

int poll_give(GiveTask& task) noexcept
{
    if (!task.active) return -1;
    if (task.strong_handle == 0u) {
        task.active = false;
        return 1;
    }
    const std::uintptr_t base = image_base();
    if (base == 0u || !exec_rva(kRvaTaskUnpin)) {
        task.active = false;
        return -1;
    }
    // the game swaps the heap with the script: reading or unpinning in another one would hit a foreign handle
    if (task.owner != 0u && script_heap(task.tls_slot) != task.owner) return 0;
    const std::uintptr_t at = resolve_strong(task.tls_slot, task.strong_handle);
    std::uint64_t q[8]{};
    if (at >= 0x10000u && read_bytes(at, q, sizeof(q))) {
        const auto status = static_cast<std::uint32_t>((q[2] >> 16u) & 0xFFu);
        if (status >= 5u) {
            (void)unpin_task(base, task.holder);
            task.active = false;
            return status == 5u ? 1 : -1;
        }
    }
    if (++task.frames >= task.max_frames) {
        // A still-running task must never be unpinned (corrupts the script heap): leave it pinned.
        task.active = false;
        return -1;
    }
    return 0;
}

// ---- ped spawn ------------------------------------------------------------------------------------------

namespace {
// Send a create call and keep its task alive until poll_give releases it.
bool submit_create(const vise::Host& host, std::uintptr_t base, std::int32_t slot, std::uint64_t native,
                   vise::NativeCall& nc, bool& off, GiveTask& out, const char** reason) noexcept
{
    if (host.invoke_native(native, nc) != VISE_OK) {
        off = true;
        *reason = "native_call_failed";
        return false;
    }
    const auto task = static_cast<std::uintptr_t>(nc.return_u64());
    if (task < 0x10000u || !readable(task, 0x40u)) {
        *reason = "no_task";
        return false;
    }
    if (!pin_task(base, out.holder, task)) {
        out = {};
        off = true;
        *reason = "pin_failed";
        return false;
    }
    out.active = true;
    out.strong_handle = static_cast<std::uint32_t>(out.holder[0]);
    out.tls_slot = slot;
    out.owner = script_heap(slot);
    if (out.strong_handle == 0u || out.owner == 0u) { // could never be released safely: stop spawning
        off = true;
        *reason = "pin_unusable";
        return false;
    }
    out.max_frames = 0x7FFFFFFF; // never given up: a running task stays pinned until the game finishes it
    return true;
}
} // namespace

// The same call, argument for argument, as VISE's ped_spawn.cpp (GPLv3, letilav0).
bool submit_ped(const vise::Host& host, std::uint64_t model, float x, float y, float z, float heading, GiveTask& out,
                const char** reason) noexcept
{
    static bool off = false;
    static std::uintptr_t last_prog = 0u;
    static std::uint32_t token = 0u;
    out = {};
    const std::uintptr_t base = image_base();
    if (off || base == 0u || !exec_rva(kRvaTaskPin) || !exec_rva(kRvaTaskUnpin)) {
        *reason = off ? "off_after_fault" : "wrong_game_build";
        return false;
    }
    std::int32_t slot = -1;
    const std::uintptr_t prog = current_program(base, slot);
    if (prog == 0u) {
        *reason = "no_script_program";
        return false;
    }
    if (prog != last_prog || token == 0u) {
        last_prog = prog;
        token = full_token_scan(prog, kPedTaskTypeHash);
    }
    if (token == 0u) {
        *reason = "no_task_token";
        return false;
    }
    std::uint32_t xb = 0u, yb = 0u, zb = 0u;
    std::memcpy(&xb, &x, 4);
    std::memcpy(&yb, &y, 4);
    std::memcpy(&zb, &z, 4);
    vise::NativeCall nc{};
    nc.push_u64(model);
    nc.push_u64(static_cast<std::uint64_t>(xb) | (static_cast<std::uint64_t>(yb) << 32u));
    nc.push_u64(zb);
    nc.push_f32(heading);
    for (const std::uint64_t cell : {1ULL, 0ULL, 1ULL, 0ULL, 0ULL,
                                     static_cast<std::uint64_t>(static_cast<std::uint32_t>(-15793149)), 1ULL, 0ULL, 0ULL})
        nc.push_u64(cell);
    nc.push_u64(token);
    return submit_create(host, base, slot, kCreatePedNative, nc, off, out, reason);
}

// The same call as VISE's object_spawn.cpp (GPLv3, letilav0), with the token found our way. Static, not networked.
bool submit_object(const vise::Host& host, std::uint64_t model, float x, float y, float z, GiveTask& out,
                   const char** reason) noexcept
{
    static bool off = false;
    out = {};
    const std::uintptr_t base = image_base();
    if (off || base == 0u || !exec_rva(kRvaTaskPin) || !exec_rva(kRvaTaskUnpin)) {
        *reason = off ? "off_after_fault" : "wrong_game_build";
        return false;
    }
    std::int32_t slot = -1;
    const std::uintptr_t prog = current_program(base, slot);
    const std::uint32_t token = full_token_scan(prog, kObjectTaskTypeHash);
    if (token == 0u) {
        *reason = prog == 0u ? "no_script_program" : "no_task_token";
        return false;
    }
    std::uint32_t xb = 0u, yb = 0u, zb = 0u;
    std::memcpy(&xb, &x, 4);
    std::memcpy(&yb, &y, 4);
    std::memcpy(&zb, &z, 4);
    vise::NativeCall nc{};
    // model, x|y, z, networked, script host, padding, dynamic, force object, flags, callback, token
    for (const std::uint64_t cell : {model, static_cast<std::uint64_t>(xb) | (static_cast<std::uint64_t>(yb) << 32u),
                                     static_cast<std::uint64_t>(zb), 0ULL, 1ULL, 0ULL, 0ULL, 0ULL, 0ULL, 0ULL,
                                     static_cast<std::uint64_t>(token)})
        nc.push_u64(cell);
    return submit_create(host, base, slot, kCreateObjectNative, nc, off, out, reason);
}

// ---- inventory give --------------------------------------------------------------------------------------

namespace {

constexpr std::uintptr_t kRvaPedFromHandle = 0x00350170u; // (handle*) -> ped object
constexpr std::uintptr_t kRvaInventoryOf   = 0x050AB0D0u; // (ped id u32 at ped+0x9C) -> inventory
constexpr std::uintptr_t kRvaInventoryGive = 0x02EE4C60u; // (inventory+0x190, out id*, request*, callback*)

// First bytes of the three functions on 1.0.2.1: another build or a foreign hook turns the path off.
constexpr std::uint8_t kPedFromHandleBytes[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8, 0x56, 0x71, 0x0E, 0x00};
constexpr std::uint8_t kInventoryOfBytes[]   = {0x48, 0x83, 0xEC, 0x28, 0xE8, 0x17, 0x00, 0x00,
                                                0x00, 0x48, 0x85, 0xC0, 0x74, 0x09, 0x48, 0x8B};
constexpr std::uint8_t kInventoryGiveBytes[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54,
                                                0x56, 0x57, 0x55, 0x53, 0x48, 0x81, 0xEC, 0xD8};

template <std::size_t N>
bool prologue(std::uintptr_t base, std::uintptr_t rva, const std::uint8_t (&want)[N]) noexcept
{
    std::uint8_t got[N]{};
    return exec_rva(rva) && read_bytes(base + rva, got, N) && std::memcmp(got, want, N) == 0;
}

// The request and callback blocks are zero apart from the four fields set here.
bool inventory_call(std::uintptr_t base, const vise::NativeHandle& ped, std::uint32_t item, std::uint32_t rounds,
                    std::uint32_t& transaction, const char** reason)
{
    const auto obj = reinterpret_cast<std::uintptr_t (*)(const vise::NativeHandle*)>(base + kRvaPedFromHandle)(&ped);
    if (obj == 0u || !readable(obj, 0xA0u)) {
        *reason = "no_ped_object";
        return false;
    }
    std::uint32_t id = 0u;
    std::memcpy(&id, reinterpret_cast<const void*>(obj + 0x9Cu), sizeof(id));
    const auto bag = reinterpret_cast<std::uintptr_t (*)(std::uint32_t)>(base + kRvaInventoryOf)(id);
    if (bag == 0u || !readable(bag, 0x1A0u)) {
        *reason = "no_inventory";
        return false;
    }
    alignas(16) std::uint32_t request[0x88 / 4]{};
    alignas(16) std::uint32_t callback[0x70 / 4]{};
    request[0x64 / 4] = item;
    request[0x70 / 4] = 0xBC93F7C8u; // add reason
    request[0x74 / 4] = rounds;
    request[0x78 / 4] = 0xA1212100u;
    reinterpret_cast<void (*)(std::uintptr_t, std::uint32_t*, const std::uint32_t*, const std::uint32_t*)>(
        base + kRvaInventoryGive)(bag + 0x190u, &transaction, request, callback);
    if (transaction == 0u) *reason = "inventory_refused";
    return transaction != 0u;
}

} // namespace

bool give_inventory(const vise::NativeHandle& ped, std::uint32_t item_hash, std::uint32_t rounds,
                    const char** reason) noexcept
{
    static bool broken = false;
    const std::uintptr_t base = image_base();
    if (broken || base == 0u) {
        *reason = broken ? "off_after_fault" : "wrong_game_build";
        return false;
    }
    if (!prologue(base, kRvaPedFromHandle, kPedFromHandleBytes) ||
        !prologue(base, kRvaInventoryOf, kInventoryOfBytes) ||
        !prologue(base, kRvaInventoryGive, kInventoryGiveBytes)) {
        *reason = "code_mismatch";
        return false;
    }
    std::uint32_t transaction = 0u;
    __try {
        return inventory_call(base, ped, item_hash, rounds, transaction, reason);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        broken = true;
        *reason = "fault";
        return false;
    }
}

// ---- weapon parts (diagnosis) ----------------------------------------------------------------------------
// Layout from the game code of _ADD_WEAPON_OBJECT_COMPONENTS (ReverseEngineering/FINDINGS.md). Nothing is written.

namespace {

constexpr std::uintptr_t kRvaWeaponFromHandle = 0x0133BBD0u; // (handle*) -> weapon object
constexpr std::uintptr_t kRvaWeaponManagerOf  = 0x04F39FD0u; // (u32 at weapon+0x9C) -> component holder
constexpr std::uintptr_t kRvaComponentTable   = 0x0A922F88u; // global: registry of components
constexpr std::uintptr_t kRvaComponentBase    = 0x0AB83EC0u; // global: base of the registry's entries
constexpr std::uint8_t kWeaponFromHandleBytes[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8, 0xF6, 0xB6, 0x0F, 0xFF};
constexpr std::uint8_t kWeaponManagerOfBytes[]  = {0x89, 0xC8, 0x25, 0x00, 0x00, 0x3E, 0x00, 0x3D, 0x00, 0x00};

template <typename T>
T peek(std::uintptr_t at) // only inside the SEH blocks below
{
    return *reinterpret_cast<const T*>(at);
}

bool parts_call(std::uintptr_t base, const vise::NativeHandle& weapon, WeaponParts& out, const char** reason)
{
    const auto obj =
        reinterpret_cast<std::uintptr_t (*)(const vise::NativeHandle*)>(base + kRvaWeaponFromHandle)(&weapon);
    if (obj == 0u) {
        *reason = "no_weapon_object";
        return false;
    }
    const auto holder =
        reinterpret_cast<std::uintptr_t (*)(std::uint32_t)>(base + kRvaWeaponManagerOf)(peek<std::uint32_t>(obj + 0x9Cu));
    const std::uintptr_t list = holder != 0u ? peek<std::uintptr_t>(holder + 0x1F08u) : 0u;
    if (list == 0u) {
        *reason = "no_part_list";
        return false;
    }
    out.count = peek<std::uint32_t>(list + 0x1C4u);
    if (out.count > 40u) {
        *reason = "bad_count";
        return false;
    }
    for (std::uint32_t i = 0u; i < out.count; ++i) {
        const auto item = peek<std::uintptr_t>(list + 0x1C8u + i * 8u);
        out.part[i].id = peek<std::uint32_t>(item + 0x20u);
        out.part[i].slot = peek<std::uint32_t>(peek<std::uintptr_t>(item + 0x10u) + 0x0Cu);
    }
    return true;
}

} // namespace

bool read_weapon_parts(const vise::NativeHandle& weapon, WeaponParts& out, const char** reason) noexcept
{
    const std::uintptr_t base = image_base();
    if (base == 0u || !prologue(base, kRvaWeaponFromHandle, kWeaponFromHandleBytes) ||
        !prologue(base, kRvaWeaponManagerOf, kWeaponManagerOfBytes)) {
        *reason = "code_mismatch";
        return false;
    }
    __try {
        return parts_call(base, weapon, out, reason);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        *reason = "fault";
        return false;
    }
}

int component_state(std::uint32_t name) noexcept
{
    const std::uintptr_t base = image_base();
    if (base == 0u || name == 0u) return -1;
    __try {
        const auto table = peek<std::uintptr_t>(base + kRvaComponentTable);
        if (table == 0u) return -1;
        const auto count = peek<std::uint32_t>(table + 0x14u);
        const auto offsets = peek<std::uintptr_t>(table + 0x18u);
        const auto heap = peek<std::uintptr_t>(base + kRvaComponentBase);
        for (std::uint32_t i = 0u; i < count && i < 100000u; ++i) {
            const auto off = peek<std::uint32_t>(offsets + i * 4u);
            if (off == 0u) continue;
            const std::uintptr_t entry = heap + off;
            if (peek<std::uint32_t>(entry + 0x20u) == name) return peek<std::uint8_t>(entry + 0x19u) != 0u ? 1 : 0;
        }
        return -1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return -1;
    }
}

// ---- outfits ---------------------------------------------------------------------------------------------

namespace {

constexpr std::uintptr_t kRvaOutfitCatalogCount = 0x0AB566BCu;
constexpr std::uintptr_t kRvaOutfitCatalogs     = 0x0AB566C0u;
constexpr std::uintptr_t kRvaOutfitPool         = 0x078A34D0u;
constexpr std::uint32_t kMaxOutfitItems = 256u;

struct RawOutfitCatalog {
    std::uintptr_t vtable;
    std::uint32_t capacity;
    std::uint32_t count;
    std::uintptr_t dense_array;
    std::uint32_t groups_n;
    std::uint32_t pad1c;
    std::uintptr_t groups;
    std::uint8_t ready;
    std::uint8_t pad29[7];
};
static_assert(sizeof(RawOutfitCatalog) == 0x30);

struct Category {
    std::uint32_t hash;
    int kind; // 1 clothing, 2 body
    const char* name;
};
constexpr Category kCategories[] = {
    {0x97FB5EE9u, 0, "skin"}, // unclassified before 2026-12-14: 8 player items with only the tags 2D497CDB + 97FB5EE9; officer copy kept his skin
    {0xAC82AD6Bu, 1, "fullbody"},
    {0xCB9390D3u, 1, "beltattachment"}, // police extras without a category name (officer item list 2026-12-17)
    {0xE193801Eu, 1, "legholster"},
    {0x62835DE4u, 1, "armorloadout"},
    {0xBF718B3Au, 1, "balaclava"},
    {0x20AAFA4Du, 1, "altfullbody"},
    {0x5E03C64Bu, 1, "proxyfullbody"},
    {0xE067789Fu, 1, "dress"},
    {0xF6DA9DB6u, 1, "altdress"},
    {0x98647411u, 1, "proxydress"},
    {0x596DBAB8u, 1, "costume"},
    {0x9C8E8332u, 1, "altcostume"},
    {0xA5314752u, 1, "proxycostume"},
    {0x1FA32872u, 1, "swimsuit"},
    {0x12E116B2u, 1, "altswimsuit"},
    {0xDBF778A1u, 1, "proxyswimsuit"},
    {0x9925C067u, 1, "hats"},
    {0x1D79B81Cu, 1, "althats"},
    {0xF9C3EB12u, 1, "proxyhats"},
    {0x119F1244u, 1, "helmets"},
    {0xFC12C26Eu, 1, "althelmets"},
    {0x6AA98185u, 1, "proxyhelmets"},
    {0xD49A5421u, 1, "shades"},
    {0xBE054C73u, 1, "altshades"},
    {0x1C1DD8CEu, 1, "proxyshades"},
    {0x7A4CDFC3u, 1, "goggles"},
    {0xBD36AE49u, 1, "altgoggles"},
    {0x3599A872u, 1, "proxygoggles"},
    {0x7505EF42u, 1, "masks"},
    {0xAD29236Eu, 1, "altmasks"},
    {0xD06BD5B2u, 1, "proxymasks"},
    {0xB8F8D0AEu, 1, "bandanas"},
    {0x2406AF37u, 1, "altbandanas"},
    {0x5519B61Au, 1, "proxybandanas"},
    {0x1B3E549Cu, 1, "shirts"},
    {0xD0C4E8D3u, 1, "altshirts"},
    {0xC4F25EB5u, 1, "proxyshirts"},
    {0xB7174333u, 1, "tshirts"},
    {0x2530336Du, 1, "alttshirts"},
    {0x1D36A415u, 1, "proxytshirts"},
    {0x3F50F104u, 1, "tanktops"},
    {0xCDC8E407u, 1, "alttanktops"},
    {0xC18815D6u, 1, "proxytanktops"},
    {0x690FFEE0u, 1, "sweatshirts"},
    {0x2CAA4535u, 1, "altsweatshirts"},
    {0x332E92D8u, 1, "proxysweatshirts"},
    {0x70D4BE6Au, 1, "hoodies"},
    {0x0818A780u, 1, "althoodies"},
    {0x7C3C43E7u, 1, "proxyhoodies"},
    {0x34596CE1u, 1, "basetops"},
    {0xB094E700u, 1, "altbasetops"},
    {0x05DCC7A8u, 1, "proxybasetops"},
    {0xA997270Cu, 1, "bras"},
    {0x05028601u, 1, "altbras"},
    {0xF8B760F6u, 1, "proxybras"},
    {0xB26E035Du, 1, "lingerie"},
    {0x156C4292u, 1, "altlingerie"},
    {0x8BE5B104u, 1, "proxylingerie"},
    {0xB82D0DBAu, 1, "jackets"},
    {0xAD664D61u, 1, "altjackets"},
    {0x53D302D9u, 1, "proxyjackets"},
    {0xE06D30CEu, 1, "coats"},
    {0xECE2D351u, 1, "altcoats"},
    {0x9DEBFCC2u, 1, "proxycoats"},
    {0x485EE834u, 1, "vests"},
    {0x52B16A2Eu, 1, "altvests"},
    {0x995B4F19u, 1, "proxyvests"},
    {0xAC641C9Au, 1, "gilets"},
    {0x69BE105Fu, 1, "altgilets"},
    {0x58FED40Cu, 1, "proxygilets"},
    {0x1D4C528Au, 1, "pants"},
    {0xC9A23663u, 1, "altpants"},
    {0xAED56539u, 1, "proxypants"},
    {0x917311A8u, 1, "shorts"},
    {0x49C12CE0u, 1, "altshorts"},
    {0xF5D208E9u, 1, "proxyshorts"},
    {0xA0E3AB7Fu, 1, "skirts"},
    {0xDAB87ACEu, 1, "altskirts"},
    {0xFC364CF7u, 1, "proxyskirts"},
    {0x4E347DC1u, 1, "basebottoms"},
    {0x6EDE472Eu, 1, "altbasebottoms"},
    {0x121D2B2Bu, 1, "proxybasebottoms"},
    {0x768BC00Au, 1, "undies"},
    {0x3E3E663Eu, 1, "altundies"},
    {0xC78A7E1Bu, 1, "proxyundies"},
    {0x777EC6EFu, 1, "boots"},
    {0x2393DFC8u, 1, "altboots"},
    {0xABDEF141u, 1, "proxyboots"},
    {0xD7C6BADDu, 1, "shoes"},
    {0xC694E875u, 1, "altshoes"},
    {0xF861E7CAu, 1, "proxyshoes"},
    {0x7B420F92u, 1, "socks"},
    {0x0F8C1911u, 1, "altsocks"},
    {0x6034E61Eu, 1, "proxysocks"},
    {0x8D150D40u, 1, "handbags"},
    {0xB699A081u, 1, "althandbags"},
    {0x5FA93914u, 1, "proxyhandbags"},
    {0xA0D27180u, 1, "backpacks"},
    {0x874E227Fu, 1, "altbackpacks"},
    {0x1C25FCFFu, 1, "proxybackpacks"},
    {0xB57E3AA1u, 1, "dufflebags"},
    {0x9B20585Au, 1, "altdufflebags"},
    {0x6A3525F3u, 1, "proxydufflebags"},
    {0xBC87A0F7u, 1, "slings"},
    {0xF8F6EA7Du, 1, "altslings"},
    {0xB6AA477Fu, 1, "proxyslings"},
    {0x36F78B53u, 1, "bagstraps"},
    {0x198C9A6Eu, 1, "altbagstraps"},
    {0xBB96160Du, 1, "proxybagstraps"},
    {0xEABE0032u, 1, "gloves"},
    {0xBF41715Du, 1, "altgloves"},
    {0x8947A41Cu, 1, "proxygloves"},
    {0xBCC9A791u, 1, "headphones"},
    {0xC721C2ABu, 1, "altheadphones"},
    {0x29972BF5u, 1, "proxyheadphones"},
    {0xF8BB65BEu, 1, "armortorso"},
    {0xD61925EEu, 1, "altarmortorso"},
    {0x67C09EC8u, 1, "proxyarmortorso"},
    {0x8E88BCDEu, 1, "armorleg"},
    {0xF31023B4u, 1, "altarmorleg"},
    {0xD8814344u, 1, "proxyarmorleg"},
    {0x23858DCEu, 1, "armorarm"},
    {0xDF42DDF8u, 1, "altarmorarm"},
    {0x12805080u, 1, "proxyarmorarm"},
    {0x284F1925u, 1, "necklaces"},
    {0xC9789984u, 1, "altnecklaces"},
    {0x357638EAu, 1, "proxynecklaces"},
    {0x5FC29285u, 1, "neckwear"},
    {0xFE75E818u, 1, "altneckwear"},
    {0xE55253E8u, 1, "proxyneckwear"},
    {0x7FE84E9Eu, 1, "watches"},
    {0xFA35111Fu, 1, "altwatches"},
    {0x5B72184Au, 1, "proxywatches"},
    {0xE42FA6F7u, 1, "bracelets"},
    {0xA268ACAAu, 1, "altbracelets"},
    {0x0CA89E78u, 1, "proxybracelets"},
    {0x7939AA29u, 1, "rings"},
    {0x804BC50Du, 1, "altrings"},
    {0x7B434C9Au, 1, "proxyrings"},
    {0xA6D134C6u, 1, "belts"},
    {0xB630098Eu, 1, "altbelts"},
    {0xB2DB83A5u, 1, "proxybelts"},
    {0x44ED15BFu, 1, "belt"},
    {0x98C94A52u, 1, "altbelt"},
    {0x1500848Fu, 1, "proxybelt"},
    {0x926E2995u, 1, "holsters"},
    {0xC2A0155Bu, 1, "altholsters"},
    {0xBADF078Au, 1, "proxyholsters"},
    {0xCA21928Eu, 1, "holster"},
    {0xAA2B5507u, 1, "altholster"},
    {0xD255EF4Cu, 1, "proxyholster"},
    {0x3F7F3587u, 1, "badges"},
    {0x35BC0933u, 1, "altbadges"},
    {0x3ABFC3EEu, 1, "proxybadges"},
    {0x31F606EBu, 1, "badge"},
    {0x7E87B916u, 1, "altbadge"},
    {0xC184A9B7u, 1, "proxybadge"},
    {0xBF8F7A45u, 1, "radios"},
    {0x94B89806u, 1, "altradios"},
    {0xEF7405F0u, 1, "proxyradios"},
    {0x1A5C8A82u, 1, "ties"},
    {0x93050C02u, 1, "altties"},
    {0x8DAC80AFu, 1, "proxyties"},
    {0x5374A87Eu, 1, "patches"},
    {0x98C1C4CEu, 1, "altpatches"},
    {0xAE0CADF3u, 1, "proxypatches"},
    {0x877A2CF7u, 1, "suspenders"},
    {0x81332D8Cu, 1, "altsuspenders"},
    {0x507C807Du, 1, "proxysuspenders"},
    {0xDAE98552u, 1, "utilitybelts"},
    {0x2759A58Bu, 1, "altutilitybelts"},
    {0x6E8D4267u, 1, "proxyutilitybelts"},
    {0x378AD10Cu, 2, "heads"},
    {0xC43CD230u, 2, "altheads"},
    {0x61326BC9u, 2, "proxyheads"},
    {0x84533F51u, 2, "head"},
    {0x9F031B46u, 2, "althead"},
    {0xFC0A51E5u, 2, "proxyhead"},
    {0x864B03AEu, 2, "hair"},
    {0x7C3689DCu, 2, "althair"},
    {0xDCEE8C18u, 2, "proxyhair"},
    {0x50B18577u, 2, "beards"},
    {0x22246880u, 2, "altbeards"},
    {0x5BE79B71u, 2, "proxybeards"},
    {0x44D2709Fu, 2, "beard"},
    {0xB84DB493u, 2, "altbeard"},
    {0x85DC8364u, 2, "proxybeard"},
    {0x0BFB10DDu, 2, "mustaches"},
    {0x40CC8B1Fu, 2, "altmustaches"},
    {0xBE78B613u, 2, "proxymustaches"},
    {0x1A19EE85u, 2, "mustache"},
    {0xC0B887C0u, 2, "altmustache"},
    {0x3A9EBB1Cu, 2, "proxymustache"},
    {0xD85AD968u, 2, "facialhair"},
    {0x18635BFFu, 2, "altfacialhair"},
    {0x5AABA776u, 2, "proxyfacialhair"},
    {0x195075E9u, 2, "facial_hair"},
    {0xA3764FE9u, 2, "altfacial_hair"},
    {0x52AC8527u, 2, "proxyfacial_hair"},
    {0x0EAF8BBEu, 2, "eyebrows"},
    {0xEC457413u, 2, "alteyebrows"},
    {0x0B190E6Fu, 2, "proxyeyebrows"},
    {0x7C50AD43u, 2, "brows"},
    {0x4C7B7860u, 2, "altbrows"},
    {0xEE2301D5u, 2, "proxybrows"},
    {0xEA24B45Eu, 2, "eyes"},
    {0x87BBF6B1u, 2, "alteyes"},
    {0x53A7715Fu, 2, "proxyeyes"},
    {0xDE72533Bu, 2, "eyelashes"},
    {0x9FA9B61Du, 2, "alteyelashes"},
    {0xDD786BF7u, 2, "proxyeyelashes"},
    {0x83A664E7u, 2, "lashes"},
    {0x57FE9D90u, 2, "altlashes"},
    {0xB8B2C0C9u, 2, "proxylashes"},
    {0x96EDAE5Cu, 2, "teeth"},
    {0x5CA211D2u, 2, "altteeth"},
    {0xC348277Eu, 2, "proxyteeth"},
    {0xD13F87E1u, 2, "grills"},
    {0xC9CBE4EDu, 2, "altgrills"},
    {0x6F9F0FD6u, 2, "proxygrills"},
    {0x40EBE4EBu, 2, "bodies"},
    {0x238B6C2Eu, 2, "altbodies"},
    {0x0DD56D28u, 2, "proxybodies"},
    {0x8C255AA8u, 2, "body"},
    {0x645FE902u, 2, "altbody"},
    {0x187B52D3u, 2, "proxybody"},
    {0x602915C5u, 2, "hands"},
    {0xE3EA8559u, 2, "althands"},
    {0xA0895A80u, 2, "proxyhands"},
    {0x1889D3B0u, 2, "feet"},
    {0x29D4A386u, 2, "altfeet"},
    {0x1569967Bu, 2, "proxyfeet"},
    {0x0980B953u, 2, "nails"},
    {0x29764055u, 2, "altnails"},
    {0x009F5CBEu, 2, "proxynails"},
    {0xCBAAACFFu, 2, "tattoos"},
    {0xC27385F0u, 2, "alttattoos"},
    {0x0D9ADC35u, 2, "proxytattoos"},
    {0x53A1EC2Cu, 2, "makeup"},
    {0x7874AF79u, 2, "altmakeup"},
    {0x3FB0B673u, 2, "proxymakeup"},
    {0x775184B7u, 2, "chesthair"},
    {0x49EE9212u, 2, "altchesthair"},
    {0xFB4967A8u, 2, "proxychesthair"},
    {0x1B2AE76Cu, 2, "piercings"},
    {0x0F334493u, 2, "altpiercings"},
    {0x4835F342u, 2, "proxypiercings"},
    {0x8AC80303u, 2, "earrings"},
    {0xB37E0058u, 2, "altearrings"},
    {0xF88099C0u, 2, "proxyearrings"},
    {0xE4AC7830u, 2, "skin"},
    {0x654D9D0Cu, 2, "altskin"},
    {0x027684E7u, 2, "proxyskin"},
    {0x83BC550Au, 2, "haircolor"},
    {0x37AD23DBu, 2, "althaircolor"},
    {0x02CE73DCu, 2, "proxyhaircolor"},
    {0x23FFEE16u, 2, "hair_color"},
    {0x3669BD6Au, 2, "althair_color"},
    {0xBD92BE42u, 2, "proxyhair_color"},
    {0x435C1AA9u, 2, "beardcolor"},
    {0xCCCC0945u, 2, "altbeardcolor"},
    {0x01C2486Du, 2, "proxybeardcolor"},
    {0xD1819331u, 2, "browcolor"},
    {0x03B30925u, 2, "altbrowcolor"},
    {0x189C8173u, 2, "proxybrowcolor"},
    {0x9B8BCF80u, 2, "scars"},
    {0x9A3332BAu, 2, "altscars"},
    {0x85B038F1u, 2, "proxyscars"},
    {0xFC00606Fu, 2, "freckles"},
    {0x115E2BBFu, 2, "altfreckles"},
    {0x257A2F00u, 2, "proxyfreckles"},
    {0x129C4311u, 2, "stubble"},
    {0x52E3CAA6u, 2, "altstubble"},
    {0xF1875150u, 2, "proxystubble"},
    {0x47F5AEA8u, 2, "goatees"},
    {0xCD2BF30Eu, 2, "altgoatees"},
    {0x68A0437Fu, 2, "proxygoatees"},
    {0x87320C84u, 2, "sideburns"},
    {0xD962684Cu, 2, "altsideburns"},
    {0x1414113Eu, 2, "proxysideburns"},
};

// Walks the item catalogs once and fills in the category of every item in the list.
void fill_categories(std::uintptr_t base, std::vector<OutfitItem>& items) noexcept
{
    std::uint32_t n = 0u;
    std::uintptr_t cats = 0u;
    if (!read_val(base + kRvaOutfitCatalogCount, n) || n == 0u || n > 4u ||
        !read_val(base + kRvaOutfitCatalogs, cats) || cats < 0x10000u)
        return;
    RegionCache groups_rc{}, items_rc{};
    for (std::uint32_t b = 0u; b < n; ++b) {
        RawOutfitCatalog cat{};
        if (!read_val(cats + static_cast<std::uintptr_t>(b) * sizeof(cat), cat) || cat.ready != 1u ||
            cat.groups < 0x10000u || cat.dense_array < 0x10000u || cat.groups_n == 0u || cat.groups_n > 65536u)
            continue;
        for (std::uint32_t g = 0u; g < cat.groups_n; ++g) {
            std::uint8_t raw[0xD0]{};
            if (!read_cached(cat.groups + static_cast<std::uintptr_t>(g) * 0xD0u, raw, sizeof(raw), groups_rc)) break;
            for (std::uint32_t s = 0u; s < 16u; ++s) {
                if (raw[s] >= 0x80u) continue;
                std::uint32_t hash = 0u, dense = 0u;
                std::memcpy(&hash, raw + 0x10u + s * 12u, 4u);
                std::memcpy(&dense, raw + 0x14u + s * 12u, 4u);
                if (hash == 0u || dense >= cat.count) continue;
                for (OutfitItem& it : items) {
                    if (it.item != hash || it.slot != 0u) continue;
                    std::uint8_t rec[0x40]{};
                    if (!read_cached(cat.dense_array + static_cast<std::uintptr_t>(dense) * 0x58u, rec, sizeof(rec), items_rc))
                        continue;
                    std::uintptr_t tag_ptr = 0u;
                    std::uint16_t tag_n = 0u;
                    std::memcpy(&it.slot, rec + 0x18u, 4u);
                    std::memcpy(&tag_ptr, rec + 0x30u, 8u);
                    std::memcpy(&tag_n, rec + 0x38u, 2u);
                    for (std::uint32_t k = 0u; k < tag_n && k < 8u; ++k) {
                        std::uint32_t tag = 0u;
                        if (read_val(tag_ptr + static_cast<std::uintptr_t>(k) * 0x18u, tag) && tag != 0u)
                            it.tags[it.tag_count++] = tag;
                    }
                }
            }
        }
    }
}

} // namespace

bool read_outfit(std::uint32_t collection, std::vector<OutfitItem>& out) noexcept
{
    out.clear();
    const std::uintptr_t base = image_base();
    if (base == 0u || (collection & 0xFFFFu) == 0xFFFFu) return false;
    std::uint32_t pool_n = 0u;
    const std::uint32_t index = collection & 0xFFFFu;
    if (!read_val(base + kRvaOutfitPool + 4u, pool_n) || pool_n == 0u || pool_n > 4096u || index >= pool_n) return false;
    const std::uintptr_t entry = base + kRvaOutfitPool + 8u + static_cast<std::uintptr_t>(index) * 0x80u;
    std::uint16_t gen = 0u;
    std::uint8_t ready = 0u;
    std::uint32_t count = 0u;
    std::uintptr_t pairs = 0u;
    if (!read_val(entry + 0x78u, gen) || gen != static_cast<std::uint16_t>(collection >> 16) ||
        !read_val(entry + 0x7Bu, ready) || ready != 1u || !read_val(entry + 0x4Cu, count) ||
        !read_val(entry + 0x50u, pairs) || count > kMaxOutfitItems)
        return false;
    try {
        for (std::uint32_t i = 0u; i < count; ++i) {
            std::uint32_t pair[2]{};
            if (!read_val(pairs + static_cast<std::uintptr_t>(i) * 8u, pair)) return false;
            if (pair[0] == 0u) continue;
            OutfitItem it{};
            it.item = pair[0];
            it.variant = pair[1];
            out.push_back(it);
        }
    } catch (...) {
        return false;
    }
    fill_categories(base, out);
    return true;
}

bool read_outfit_record(std::uint32_t collection, std::uint8_t (&out)[0x80]) noexcept
{
    const std::uintptr_t base = image_base();
    const std::uint32_t index = collection & 0xFFFFu;
    std::uint32_t pool_n = 0u;
    if (base == 0u || !read_val(base + kRvaOutfitPool + 4u, pool_n) || pool_n > 4096u || index >= pool_n) return false;
    return read_bytes(base + kRvaOutfitPool + 8u + static_cast<std::uintptr_t>(index) * 0x80u, out, sizeof(out));
}

Kind category_kind(std::uint32_t hash, const char** name) noexcept
{
    for (const Category& c : kCategories) {
        if (c.hash == hash) {
            *name = c.name;
            return c.kind == 1 ? Kind::Clothing : Kind::Body;
        }
    }
    return Kind::Unknown;
}

Kind item_kind(const OutfitItem& item, const char** name) noexcept
{
    *name = "";
    if (const Kind k = category_kind(item.slot, name); k != Kind::Unknown) return k;
    for (std::uint32_t i = 0u; i < item.tag_count; ++i)
        if (const Kind k = category_kind(item.tags[i], name); k != Kind::Unknown) return k;
    return Kind::Unknown;
}

// ---- licence plate ---------------------------------------------------------------------------------------
// GET_VEHICLE_PLATE_TYPE's engine code (RVA 0x4AAA7A0) gets the vehicle object from the handle with 0xD35050 and a
// component from the u32 at +0x9C with 0x4E68150. The plate's text lies at component+0x508 (memory search in game,
// 2026-12-23, matched the plate on the car). Nothing is written.

namespace {

constexpr std::uintptr_t kRvaVehicleFromHandle = 0x00D35050u;
constexpr std::uintptr_t kRvaVehicleComponent  = 0x04E68150u;
constexpr std::uint8_t kVehicleFromHandleBytes[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8, 0x76, 0x22, 0x70, 0xFF};
constexpr std::uint8_t kVehicleComponentBytes[]  = {0x89, 0xC8, 0x25, 0x00, 0x00, 0x3E, 0x00, 0x3D};

} // namespace

bool read_plate(const vise::NativeHandle& vehicle, char (&text)[9]) noexcept
{
    const std::uintptr_t base = image_base();
    if (base == 0u || !prologue(base, kRvaVehicleFromHandle, kVehicleFromHandleBytes) ||
        !prologue(base, kRvaVehicleComponent, kVehicleComponentBytes))
        return false;
    __try {
        const std::uint64_t handle[2] = {vehicle.lo, vehicle.hi};
        const auto obj = reinterpret_cast<std::uintptr_t (*)(const std::uint64_t*)>(base + kRvaVehicleFromHandle)(handle);
        std::uint32_t id = 0u;
        if (obj == 0u || !read_val(obj + 0x9Cu, id)) return false;
        const auto comp = reinterpret_cast<std::uintptr_t (*)(std::uint32_t)>(base + kRvaVehicleComponent)(id);
        if (comp == 0u || !read_bytes(comp + 0x508u, text, sizeof(text))) return false;
        for (std::size_t i = 0; i < sizeof(text); ++i) {
            const char ch = text[i];
            if (ch == 0) return i >= 2u;
            if (!((ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') || ch == ' ')) return false;
        }
        return false;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

// ---- livery zones ----------------------------------------------------------------------------------------

namespace {

// Sticker layout record as the game's data file describes it (40 bytes, struct e2d9c73a).
struct ZoneLayout {
    std::uint32_t name;
    std::uint32_t location;
    std::uint32_t other[4]; // size, position ..
    std::uint32_t count;
    std::uint32_t capacity;
    std::uintptr_t zones; // count bytes
};
static_assert(sizeof(ZoneLayout) == 40u);

constexpr std::uint32_t kZoneLocation = 0xB10DCEB2u;

struct FeatureRecord {
    std::uint32_t name;
    std::uint32_t zero;
    std::uint32_t group;
    std::uint32_t layout;
    std::uint32_t sticker;
    std::uint32_t location;
};
constexpr std::uintptr_t kFeatureKey = 8u; // the search finds group + layout

struct GameList {
    std::uint32_t count;
    std::uint32_t capacity;
    std::uintptr_t items;
};
// The loaded livery part, from its name on. The game loads only the pictures in `textures`; unused parts may have none there.
struct PartEntry {
    std::uint32_t name;
    std::uint32_t unset; // whatever was in the memory before
    GameList features, textures, types; // types = what each feature is, u32; the game skips a feature with the wrong one
    std::uint32_t other[5];
    std::uint32_t kind;  // top byte = number of textures, low half = which slot (0x221 livery)
    std::uint32_t users; // low half
};
static_assert(sizeof(PartEntry) == 88u && offsetof(PartEntry, kind) == 76u);
constexpr std::uint32_t kStickerType = 0x6Au;

// A sticker's record: its name and the pictures it needs (0 = none).
struct StickerEntry {
    std::uint64_t name;
    std::uint64_t textures[2];
};

// The sticker's whole record in the data. The game reads it each time a car gets its stickers.
struct StickerRecord {
    std::uintptr_t type;
    std::uint64_t name;
    std::uint64_t textures[3];
    std::uint32_t back;
    std::uint32_t colours[3]; // 0xAABBGGRR
    std::uint8_t more[16];
    std::uint8_t mask; // 1 = the picture's red, green and blue say where the three colours go
    std::uint8_t glow[15];
};
static_assert(sizeof(StickerRecord) == 0x58u && offsetof(StickerRecord, colours) == 0x2Cu && offsetof(StickerRecord, mask) == 0x48u);

// A sticker in colours of our own.
struct Dye {
    std::uint32_t sticker, colours[3];
    std::uint32_t spare; // 0 = none left
    bool open = false;   // a livery waits for it
    bool done = false;
    StickerRecord from{};
    std::vector<std::uintptr_t> at{}; // records of the spare one that the game uses
};

constexpr std::uint64_t pair_key(std::uint32_t low, std::uint32_t high) noexcept
{
    return (static_cast<std::uint64_t>(high) << 32) | low;
}

constexpr std::size_t kMaxZones = 32u;

constexpr std::size_t kMaxStickers = 40u; // per livery

// The list of layouts that gets ours behind its own ones. Only an unused part looks into it.
struct LayoutGroup {
    std::uint64_t name;
    GameList layouts;
};
constexpr std::uint32_t kPoolGroup = 0x9EFB1A89u;
constexpr std::uint32_t kPoolGroupCount = 3u;
constexpr std::uint32_t kPoolGroupFirst = 0x061FC6D9u;
constexpr std::uint32_t kPoolLayoutName = 0x4C500000u; // + number; must only differ inside the group

// A livery part as the game's data file describes it.
struct PartSource {
    std::uintptr_t type;
    std::uint32_t name;
    std::uint32_t slot;
    std::uint32_t other[4];
    GameList elements, features; // names
};
static_assert(sizeof(PartSource) == 64u);
constexpr std::uintptr_t kSourceBack = 16u; // the loaded part and the loaded sticker have the pointer to it there, before the name

const PoolPart* pool_livery(std::uint32_t part) noexcept
{
    for (const PoolPart& p : kPoolLiveries)
        if (p.part == part) return &p;
    return nullptr;
}

const FreePart* free_part(std::uint32_t part) noexcept
{
    for (const FreePart& p : kFreeParts)
        if (p.part == part) return &p;
    return nullptr;
}

// Next place in [at, end) that starts like one of the records, 0 = none. `wanted` = low 16 bits of the names we look for.
std::uintptr_t find_livery_record(std::uintptr_t at, std::uintptr_t end, const bool* wanted, std::uint64_t& value) noexcept
{
    __try {
        for (; at + 8u <= end; at += 8u) {
            value = *reinterpret_cast<const volatile std::uint64_t*>(at);
            if (wanted[value & 0xFFFFu]) return at;
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { // freed while we looked
    }
    return 0u;
}

// Where the records of one sticker are. The game has one layout, but may have several copies of the sticker.
struct FoundSticker {
    std::vector<std::uintptr_t> layouts, features;
};

bool layout_matches(std::uintptr_t at, const FreeSticker& s) noexcept
{
    ZoneLayout r{};
    return read_bytes(at, &r, sizeof(r)) && r.name == s.layout && r.location == s.location && r.count == s.zones &&
           r.capacity == s.zones && std::memcmp(r.other, s.other, sizeof(r.other)) == 0 && readable(r.zones, s.zones) &&
           pages_have(at, sizeof(r), PAGE_READWRITE);
}

bool feature_matches(std::uintptr_t at, const FreeSticker& s) noexcept
{
    FeatureRecord f{};
    return read_bytes(at, &f, sizeof(f)) && f.name == s.feature && f.group == s.group && f.layout == s.layout &&
           f.sticker == s.sticker && pages_have(at, sizeof(f), PAGE_READWRITE);
}

// Is there a pointer into the game's program? The game's objects start with one.
bool has_type(std::uintptr_t at) noexcept
{
    std::uintptr_t type = 0u;
    MEMORY_BASIC_INFORMATION mbi{};
    return read_bytes(at, &type, sizeof(type)) && type > 0x10000u &&
           VirtualQuery(reinterpret_cast<const void*>(type), &mbi, sizeof(mbi)) && mbi.Type == MEM_IMAGE;
}

bool part_matches(std::uintptr_t at, const auto& p) noexcept // FreePart or PoolPart
{
    PartEntry e{};
    std::uint64_t head[4]{}; // type, 0xFFFF, source, 0x100, the rest is not set: our own copy of an entry on the stack does not have it
    return read_bytes(at - sizeof(head), head, sizeof(head)) && (head[1] & 0xFFFFu) == 0xFFFFu && static_cast<std::uint32_t>(head[3]) == 0x100u &&
           read_bytes(at, &e, sizeof(e)) && e.name == p.part && e.features.count == p.count && e.features.capacity == p.count &&
           e.types.count == p.count && e.textures.count == e.textures.capacity && e.kind >> 24 == e.textures.count &&
           (e.kind & 0xFFFFFFu) < 0x1000u && (e.users & 0xFFFFu) == 0u && pages_have(at, sizeof(e), PAGE_READWRITE) && has_type(at - 32u);
}

// The sticker's own record starts with a pointer into the game's program; the game's list of names has the same name without it.
bool read_sticker(std::uintptr_t at, StickerEntry& s) noexcept
{
    return read_bytes(at, &s, sizeof(s)) && s.textures[0] != 0u && has_type(at - 8u);
}

// The record behind the loaded sticker whose name is at `at`, 0 = there is none.
std::uintptr_t loaded_record(std::uintptr_t at, std::uint32_t name) noexcept
{
    std::uintptr_t record = 0u;
    StickerRecord r{};
    return read_bytes(at - kSourceBack, &record, sizeof(record)) && read_bytes(record, &r, sizeof(r)) && r.name == name && has_type(record) &&
                   pages_have(record, sizeof(r), PAGE_READWRITE)
               ? record
               : 0u;
}

bool same_dye(const Dye& d, const OwnLivery::Sticker& s) noexcept
{
    return d.sticker == s.sticker && std::memcmp(d.colours, s.colours, sizeof(d.colours)) == 0;
}

// Gives each pair of sticker and colours its own spare one: the same in every look, the files do not change meanwhile.
std::vector<Dye> make_dyes(std::vector<OwnLivery>& own)
{
    std::vector<Dye> dyes;
    for (OwnLivery& l : own)
        for (OwnLivery::Sticker& s : l.stickers) {
            s.shown = s.sticker;
            if (!s.dyed) continue;
            auto it = std::find_if(dyes.begin(), dyes.end(), [&](const Dye& d) { return same_dye(d, s); });
            if (it == dyes.end()) {
                const std::uint32_t spare = dyes.size() < std::size(kSpareStickers) ? kSpareStickers[dyes.size()] : 0u;
                it = dyes.insert(dyes.end(), Dye{s.sticker, {s.colours[0], s.colours[1], s.colours[2]}, spare});
            }
            it->open = it->open || !l.done;
        }
    return dyes;
}

bool write_dye(const Dye& d) noexcept
{
    if (d.spare == 0u || d.at.empty() || d.from.mask != 1u) return false; // other pictures have their own colours
    StickerRecord r = d.from;
    std::memcpy(r.colours, d.colours, sizeof(r.colours));
    __try {
        for (const std::uintptr_t at : d.at) // type and name stay
            std::memcpy(reinterpret_cast<void*>(at + offsetof(StickerRecord, textures)), r.textures, sizeof(r) - offsetof(StickerRecord, textures));
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

// Every picture the livery needs, once. Empty = a sticker is missing.
std::vector<std::uint64_t> livery_textures(const OwnLivery& own, const std::vector<StickerEntry>& stickers)
{
    std::vector<std::uint64_t> out;
    for (const OwnLivery::Sticker& s : own.stickers) {
        const auto it = std::find_if(stickers.begin(), stickers.end(), [&](const StickerEntry& e) { return e.name == s.sticker; });
        if (it == stickers.end()) return {};
        for (const std::uint64_t t : it->textures)
            if (t != 0u && std::find(out.begin(), out.end(), t) == out.end()) out.push_back(t);
    }
    return out;
}

bool write_livery(const OwnLivery& own, const std::vector<FoundSticker>& found, std::uintptr_t part,
                  const std::vector<std::uint64_t>& textures) noexcept
{
    const std::size_t zone_bytes = found.size() * kMaxZones; // a multiple of 8
    auto* lists = static_cast<std::uint8_t*>(
        VirtualAlloc(nullptr, zone_bytes + textures.size() * 8u, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE));
    if (lists == nullptr) return false; // never freed: the game keeps using them when the plugin is gone
    __try {
        for (std::size_t k = 0; k < found.size(); ++k) {
            std::uint8_t* zones = lists + k * kMaxZones;
            auto& r = *reinterpret_cast<ZoneLayout*>(found[k].layouts[0]);
            std::uint32_t count = 1u;
            if (k < own.stickers.size()) {
                const OwnLivery::Sticker& s = own.stickers[k];
                std::memcpy(zones, s.zones.data(), s.zones.size());
                count = static_cast<std::uint32_t>(s.zones.size());
                std::memcpy(r.other, s.other, sizeof(r.other));
                for (const std::uintptr_t f : found[k].features) reinterpret_cast<FeatureRecord*>(f)->sticker = s.shown;
            } else {
                zones[0] = 200u; // more stickers than we need: a zone no car has
            }
            r.location = kZoneLocation;
            r.zones = reinterpret_cast<std::uintptr_t>(zones);
            r.capacity = count;
            r.count = count;
        }
        const auto n = static_cast<std::uint32_t>(textures.size());
        std::memcpy(lists + zone_bytes, textures.data(), n * 8u);
        auto& e = *reinterpret_cast<PartEntry*>(part);
        e.textures = {0u, n, reinterpret_cast<std::uintptr_t>(lists + zone_bytes)};
        e.kind = (e.kind & 0xFFFFFFu) | (n << 24);
        e.textures.count = n;
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

bool is_pool_group(std::uintptr_t at) noexcept
{
    LayoutGroup g{};
    std::uint32_t first = 0u;
    return read_bytes(at, &g, sizeof(g)) && g.name == kPoolGroup && g.layouts.count == kPoolGroupCount &&
           g.layouts.capacity == kPoolGroupCount && readable(g.layouts.items, sizeof(ZoneLayout) * kPoolGroupCount) &&
           read_bytes(g.layouts.items, &first, sizeof(first)) && first == kPoolGroupFirst && pages_have(at, sizeof(g), PAGE_READWRITE);
}

// A sticker of the pool: the loaded one, its name and its record in the data.
struct PoolSticker {
    std::uintptr_t object, record;
    std::uint32_t name;
};

// The stickers of a loaded part, nothing if one is not as expected.
std::vector<PoolSticker> part_stickers(std::uintptr_t at, const PoolPart& p)
{
    std::vector<PoolSticker> out;
    PartEntry e{};
    if (!read_bytes(at, &e, sizeof(e))) return {};
    for (std::uint32_t i = 0; i < p.count; ++i) {
        PoolSticker s{};
        FeatureRecord f{};
        std::uint32_t type = 0u;
        if (!read_bytes(e.types.items + i * 4u, &type, 4u) || type != kStickerType) return {};
        if (!read_bytes(e.features.items + i * 8u, &s.object, 8u) || !read_bytes(s.object + 16u, &s.record, 8u)) return {};
        s.record += 8u; // a type pointer comes first
        if (!read_bytes(s.object + 32u, &s.name, 4u) || !read_bytes(s.record, &f, sizeof(f)) || f.name != s.name ||
            !pages_have(s.record, sizeof(f), PAGE_READWRITE))
            return {};
        out.push_back(s);
    }
    return out;
}

struct PoolJob {
    const OwnLivery* own;
    std::uintptr_t entry, source;
    std::vector<PoolSticker> stickers; // as many as the livery has
    std::vector<std::uint64_t> textures;
};

bool source_matches(std::uintptr_t entry, const PoolPart& p, std::uintptr_t& source) noexcept
{
    PartSource s{};
    return read_bytes(entry - kSourceBack, &source, sizeof(source)) && read_bytes(source, &s, sizeof(s)) && s.name == p.part &&
           s.elements.count == 0u && s.features.count == p.count && s.features.capacity == p.count &&
           pages_have(source, sizeof(s), PAGE_READWRITE);
}

bool write_pool(std::uintptr_t group, const std::vector<PoolJob>& jobs) noexcept
{
    std::size_t total = 0u, pictures = 0u;
    for (const PoolJob& j : jobs) {
        total += j.stickers.size();
        pictures += j.textures.size();
    }
    const std::size_t layouts = kPoolGroupCount + total;
    // layouts, then per livery: loaded stickers, pictures, their types, names; zones last
    const std::size_t bytes = layouts * sizeof(ZoneLayout) + total * 16u + pictures * 8u + total * kMaxZones;
    auto* mem = static_cast<std::uint8_t*>(VirtualAlloc(nullptr, bytes, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE));
    if (mem == nullptr) return false; // never freed: the game keeps using it when the plugin is gone
    __try {
        auto* g = reinterpret_cast<LayoutGroup*>(group);
        auto* rec = reinterpret_cast<ZoneLayout*>(mem);
        std::memcpy(rec, reinterpret_cast<const void*>(g->layouts.items), sizeof(ZoneLayout) * kPoolGroupCount);
        auto* zones = mem + bytes - total * kMaxZones;
        std::size_t n = kPoolGroupCount;
        for (const PoolJob& j : jobs)
            for (const OwnLivery::Sticker& s : j.own->stickers) {
                ZoneLayout& r = rec[n];
                r.name = kPoolLayoutName + static_cast<std::uint32_t>(n);
                r.location = kZoneLocation;
                std::memcpy(r.other, s.other, sizeof(r.other));
                std::memcpy(zones, s.zones.data(), s.zones.size());
                r.count = r.capacity = static_cast<std::uint32_t>(s.zones.size());
                r.zones = reinterpret_cast<std::uintptr_t>(zones);
                zones += kMaxZones;
                ++n;
            }
        // the longer list first, then those who look into it
        const auto count = static_cast<std::uint32_t>(layouts);
        g->layouts = {count, count, reinterpret_cast<std::uintptr_t>(rec)};
        n = kPoolGroupCount;
        std::uint8_t* at = mem + layouts * sizeof(ZoneLayout);
        for (const PoolJob& j : jobs) {
            const auto many = static_cast<std::uint32_t>(j.stickers.size());
            const auto shown = static_cast<std::uint32_t>(j.textures.size());
            auto* objects = reinterpret_cast<std::uintptr_t*>(at);
            std::uint8_t* keys = at + many * 8u;
            auto* types = reinterpret_cast<std::uint32_t*>(keys + shown * 8u);
            std::uint32_t* names = types + many;
            at = reinterpret_cast<std::uint8_t*>(names + many);
            std::memcpy(keys, j.textures.data(), shown * 8u);
            for (std::uint32_t k = 0; k < many; ++k, ++n) {
                auto& f = *reinterpret_cast<FeatureRecord*>(j.stickers[k].record);
                f.group = kPoolGroup;
                f.layout = rec[n].name;
                f.sticker = j.own->stickers[k].shown;
                f.location = kZoneLocation;
                objects[k] = j.stickers[k].object;
                types[k] = kStickerType;
                names[k] = j.stickers[k].name;
            }
            auto& e = *reinterpret_cast<PartEntry*>(j.entry);
            reinterpret_cast<PartSource*>(j.source)->features = {many, many, reinterpret_cast<std::uintptr_t>(names)};
            e.types = {many, many, reinterpret_cast<std::uintptr_t>(types)};
            e.textures = {shown, shown, reinterpret_cast<std::uintptr_t>(keys)};
            e.kind = (e.kind & 0xFFFFFFu) | (shown << 24);
            e.features = {many, many, reinterpret_cast<std::uintptr_t>(objects)};
        }
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

} // namespace

bool parse_livery(const std::string& text, OwnLivery& out)
{
    out = {};
    std::istringstream lines(text);
    for (std::string line; std::getline(lines, line);) {
        std::istringstream in(line);
        std::string key;
        if (!(in >> key) || key[0] == '#') continue;
        in >> std::hex;
        if (key == "car") {
            in >> out.car;
        } else if (key == "part") {
            in >> out.part;
        } else if (key == "sticker") {
            OwnLivery::Sticker s{};
            in >> s.sticker;
            for (std::uint32_t& o : s.other) in >> o;
            if (!in) return false;
            in >> std::dec;
            for (unsigned z = 0u; in >> z;) {
                if (z > 255u || s.zones.size() == kMaxZones) return false;
                s.zones.push_back(static_cast<std::uint8_t>(z));
            }
            if (!in.eof() || s.zones.empty()) return false;
            out.stickers.push_back(std::move(s));
            continue;
        } else if (key == "tint") { // of the sticker before it
            if (out.stickers.empty()) return false;
            OwnLivery::Sticker& s = out.stickers.back();
            s.dyed = true;
            for (std::uint32_t& c : s.colours) in >> c;
        } else {
            return false;
        }
        if (!in) return false;
    }
    const FreePart* part = free_part(out.part);
    const std::size_t room = part != nullptr ? part->count : pool_livery(out.part) != nullptr ? kMaxStickers : 0u;
    return out.car != 0u && !out.stickers.empty() && out.stickers.size() <= room;
}

bool patch_liveries(const std::atomic<bool>& stop, std::vector<OwnLivery>& own, std::string& report)
{
    constexpr std::size_t kPages = 512u;
    static PSAPI_WORKING_SET_EX_INFORMATION info[kPages]; // one thread only
    std::vector<std::vector<FoundSticker>> found;
    std::vector<std::vector<std::uintptr_t>> parts(own.size());
    std::vector<StickerEntry> pictures;
    const auto wanted = std::make_unique<bool[]>(0x10000u);
    std::vector<PoolPart> pool;
    pool.insert(pool.end(), std::begin(kPoolGivers), std::end(kPoolGivers));
    pool.insert(pool.end(), std::begin(kPoolLiveries), std::end(kPoolLiveries));
    std::vector<std::vector<std::uintptr_t>> pool_at(pool.size());
    std::vector<std::uintptr_t> groups;
    bool open = false, pool_open = false;
    for (const OwnLivery& l : own) {
        const FreePart* in_place = free_part(l.part);
        found.emplace_back(in_place != nullptr ? in_place->count : 0u);
        if (in_place == nullptr) {
            pool_open = pool_open || !l.done;
            open = open || !l.done;
            for (const OwnLivery::Sticker& s : l.stickers) wanted[s.sticker & 0xFFFFu] = true;
            continue;
        }
        const FreePart& p = *in_place;
        for (std::uint32_t k = 0; k < p.count && !l.done; ++k)
            open = wanted[p.stickers[k].layout & 0xFFFFu] = wanted[p.stickers[k].group & 0xFFFFu] = true;
        if (l.done) continue;
        wanted[l.part & 0xFFFFu] = true;
        for (const OwnLivery::Sticker& s : l.stickers) wanted[s.sticker & 0xFFFFu] = true;
    }
    if (!open) return true;
    std::vector<Dye> dyes = make_dyes(own);
    for (const Dye& d : dyes)
        if (d.open && d.spare != 0u) wanted[d.spare & 0xFFFFu] = true;
    if (pool_open) {
        wanted[kPoolGroup & 0xFFFFu] = true;
        for (const PoolPart& p : pool) wanted[p.part & 0xFFFFu] = true;
    }
    ULONG_PTR stack_low = 0u, stack_high = 0u; // our own copies of records lie there, some look like the real ones
    GetCurrentThreadStackLimits(&stack_low, &stack_high);
    std::uintptr_t cursor = 0x10000u;
    MEMORY_BASIC_INFORMATION mbi{};
    while (!stop && cursor < kMaxUserAddress && VirtualQuery(reinterpret_cast<const void*>(cursor), &mbi, sizeof(mbi))) {
        const auto start = reinterpret_cast<std::uintptr_t>(mbi.BaseAddress);
        const std::uintptr_t end = start + mbi.RegionSize;
        if (end <= cursor) break;
        cursor = end;
        // Plain data only: write-combined graphics memory is very slow to read.
        if (mbi.State != MEM_COMMIT || mbi.Type == MEM_IMAGE ||
            (mbi.Protect != PAGE_READWRITE && mbi.Protect != PAGE_READONLY) || (start >= stack_low && start < stack_high))
            continue;
        for (std::uintptr_t chunk = start; chunk < end && !stop; chunk += kPages * kPage) {
            const std::size_t n = (std::min)(kPages, static_cast<std::size_t>((end - chunk) / kPage));
            for (std::size_t i = 0; i < n; ++i) info[i] = {reinterpret_cast<void*>(chunk + i * kPage), {}};
            if (!K32QueryWorkingSetEx(GetCurrentProcess(), info, static_cast<DWORD>(n * sizeof(info[0])))) continue;
            for (std::size_t i = 0; i < n; ++i) { // pages not in use stay untouched
                if (!info[i].VirtualAttributes.Valid) continue;
                const std::uintptr_t page = chunk + i * kPage;
                std::uint64_t value = 0u;
                for (std::uintptr_t at = page; (at = find_livery_record(at, page + kPage, wanted.get(), value)) != 0u; at += 8u) {
                    const auto name = static_cast<std::uint32_t>(value);
                    if (pool_open) {
                        if (value == kPoolGroup && is_pool_group(at)) groups.push_back(at);
                        for (std::size_t q = 0; q < pool.size(); ++q)
                            if (name == pool[q].part && part_matches(at, pool[q])) pool_at[q].push_back(at);
                    }
                    for (Dye& d : dyes) {
                        if (!d.open) continue;
                        StickerEntry entry{};
                        if (value == d.sticker && d.from.mask != 1u && read_sticker(at, entry) && !read_bytes(at - 8u, &d.from, sizeof(d.from)))
                            d.from = {};
                        if (name != d.spare || name == 0u) continue;
                        const std::uintptr_t record = loaded_record(at, name);
                        if (record != 0u && std::find(d.at.begin(), d.at.end(), record) == d.at.end()) d.at.push_back(record);
                    }
                    for (std::size_t o = 0; o < own.size(); ++o) {
                        if (own[o].done) continue;
                        StickerEntry entry{};
                        for (const OwnLivery::Sticker& s : own[o].stickers)
                            if (value == s.sticker && read_sticker(at, entry)) {
                                pictures.push_back(entry);
                                break;
                            }
                        const FreePart* in_place = free_part(own[o].part);
                        if (in_place == nullptr) continue;
                        const FreePart& p = *in_place;
                        if (name == p.part && part_matches(at, p)) parts[o].push_back(at);
                        for (std::uint32_t k = 0; k < p.count; ++k) {
                            const FreeSticker& s = p.stickers[k];
                            if (value == pair_key(s.layout, s.location) && layout_matches(at, s))
                                found[o][k].layouts.push_back(at);
                            else if (value == pair_key(s.group, s.layout) && feature_matches(at - kFeatureKey, s))
                                found[o][k].features.push_back(at - kFeatureKey);
                        }
                    }
                }
            }
        }
    }
    if (stop) return false;
    std::size_t dyes_open = 0u, dyes_ok = 0u;
    for (Dye& d : dyes) {
        if (!d.open) continue;
        d.done = write_dye(d);
        ++dyes_open;
        dyes_ok += d.done ? 1u : 0u;
    }
    for (OwnLivery& l : own) // a colour that did not work must not take the livery away: that sticker keeps the game's colours
        for (OwnLivery::Sticker& s : l.stickers)
            for (const Dye& d : dyes)
                if (d.done && s.dyed && same_dye(d, s)) s.shown = d.spare;
    if (dyes_open != 0u) report += "liveries: own colours " + std::to_string(dyes_ok) + " of " + std::to_string(dyes_open) + "\n";
    bool all = true;
    for (std::size_t o = 0; o < own.size(); ++o) {
        if (own[o].done || free_part(own[o].part) == nullptr) continue;
        std::size_t layouts = 0u, stickers = 0u;
        for (const FoundSticker& f : found[o]) {
            layouts += f.layouts.size() == 1u ? 1u : 0u;
            stickers += f.features.empty() ? 0u : 1u;
        }
        const std::size_t want = found[o].size();
        const std::vector<std::uint64_t> textures = livery_textures(own[o], pictures);
        own[o].done = layouts == want && stickers == want && parts[o].size() == 1u && !textures.empty() &&
                      write_livery(own[o], found[o], parts[o][0], textures);
        all = all && own[o].done;
        char line[160];
        std::snprintf(line, sizeof(line), "liveries: part %08X, layouts %zu, stickers %zu of %zu, entries %zu, pictures %zu, %s\n",
                      own[o].part, layouts, stickers, want, parts[o].size(), textures.size(), own[o].done ? "changed" : "NOT changed");
        report += line;
    }
    if (!pool_open) return all;
    // Everything the pool has, then each livery takes the next ones.
    std::vector<PoolSticker> stickers;
    std::vector<PoolJob> jobs;
    std::size_t have = 0u, need = 0u;
    bool ready = groups.size() == 1u;
    for (std::size_t i = 0; i < pool.size(); ++i) {
        if (pool_at[i].size() != 1u) continue;
        const std::vector<PoolSticker> more = part_stickers(pool_at[i][0], pool[i]);
        have += more.empty() ? 0u : 1u;
        stickers.insert(stickers.end(), more.begin(), more.end());
    }
    for (const OwnLivery& l : own) {
        if (l.done || free_part(l.part) != nullptr) continue;
        PoolJob j{&l, 0u, 0u, {}, livery_textures(l, pictures)};
        for (std::size_t i = 0; i < pool.size(); ++i)
            if (pool[i].part == l.part && pool_at[i].size() == 1u && source_matches(pool_at[i][0], pool[i], j.source)) j.entry = pool_at[i][0];
        const std::size_t first = need;
        need += l.stickers.size();
        ready = ready && j.entry != 0u && !j.textures.empty() && j.textures.size() < 256u && need <= stickers.size();
        if (ready) j.stickers.assign(stickers.begin() + first, stickers.begin() + need);
        jobs.push_back(std::move(j));
    }
    const bool pool_done = ready && write_pool(groups[0], jobs);
    for (OwnLivery& l : own)
        if (pool_done && free_part(l.part) == nullptr) l.done = true;
    char line[200];
    std::size_t entries = 0u, pictured = 0u;
    for (const PoolJob& j : jobs) {
        entries += j.entry != 0u ? 1u : 0u;
        pictured += j.textures.empty() ? 0u : 1u;
    }
    std::snprintf(line, sizeof(line),
                  "liveries: pool lists %zu, parts %zu of %zu, stickers %zu of %zu; liveries %zu, entries %zu, with pictures %zu, %s\n",
                  groups.size(), have, pool.size(), need, stickers.size(), jobs.size(), entries, pictured, pool_done ? "changed" : "NOT changed");
    report += line;
    return all && pool_done;
}

} // namespace ln
