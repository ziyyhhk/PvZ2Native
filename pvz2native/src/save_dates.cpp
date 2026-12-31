/* Repairs to the player's save made before the guest loads it -- see include/pvz2native/save_dates.h.
 *
 * Both repairs are the same operation on the same files: parse the RTON, plan a few byte-range edits, apply
 * them, prove the result still parses and has nothing left to fix, and only then replace the file. That is
 * edit_save_file(); each repair is only the plan. */

#include <pvz2native/save_dates.h>

#include <pvz2native/config.h>
#include <pvz2native/host_files.h>
#include <pvz2native/log.h>
#include <pvz2native/rton_tree.h>

#include <algorithm>
#include <ctime>
#include <filesystem>
#include <functional>
#include <string>
#include <vector>

namespace {

using pvz2native::RtonEdit;
using pvz2native::RtonNode;

constexpr long long kFutureLimitSeconds = 30LL * 86400; /* anything further ahead than this is bogus */
constexpr long long kResetBackSeconds = 86400;          /* reset to "one day ago", past the 12 h pick wait */
constexpr std::int64_t kQuestClaimed = 3;               /* `s` of a cqi entry: 2 = completed, 3 = claimed */

/* The engine's own folder name for save data, as vfs.cpp maps it, relative to the working dir. */
const char *const kSaveFiles[] = {"userdata/pp.dat", "userdata/snapshot1.dat", "userdata/snapshot2.dat"};

/* A plan reads the parsed file, appends the edits it wants and returns how many changes they make. A file
 * is rewritten only when it is non-zero, and only if `verify` accepts the re-parsed result. */
using Plan = std::function<int(const RtonNode &root, std::vector<RtonEdit> &edits)>;
using Verify = std::function<bool(const RtonNode &root)>;

/* Returns the number of changes made to one file; 0 when it is missing, needs nothing or was left alone. */
int edit_save_file(const std::string &path, const Plan &plan, const Verify &verify) {
    std::error_code ec;
    if (!std::filesystem::is_regular_file(path, ec)) return 0;
    const std::vector<std::uint8_t> data = pvz2native::host_files::read(path);

    RtonNode root;
    if (!pvz2native::rton_parse(data, root)) {
        pvz2_log("[save] %s: not understood as RTON -- left untouched", path.c_str());
        return 0;
    }
    std::vector<RtonEdit> edits;
    const int changes = plan(root, edits);
    if (changes == 0) return 0;

    const std::vector<std::uint8_t> out = pvz2native::rton_apply_edits(data, std::move(edits));
    RtonNode check;
    if (!pvz2native::rton_parse(out, check) || !verify(check)) {
        pvz2_log("[save] %s: rewrite did not verify -- left untouched", path.c_str());
        return 0;
    }
    if (!pvz2native::host_files::write_atomic(path, out)) {
        pvz2_log("[save] %s: could not replace the file", path.c_str());
        return 0;
    }
    return changes;
}

/* qlgi: the last pick time `l` of each quest group. */
int plan_future_dates(const RtonNode &root, long long now, std::vector<RtonEdit> &edits) {
    const RtonNode *groups = root.find("qlgi");
    if (groups == nullptr) return 0;
    const std::uint64_t limit = (std::uint64_t)(now + kFutureLimitSeconds);
    const std::uint64_t replacement = (std::uint64_t)(now - kResetBackSeconds);
    int changes = 0;
    for (const RtonNode &group : groups->a) {
        const RtonNode *l = group.get("l");
        if (l == nullptr || l->kind != RtonNode::Int || (std::uint64_t)l->i <= limit) continue;
        edits.push_back({l->begin, l->end, pvz2native::rton_encode_int(l->tag, replacement)});
        ++changes;
    }
    return changes;
}

/* cqi: the quests the player has completed, one {i: id hash, s: state} per quest. A repeatable that was
 * claimed goes; the element count is rewritten to match. */
int plan_claimed_repeatables(const RtonNode &root, const std::vector<std::uint32_t> &repeatable_sorted,
                             std::vector<RtonEdit> &edits, std::size_t &kept) {
    const RtonNode *cqi = root.find("cqi");
    if (cqi == nullptr || cqi->kind != RtonNode::Arr) return 0;
    int removed = 0;
    kept = 0;
    for (const RtonNode &entry : cqi->a) {
        const RtonNode *id = entry.get("i");
        const RtonNode *state = entry.get("s");
        const bool claimed_repeatable =
            id != nullptr && state != nullptr && state->i == kQuestClaimed &&
            std::binary_search(repeatable_sorted.begin(), repeatable_sorted.end(), (std::uint32_t)id->i);
        if (claimed_repeatable) {
            edits.push_back({entry.begin, entry.end, {}});
            ++removed;
        } else {
            ++kept;
        }
    }
    if (removed > 0) edits.push_back({cqi->count_begin, cqi->count_end, pvz2native::rton_encode_varint(kept)});
    return removed;
}

}  // namespace

extern "C" int pvz2_fix_future_save_dates(void) {
    const pvz2_config_t *cfg = pvz2_config();
    if (cfg->no_fix_save_dates) return 0;
    if (cfg->force_date[0] != '\0') return 0;

    const long long now = (long long)std::time(nullptr);
    const Plan plan = [now](const RtonNode &root, std::vector<RtonEdit> &edits) {
        return plan_future_dates(root, now, edits);
    };
    const Verify verify = [now](const RtonNode &root) {
        std::vector<RtonEdit> none;
        return plan_future_dates(root, now, none) == 0;
    };
    int total = 0;
    for (const char *name : kSaveFiles) {
        const int n = edit_save_file(name, plan, verify);
        if (n > 0) {
            pvz2_log("[save] %s: %d quest-pick time(s) were more than 30 days in the future -- reset to yesterday",
                     name, n);
            total += n;
        }
    }
    return total;
}

int pvz2_fix_repeat_quests(const std::vector<std::uint32_t> &repeatable_sorted) {
    if (repeatable_sorted.empty()) return 0;
    int total = 0;
    for (const char *name : kSaveFiles) {
        std::size_t kept = 0;
        const Plan plan = [&](const RtonNode &root, std::vector<RtonEdit> &edits) {
            return plan_claimed_repeatables(root, repeatable_sorted, edits, kept);
        };
        const Verify verify = [&](const RtonNode &root) {
            std::vector<RtonEdit> none;
            std::size_t left = 0;
            const RtonNode *cqi = root.find("cqi");
            return plan_claimed_repeatables(root, repeatable_sorted, none, left) == 0 && cqi != nullptr &&
                   cqi->a.size() == kept;
        };
        const int n = edit_save_file(name, plan, verify);
        if (n > 0) {
            pvz2_log("[save] %s: %d claimed repeatable quest(s) taken off the completed list (the engine would "
                     "complete them on its own, without kills, whenever they are picked again)",
                     name, n);
            total += n;
        }
    }
    return total;
}

/* ---------------------------------------------------------------------------
 * One-shot Stats overrides (Configuration -> Stats).
 *
 * The settings screen cannot touch the save while the guest session is live -- the engine
 * rewrites it during play -- so it records the desired coins/gems in [stats] in config.ini.
 * At the next boot, before the guest loads anything, the values are spliced into every save
 * file that still exists (pp.dat + snapshots, exactly like the repairs above), a timestamped
 * backup is taken first, and the override keys are removed again. Setting an absolute value is
 * idempotent, so a retried boot is safe.
 * ------------------------------------------------------------------------ */
namespace {

/* Absolute path of `rel` ("userdata/pp.dat") against [paths] save, which is absolute after
 * pvz2_config_load. Falls back to the process cwd, which is what the repairs use. */
std::string save_base(void) {
    const pvz2_config_t *cfg = pvz2_config();
    if (cfg && cfg->save_dir[0]) return std::string(cfg->save_dir);
    return std::string(".");
}

std::string save_path(const char *rel) {
    std::string base = save_base();
    if (!base.empty() && base.back() != '/') base += '/';
    return base + rel;
}

/* The profile object is the `objdata` of the `objects` array element that carries the
 * `c` (coins) and `g` (gems) ints (PlayerInfo in pp.dat/snapshot*.dat: the element itself
 * holds uid/objclass/objdata, the balances live one level down under objdata).
 * Returns that objdata node, or nullptr when no element has `c`/`g` ints there. */
const RtonNode *find_profile_object(const RtonNode &root) {
    const RtonNode *objects = root.find("objects");
    if (objects == nullptr || objects->kind != RtonNode::Arr) return nullptr;
    for (const RtonNode &obj : objects->a) {
        if (obj.kind != RtonNode::Obj) continue;
        const RtonNode *data = obj.get("objdata");
        const RtonNode *owner = (data != nullptr && data->kind == RtonNode::Obj) ? data : &obj;
        const RtonNode *c = owner->get("c");
        const RtonNode *g = owner->get("g");
        if ((c != nullptr && c->kind == RtonNode::Int) || (g != nullptr && g->kind == RtonNode::Int))
            return owner;
    }
    return nullptr;
}

bool profile_has_stats(const RtonNode &root, int want_coins, int want_gems) {
    const RtonNode *obj = find_profile_object(root);
    if (obj == nullptr) return false;
    if (want_coins >= 0) {
        const RtonNode *c = obj->get("c");
        if (c == nullptr || c->kind != RtonNode::Int || c->i != (std::int64_t)want_coins) return false;
    }
    if (want_gems >= 0) {
        const RtonNode *g = obj->get("g");
        if (g == nullptr || g->kind != RtonNode::Int || g->i != (std::int64_t)want_gems) return false;
    }
    return true;
}

}  // namespace

extern "C" int pvz2_read_stat_values(int *coins, int *gems) {
    if (coins) *coins = -1;
    if (gems) *gems = -1;
    const std::string path = save_path("userdata/pp.dat");
    std::error_code ec;
    if (!std::filesystem::is_regular_file(path, ec)) return 0;
    const std::vector<std::uint8_t> data = pvz2native::host_files::read(path);
    RtonNode root;
    if (!pvz2native::rton_parse(data, root)) return 0;
    const RtonNode *obj = find_profile_object(root);
    if (obj == nullptr) return 0;
    int found = 0;
    if (const RtonNode *c = obj->get("c"); c != nullptr && c->kind == RtonNode::Int) {
        if (coins) *coins = (int)c->i;
        ++found;
    }
    if (const RtonNode *g = obj->get("g"); g != nullptr && g->kind == RtonNode::Int) {
        if (gems) *gems = (int)g->i;
        ++found;
    }
    return found > 0 ? 1 : 0;
}

extern "C" int pvz2_apply_stat_overrides(void) {
    const pvz2_config_t *cfg = pvz2_config();
    if (cfg == nullptr) return 0;
    const int want_coins = cfg->stats_coins;
    const int want_gems = cfg->stats_gems;
    if (want_coins < 0 && want_gems < 0) return 0;

    /* Safety backup of everything we are about to touch (timestamped, kept forever). */
    {
        std::error_code ec;
        const std::string dir = save_base() + "/backups";
        std::filesystem::create_directories(dir, ec);
        if (!ec) {
            const std::string stamp = std::to_string((long long)std::time(nullptr));
            const std::string backup = dir + "/stats-" + stamp;
            std::filesystem::create_directories(backup, ec);
            if (!ec) {
                for (const char *name : kSaveFiles) {
                    std::error_code e2;
                    const std::string src = save_path(name);
                    if (!std::filesystem::is_regular_file(src, e2)) continue;
                    const std::filesystem::path fn = std::filesystem::path(name).filename();
                    std::filesystem::copy_file(src, backup + "/" + fn.string(),
                                               std::filesystem::copy_options::overwrite_existing, e2);
                }
            }
        }
    }

    int applied = 0, failed = 0;
    for (const char *name : kSaveFiles) {
        const std::string path = save_path(name);
        std::error_code ec;
        if (!std::filesystem::is_regular_file(path, ec)) continue;
        const std::vector<std::uint8_t> data = pvz2native::host_files::read(path);

        RtonNode root;
        if (!pvz2native::rton_parse(data, root)) {
            pvz2_log("[stats] %s: not understood as RTON -- left untouched", path.c_str());
            ++failed;
            continue;
        }
        const RtonNode *obj = find_profile_object(root);
        if (obj == nullptr) {
            pvz2_log("[stats] %s: no profile object found -- left untouched", path.c_str());
            ++failed;
            continue;
        }
        /* const_cast is not involved: `obj` points into `root`; collect the byte ranges. */
        std::vector<RtonEdit> edits;
        auto queue_int = [&](const char *key, int want) {
            if (want < 0) return;
            const RtonNode *n = obj->get(key);
            if (n == nullptr || n->kind != RtonNode::Int) return;
            if (n->i == (std::int64_t)(std::int64_t)want) return;
            edits.push_back({n->begin, n->end, pvz2native::rton_encode_int(n->tag, (std::uint64_t)(std::int64_t)want)});
        };
        queue_int("c", want_coins);
        queue_int("g", want_gems);
        if (edits.empty()) { /* already at the desired values */
            ++applied;
            continue;
        }

        const std::vector<std::uint8_t> out = pvz2native::rton_apply_edits(data, std::move(edits));
        RtonNode check;
        if (!pvz2native::rton_parse(out, check) || !profile_has_stats(check, want_coins, want_gems)) {
            pvz2_log("[stats] %s: rewrite did not verify -- left untouched", path.c_str());
            ++failed;
            continue;
        }
        if (!pvz2native::host_files::write_atomic(path, out)) {
            pvz2_log("[stats] %s: could not replace the file", path.c_str());
            ++failed;
            continue;
        }
        pvz2_log("[stats] %s: coins=%d gems=%d", path.c_str(), want_coins, want_gems);
        ++applied;
    }

    if (failed == 0) {
        extern const char *pvz2_config_ini_path(void);
        pvz2_config_clear_stat_overrides(pvz2_config_ini_path());
        pvz2_log("[stats] override applied and cleared (%d file(s))", applied);
    } else {
        /* Idempotent by construction; keep the override so the next boot retries. */
        pvz2_log("[stats] override kept: %d file(s) could not be updated", failed);
    }
    return applied;
}
