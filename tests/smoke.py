#!/usr/bin/env python3
"""Loads the addon in a stand-in client as ten different characters, opens every window, and reports Lua errors.

    pip install lupa
    python3 tests/smoke.py              all characters, with an empty Profile.lua and then with yours
    python3 tests/smoke.py warrior      one of them

Run it after every change. It catches typos, missing commas and nil values. It cannot prove that something works in the
real game: the client hides values in combat and refuses calls that this stand-in accepts.
"""
import os
import sys

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    try:
        from lupa import LuaRuntime
    except ImportError:
        sys.exit('This test needs lupa: pip install lupa')

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.join(HERE, '..', 'addon', 'ClaudeCompanion')
# class, faction, professions, talent points per tree
CHARS = {
    'warrior': ('Warrior', 'Alliance', ['Mining', 'Blacksmithing'], (20, 31, 0)),
    'paladin': ('Paladin', 'Alliance', [], (31, 20, 0)),
    'hunter': ('Hunter', 'Alliance', ['Engineering'], (0, 31, 20)),
    'rogue': ('Rogue', 'Horde', [], (20, 31, 0)),
    'priest': ('Priest', 'Alliance', ['Herbalism', 'Alchemy'], (0, 10, 41)),
    'shaman': ('Shaman', 'Horde', ['Herbalism', 'Alchemy'], (0, 31, 20)),
    'shaman-heal': ('Shaman', 'Alliance', ['Skinning'], (0, 10, 41)),
    'mage': ('Mage', 'Horde', ['Tailoring', 'Enchanting'], (10, 0, 41)),
    'warlock': ('Warlock', 'Horde', ['Tailoring'], (0, 21, 30)),
    'druid': ('Druid', 'Horde', ['Leatherworking', 'Skinning'], (0, 40, 11)),
}
WINDOWS = ['NS.ShowTab("now")', 'NS.ShowTab("raids")', 'NS.ShowTab("loot")'] + [
    'local u = NS.Ledger._ui; NS.Ledger.OpenPage(); u.page, u.sub = "%s", "%s"; NS.Ledger.Redraw()' % p for p in (
        ('stats', 'overview'), ('stats', 'history'), ('trades', 'overview'), ('market', 'overview'), ('herbs', 'overview'),
        ('alch', 'overview'), ('raid', 'overview'))] + [
    'if ClaudeCompanionGoalsPage then ClaudeCompanionGoalsPage:Hide() end; ClaudeCompanionDB.ui.goalsSel = "%s"; '
    'NS.Goals.OpenPage(); NS.Goals.RedrawPage()' % g for g in ('GEAR', 'RUNS', 'MATS', 'LIBRARY', 'RAID-HS', 'CONS')]
SLASH = ['fc', 'fc help', 'fc brief', 'fc set off', 'fc set main', 'fc rares', 'kit', 'kit budget', 'kit bis', 'desk status', 'plan', 'farm', 'cue']


def play(who, profile):
    cls, faction, profs, trees = CHARS[who]
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute('CHAR = { class = "%s", faction = "%s", level = 60, money = 3456789, zone = "Orgrimmar", gear = {}, bags = {}, '
                'questLog = {}, completedQuests = {}, reputation = {}, skills = { %s }, trees = { %s } }; NOW = 1798123800' % (
                    cls, faction, ', '.join('{ name = "%s", rank = 300, max = 300 }' % p for p in profs),
                    ', '.join('{ "Tree", %d }' % t for t in trees)))
    lua.execute(open(os.path.join(HERE, 'mock.lua'), encoding='utf-8').read())
    ns = lua.eval('{}')
    lua.globals().NS = ns
    load = lua.eval('function(src, name) local f, e = (loadstring or load)(src, name); return f or e end')
    toc = open(os.path.join(ADDON, 'ClaudeCompanion_Forever.toc'), encoding='utf-8').read().splitlines()
    for name in [x.strip() for x in toc if x.strip() and not x.startswith('#')]:
        if name == 'Profile.lua' and not profile:
            continue
        chunk = load(open(os.path.join(ADDON, name), encoding='utf-8').read(), '@' + name)
        if isinstance(chunk, (str, bytes)):
            return ['syntax: %s' % chunk]
        chunk('ClaudeCompanion', ns)
    bad = []

    def do(what, code):
        try:
            lua.execute(code)
            lua.execute('Advance(0.5)')
        except Exception as e:      # noqa: BLE001
            bad.append('%s: %s' % (what, str(e).split('\n')[0]))
    do('login', 'FireEvent("ADDON_LOADED", "ClaudeCompanion"); FireEvent("PLAYER_LOGIN"); FireEvent("PLAYER_ENTERING_WORLD"); Advance(8)')
    for w in WINDOWS:
        do(w, w)
    for s in SLASH:
        cmd, _, rest = s.partition(' ')
        do('/' + s, 'for k, f in pairs(SlashCmdList) do local i = 1; while _G["SLASH_" .. k .. i] do '
                    'if _G["SLASH_" .. k .. i] == "/%s" then f("%s", {}) end i = i + 1 end end' % (cmd, rest))
    do('auction house', 'OpenAH(); Advance(30); CloseAH(); Advance(1)')
    do('logout', 'FireEvent("PLAYER_LOGOUT")')
    log = lua.eval('(function() local t = {} for _, e in ipairs(ClaudeCompanionDB.errorLog or {}) do t[#t + 1] = tostring(e.where) .. ": " .. tostring(e.err) end '
                   'for _, p in ipairs(PRINTS) do if p:find("ERR ", 1, true) then t[#t + 1] = p end end return table.concat(t, "\\n") end)()')
    # the stand-in has no aura frames, which the combat cues report by themselves
    bad += [x for x in log.split('\n') if x and 'the game gave no aura' not in x]
    return bad


def main(names):
    failed = 0
    for who in names or CHARS:
        for profile in (False, True):
            bad = play(who, profile)
            print('%-5s %-12s %s' % ('FAIL' if bad else 'ok', who, 'with Profile.lua' if profile else 'empty profile'))
            for b in sorted(set(bad)):
                print('      ' + b)
            failed += bool(bad)
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
