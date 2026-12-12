"""Reads Dungeon Journal's data (the Dungeon Journal addon by Exehn, ForeverDungeonJournal,
https://www.curseforge.com/wow/addons/dungeonjournal; no licence stated) for the instances
ForeverDB.net has nothing on yet, at the user's direction: game facts only (level ranges, boss
names in order, the item IDs each drops, the trash's item IDs, quest IDs and their side), none of
its own text (descriptions, notes, objectives). Used by build_dungeon_loot.py and
build_dungeon_quests.py, given its Data/Dungeons.lua (in the addon's folder).
"""
import re

TOKEN = re.compile(r'\s+|--[^\n]*|"((?:[^"\\]|\\.)*)"|([A-Za-z_][A-Za-z0-9_]*)|(-?\d+(?:\.\d+)?)'
                   r'|(\[|\]|\{|\}|=|,)')


def tokens(text):
    """Yields a Lua table literal's tokens: ("s", string), ("n", number), ("w", word) or
    ("p", punctuation)."""
    pos = 0
    while pos < len(text):
        match = TOKEN.match(text, pos)
        if not match:
            raise SystemExit("Dungeon Journal: cannot read %r" % text[pos:pos + 40])
        pos = match.end()
        string, word, number, punct = match.groups()
        if string is not None:
            yield "s", string.replace('\\"', '"').replace("\\\\", "\\")
        elif word is not None:
            yield "w", word
        elif number is not None:
            yield "n", float(number) if "." in number else int(number)
        elif punct is not None:
            yield "p", punct


def parse_table(items):
    """Returns the table whose "{" was just read, as a dict (its list part under 1, 2...)."""
    table, index = {}, 0
    while True:
        kind, value = next(items)
        if (kind, value) == ("p", "}"):
            return table
        if (kind, value) == ("p", ","):
            continue
        key = None
        if (kind, value) == ("p", "["):
            key = parse_value(next(items), items)
            next(items)  # ]
            next(items)  # =
            kind, value = next(items)
        elif kind == "w" and value not in ("true", "false", "nil"):
            following = next(items)
            if following != ("p", "="):
                raise SystemExit("Dungeon Journal: a name in a table (%s)" % value)
            key = value
            kind, value = next(items)
        parsed = parse_value((kind, value), items)
        if key is None:
            index += 1
            key = index
        table[key] = parsed


def parse_value(token, items):
    """Returns the value starting at token."""
    kind, value = token
    if (kind, value) == ("p", "{"):
        return parse_table(items)
    if kind in ("s", "n"):
        return value
    if kind == "w" and value in ("true", "false", "nil"):
        return {"true": True, "false": False, "nil": None}[value]
    raise SystemExit("Dungeon Journal: not plain data (%s)" % value)


def as_list(table):
    """Returns a parsed table's list part, in order."""
    return [table[i] for i in range(1, len(table) + 1) if i in table] if table else []


def read_instance(path, name):
    """Returns one instance of Dungeon Journal's Data/Dungeons.lua (its FDJ.DB entry), parsed;
    None when it has none."""
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    match = re.search(r'^(?:FDJ\.)?DB\["%s"\] = \{' % re.escape(name), text, re.M)
    if not match:
        return None
    return parse_table(tokens_from(text, match.end()))


def tokens_from(text, start):
    """Returns an iterator over the tokens from start on (to the table's end, read lazily)."""
    return iter(tokens(text[start:]))


def names(path):
    """Returns the names of every instance in Dungeon Journal's Data/Dungeons.lua."""
    with open(path, encoding="utf-8") as handle:
        return re.findall(r'^(?:FDJ\.)?DB\["([^"]+)"\] = \{', handle.read(), re.M)


def loot_of(instance):
    """Returns (levels, [(boss, npc ID, [item IDs], whether it is a rare mob)], [trash item IDs])
    of a parsed instance."""
    bosses, trash = [], []
    for boss in as_list(instance.get("bosses")):
        items = [entry[1] for entry in as_list(boss.get("loot")) if isinstance(entry, dict)]
        if boss.get("trash"):
            trash += items
        else:
            bosses.append((boss["name"], boss.get("npcID") or boss.get("portraitNpcID") or 0,
                           items, bool(boss.get("rare"))))
    return instance.get("level", ""), bosses, trash


def quests_of(instance):
    """Returns [(quest ID, title, level, side: "a", "h" or "")] of a parsed instance."""
    sides = {"Alliance": "a", "Horde": "h"}
    return [(q["id"], q.get("name", ""), int(q.get("level") or 0), sides.get(q.get("faction"), ""))
            for q in as_list(instance.get("quests")) if isinstance(q.get("id"), int)]
