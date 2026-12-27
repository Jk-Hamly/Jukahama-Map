"""Reads OneForAll's dungeon data (the OneForAll addon by Smoergi, GPL-3.0-or-later,
https://www.curseforge.com/wow/addons/oneforall-forever), a source for the instances ForeverDB.net has
nothing on yet, at the user's direction (2026-12-19): game facts only (level ranges, boss names in
order, the item IDs each drops and their drop chances, quest IDs with their title, level and
side), none of its own text (descriptions, notes, objectives). Used by build_dungeon_loot.py and
build_dungeon_quests.py, given the addon's folder. Its files are generated in a fixed layout
(one field a line, four spaces a level), which this reads by; a layout it does not know stops
the build.
"""
import glob
import os
import re

NAME = re.compile(r'DUNGEON_REGISTRY\["((?:[^"\\]|\\.)*)"\]')
SECTION = "\n    %s = {"
ENTRY = "\n        {\n"
STRING = r'"((?:[^"\\]|\\.)*)"'
SIDES = {"Alliance": "a", "Horde": "h"}
# Its dungeons that the other sources name differently, or keep as one instance.
ALIASES = {"The Stockade": "Stormwind Stockade", "The Temple of Atal'Hakkar": "Sunken Temple",
           "Stratholme: Living": "Stratholme", "Stratholme: Undead": "Stratholme"}


def names_of(name):
    """Returns the names the other sources may know one of its dungeons by, nearest first: its
    own (or its alias), then its instance's when it is a wing."""
    name = ALIASES.get(name, name)
    whole = "Blackrock Spire" if name.endswith(" Blackrock Spire") else name.split(":")[0]
    return [name] if whole == name else [name, whole]


def section(text, key):
    """Returns the text of one of a dungeon's lists (quests, bosses, trashLoot), "" without it."""
    start = text.find(SECTION % key)
    # None, or an empty one written on its line ("key = {},").
    if start < 0 or text.startswith("}", start + len(SECTION % key)):
        return ""
    end = text.find("\n    }", start)
    if end < 0:
        raise SystemExit("OneForAll: the %s list has no end" % key)
    return text[start:end]


def items_of(text):
    """Returns the item IDs of a loot list's rows ({item ID, "name", ...})."""
    return [int(item) for item in re.findall(r'\{(\d+), "', text)]


def read_chances(folder):
    """Returns {(dungeon, boss): {item ID: percent}} of Data/DungeonDropChance.lua."""
    path = os.path.join(folder, "Data", "DungeonDropChance.lua")
    chances, dungeon = {}, None
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            match = re.match(r'  \[%s\] = \{' % STRING, line)
            if match:
                dungeon = match.group(1)
                continue
            match = re.match(r'    \[%s\] = \{(.*?)\}' % STRING, line)
            if match and dungeon:
                chances[(dungeon, match.group(1))] = {
                    int(item): float(chance)
                    for item, chance in re.findall(r"\[(\d+)\]=([\d.]+)", match.group(2))}
            elif line.startswith("}"):
                dungeon = None
    return chances


def read(folder):
    """Returns {dungeon name: (levels, [(boss, [(item ID, chance in percent, 0 unknown)], whether
    it is a rare mob)], [trash item IDs], [(quest ID, title, level, side: "a", "h" or "")])}."""
    files = sorted(glob.glob(os.path.join(folder, "Data", "Dungeons", "*.lua")))
    if not files:
        raise SystemExit("OneForAll: no dungeon files in " + folder)
    chances = read_chances(folder)
    dungeons = {}
    for path in files:
        with open(path, encoding="utf-8") as handle:
            whole = handle.read()
        # A file holds one dungeon, or an instance's wings one after another.
        starts = [match.start() for match in NAME.finditer(whole)]
        if not starts:
            raise SystemExit("OneForAll: no dungeon in " + path)
        for start, end in zip(starts, starts[1:] + [len(whole)]):
            read_dungeon(whole[start:end], path, chances, dungeons)
    return dungeons


def read_dungeon(text, path, chances, dungeons):
    """Adds the dungeon whose table text holds to dungeons (see read)."""
    name = NAME.search(text).group(1)
    levels = re.search(r'\n    level = "([^"]*)"', text)
    bosses = []
    for part in section(text, "bosses").split(ENTRY)[1:]:
        boss = re.search(r'^            name = %s' % STRING, part, re.M)
        if not boss:
            raise SystemExit("OneForAll: a boss with no name in " + path)
        loot = re.search(r"\n            loot = \{(.*?)\n            \}", part, re.S)
        known = chances.get((name, boss.group(1)), {})
        bosses.append((boss.group(1),
                       [(item, known.get(item, 0)) for item in items_of(loot.group(1))]
                       if loot else [],
                       bool(re.search(r"\n            rare = true", part))))
    quests = []
    for part in section(text, "quests").split(ENTRY)[1:]:
        quest = re.search(r"^            id = (\d+)", part, re.M)
        title = re.search(r'^            name = %s' % STRING, part, re.M)
        if not quest or not title:
            continue
        level = re.search(r"^            level = (\d+)", part, re.M)
        side = re.search(r'^            faction = "([^"]*)"', part, re.M)
        quests.append((int(quest.group(1)), title.group(1), int(level.group(1)) if level else 0,
                       SIDES.get(side.group(1), "") if side else ""))
    dungeons[name] = (levels.group(1) if levels else "", bosses,
                      items_of(section(text, "trashLoot")), quests)
