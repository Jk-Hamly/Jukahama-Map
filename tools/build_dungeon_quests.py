"""Builds Jukahama_Map/DungeonQuests.lua, each instance's quests for the
dungeons' quests page (the side tab beside an instance on the map's dungeons panel).

Source: ForeverDB.net (https://foreverdb.net), GPL-3.0 with an attribution term: keep the
notice in the data files (Dungeons.lua's first line is copied into the output) and credit "Data
from ForeverDB.net (https://foreverdb.net)" where the work lists its credits (it already is, for
the loot). Its data files are found through https://foreverdb.net/downloads/addon-manifest.json:
- Data/Dungeons.lua: every dungeon and raid by its map table ID (the journal's instance IDs),
  with the dungeon quests confirmed in WoW Forever (q="id id ...").
- Data/QuestForever.lua: Forever's own quests (title, level, side, classes), which win.
- Data/QuestClassic.lua: cMaNGOS classic-db's quests in Forever's client (title, level, side,
  classes, the quests each needs first): fills what Forever's has not, and walks the attunement
  chains back to their first quest.

Attunements (the quests that let a player in: a raid's attunement, a key to the door) are in no
source as such: ATTUNEMENTS below names each instance's last ones by hand, and the chain before
each comes from QuestClassic's "needs all" and "needs one of". A wing split off (Scarlet
Monastery's) keeps its instance's map ID, so every wing shows the instance's quests.

Kept per instance: its attunement and its quests, each split into chains (quests linked by those
each needs first, in the order they are done; a quest in no chain stands alone), the chains by
their first quest's level; each row its quest IDs (one, or the choices of an exclusive group such as Naxxramas's three by
reputation, any of which counts), title, level, side ("a", "h" or "" for both) and classes mask
(0: every class). An instance MapGen has a floor map of (the map data addon's Dungeons.lua) that
ForeverDB.net lists no quests for yet takes its quest IDs from OneForAll's data
(read_oneforall.py; the addon by Smoergi, GPL-3.0-or-later, at the user's direction), described
from ForeverDB.net's quest files where they have them (else OneForAll's title, level and side).

An instance OneForAll does not have is not open to players yet (the user, 2026-12-19):
build_dungeon_loot.py leaves it out, and an instance with no loot page is left out here.
OneForAll also gives each other instance the quests it ties to it that none of the sources
above does (a wing's go to its instance); only ones the game client has.

Given the other sources too, each instance also takes the quests they tie to it that
ForeverDB.net does not list: those forever-db
(forever.json.gz, GPL-3.0) or cMaNGOS classic-db (its dump, GPL-3.0) file under the instance's
own zone; only ones the game client has (its QuestV2 table, Blizzard's game data, as CSV from
https://wago.tools/db2/QuestV2/csv?build=<Forever's build>; it leaves out repeatable quests, so
none of those are added). Each quest also gets where it is on the world map (at: map table
ID, yards north and west): where forever-db, else cMaNGOS, has the NPC or object that gives
it, else the one it is handed in to; a quest given and handed in inside an instance has none.
The same two databases' links between quests (a quest needed first, a
quest that leads to the next) join chains ForeverDB.net's files leave apart. Run from anywhere:
  python -I tools/build_dungeon_quests.py
    [path/to/forever.json.gz path/to/ClassicDB.sql.gz path/to/QuestV2.csv
    [path/to/AddOns/OneForAll]]
Dungeon Journal's data is not read here (2026-12-19, at the user's direction: nothing is copied
from it).
"""
import gzip
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_dungeon_loot import data_urls, fetch  # noqa: E402
from build_map_places import normalize, read_dungeon_maps, read_tables  # noqa: E402
import read_oneforall  # noqa: E402

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "DungeonQuests.lua")
FILES = ("Data/Dungeons.lua", "Data/QuestForever.lua", "Data/QuestClassic.lua")

# Map table ID -> the last quests of its attunement (both sides'), checked by title below.
ATTUNEMENTS = {
    229: {4743: "Seal of Ascension"},
    # Blackrock Depths' Shadowforge Key.
    230: {3802: "Dark Iron Legacy"},
    249: {6502: "Drakefire Amulet", 6602: "Blood of the Black Dragon Champion"},
    289: {5505: "The Key to Scholomance", 5511: "The Key to Scholomance"},
    409: {7848: "Attunement to the Core"},
    469: {7761: "Blackhand's Command"},
    533: {9121: "The Dread Citadel - Naxxramas"},
}
# Instances whose zone the other databases know by another name.
ZONE_NAMES = {"Stormwind Stockade": "The Stockade", "Sunken Temple": "The Temple of Atal'Hakkar"}
# The continents' map table IDs: a spot on any other map is inside an instance.
WORLD_MAPS = (0, 1)
# cMaNGOS's tables of who gives a quest and who it is handed in to, by forever-db's key letter.
GIVER_TABLES = (("c", "creature_questrelation"), ("o", "gameobject_questrelation"))
ENDER_TABLES = (("c", "creature_involvedrelation"), ("o", "gameobject_involvedrelation"))
SPAWN_TABLES = (("c", "creature"), ("o", "gameobject"))
# Races' bits in a quest's race mask, by side.
ALLIANCE_RACES, HORDE_RACES = 77, 178
# Quests that must land where they do, or the sources changed shape.
CHECKS = {36: (214, 166), 409: (7848,)}


def read_rows(text, table):
    """Returns {id: [fields]} of a ForeverDB.net table of "a|b|c" strings (ns.<table>)."""
    start = text.index("ns.%s = {" % table)
    end = text.index("\n}", start)
    rows = {}
    for m in re.finditer(r'^\[(\d+)\]="((?:[^"\\]|\\.)*)"', text[start:end], re.M):
        rows[int(m.group(1))] = m.group(2).replace('\\"', '"').split("|")
    return rows


def ids(field):
    return [int(x) for x in re.findall(r"\d+", field or "")]


def field(row, index):
    return row[index] if row and len(row) > index else ""


def lua_string(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def side_of(races):
    alliance, horde = races & ALLIANCE_RACES, races & HORDE_RACES
    return "a" if alliance and not horde else "h" if horde and not alliance else ""


def read_others(forever_path, dump_path, client_path):
    """Returns what forever-db, cMaNGOS and the client say: {quest: the quests it follows},
    {normalized zone name: its quests}, {quest: (title, level, side)}, the client's quests,
    {quest: (map table ID, north, west)}, where it is on the world map, {quest: "ender" (that
    spot is who takes it, not who gives it) or "inside" (given inside an instance)} and
    {quest: (copper, XP, [items to choose one of], [items given])}, forever-db's rewards."""
    with gzip.open(forever_path, "rt", encoding="utf-8") as f:
        forever = json.load(f)
    zone_names = {int(area): normalize(row[0]) for area, row in forever["dng"].items()}
    leads, zones, info = {}, {}, {}
    tables = read_tables(dump_path, ["quest_template"] + [
        name for _, name in GIVER_TABLES + ENDER_TABLES + SPAWN_TABLES])

    # Where each NPC ("c" + ID) and object ("o" + ID) stands on the continents: forever-db's
    # spot, else cMaNGOS's first spawn.
    world, indoors = {}, set()
    for key, rows in forever["spw"].items():
        for row in rows:
            if row[0] in WORLD_MAPS and len(row) >= 3:
                world.setdefault(key, (row[0], row[1], row[2]))
            elif row[0] not in WORLD_MAPS:
                indoors.add(key)
    for letter, name in SPAWN_TABLES:
        for row in tables[name]:
            if int(row["map"]) in WORLD_MAPS:
                world.setdefault(letter + row["id"], (int(row["map"]),
                                 round(float(row["position_x"])), round(float(row["position_y"]))))
            else:
                indoors.add(letter + row["id"])

    def people(forever_key, cmangos_tables):
        """Returns {quest: [keys]} of who gives (or takes) each quest, forever-db's first."""
        found = {int(quest): list(keys) for quest, keys in forever[forever_key].items()}
        for letter, name in cmangos_tables:
            for row in tables[name]:
                found.setdefault(int(row["quest"]), []).append(letter + row["id"])
        return found
    spots, starts = {}, {}
    givers = people("qg", GIVER_TABLES)
    for found in (givers, people("qe", ENDER_TABLES)):
        for quest, keys in found.items():
            for key in keys:
                if key in world:
                    if quest not in spots and found is not givers:
                        starts[quest] = "ender"
                    spots.setdefault(quest, world[key])
                    break
    for quest, keys in givers.items():
        # Given by someone who only stands inside an instance.
        if keys and all(key in indoors and key not in world for key in keys):
            starts[quest] = "inside"
    rewards = {int(quest): (row[0] or 0, row[1] or 0, row[2] or [], row[3] or [])
               for quest, row in forever["qrw"].items()}
    for row in tables["quest_template"]:
        quest = int(row["entry"])
        info[quest] = (row["Title"], int(row["QuestLevel"]), side_of(int(row["RequiredRaces"])))
        if int(row["PrevQuestId"]) > 0:
            leads.setdefault(quest, set()).add(int(row["PrevQuestId"]))
        for column in ("NextQuestId", "NextQuestInChain"):
            if int(row[column]) > 0:
                leads.setdefault(int(row[column]), set()).add(quest)
        if int(row["ZoneOrSort"]) in zone_names:
            zones.setdefault(zone_names[int(row["ZoneOrSort"])], set()).add(quest)
    for quest, row in forever["quest"].items():
        # forever-db's quest: title, level, least level; its extra row: race mask, ?, the
        # quests needed first, ... and (11th) its zone.
        extra = forever["qx"].get(quest) or []
        if row[0]:
            info[int(quest)] = (row[0], int(row[1] or 0),
                                side_of(int(extra[0] or 0)) if extra else "")
        if len(extra) > 2 and isinstance(extra[2], list):
            leads.setdefault(int(quest), set()).update(int(q) for q in extra[2])
        if len(extra) > 10 and extra[10] in zone_names:
            zones.setdefault(zone_names[extra[10]], set()).add(int(quest))
    with open(client_path, encoding="utf-8") as f:
        client = {int(line.split(",")[0]) for line in f if line[:1].isdigit()}
    return leads, zones, info, client, spots, starts, rewards


def main(forever_path=None, dump_path=None, client_path=None, oneforall_path=None):
    leads, zones, info, client, spots, starts, rewards = \
        read_others(forever_path, dump_path, client_path) \
        if forever_path else ({}, {}, {}, set(), {}, {}, {})
    _, urls = data_urls(*FILES)
    dungeons_text, forever_text, classic_text = (fetch(url) for url in urls)
    notice = dungeons_text.splitlines()[0]
    forever = read_rows(forever_text, "qfQuests")
    classic = read_rows(classic_text, "qcQuests")

    other_quests = {}

    def describe(quest):
        """Returns (title, level, side, classes) from Forever's data, then Classic's, then the
        other sources'."""
        f, c = forever.get(quest), classic.get(quest)
        if not (field(f, 0) or field(c, 0)) and quest in other_quests:
            title, level, side = other_quests[quest]
            return title, level, side, 0
        title = field(f, 0) or field(c, 0)
        # Forever's data says 0 where its cache has no level.
        level = int(field(f, 1) or 0) or int(field(c, 1) or 0)
        side = field(f, 10) or field(c, 3)
        classes = int(field(c, 4) or field(f, 12) or 0)
        return title, level, side, classes

    def chain(last):
        """Returns the quests before last (and last), each after those it needs."""
        order, seen = [], set()

        def visit(quest):
            if quest in seen or quest not in classic and quest not in forever:
                return
            seen.add(quest)
            row = classic.get(quest)
            for before in ids(field(row, 6)) + ids(field(row, 7)):
                visit(before)
            order.append(quest)
        visit(last)
        return order

    def before(quest):
        """Returns the quests quest needs done first: Classic's, and the one Forever's players
        confirmed."""
        row = classic.get(quest)
        found = ids(field(row, 6)) + ids(field(row, 7))
        confirmed = int(field(forever.get(quest), 8) or 0)
        return found + ([confirmed] if confirmed else []) + sorted(leads.get(quest, ()))

    def chains(quests):
        """Splits quests into chains (linked by the quests each needs first, or one exclusive
        group's choices), each in the order it is done; quests in no chain stand alone. Returns
        the chains by their first quest's level."""
        members = list(dict.fromkeys(quests))
        root = {q: q for q in members}

        def find(q):
            while root[q] != q:
                root[q] = root[root[q]]
                q = root[q]
            return q
        groups = {}
        for q in members:
            for p in before(q):
                if p in root:
                    root[find(q)] = find(p)
            group = int(field(classic.get(q), 8) or 0)
            if group:
                if group in groups:
                    root[find(q)] = find(groups[group])
                else:
                    groups[group] = q
        parts = {}
        for q in members:
            parts.setdefault(find(q), []).append(q)

        def key(q):
            title, level = describe(q)[:2]
            return level, title, q
        result = []
        for part in parts.values():
            inside, order, seen = set(part), [], set()

            def visit(q):
                if q in seen:
                    return
                seen.add(q)
                for p in sorted((p for p in before(q) if p in inside), key=key):
                    visit(p)
                order.append(q)
            for q in sorted(part, key=key):
                visit(q)
            result.append(order)
        return sorted(result, key=lambda part: key(part[0]))

    def rows_for(quests, classic_groups):
        """Merges an exclusive group's same-titled choices into one row; returns the rows."""
        rows, by_group = [], {}
        for quest in quests:
            title, level, side, classes = describe(quest)
            if not title:
                print("no title for quest %d: left out" % quest, file=sys.stderr)
                continue
            group = int(field(classic.get(quest), 8) or 0) if classic_groups else 0
            key = (group, title)
            if group and key in by_group:
                by_group[key]["ids"].append(quest)
                by_group[key]["at"] = by_group[key]["at"] or spots.get(quest)
                continue
            row = {"ids": [quest], "title": title, "level": level, "side": side,
                   "classes": classes, "at": spots.get(quest), "start": starts.get(quest),
                   "rewards": rewards.get(quest)}
            if group:
                by_group[key] = row
            rows.append(row)
        return rows

    instances = {}
    for m in re.finditer(r'^\[(\d+)\]=\{n="([^"]*)"(.*)$', dungeons_text, re.M):
        map_id, name, rest = int(m.group(1)), m.group(2), m.group(3)
        q = re.search(r'[,{]q="([^"]*)"', "{" + rest)
        instances[map_id] = (name, ids(q.group(1) if q else ""))

    their_quests = {}
    if oneforall_path:
        theirs = {normalize(n): entry for n, entry in read_oneforall.read(oneforall_path).items()}
        known = {normalize(name) for name, _ in instances.values()}
        for name, entry in read_oneforall.read(oneforall_path).items():
            # Its wings' quests go to the instance the other sources keep whole.
            home = next((normalize(n) for n in read_oneforall.names_of(name)
                         if normalize(n) in known), None)
            their_quests.setdefault(home, []).extend(entry[3])
        for map_id, (name, _) in read_dungeon_maps().items():
            found = theirs.get(normalize(name), ((), (), (), ()))[3]
            if instances.get(map_id, ("", []))[1] or not found:
                continue
            for quest, title, level, side in found:
                other_quests[quest] = (title, level, side)
            instances[map_id] = (name, [q[0] for q in found])
            print("%s (%d): %d quests from OneForAll" % (name, map_id, len(found)))

    if forever_path:
        # The quests the other sources tie to each instance that it does not list yet.
        for map_id, (name, quests) in sorted(instances.items()):
            found = set(zones.get(normalize(name), ())) \
                | set(zones.get(normalize(ZONE_NAMES.get(name, "")), ()))
            for quest, title, level, side in their_quests.get(normalize(name), ()):
                found.add(quest)
                other_quests.setdefault(quest, (title, level, side))
            added = sorted(q for q in found if q in client and q not in quests)
            for quest in added:
                if quest in info:
                    other_quests.setdefault(quest, info[quest])
            if added:
                instances[map_id] = (name, quests + added)
                print("%s (%d): %d more quests from the other sources" % (
                    name, map_id, len(added)))

    out = {}
    for map_id, (name, quests) in sorted(instances.items()):
        attune_ids = []
        for last, title in ATTUNEMENTS.get(map_id, {}).items():
            assert describe(last)[0] == title, (map_id, last, describe(last)[0])
            group = int(field(classic.get(last), 8) or 0)
            alternatives = [q for q, row in classic.items()
                            if group and int(field(row, 8) or 0) == group] or [last]
            for alt in sorted(alternatives):
                for quest in chain(alt):
                    if quest not in attune_ids:
                        attune_ids.append(quest)
        plain = [q for q in dict.fromkeys(quests) if q not in attune_ids]
        attune = [r for r in (rows_for(part, True) for part in chains(attune_ids)) if r]
        plain = [r for r in (rows_for(part, True) for part in chains(plain)) if r]
        if attune or plain:
            out[map_id] = (name, attune, plain)

    for map_id, expected in CHECKS.items():
        found = {q for part in out[map_id][1] + out[map_id][2] for row in part
                 for q in row["ids"]}
        assert set(expected) <= found, (map_id, expected)
    assert out[409][1][-1][-1]["ids"] == [7848]
    # Onyxia's attunement: one chain per side, each ending on its amulet's quest.
    assert sorted(part[-1]["ids"][0] for part in out[249][1]) == [6502, 6602], out[249][1]
    for map_id, (name, attune, plain) in sorted(out.items()):
        print("%5d %-28s %2d attunement chains, %2d quest chains (%d quests)" % (
            map_id, name, len(attune), len(plain), sum(len(part) for part in plain)))
    for map_id, (name, _) in sorted(instances.items()):
        if map_id not in out:
            print("%5d %-28s none" % (map_id, name))

    # The quests page hangs off an instance's loot page: an instance DungeonLoot.lua (built
    # first) does not list has nowhere to show its quests.
    with open(os.path.join(os.path.dirname(OUT), "DungeonLoot.lua"), encoding="utf-8") as f:
        listed = {int(found) for found in re.findall(r"^  \{ id = (\d+),", f.read(), re.M)}
    for map_id in sorted(set(out) - listed):
        print("%5d %-28s left out: no loot page" % (map_id, out.pop(map_id)[0]))

    def lua_rows(parts):
        lines = []
        for part in parts:
            lines.append("      {")
            for row in part:
                at = ", at = { %d, %d, %d }" % row["at"] if row["at"] else ""
                if row["start"]:
                    at += ', start = "%s"' % row["start"]
                money, xp, choice, items = row["rewards"] or (0, 0, [], [])
                if xp:
                    at += ", xp = %d" % xp
                if money > 0:
                    at += ", money = %d" % money
                if choice:
                    at += ", choice = { %s }" % ", ".join(map(str, choice))
                if items:
                    at += ", items = { %s }" % ", ".join(map(str, items))
                lines.append("        { ids = { %s }, title = %s, level = %d, side = %s, "
                             "classes = %d%s }," % (", ".join(map(str, row["ids"])),
                                                    lua_string(row["title"]), row["level"],
                                                    lua_string(row["side"]), row["classes"], at))
            lines.append("      },")
        return lines

    lines = [
        notice,
        "-- Each instance's quests for the dungeons' quests page, by map table ID: its",
        "-- attunement (the quests that let a player in) and its quests, each a list of chains (in",
        "-- the order they are done; one quest alone in none) by their first quest's level. ids: the quest, or the choices any of which counts; side: \"a\", \"h\" or \"\"",
        "-- (both); classes: a mask of class IDs (0: all); at: where it is on the world map (map table",
        "-- ID, yards north and west: who gives it, else who takes it), none for a quest given and",
        "-- handed in inside an instance; start: \"ender\" when that spot is who takes it, \"inside\"",
        "-- when it is given inside an instance; its rewards (forever-db, GPL-3.0): xp (in full,",
        "-- before any penalty for a quest far below the player), money (copper), choice (items to",
        "-- pick one of) and items (given). Generated by tools/build_dungeon_quests.py",
        "-- from ForeverDB.net's Dungeons.lua, QuestForever.lua and QuestClassic.lua (cMaNGOS",
        "-- classic-db, GPL-3.0); instances ForeverDB.net lists no quests for: their quest IDs",
        "-- from OneForAll (by Smoergi, GPL-3.0-or-later; game facts only). Do not edit by hand.",
        "local addonName, ns = ...",
        "",
        "ns.INSTANCE_QUESTS = {",
    ]
    for map_id, (name, attune, plain) in sorted(out.items()):
        lines.append("  -- %s" % name)
        lines.append("  [%d] = {" % map_id)
        lines.append("    attunement = {")
        lines += lua_rows(attune)
        lines.append("    },")
        lines.append("    quests = {")
        lines += lua_rows(plain)
        lines.append("    },")
        lines.append("  },")
    lines.append("}")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print("wrote", OUT)


if __name__ == "__main__":
    main(*sys.argv[1:5])
