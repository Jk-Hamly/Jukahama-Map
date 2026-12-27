"""Builds Jukahama_Map/DungeonLoot.lua, the dungeons and raids' boss drops.

Source: ForeverDB.net (https://foreverdb.net), GPL-3.0 with an attribution term: keep the
notice in the data files (the loot file's first line is copied into the output) and credit "Data
from ForeverDB.net (https://foreverdb.net)" where the work lists its credits (Credits.lua, shown
on the options' Credits page, and the CurseForge descriptions). Its loot file
(Data/Loot.lua, found through https://foreverdb.net/downloads/addon-manifest.json) holds every
dungeon and raid in the Forever client in level order, with its bosses in order and what each
drops, measured from players' kills in Forever (or Classic's chances from cMaNGOS classic-db
where Forever has none).

Each boss's portrait: the client's Adventure Guide portrait (interface/encounterjournal/
ui-ej-boss-<name>), found by name in the community listfile
(https://github.com/wowdev/wow-listfile/releases/latest/download/community-listfile.csv); a boss
without one shows the guide's question-mark portrait.

Each boss's drops are only its own: an item stays when ForeverDB records it from no instance's
trash and from no other boss, or from this boss at least STRAY_RATIO times as often as from any
other (players' records hold strays: one kill's item noted under the wrong boss must not take a
real drop off both; an item several bosses drop about as often stays off them all), and cMaNGOS classic-db (its dump,
Full_DB/ClassicDB_1_12_1_z2815.sql.gz, GPL-3.0: creature_loot_template, through its references)
has it dropping from at most WORLD_DROP_CREATURES creatures; more is a world drop that players
happened to see from this boss. Forever's own items, unknown to cMaNGOS, are judged by ForeverDB
alone.

Each instance's trash drops are only its own too: an item ForeverDB records from this instance
alone (its bosses or trash), and that every cMaNGOS creature dropping it lives in one instance's
map (never the open world's); the rest are world drops. A wing split off keeps its instance's.

An instance made of wings (Scarlet Monastery, Dire Maul, Blackrock Spire) is split into one
instance per wing (build_map_places.py's WINGS, MapGen's wings, which the map splits by too),
each with its own bosses and level range; the wings keep the instance's map table ID.

An instance MapGen has a floor map of (the map data addon's Dungeons.lua) that ForeverDB.net
has nothing on yet comes from OneForAll's data (read_oneforall.py; the addon by Smoergi,
GPL-3.0-or-later, at the user's direction): its level range, bosses in order, rare mobs, the item
IDs each drops and its drop chances (0 where it has none), with forever-db's drops of each boss's
creature added (uncommon and better only). One in neither is left out, and reported.
An instance OneForAll does not have is not open to players yet (the user, 2026-12-19: such as
the 40-player raids ForeverDB.net lists from Classic's data): given OneForAll, it is left out.

OneForAll also gives the bosses the other instances lack (a boss ForeverDB.net does not list,
such as one with no kills recorded yet): each with the items OneForAll lists under it alone and
neither a boss nor the trash here has, after the boss before it there; a boss left with no item
is not added, and one whose name is another spelling of a boss here (SAME_BOSS, BOSS_ALIASES) is
that boss: it takes those items when it has none yet.

Dungeon Journal (the addon by Exehn; no licence stated) is read only to confirm, never copied
from, at the user's direction (2026-12-19): given its Data/Dungeons.lua, the build prints where
its bosses' items disagree with what was built, and nothing of it reaches the output.

Rare mobs inside instances (Places.lua's bosses marked rare, built first by build_map_places.py
from cMaNGOS: rare and rare elite creatures with no encounter) are marked rare; one ForeverDB.net
has no loot for comes after its instance's bosses, with its own drops from cMaNGOS's loot tables
(chances as cMaNGOS gives them; an item more than WORLD_DROP_CREATURES creatures drop left out).

Kept: dungeons and raids, their level range, bosses, their portrait, each
boss's own items, with their drop chance ("item:chance;...", chance 0 when unknown). Left out:
shared and world drops, the trash's drops (worked out, to keep them off the bosses, but not
written: the addon shows none), kill counts, vendors. Run from
anywhere:
  python -I tools/build_dungeon_loot.py path/to/community-listfile.csv path/to/ClassicDB.sql[.gz]
    [path/to/ForeverDungeonJournal/Data/Dungeons.lua [path/to/forever-db/forever.json.gz
    [path/to/AddOns/OneForAll]]]
("" for a path leaves that source out.)
"""
import difflib
import gzip
import json
import os
import re
import sys
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_map_places  # noqa: E402
from build_map_places import WINGS, normalize, read_dungeon_maps, read_tables  # noqa: E402
import read_dungeon_journal  # noqa: E402
import read_oneforall  # noqa: E402

SITE = "https://foreverdb.net/"
MANIFEST = SITE + "downloads/addon-manifest.json"
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "DungeonLoot.lua")
# forever-db's item quality of an uncommon (green) item: below it, quest items, keys, pouches.
UNCOMMON = 2
# Fewest kills recorded in forever-db's seen drops for a chance to be worked out from them.
MIN_KILLS = 10
PLACES = os.path.join(build_map_places.MAP_DATA, "Places.lua")
RARE_ROW = re.compile(r'^  \{(\d+),0,"((?:[^"\\]|\\.)*)",.*,1\},?$', re.M)
# The site refuses Python's own user agent.
HEADERS = {"User-Agent": "Mozilla/5.0 (data build script)"}
KINDS = ("dungeon", "raid")
# Bosses whose Adventure Guide portrait carries a later name of the same NPC.
PORTRAIT_NAMES = {
    "Kirtonos": "kirtonos the herald",
    "Ras Frostwhisperer": "ras frostwhisper",
    "Shadowpriest Sezz'ziz": "shadowpriest sezzizz",
    "Emperor Dagran Thaurissan": "emperor thaurissan",
    "Cannon Master Willey": "willey hopebreaker",
}

# More creatures than this able to drop an item (in cMaNGOS) make it a world drop.
WORLD_DROP_CREATURES = 5
# cMaNGOS's open-world maps (Eastern Kingdoms, Kalimdor): a creature there is no instance's.
OPEN_WORLD_MAPS = {0, 1}

STRING = r'"((?:[^"\\]|\\.)*)"'
# lv is missing on raids ForeverDB.net has no level for yet (Hyjal Summit, The Barrow Deeps).
INSTANCE = re.compile(r'^    \{ (?:id = (\d+), )?name = ' + STRING + r', kind = "(\w+)"(?:, lv = '
                      + STRING + r')?')
BOSS = re.compile(r'^        \{ (?:npc = (\d+), )?name = ' + STRING + r', loot = ' + STRING)
TRASH = re.compile(r'^      trash = ' + STRING)
PORTRAIT_FILE = re.compile(r"^(\d+);interface/encounterjournal/ui-ej-boss-(.+)\.blp$")


# Two boss names this alike (difflib's ratio) are one boss spelt two ways.
SAME_BOSS = 0.8
# OneForAll's boss -> the boss here it is, where the names do not show it.
BOSS_ALIASES = {"Sylvestris Dusksong": "Sylvestris and Stormwraith"}

# A boss keeps an item another boss is recorded with when it drops this many times as often
# from it: below that the item is taken as shared loot, not a stray record.
STRAY_RATIO = 3


def fetch(url):
    """Returns a URL's body as text."""
    request = urllib.request.Request(url, headers=HEADERS)
    with urllib.request.urlopen(request, timeout=60) as response:
        return response.read().decode("utf-8")


def data_urls(*paths):
    """Returns the data's version and each file's URL, from the site's manifest."""
    data = json.loads(fetch(MANIFEST))["data"]
    urls = {entry["path"]: SITE + entry["url"] for entry in data["files"]}
    missing = [path for path in paths if path not in urls]
    if missing:
        raise SystemExit("not in the manifest: " + ", ".join(missing))
    return data["version"], [urls[path] for path in paths]


def tight(name):
    """Returns a name as the portrait files spell it at their loosest: lower case letters and
    digits only."""
    return re.sub(r"[^a-z0-9]", "", name.lower())


def read_portraits(listfile):
    """Returns {tight name: file ID} of the Adventure Guide's boss portraits."""
    portraits = {}
    with open(listfile, encoding="utf-8") as handle:
        for line in handle:
            match = PORTRAIT_FILE.match(line.strip())
            if match:
                portraits.setdefault(tight(match.group(2)), int(match.group(1)))
    return portraits


def read_droppers(dump):
    """Returns {item ID: (how many creatures can drop it, the maps they live in)} from
    cMaNGOS."""
    rows = read_tables(dump, ["creature_loot_template", "reference_loot_template", "creature"])
    maps = {}
    for r in rows["creature"]:
        maps.setdefault(int(r["id"]), set()).add(int(r["map"]))
    refs = {}
    for r in rows["reference_loot_template"]:
        refs.setdefault(int(r["entry"]), []).append(
            (int(r["item"]), int(r["mincountOrRef"])))

    def items_of(ref, seen):
        """Yields every item a reference holds, through the references inside it."""
        for item, mincount in refs.get(ref, ()):
            if mincount < 0:
                if -mincount not in seen:
                    seen.add(-mincount)
                    yield from items_of(-mincount, seen)
            else:
                yield item

    droppers = {}
    for r in rows["creature_loot_template"]:
        entry, item, mincount = int(r["entry"]), int(r["item"]), int(r["mincountOrRef"])
        items = items_of(-mincount, {-mincount}) if mincount < 0 else (item,)
        for each in items:
            droppers.setdefault(each, set()).add(entry)
    return {item: (len(entries), set().union(*(maps.get(e, ()) for e in entries)))
            for item, entries in droppers.items()}


def is_instance_only(item, droppers):
    """True unless cMaNGOS has the item dropping in the open world or in several maps."""
    if item not in droppers:
        return True
    maps = droppers[item][1]
    return len(maps) == 1 and not maps & OPEN_WORLD_MAPS


def parse(text, portraits, droppers):
    """Returns [(name, kind, levels, [(boss, portrait, "item:chance;...")], instance ID,
    trash "item:chance;...")] in the file's order, each boss and the trash with only their own
    drops; portrait is 0 when the boss has none."""
    instances, current = [], None
    sources = {}
    for line in text.splitlines():
        match = INSTANCE.match(line)
        if match:
            instance_id, name, kind, levels = match.groups()
            current = [name, kind, levels or "", [], int(instance_id or 0), []] if kind in KINDS \
                else None
            if current:
                instances.append(current)
            continue
        if not current:
            continue
        match = BOSS.match(line)
        if match:
            _, boss, loot = match.groups()
            drops = [drop.split(":") for drop in loot.split(";") if drop]
            for fields in drops:
                sources.setdefault(fields[0], {})[(current[0], boss)] = float(fields[1] or 0)
            portrait = portraits.get(tight(PORTRAIT_NAMES.get(boss, boss)), 0)
            current[3].append([boss, portrait, drops])
            continue
        match = TRASH.match(line)
        if match:
            for drop in filter(None, match.group(1).split(";")):
                fields = drop.split(":")
                sources.setdefault(fields[0], {})[(current[0], None)] = 0
                current[5].append(fields)

    def is_own(item, key):
        """True when the item is this boss's alone, or its far more often than any other boss's
        (and no trash's): the others are strays in players' records."""
        found = sources[item]
        if len(found) == 1:
            return True
        return all(other[1] is not None and chance * STRAY_RATIO <= found[key]
                   for other, chance in found.items() if other != key)

    for instance in instances:
        bosses = instance[3]
        for boss in bosses:
            own = [fields for fields in boss[2] if is_own(fields[0], (instance[0], boss[0]))
                   and droppers.get(int(fields[0]), (0,))[0] <= WORLD_DROP_CREATURES]
            boss[2] = loot_string(own)
        trash = [fields for fields in instance[5]
                 if all(source[0] == instance[0] for source in sources[fields[0]])
                 and is_instance_only(int(fields[0]), droppers)]
        instance[5] = loot_string(trash)
    return instances


def read_rares():
    """Returns {(instance map ID, name): name} of the rare mobs inside instances (Places.lua)."""
    with open(PLACES, encoding="utf-8") as handle:
        text = handle.read()
    return {(int(m.group(1)), m.group(2).lower()): m.group(2) for m in RARE_ROW.finditer(text)}


def read_rare_loot(dump, rares, droppers):
    """Returns {(instance map ID, lower-case name): "item:chance;..."}: each rare's own drops in
    cMaNGOS (its loot table's items, a group's unset chances sharing what its set ones leave; quest
    items and world drops left out)."""
    rows = read_tables(dump, ["creature_template", "creature", "creature_loot_template",
                              "creature_spawn_entry"])
    maps = {r["guid"]: int(r["map"]) for r in rows["creature"]}
    spawned = {(int(r["map"]), r["id"]) for r in rows["creature"]}
    # A spawn shared by several creatures (its id 0) lists them in creature_spawn_entry.
    spawned |= {(maps[r["guid"]], r["entry"]) for r in rows["creature_spawn_entry"]
                if r["guid"] in maps}
    tables = {}
    for r in rows["creature_template"]:
        for map_id, name in rares:
            if r["Name"].lower() == name and (map_id, r["Entry"]) in spawned:
                tables[(map_id, name)] = r["LootId"] or r["Entry"]
    entries = {}
    for r in rows["creature_loot_template"]:
        entries.setdefault(r["entry"], []).append(r)
    result = {}
    for key, table in tables.items():
        drops, groups = [], {}
        for r in entries.get(table, []):
            if int(r["mincountOrRef"]) < 0 or float(r["ChanceOrQuestChance"]) < 0:
                continue
            group = int(r["groupid"])
            groups.setdefault(group, []).append(r)
        for group, members in groups.items():
            set_chance = sum(float(r["ChanceOrQuestChance"]) for r in members)
            unset = [r for r in members if float(r["ChanceOrQuestChance"]) == 0]
            share = (100 - set_chance) / len(unset) if group and unset else 0
            for r in members:
                item = int(r["item"])
                if droppers.get(item, (0,))[0] > WORLD_DROP_CREATURES:
                    continue
                chance = float(r["ChanceOrQuestChance"]) or share
                drops.append([str(item), "%.2f" % chance])
        result[key] = loot_string(drops)
    return result


def add_rares(instances, rares, rare_loot):
    """Marks the rare mobs among each instance's bosses, and adds those ForeverDB.net lacks after
    its bosses (before its wings are split), with their cMaNGOS drops, taken out of its trash."""
    for instance in instances:
        names = {boss[0].lower() for boss in instance[3]}
        for boss in instance[3]:
            boss.append((instance[4], boss[0].lower()) in rares)
        for (map_id, name), shown in sorted(rares.items()):
            if map_id == instance[4] and name not in names:
                instance[3].append([shown, 0, rare_loot.get((map_id, name), ""), True])
                names.add(name)
        # ForeverDB.net counts a rare it has no entry for as trash: its drops are the rare's.
        owned = {drop.split(":")[0] for boss in instance[3] if boss[3]
                 for drop in boss[2].split(";") if drop}
        instance[5] = ";".join(drop for drop in instance[5].split(";")
                               if drop and drop.split(":")[0] not in owned)


def loot_string(drops):
    """Returns drops ([item, chance, ...]) as "item:chance;...", chance 0 when unknown."""
    # Never "%g": it writes a tiny chance as 5e-05, which the addon reads as 5.
    return ";".join("%s:%s" % (fields[0], ("%.4f" % float(fields[1] or 0)).rstrip("0").rstrip("."))
                    for fields in drops)


def split_wings(instances):
    """Returns the instances with each one in WINGS replaced by its wings, in order; a boss in no
    wing stops the build."""
    result = []
    for name, kind, levels, bosses, instance_id, trash in instances:
        wings = WINGS.get(name, (0, None))[1]
        if not wings:
            result.append((name, kind, levels, bosses, instance_id, trash))
            continue
        placed = set()
        for wing, wing_levels, names in wings:
            own = [boss for boss in bosses if boss[0] in names]
            placed.update(boss[0] for boss in own)
            if own:
                result.append((wing, kind, wing_levels, own, instance_id, trash))
        missing = [boss[0] for boss in bosses if boss[0] not in placed]
        if missing:
            raise SystemExit("%s: bosses in no wing: %s" % (name, ", ".join(missing)))
    return result


def lua_string(text):
    """Returns text as a Lua string literal (it is already escaped as the source's was)."""
    return '"%s"' % text


def read_creature_drops(forever_path):
    """Returns {creature ID or lower-case name: [item ID]} of forever-db's drops (most seen first),
    uncommon and better items only; by name, every creature of that name's."""
    with gzip.open(forever_path, "rt", encoding="utf-8") as handle:
        data = json.load(handle)
    items, drops = data["item"], {}
    for item, rows in data["drop"].items():
        if ((items.get(item) or [None, 0])[1] or 0) < UNCOMMON:
            continue
        for creature, seen in rows:
            drops.setdefault(creature, []).append((-seen, int(item)))
    result = {}
    for creature, found in drops.items():
        result[creature] = [item for _, item in sorted(found)]
        name = ((data["npc"].get(str(creature)) or [""])[0] or "").lower()
        result.setdefault(name, [])
        result[name] += [item for item in result[creature] if item not in result[name]]
    return result


def fill_chances(instances, forever_path):
    """Gives each drop of unknown chance (0) the chance players saw in WoW Forever (forever-db's
    seen drops: times dropped over kills, MIN_KILLS kills at least; else its drop table's chance,
    in hundredths of a percent): a boss's of its creatures
    (those living in its instance, else any of its name), the trash's of every creature of the
    instance that dropped it (any that did, for an instance forever-db has no spawns in). Returns
    how many were filled and left."""
    with gzip.open(forever_path, "rt", encoding="utf-8") as handle:
        data = json.load(handle)
    seen, names, maps = data["seen"], {}, {}
    for creature, row in data["npc"].items():
        if row and row[0]:
            names.setdefault(row[0].lower(), []).append(creature)
    for key, spawns in data["spw"].items():
        for spawn in spawns:
            maps.setdefault(spawn[0], set()).add(key[1:])
    rates = {}
    for item, rows in data["drop"].items():
        for creature, rate in rows:
            if rate:
                rates.setdefault(item, []).append((str(creature), rate / 100))
    droppers = {}
    for key, items in seen.items():
        for item in items:
            droppers.setdefault(item, []).append(key[1:])

    def kills(creature):
        """Returns how many kills of a creature forever-db saw (0: none)."""
        return max((row[1] for row in seen.get("c" + creature, {}).values()), default=0)

    def chance(creatures, item):
        """Returns the creatures' chance of dropping an item in percent, 0 when too few kills."""
        dropped = [c for c in droppers.get(item, ()) if creatures is None or c in creatures]
        total = sum(kills(c) for c in dropped)
        if total < MIN_KILLS:
            return max((rate for c, rate in rates.get(item, ())
                        if creatures is None or c in creatures), default=0)
        return 100 * sum(seen["c" + c][item][0] for c in dropped) / total

    def refill(loot, creatures, counts):
        """Returns "item:chance;..." with its unknown chances filled where it can."""
        drops = []
        for drop in filter(None, loot.split(";")):
            item, value = drop.split(":")[:2]
            if float(value) == 0:
                found = chance(creatures, item)
                counts[0 if found else 1] += 1
                value = "%g" % round(found, 2)
            drops.append("%s:%s" % (item, value))
        return ";".join(drops)

    counts = [0, 0]
    for index, instance in enumerate(instances):
        # The wings come out of split_wings as tuples.
        instance = instances[index] = list(instance)
        instance[3] = [list(boss) for boss in instance[3]]
        living = maps.get(instance[4], set())
        for boss in instance[3]:
            named = names.get(boss[0].replace('\\"', '"').lower(), [])
            boss[2] = refill(boss[2], [c for c in named if c in living] or named, counts)
        instance[5] = refill(instance[5], living or None, counts)
    return counts


def add_oneforall_instances(instances, portraits, oneforall_path, forever_path=None):
    """Adds, in level order, each instance MapGen has a floor map of and the loot has not, from
    OneForAll's data when it has it, with forever-db's drops of each boss by name."""
    creature_drops = read_creature_drops(forever_path) if forever_path else {}
    known = {instance[4] for instance in instances}
    theirs = {normalize(name): entry for name, entry in read_oneforall.read(oneforall_path).items()}
    for map_id, (name, _) in sorted(read_dungeon_maps().items()):
        entry = theirs.get(normalize(name))
        if map_id in known or not entry:
            continue
        levels, bosses, trash, _ = entry
        rows = []
        for boss, drops, is_rare in bosses:
            listed = {item for item, _ in drops}
            # The name is as its Lua source escapes it, as the output wants it.
            drops = drops + [(item, 0)
                             for item in creature_drops.get(boss.replace('\\"', '"').lower(), ())
                             if item not in listed]
            rows.append([boss,
                         portraits.get(tight(PORTRAIT_NAMES.get(boss, boss)), 0),
                         loot_string([[str(item), chance] for item, chance in drops]), is_rare])
        low = int(re.match(r"\d+", levels).group(0)) if re.match(r"\d+", levels) else 0
        # An instance with no level range yet (ForeverDB.net's newest raids) stays last.
        at = next((i for i, other in enumerate(instances)
                   if int((re.match(r"\d+", other[2]) or re.match("9+", "999")).group(0)) > low),
                  len(instances))
        instances.insert(at, [name, "dungeon", levels, rows, map_id,
                              ";".join("%d:0" % item for item in trash)])
        print("%s (%d): from OneForAll, %d bosses" % (name, map_id, len(rows)))


def drop_unreleased(instances, oneforall_path):
    """Takes out the instances OneForAll does not have (not open to players yet); reports them."""
    released = {normalize(n) for name in read_oneforall.read(oneforall_path)
                for n in read_oneforall.names_of(name)}
    for instance in [i for i in instances if normalize(i[0]) not in released]:
        instances.remove(instance)
        print("%s (%d): not in OneForAll (not open yet), left out" % (instance[0], instance[4]))


def is_same_boss(one, other):
    """True when two boss names are the same boss's: equal, one inside the other ("Kirtonos",
    "Kirtonos the Herald"), or nearly equal ("Gelihast", "Geilhast")."""
    one, other = tight(one), tight(other)
    return one in other or other in one \
        or difflib.SequenceMatcher(None, one, other).ratio() >= SAME_BOSS


def add_oneforall_bosses(instances, portraits, oneforall_path):
    """Adds to each instance the bosses OneForAll has and it lacks, with the items that are
    theirs alone there and neither a boss's nor the trash's here, and gives a boss here with no
    loot the same; reports both."""
    theirs = {}
    for name, entry in read_oneforall.read(oneforall_path).items():
        # A wing of theirs that is one instance here: its bosses after the wing's before it.
        theirs.setdefault(normalize(read_oneforall.names_of(name)[0]), []).extend(entry[1])
    for instance in instances:
        bosses = theirs.get(normalize(instance[0]))
        if not bosses:
            continue
        taken = {drop.split(":")[0] for loot in [boss[2] for boss in instance[3]] + [instance[5]]
                 for drop in loot.split(";") if drop}
        listed = {}
        for _, drops, _ in bosses:
            for item, _ in drops:
                listed[item] = listed.get(item, 0) + 1
        at = 0
        for boss, drops, is_rare in bosses:
            plain = boss.replace('\\"', '"')
            known = BOSS_ALIASES.get(plain, plain)
            found = next((i for i, own in enumerate(instance[3])
                          if is_same_boss(own[0].replace('\\"', '"'), known)), None)
            own = [[str(item), chance] for item, chance in drops
                   if listed[item] == 1 and str(item) not in taken]
            if found is not None:
                at = found + 1
                if own and not instance[3][found][2]:
                    instance[3][found][2] = loot_string(own)
                    print("%s: %s takes %d items from OneForAll" % (instance[0], known, len(own)))
                continue
            if not own:
                continue
            instance[3].insert(at, [boss, portraits.get(tight(PORTRAIT_NAMES.get(plain, plain)), 0),
                                    loot_string(own), is_rare])
            at += 1
            print("%s: %s added from OneForAll, %d items" % (instance[0], plain, len(own)))


def confirm_with_journal(instances, journal_path):
    """Prints how the built loot compares with Dungeon Journal's: the instances MapGen has a floor
    map of that the loot lacks, and each built item Dungeon Journal lists under another boss of
    the same instance. Reads only; nothing of Dungeon Journal's is kept."""
    known = {instance[4] for instance in instances}
    for map_id, (name, _) in sorted(read_dungeon_maps().items()):
        if map_id not in known:
            print("%s (%d): no loot in ForeverDB.net yet, left out" % (name, map_id))
    journal = {normalize(name): name for name in read_dungeon_journal.names(journal_path)}
    agreed = checked = 0
    for instance in instances:
        source = journal.get(normalize(instance[0]))
        entry = source and read_dungeon_journal.read_instance(journal_path, source)
        if not entry:
            continue
        theirs = {}
        for boss, _, items, _ in read_dungeon_journal.loot_of(entry)[1]:
            for item in items:
                theirs.setdefault(item, set()).add(boss.lower())
        for boss in instance[3]:
            for drop in filter(None, boss[2].split(";")):
                holders = theirs.get(int(drop.split(":")[0]))
                if holders:
                    checked += 1
                    if boss[0].replace('\\"', '"').lower() in holders:
                        agreed += 1
                    else:
                        print("  check: %s, item %s: ours %s, Dungeon Journal %s" % (
                            instance[0], drop.split(":")[0], boss[0], ", ".join(sorted(holders))))
    print("Dungeon Journal agrees on %d of %d items both list" % (agreed, checked))


def write(instances, version, notice):
    """Writes the journal's loot file, under the source's own notice line."""
    lines = [
        "local addonName, ns = ...",
        "",
        notice,
        "-- Data version %s, GPL-3.0 with ForeverDB.net's attribution term; world drops told"
        % version,
        "-- apart with cMaNGOS classic-db (GPL-3.0), which gives the drops of the rare mobs",
        "-- ForeverDB.net has no entry for. Instances ForeverDB.net has nothing on yet: their",
        "-- bosses, item IDs and drop chances from OneForAll (by Smoergi, GPL-3.0-or-later; game",
        "-- facts only), with forever-db's drops of each boss (GPL-3.0). Generated by",
        "-- tools/build_dungeon_loot.py;",
        "-- never edit by hand.",
        "-- Every dungeon and raid in level order: its instance's map table ID (0 unknown), its",
        "-- level range and its bosses in order, each",
        "-- with its portrait (the Adventure Guide's file, when it has one), rare = true for a",
        "-- rare mob (no encounter of its own), and the drops that",
        "-- are its own (no other boss's, or its far more often; no world drops),",
        "-- \"item:chance;...\" (chance in percent, 0 when unknown; where the sources above give",
        "-- none, as players saw it in forever-db's recorded drops).",
        "ns.BOSS_LOOT = {",
    ]
    for name, kind, levels, bosses, instance_id, trash in instances:
        # The trash's own drops are not written: the addon shows none of them.
        lines.append("  { id = %d, name = %s, kind = %s, levels = %s, bosses = {"
                     % (instance_id, lua_string(name), lua_string(kind), lua_string(levels)))
        for boss, portrait, loot, is_rare in bosses:
            art = "portrait = %d, " % portrait if portrait else ""
            rare = "rare = true, " if is_rare else ""
            lines.append("    { name = %s, %s%sloot = %s },"
                         % (lua_string(boss), rare, art, lua_string(loot)))
        lines.append("  } },")
    lines.append("}")
    with open(OUT, "w", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(lines) + "\n")


def main(listfile, dump, journal_path=None, forever_path=None, oneforall_path=None):
    version, (url,) = data_urls("Data/Loot.lua")
    text = fetch(url)
    notice = text.splitlines()[0]
    if not notice.startswith("-- Data: ForeverDB.net"):
        raise SystemExit("the loot file's notice line changed: " + notice)
    portraits = read_portraits(listfile)
    droppers = read_droppers(dump)
    instances = parse(text, portraits, droppers)
    rares = read_rares()
    add_rares(instances, rares, read_rare_loot(dump, rares, droppers))
    instances = split_wings(instances)
    if not instances or not all(instance[3] for instance in instances):
        raise SystemExit("the loot file's layout changed: an instance has no bosses")
    if oneforall_path:
        add_oneforall_bosses(instances, portraits, oneforall_path)
        add_oneforall_instances(instances, portraits, oneforall_path, forever_path)
        drop_unreleased(instances, oneforall_path)
    if forever_path:
        print("drop chances from forever-db: %d filled, %d still unknown"
              % tuple(fill_chances(instances, forever_path)))
    if journal_path:
        confirm_with_journal(instances, journal_path)
    write(instances, version, notice)
    bosses = [b for instance in instances for b in instance[3]]
    trash = sum(len(instance[5].split(";")) for instance in instances if instance[5])
    print("%s: %d instances, %d bosses (%d with a portrait), %d trash drops, version %s" % (
        OUT, len(instances), len(bosses), sum(1 for b in bosses if b[1]), trash, version))


if __name__ == "__main__":
    if len(sys.argv) not in (3, 4, 5, 6):
        raise SystemExit(__doc__)
    main(*sys.argv[1:])
