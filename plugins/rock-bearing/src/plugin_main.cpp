/* Dirt Town Rock Bearing (rock_bearing.dll)
 *
 * Parked (static) rocks sink into soft soil when a heavy wheel loads them past the
 * soil's bearing capacity, instead of acting as an immovable ramp that tips the
 * machine. Light machines stay below the bearing capacity and behave as stock.
 *
 *   applied pressure  q = (wheel load + rock weight) / rock footprint
 *   soil capacity     qu = the soil material's `bearing` (materials.toml, Pa)
 *   if q > qu:        sink speed = K * (q/qu - 1), capped, until the rock is buried
 *
 * Public build 27535554 only. Every game address is byte-checked at startup; any
 * mismatch disables the plugin. DT_ROCK_BEARING=off disables it at runtime.
 */

#include "dt_mod_api.h"

#include <stddef.h>
#include <stdint.h>

extern "C" {
int _fltused = 0;
__declspec(dllimport) int __stdcall DisableThreadLibraryCalls(void*);
__declspec(dllimport) uint32_t __stdcall GetEnvironmentVariableA(const char*, char*, uint32_t);

void* memset(void* d, int c, size_t n) {
    auto* p = static_cast<uint8_t*>(d);
    for (size_t i = 0; i < n; ++i) p[i] = static_cast<uint8_t>(c);
    return d;
}
void* memcpy(void* d, const void* s, size_t n) {
    auto* a = static_cast<uint8_t*>(d);
    const auto* b = static_cast<const uint8_t*>(s);
    for (size_t i = 0; i < n; ++i) a[i] = b[i];
    return d;
}
}

namespace {

#define MSABI __attribute__((ms_abi))

// ---------------------------------------------------------------- build 27535554
constexpr char kSha27535554[] = "9f02cd8c62056b51927afb3ed1f094f2ffa8d0e5589c74083d604a2231cc906c";

constexpr uint32_t kRvaRockUpdate     = 0x0108DF00;  // World rock tick, rcx = world
constexpr uint32_t kRvaRockUpdateCall = 0x011B0B43;  // E8 call site in the world tick
constexpr uint32_t kRvaSetPosRot      = 0x004ADDA0;  // body interface SetPositionAndRotation
constexpr uint32_t kRvaGroundHeight   = 0x00D19D00;  // float(site, x, z)
constexpr uint32_t kRvaSimHz          = 0x01D29720;  // float simulation rate

constexpr uint8_t kSigSetPosRot[]  = {0x57, 0x56, 0x53, 0x48, 0x83, 0xC4, 0x80, 0xC5, 0xF8, 0x11, 0x74, 0x24, 0x70};
constexpr uint8_t kSigGround[]     = {0xC5, 0xE0, 0x57, 0xDB, 0x44, 0x8B, 0x81, 0x20, 0x2C, 0x00, 0x00};
constexpr uint8_t kSigRockUpdate[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x55, 0x57, 0x56, 0x53};

// World (site) layout
constexpr size_t kWorldBodyIface  = 0x4A40;
constexpr size_t kWorldBodyCount  = 0x4AB0;   // body-type table count = valid body indices
constexpr size_t kWorldMaterials  = 0x31B8;   // material table ptr, count at +8, stride 0x178
constexpr size_t kMaterialStride  = 0x178;
constexpr size_t kWorldRocks      = 0x11B30;  // rock array ptr, count at +8, stride 0x480
constexpr size_t kRockStride      = 0x480;
constexpr size_t kWorldRockByBody = 0x11B90;  // int[bodyIndex] = rockIndex + 1 (cache)
constexpr size_t kWorldMachines   = 0x15760;  // Machine* array, count at +8 (entries may be null)

// Machine layout
constexpr size_t kMachineWheels   = 0xF80;    // wheel array ptr, count at +8, stride 0x1A0
constexpr size_t kWheelStride     = 0x1A0;
constexpr size_t kMachineLoad     = 0x290;    // float load[] (N), count at +8
constexpr size_t kWheelContact    = 0x140;    // uint32 body id, 0xFFFFFFFF = none
constexpr size_t kWheelOnRock     = 0x144;    // uint8

// Rock layout
constexpr size_t kRockBody      = 0x000;      // uint32 body id
constexpr size_t kRockHalf      = 0x010;      // float hx, hy, hz
constexpr size_t kRockMass      = 0x028;      // float kg
constexpr size_t kRockDynamic   = 0x1BE;      // uint8
constexpr size_t kRockRestPos   = 0x240;      // double x, y, z, pad
constexpr size_t kRockRestRot   = 0x260;      // float qx, qy, qz, qw
constexpr size_t kRockDirtMat   = 0x3F4;      // int soil material under the rock

// ---------------------------------------------------------------- tuning
constexpr float kGravity     = 9.81f;
constexpr float kSinkK       = 1.5f;   // m/s per unit of overload ratio
constexpr float kSinkMax     = 4.0f;   // m/s
constexpr float kBuryMargin  = 0.05f;  // stop once the rock top is this far under the surface
constexpr float kMinFootprint = 0.02f; // m^2

using RockUpdateFn = void (MSABI*)(void* world);
using SetPosRotFn  = void (MSABI*)(void* iface, uint32_t body, const double* pos, const float* rot, int activation);
using GroundFn     = float (MSABI*)(void* world, float x, float z);
using VFn          = uint8_t* (MSABI*)(void* self);

const DtHostApi* g_api = nullptr;
RockUpdateFn g_orig_rock_update = nullptr;
SetPosRotFn g_set_pos_rot = nullptr;
GroundFn g_ground = nullptr;
float g_sim_hz = 60.0f;
size_t g_bearing_off = 0;        // discovered offset of `bearing` inside a material entry
bool g_disabled = false;         // set once if the material layout never matches
uint32_t g_discover_tries = 0;
constexpr uint32_t kDiscoverBudget = 600;  // ticks (10 s at 60 Hz) before giving up for good
uint64_t g_sunk_events = 0;
uint32_t g_ticks = 0;
bool g_verbose = false;                 // DT_ROCK_BEARING_LOG=1
constexpr uint32_t kLogBudget = 4;      // debug lines per second, at most
uint32_t g_log_window = 0;              // tick the current one-second window started
uint32_t g_log_used = 0;
size_t g_cur_machine = 0, g_cur_wheel = 0;

template <class T> inline T rd(const void* base, size_t off) {
    T v;
    memcpy(&v, static_cast<const uint8_t*>(base) + off, sizeof(T));
    return v;
}
inline bool finite(float f) { return f == f && f < 3.0e38f && f > -3.0e38f; }

bool str_eq(const char* a, const char* b) {
    if (!a || !b) return false;
    while (*a && *a == *b) { ++a; ++b; }
    return *a == *b;
}

bool bytes_at(uint32_t rva, const uint8_t* sig, size_t n) {
    const auto* p = static_cast<const uint8_t*>(g_api->resolve_rva(rva));
    if (!p) return false;
    for (size_t i = 0; i < n; ++i)
        if (p[i] != sig[i]) return false;
    return true;
}

void logf(uint32_t level, const char* msg) {
    if (g_api && g_api->log) g_api->log(level, "rock-bearing", msg);
}

void append(char* d, size_t cap, const char* s) {
    size_t n = 0;
    while (n < cap && d[n]) ++n;
    while (*s && n + 1 < cap) d[n++] = *s++;
    d[n < cap ? n : cap - 1] = 0;
}
void append_u(char* d, size_t cap, uint64_t v) {
    char t[24]; int i = 0;
    do { t[i++] = static_cast<char>('0' + v % 10); v /= 10; } while (v && i < 23);
    char o[24]; int j = 0;
    while (i) o[j++] = t[--i];
    o[j] = 0;
    append(d, cap, o);
}

void append_f(char* d, size_t cap, float v, int decimals) {
    if (!finite(v)) { append(d, cap, "nan"); return; }
    if (v < 0.f) { append(d, cap, "-"); v = -v; }
    uint64_t scale = 1;
    for (int i = 0; i < decimals; ++i) scale *= 10;
    const uint64_t fixed = static_cast<uint64_t>(v * static_cast<float>(scale) + 0.5f);
    append_u(d, cap, fixed / scale);
    if (decimals <= 0) return;
    append(d, cap, ".");
    uint64_t frac = fixed % scale;
    for (uint64_t s = scale / 10; s > 1 && frac < s; s /= 10) append(d, cap, "0");
    append_u(d, cap, frac);
}

// Debug line budget: at most kLogBudget lines per simulated second.
bool debug_slot() {
    if (!g_verbose) return false;
    if (g_ticks - g_log_window >= static_cast<uint32_t>(g_sim_hz)) { g_log_window = g_ticks; g_log_used = 0; }
    return g_log_used++ < kLogBudget;
}

const char* material_name(void* world, int mat) {
    const uint8_t* table = rd<const uint8_t*>(world, kWorldMaterials);
    const size_t count = rd<size_t>(world, kWorldMaterials + 8);
    if (mat < 0 || static_cast<size_t>(mat) >= count || !table) return "none";
    const char* n = rd<const char*>(table + static_cast<size_t>(mat) * kMaterialStride, 0);
    return n ? n : "?";
}

void debug_press(void* world, const uint8_t* rock, const char* what, float load, float area,
                 float q, float qu, float dy) {
    if (!debug_slot()) return;
    char msg[320] = "";
    append(msg, sizeof(msg), what);
    append(msg, sizeof(msg), " machine "); append_u(msg, sizeof(msg), g_cur_machine);
    append(msg, sizeof(msg), " wheel "); append_u(msg, sizeof(msg), g_cur_wheel);
    append(msg, sizeof(msg), " rock body "); append_u(msg, sizeof(msg), rd<uint32_t>(rock, kRockBody));
    append(msg, sizeof(msg), " soil "); append(msg, sizeof(msg), material_name(world, rd<int32_t>(rock, kRockDirtMat)));
    append(msg, sizeof(msg), " load_kN "); append_f(msg, sizeof(msg), load / 1000.f, 1);
    append(msg, sizeof(msg), " area_m2 "); append_f(msg, sizeof(msg), area, 2);
    append(msg, sizeof(msg), " q_kPa "); append_f(msg, sizeof(msg), q / 1000.f, 0);
    append(msg, sizeof(msg), " qu_kPa "); append_f(msg, sizeof(msg), qu / 1000.f, 0);
    append(msg, sizeof(msg), " dy_mm "); append_f(msg, sizeof(msg), dy * 1000.f, 1);
    logf(DT_LOG_INFO, msg);
}

// ---------------------------------------------------------------- materials
// Find the `bearing` field by matching four known materials' stock values at one offset.
bool discover_bearing_offset(void* world) {
    const uint8_t* table = rd<const uint8_t*>(world, kWorldMaterials);
    const size_t count = rd<size_t>(world, kWorldMaterials + 8);
    if (!table || count < 4 || count > 256) return false;
    struct Want { const char* name; float bearing; const uint8_t* entry; };
    Want want[] = {{"sand", 350000.f, nullptr}, {"gravel", 600000.f, nullptr},
                   {"clay", 400000.f, nullptr}, {"topsoil", 250000.f, nullptr}};
    for (size_t i = 0; i < count; ++i) {
        const uint8_t* e = table + i * kMaterialStride;
        const char* name = rd<const char*>(e, 0);
        for (auto& w : want)
            if (!w.entry && str_eq(name, w.name)) w.entry = e;
    }
    for (auto& w : want)
        if (!w.entry) return false;
    size_t found = 0;
    for (size_t off = 8; off + 4 <= kMaterialStride; off += 4) {
        bool all = true;
        for (auto& w : want)
            if (rd<float>(w.entry, off) != w.bearing) { all = false; break; }
        if (all) {
            if (found) return false;  // ambiguous: refuse
            found = off;
        }
    }
    g_bearing_off = found;
    return found != 0;
}

float soil_bearing(void* world, int mat) {
    const uint8_t* table = rd<const uint8_t*>(world, kWorldMaterials);
    const size_t count = rd<size_t>(world, kWorldMaterials + 8);
    if (mat < 0 || static_cast<size_t>(mat) >= count || !table) return -1.f;
    const float b = rd<float>(table + static_cast<size_t>(mat) * kMaterialStride, g_bearing_off);
    return (finite(b) && b > 1000.f) ? b : -1.f;
}

// ---------------------------------------------------------------- rocks
uint8_t* rock_for_body(void* world, uint32_t body) {
    uint8_t* rocks = rd<uint8_t*>(world, kWorldRocks);
    const size_t count = rd<size_t>(world, kWorldRocks + 8);
    const int32_t* cache = rd<const int32_t*>(world, kWorldRockByBody);
    const size_t index = body & 0x7FFFFF;
    if (!rocks || !count || !cache || index >= rd<size_t>(world, kWorldBodyCount)) return nullptr;
    const int32_t slot = cache[index];
    if (slot <= 0 || static_cast<size_t>(slot - 1) >= count) return nullptr;
    uint8_t* rock = rocks + static_cast<size_t>(slot - 1) * kRockStride;
    return rd<uint32_t>(rock, kRockBody) == body ? rock : nullptr;
}

void press_rock(void* world, uint8_t* rock, float wheel_load) {
    if (rd<uint8_t>(rock, kRockDynamic) != 0) return;  // moving rocks are left to the physics
    const float qu = soil_bearing(world, rd<int32_t>(rock, kRockDirtMat));
    if (qu <= 0.f) {                                    // no soil under it (bedrock, invalid)
        debug_press(world, rock, "no-soil", wheel_load, 0.f, 0.f, 0.f, 0.f);
        return;
    }
    const float mass = rd<float>(rock, kRockMass);
    if (!finite(mass) || mass < 0.f) return;
    float h[3] = {rd<float>(rock, kRockHalf), rd<float>(rock, kRockHalf + 4), rd<float>(rock, kRockHalf + 8)};
    for (float f : h)
        if (!finite(f) || f <= 0.f || f > 20.f) return;
    // footprint: ellipse over the two largest half extents
    float a = h[0], b = h[1], c = h[2];
    if (a < b) { float t = a; a = b; b = t; }
    if (b < c) { float t = b; b = c; c = t; }
    if (a < b) { float t = a; a = b; b = t; }
    const float area = 3.14159265f * a * b;
    if (area < kMinFootprint) return;
    const float q = (wheel_load + mass * kGravity) / area;
    const float ratio = q / qu;
    if (!(ratio > 1.f)) {                               // soil holds: stock behaviour
        debug_press(world, rock, "held", wheel_load, area, q, qu, 0.f);
        return;
    }

    double pos[4];
    float rot[4];
    memcpy(pos, rock + kRockRestPos, sizeof(pos));
    memcpy(rot, rock + kRockRestRot, sizeof(rot));
    const float ground = g_ground(world, static_cast<float>(pos[0]), static_cast<float>(pos[2]));
    if (!finite(ground)) return;
    const float top = static_cast<float>(pos[1]) + a;  // conservative rock top
    if (top < ground - kBuryMargin) {                 // already under the surface
        debug_press(world, rock, "buried", wheel_load, area, q, qu, 0.f);
        return;
    }

    float speed = kSinkK * (ratio - 1.f);
    if (speed > kSinkMax) speed = kSinkMax;
    float dy = speed / g_sim_hz;
    const float room = top - (ground - kBuryMargin);
    if (dy > room) dy = room;
    if (!(dy > 0.f)) return;

    pos[1] -= dy;
    memcpy(rock + kRockRestPos, pos, sizeof(pos));
    g_set_pos_rot(static_cast<uint8_t*>(world) + kWorldBodyIface, rd<uint32_t>(rock, kRockBody), pos, rot, 0);
    ++g_sunk_events;
    debug_press(world, rock, "press", wheel_load, area, q, qu, dy);
}

// ---------------------------------------------------------------- tick
void press_rocks_under_wheels(void* world) {
    void** machines = rd<void**>(world, kWorldMachines);
    const size_t mcount = rd<size_t>(world, kWorldMachines + 8);
    if (!machines || mcount > 4096) return;
    for (size_t m = 0; m < mcount; ++m) {
        void* mach = machines[m];
        if (!mach) continue;
        // Type gate first, exactly as the game's state dump does: the wheel fields below
        // only exist on machine classes that pass it. O(1): one indirect call.
        void** vtbl = *static_cast<void***>(mach);
        const uint8_t* kind = reinterpret_cast<VFn>(vtbl[0x28 / 8])(mach);
        if (!kind || kind[0x25] != 0) continue;
        const size_t wcount = rd<size_t>(mach, kMachineWheels + 8);
        if (!wcount || wcount > 64) continue;              // no wheels: done with this machine
        const uint8_t* wheels = rd<const uint8_t*>(mach, kMachineWheels);
        const float* load = rd<const float*>(mach, kMachineLoad);
        const size_t lcount = rd<size_t>(mach, kMachineLoad + 8);
        if (!wheels || !load || lcount < wcount) continue;
        for (size_t w = 0; w < wcount; ++w) {
            const uint8_t* wheel = wheels + w * kWheelStride;
            if (!rd<uint8_t>(wheel, kWheelOnRock)) continue;
            const uint32_t body = rd<uint32_t>(wheel, kWheelContact);
            if (body == 0xFFFFFFFFu) continue;
            const float l = load[w];
            if (!finite(l) || l <= 0.f || l > 5.0e7f) continue;
            if (uint8_t* rock = rock_for_body(world, body)) {
                g_cur_machine = m;
                g_cur_wheel = w;
                press_rock(world, rock, l);
            }
        }
    }
}

MSABI void hook_rock_update(void* world) {
    g_orig_rock_update(world);
    if (g_disabled || !world) return;                  // O(1) exit once turned off
    if (!g_bearing_off) {
        if (!discover_bearing_offset(world)) {         // materials not loaded yet, or layout changed
            if (++g_discover_tries >= kDiscoverBudget) {
                g_disabled = true;
                logf(DT_LOG_WARN, "soil bearing field not found in the material table; turning off.");
            }
            return;
        }
        char msg[96] = "soil bearing field found at material offset +";
        append_u(msg, sizeof(msg), g_bearing_off);
        logf(DT_LOG_INFO, msg);
    }
    press_rocks_under_wheels(world);
    if (++g_ticks % (60u * 60u) == 0u && g_sunk_events) {
        char msg[96] = "rock press steps in the last minute: ";
        append_u(msg, sizeof(msg), g_sunk_events);
        logf(DT_LOG_INFO, msg);
        g_sunk_events = 0;
    }
}

bool env_on(const char* name) {
    char buf[8]{};
    const uint32_t n = GetEnvironmentVariableA(name, buf, sizeof(buf));
    return n > 0 && n < sizeof(buf) && (buf[0] == '1' || buf[0] == 'y' || buf[0] == 'Y' || buf[0] == 't' || buf[0] == 'T');
}

bool env_off() {
    char buf[8]{};
    const uint32_t n = GetEnvironmentVariableA("DT_ROCK_BEARING", buf, sizeof(buf));
    return n > 0 && n < sizeof(buf) && (buf[0] == '0' || buf[0] == 'o' || buf[0] == 'O' || buf[0] == 'n' || buf[0] == 'N');
}

}  // namespace

extern "C" __declspec(dllexport) uint32_t dt_mod_init(const DtHostApi* api) {
    if (!api || api->api_version != DT_HOST_API_VERSION || !api->hook_call || !api->resolve_rva)
        return DT_MOD_ERR_INVALID_ARG;
    g_api = api;
    if (!api->exe_sha256 || !str_eq(api->exe_sha256, kSha27535554)) {
        logf(DT_LOG_WARN, "needs Dirt Town public build 27535554; skipping.");
        return DT_MOD_ERR_UNSUPPORTED_BUILD;
    }
    if (env_off()) {
        logf(DT_LOG_INFO, "disabled via DT_ROCK_BEARING=off.");
        return DT_MOD_OK;
    }
    if (!bytes_at(kRvaSetPosRot, kSigSetPosRot, sizeof(kSigSetPosRot)) ||
        !bytes_at(kRvaGroundHeight, kSigGround, sizeof(kSigGround)) ||
        !bytes_at(kRvaRockUpdate, kSigRockUpdate, sizeof(kSigRockUpdate))) {
        logf(DT_LOG_WARN, "game code differs from the verified build; skipping.");
        return DT_MOD_ERR_BYTES_MISMATCH;
    }
    g_verbose = env_on("DT_ROCK_BEARING_LOG");
    g_set_pos_rot = reinterpret_cast<SetPosRotFn>(api->resolve_rva(kRvaSetPosRot));
    g_ground = reinterpret_cast<GroundFn>(api->resolve_rva(kRvaGroundHeight));
    const float hz = *static_cast<const float*>(api->resolve_rva(kRvaSimHz));
    if (finite(hz) && hz >= 10.f && hz <= 1000.f) g_sim_hz = hz;

    const uint32_t rc = api->hook_call(kRvaRockUpdateCall, kRvaRockUpdate,
                                       reinterpret_cast<void*>(&hook_rock_update),
                                       reinterpret_cast<void**>(&g_orig_rock_update));
    if (rc != DT_MOD_OK) {
        logf(DT_LOG_WARN, "could not hook the rock tick; skipping.");
        return rc;
    }
    logf(DT_LOG_INFO, g_verbose
        ? "active (debug log on): parked rocks sink when wheel pressure exceeds the soil's bearing capacity."
        : "active: parked rocks sink when wheel pressure exceeds the soil's bearing capacity.");
    return DT_MOD_OK;
}

extern "C" int __stdcall DllMain(void* inst, uint32_t reason, void*) {
    if (reason == 1u) DisableThreadLibraryCalls(inst);
    return 1;
}
