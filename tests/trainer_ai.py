"""Headless RGBDS ROM regression scenarios. Run with PyBoy 2.9+ after make blue."""

import os
import re
import tempfile
import unittest
from pathlib import Path

from pyboy import PyBoy


ROOT = Path(__file__).resolve().parents[1]
ROM = Path(os.environ.get("POKEDREAM_TEST_ROM", ROOT / "pokeblue.gbc"))
SYMBOLS = {
    name: (int(bank, 16), int(address, 16))
    for bank, address, name in re.findall(
        r"^(\w\w):(\w{4}) (\S+)", ROM.with_suffix(".sym").read_text(), re.M
    )
}


def constants(path, directive, initial=0):
    names = re.findall(rf"^\s*{directive}\s+(\w+)", (ROOT / path).read_text(), re.M)
    return {name: number for number, name in enumerate(names, initial)}


MOVES = constants("constants/move_constants.asm", "const")
ITEMS = constants("constants/item_constants.asm", "const")
TRAINERS = constants("constants/trainer_constants.asm", "trainer_const")
TYPES = {
    name: int(number, 16)
    for name, number in re.findall(
        r"const (\w+)\s*; \$(\w+)", (ROOT / "constants/type_constants.asm").read_text()
    )
}


class Battle:
    """Run real banked routines inside a ROM, with controlled battle memory."""

    def __init__(self, rom=ROM):
        self.temp = tempfile.TemporaryDirectory()
        path = Path(self.temp.name) / rom.name
        path.write_bytes(rom.read_bytes())
        self.gb = PyBoy(str(path), window="null", sound_emulated=False)
        self.gb.tick(120, False, False)
        self.io = self.gb.memory
        self.reg = self.gb.register_file

    def close(self):
        self.gb.stop(save=False)
        self.temp.cleanup()

    def address(self, name):
        return SYMBOLS[name][1]

    def set(self, name, value):
        self.io[self.address(name)] = value

    def get(self, name):
        return self.io[self.address(name)]

    def array(self, name, values):
        start = self.address(name)
        self.io[start : start + len(values)] = values

    def word(self, name, value):
        self.array(name, [value >> 8, value & 255])

    def read_word(self, name):
        start = self.address(name)
        return self.io[start] * 256 + self.io[start + 1]

    def run(self, name, frames=5, *, interactive=False, stop_at=None):
        bank, address = SYMBOLS[name]
        self.io[0xFFFF] = int(interactive)
        self.io[0xFF0F] = 0
        self.io[0x2000] = bank or 1
        self.set("hLoadedROMBank", bank or 1)
        # Call from ROM0 padding, record the returned SP above the test stack,
        # then spin. VBlank can interrupt the spin loop when sampled by tick().
        self.io[0xDFFD:0xDFFF] = [0, 0]
        self.io[0, 0xBE:0xC7] = [
            0xFB if interactive else 0xF3, 0xCD, address & 255, address >> 8,
            0x08, 0xFD, 0xDF, 0x18, 0xFE,
        ]
        self.reg.SP = 0xDFF0
        self.reg.PC = 0xBE
        reached = []
        if stop_at:
            self.gb.hook_register(*SYMBOLS[stop_at], lambda _: reached.append(True), None)
        if interactive:
            for flag in ("wJoyIgnore", "wStatusFlags5", "wLetterPrintingDelayFlags",
                         "hDisableJoypadPolling"):
                self.set(flag, 0)
        try:
            for frame in range(frames):
                if interactive and frame % 8 == 0:
                    self.gb.button("a", 2)
                self.gb.tick(1, False, False)
                returned_sp = self.io[0xDFFD] | self.io[0xDFFE] << 8
                if returned_sp or reached:
                    break
        finally:
            if stop_at:
                self.gb.hook_deregister(*SYMBOLS[stop_at])
        if not reached and (stop_at or returned_sp != 0xDFF0):
            raise AssertionError(
                f"{name} did not reach {stop_at or 'its caller'} in {frames} frame(s): "
                f"PC={self.reg.PC:04x} SP={self.reg.SP:04x}"
            )
        return frame + 1

    def pokemon(self, prefix, *, hp=150, max_hp=None, types=("NORMAL",),
                moves=(), pp=None, speed=80, attack=85, defense=85, status=0, level=50):
        self.set(prefix + "Species", 1)
        self.set(prefix + "Level", level)
        self.set(prefix + "Status", status)
        self.array(prefix + "Type", [TYPES[types[0]], TYPES[types[-1]]])
        self.word(prefix + "HP", hp)
        self.word(prefix + "MaxHP", hp if max_hp is None else max_hp)
        for stat, value in (
            ("Attack", attack), ("Defense", defense), ("Speed", speed),
            ("SpclAtk", attack), ("SpclDef", defense),
        ):
            self.word(prefix + stat, value)
        self.array(prefix + "Moves", [MOVES[m] for m in moves] + [0] * (4-len(moves)))
        self.array(prefix + "PP", (pp or [10] * len(moves)) + [0] * (4-len(moves)))

    def setup(self, trainer="LANCE", **enemy):
        self.set("wIsInBattle", 2)
        self.set("wTrainerClass", TRAINERS[trainer])
        self.set("wEnemyPartyCount", 1)
        self.set("wEnemyMonPartyPos", 0)
        self.set("wPlayerMonNumber", 0)
        self.array("wPlayerMonStatMods", [7] * 7)
        self.array("wEnemyMonStatMods", [7] * 7)
        self.array("wEnemyMonBaseStats", [85] * 6)
        self.pokemon("wBattleMon")
        self.pokemon("wEnemyMon", **enemy)
        self.pokemon("wEnemyMon1", **enemy)
        level = self.address("wEnemyMonLevel")
        self.array("wEnemyMonUnmodifiedLevel", self.io[level : level + 13])
        self.run("AIInitTrainerInventory")

    def pick(self):
        self.run("AIPrepareTrainerTurn")
        self.run("SelectEnemyMove")
        return self.get("wEnemySelectedMove")

    def turn(self):
        result = self.pick()
        self.run("AIChooseTrainerAction", frames=5)
        return result, self.get("wAIAction")

    def play_turn(self, player_move, *, slot=0):
        """Resolve both actions through the battle loop, then return to the test."""
        self.set("wPlayerSelectedMove", MOVES[player_move])
        self.set("wPlayerMoveListIndex", slot)
        self.set("wOptions", 0xC0)  # Set style, battle animations off.
        self.set("wStatusFlags7", 0)
        self.set("wObtainedBadges", 0x80)  # Earth Badge, so the test Pokémon obeys.
        self.set("wActionResultOrTookBattleTurn", 0)
        self.array("wBattleMonNick", [0x50])
        actions = []

        def move_used(_):
            if self.get("hWhoseTurn"):
                actions.append(("trainer move", self.get("wEnemyMoveNum")))
            else:
                actions.append(("player move", self.get("wPlayerMoveNum")))

        def item_used(_):
            actions.append(("trainer item", self.get("wAIItem")))

        def switch_used(_):
            actions.append(("trainer switch", self.get("wAINextEnemySlot")))

        def player_sleep(_):
            turns = self.get("wBattleMonStatus") & 7
            if turns:
                actions.append(("player sleep", turns))

        hooks = (
            ("PrintMonName1Text", move_used),
            ("DecrementAICount", item_used),
            ("SwitchEnemyMon", switch_used),
            ("CheckPlayerStatusConditions", player_sleep),
        )
        end = SYMBOLS["MainInBattleLoop"]
        original_instruction = self.io[end]
        self.io[end] = 0xC9  # RET at the jump back to the next turn's menu.
        try:
            for name, callback in hooks:
                self.gb.hook_register(*SYMBOLS[name], callback, None)
            self.run("MainInBattleLoop.selectEnemyMove", frames=700, interactive=True)
        finally:
            for name, _ in hooks:
                self.gb.hook_deregister(*SYMBOLS[name])
            self.io[end] = original_instruction
        return actions

    def trace_turn(self, scenario, turn, player_move, *, slot=0):
        actions = self.play_turn(player_move, slot=slot)
        if os.environ.get("POKEDREAM_TRACE_TURNS"):
            move_names = {number: name for name, number in MOVES.items()}
            item_names = {number: name for name, number in ITEMS.items()}
            descriptions = []
            for action, value in actions:
                if action == "trainer switch":
                    descriptions.append(f"trainer AI turn: switched to slot {value}")
                elif action == "player sleep":
                    result = "woke up" if value == 1 else "asleep"
                    descriptions.append(f"player turn: {result}, no move")
                else:
                    who = "player" if action == "player move" else "trainer AI"
                    name = item_names[value] if action == "trainer item" else move_names[value]
                    descriptions.append(f"{who} turn: {name}")
            print(f"{scenario} {turn} — " + " → ".join(descriptions)
                  + f" | HP {self.read_word('wBattleMonHP')}/{self.read_word('wEnemyMonHP')}"
                  + f", items {self.get('wAICount')}, cooldown {self.get('wAISwitchCooldown')}")
        return actions

    def reveal(self, move, power=80):
        self.set("hWhoseTurn", 0)
        self.set("wPlayerMoveNum", MOVES[move])
        self.set("wPlayerMovePower", power)
        self.run("AIObservePlayerAttack")

    def load_trainer(self, trainer, *, encounter=1):
        number = TRAINERS[trainer]
        self.set("wIsInBattle", 2)
        self.set("wTrainerClass", number)
        self.set("wCurOpponent", 200 + number)
        self.set("wTrainerNo", encounter)
        self.set("wLoneAttackNo", 0)
        self.run("ReadTrainer", frames=40)

    def send_out(self, slot):
        self.set("wWhichPokemon", slot - 1)
        self.set("wEnemyMonSpecies2", self.io[self.address("wEnemyPartySpecies") + slot - 1])
        self.set("wCurEnemyLevel", self.get(f"wEnemyMon{slot}Level"))
        self.run("LoadEnemyMonData", frames=15)


class TrainerAITest(unittest.TestCase):
    def setUp(self):
        self.b = Battle()
        self.addCleanup(self.b.close)

    def test_neutral_damage_beats_weak_coverage(self):
        self.b.setup(moves=("THUNDERSHOCK", "SURF"))
        self.b.pokemon("wBattleMon", types=("FLYING",))
        self.assertEqual(self.b.pick(), MOVES["SURF"])

    def test_disabling_and_depleting_moves(self):
        self.b.setup(moves=("THUNDERSHOCK", "SURF"), pp=[1, 0])
        self.b.pokemon("wBattleMon", types=("FLYING",))
        self.assertEqual(self.b.pick(), MOVES["THUNDERSHOCK"])
        self.b.run("AITrainerSpendPP")
        self.assertEqual(self.b.get("wEnemyMon1PP"), 0)
        self.assertEqual(self.b.pick(), MOVES["STRUGGLE"])

    def test_threat_memory_and_hidden_move(self):
        self.b.setup(moves=("TACKLE",), types=("WATER",))
        self.b.pokemon("wBattleMon", types=("ELECTRIC",))
        self.b.reveal("THUNDERBOLT")
        self.b.reveal("SURF")
        self.b.reveal("THUNDERBOLT")
        start = self.b.address("wAIRevealedMoves")
        self.assertEqual(self.b.io[start : start + 2], [MOVES["THUNDERBOLT"], MOVES["SURF"]])
        self.b.set("wPlayerSelectedMove", MOVES["EARTHQUAKE"])
        first = self.b.turn()
        self.b.set("wPlayerSelectedMove", MOVES["SPLASH"])
        self.assertEqual(self.b.turn(), first)
        self.assertEqual(self.b.get("wAIThreatSeen"), 1)
        self.assertGreater(self.b.read_word("wAIIncomingDamage"), 30)

    def test_setup_requires_a_compatible_follow_up(self):
        self.b.setup(moves=("SWORDS_DANCE", "TACKLE"), attack=110)
        self.b.pokemon("wBattleMon", hp=100, attack=30)
        self.assertEqual(self.b.pick(), MOVES["SWORDS_DANCE"])
        self.b.array("wEnemyMonMoves", [MOVES["SWORDS_DANCE"], MOVES["SURF"], 0, 0])
        self.assertEqual(self.b.pick(), MOVES["SURF"])

    def test_finisher_beats_setup(self):
        self.b.setup(moves=("SWORDS_DANCE", "TACKLE"), attack=110)
        self.b.pokemon("wBattleMon", hp=9)
        self.assertEqual(self.b.pick(), MOVES["TACKLE"])

    def test_attacks_take_priority_when_the_player_cannot_move(self):
        self.b.setup(moves=("CONFUSE_RAY", "LEECH_SEED", "HYPNOSIS", "TACKLE"))
        self.b.pokemon("wBattleMon", hp=220)
        for state, status, flags1, flags2 in (
            ("asleep", 3, 0, 0),
            ("frozen", 1 << 5, 0, 0),
            ("flinched", 0, 1 << 3, 0),
            ("recharging", 0, 0, 1 << 5),
        ):
            with self.subTest(state=state):
                self.b.set("wBattleMonStatus", status)
                self.b.set("wPlayerBattleStatus1", flags1)
                self.b.set("wPlayerBattleStatus2", flags2)
                self.assertEqual(self.b.pick(), MOVES["TACKLE"])

        self.b.pokemon("wBattleMon", hp=220, types=("GHOST",), status=1 << 5)
        self.b.set("wPlayerBattleStatus2", 0)
        self.b.array("wEnemyMonMoves", [MOVES["CONFUSE_RAY"], MOVES["TACKLE"], 0, 0])
        self.assertEqual(self.b.pick(), MOVES["CONFUSE_RAY"])

        self.b.pokemon("wBattleMon", hp=220, status=1 << 6)  # Paralysis may still allow an attack.
        self.assertEqual(self.b.pick(), MOVES["CONFUSE_RAY"])

    def test_setup_is_followed_by_an_attack(self):
        self.b.setup(moves=("SWORDS_DANCE", "TACKLE"), attack=110)
        self.b.pokemon("wBattleMon", hp=100, attack=30)
        self.assertEqual(self.b.pick(), MOVES["SWORDS_DANCE"])
        self.b.set("hWhoseTurn", 1)
        self.b.run("ExecuteEnemyMove", frames=360, interactive=True)
        self.assertEqual(self.b.get("wEnemyMonAttackMod"), 9)
        self.assertEqual(self.b.read_word("wEnemyMonAttack"), 220)
        self.assertEqual(self.b.get("wEnemyMonPP"), 9)
        self.assertEqual(self.b.pick(), MOVES["TACKLE"])

    def test_priority_finisher_beats_a_slower_attack_and_healing(self):
        self.b.setup(moves=("QUICK_ATTACK", "SURF"), hp=20, max_hp=150, speed=40)
        self.b.pokemon("wBattleMon", hp=15)
        self.b.reveal("SURF")
        self.assertEqual(self.b.turn(), (MOVES["QUICK_ATTACK"], 0))

    def test_criticals_and_type_immunities_affect_ranking(self):
        self.b.setup(moves=("SLASH", "BODY_SLAM"))
        self.assertEqual(self.b.pick(), MOVES["SLASH"])
        self.b.pokemon("wBattleMon", types=("GHOST",))
        self.b.array("wEnemyMonMoves", [MOVES["SLASH"], MOVES["SURF"], 0, 0])
        self.assertEqual(self.b.pick(), MOVES["SURF"])

    def test_self_ko_requires_a_worthwhile_damage_trade(self):
        self.b.setup(moves=("EXPLOSION", "TACKLE"), types=("WATER",),
                     hp=180, speed=130)
        self.b.set("wEnemyPartyCount", 2)
        self.b.pokemon("wEnemyMon2", moves=("TACKLE",))
        self.b.pokemon("wBattleMon", hp=105, attack=30, speed=100)
        self.assertEqual(self.b.pick(), MOVES["TACKLE"])

        self.b.pokemon("wBattleMon", hp=105, types=("ELECTRIC",), attack=110, speed=100)
        self.b.reveal("THUNDERBOLT")
        self.assertEqual(self.b.pick(), MOVES["EXPLOSION"])

        self.b.word("wEnemyMonHP", 28)
        self.assertEqual(self.b.pick(), MOVES["EXPLOSION"])
        self.b.word("wEnemyMonSpeed", 100)
        self.assertEqual(self.b.pick(), MOVES["TACKLE"])
        self.b.word("wEnemyMonSpeed", 80)
        self.assertEqual(self.b.pick(), MOVES["TACKLE"])
        self.b.word("wEnemyMonSpeed", 130)
        self.b.word("wEnemyMonHP", 18)
        self.assertEqual(self.b.pick(), MOVES["EXPLOSION"])
        self.b.reveal("QUICK_ATTACK")
        self.assertEqual(self.b.pick(), MOVES["TACKLE"])

    def test_self_ko_requires_a_reliable_knockout_and_a_reserve(self):
        self.b.setup(moves=("SELFDESTRUCT", "TACKLE"), types=("WATER",),
                     hp=28, max_hp=180, speed=130)
        self.b.set("wEnemyPartyCount", 2)
        self.b.pokemon("wEnemyMon2", moves=("TACKLE",))
        self.b.pokemon("wBattleMon", hp=90, types=("ELECTRIC",), attack=110, speed=100)
        self.b.reveal("THUNDERBOLT")
        self.assertEqual(self.b.pick(), MOVES["SELFDESTRUCT"])

        self.b.word("wBattleMonHP", 110)  # Possible KO, but the low damage roll falls short.
        self.assertEqual(self.b.pick(), MOVES["TACKLE"])
        self.b.word("wBattleMonHP", 90)
        self.b.set("wEnemyMonAccuracyMod", 3)
        self.assertEqual(self.b.pick(), MOVES["TACKLE"])
        self.b.set("wEnemyMonAccuracyMod", 7)
        self.b.set("wPlayerBattleStatus2", 1 << 4)
        self.b.set("wPlayerSubstituteHP", 15)
        self.assertEqual(self.b.pick(), MOVES["TACKLE"])
        self.b.set("wPlayerBattleStatus2", 0)
        self.b.word("wBattleMonHP", 12)
        self.assertEqual(self.b.pick(), MOVES["TACKLE"])

        self.b.word("wBattleMonHP", 90)
        self.b.word("wEnemyMon2HP", 0)
        self.assertEqual(self.b.pick(), MOVES["TACKLE"])
        self.b.array("wEnemyMonMoves", [MOVES["SELFDESTRUCT"], 0, 0, 0])
        self.assertEqual(self.b.pick(), MOVES["STRUGGLE"])

        self.b.word("wEnemyMon2HP", 150)
        self.b.pokemon("wBattleMon", hp=90, types=("GHOST",), attack=110, speed=100)
        self.b.array("wEnemyMonMoves", [MOVES["SELFDESTRUCT"], MOVES["SURF"], 0, 0])
        self.assertEqual(self.b.pick(), MOVES["SURF"])

        self.b.pokemon("wBattleMon", hp=90, types=("ELECTRIC",), attack=110, speed=100)
        self.b.array("wEnemyMonMoves", [MOVES["TACKLE"], MOVES["SELFDESTRUCT"], 0, 0])
        self.assertEqual(self.b.pick(), MOVES["SELFDESTRUCT"])
        self.b.word("wPartyMon1Defense", 85)  # Critical hits can read the party stat.
        self.b.array("wBattleMonNick", [0x50])
        self.b.set("wOptions", 0xC0)
        self.b.set("hWhoseTurn", 1)
        self.b.run("ExecuteEnemyMove", frames=480, interactive=True)
        self.assertEqual(self.b.read_word("wBattleMonHP"), 0)
        self.assertEqual(self.b.read_word("wEnemyMonHP"), 0)
        self.assertEqual(self.b.io[self.b.address("wEnemyMon1PP") + 1], 9)

    def test_heal_when_it_buys_a_turn(self):
        self.b.setup(moves=("TACKLE",), hp=35, max_hp=150, speed=40)
        self.b.reveal("SURF")
        _, action = self.b.turn()
        self.assertNotEqual(action, 0)
        self.assertNotEqual(action, 255)
        self.assertEqual(self.b.get("wEnemySelectedMove"), 255)
        self.b.set("wAICount", 0)
        self.assertEqual(self.b.turn()[1], 0)

    def test_item_executes_and_spends_a_single_battle_use(self):
        self.b.setup(moves=("TACKLE",), hp=35, max_hp=150, speed=40)
        self.b.reveal("SURF")
        self.b.turn()
        self.b.set("hWhoseTurn", 1)
        self.b.run("AIExecuteTrainerAction", frames=240, interactive=True)
        self.assertEqual(self.b.read_word("wEnemyMonHP"), 150)
        self.assertEqual(self.b.get("wAICount"), 1)
        self.assertEqual(self.b.get("wEnemyMonPP"), 10)
        self.assertEqual(self.b.turn()[1], 0)

    def test_committed_item_acts_before_the_players_quick_attack(self):
        self.b.setup(moves=("TACKLE",), hp=35, max_hp=150, speed=40)
        self.b.reveal("SURF")
        self.b.set("wPlayerSelectedMove", MOVES["QUICK_ATTACK"])
        self.b.run("MainInBattleLoop.selectEnemyMove", frames=250, interactive=True,
                   stop_at="MainInBattleLoop.AIActionUsedEnemyFirst")
        self.assertEqual(self.b.read_word("wEnemyMonHP"), 150)
        self.assertEqual(self.b.get("wAICount"), 1)
        self.assertEqual(self.b.get("wEnemySelectedMove"), 255)

    def test_reserve_selection_and_two_turn_cooldown(self):
        self.b.setup(moves=("TACKLE",), types=("WATER",), hp=100)
        self.b.set("wEnemyPartyCount", 3)
        self.b.pokemon("wEnemyMon2", types=("FLYING",), moves=("GUST",))
        self.b.pokemon("wEnemyMon3", types=("GROUND",), moves=("EARTHQUAKE",))
        self.b.pokemon("wBattleMon", types=("ELECTRIC",))
        self.b.reveal("THUNDERBOLT")
        self.b.set("wAICount", 0)
        active_hp = self.b.read_word("wEnemyMonHP")
        self.assertEqual(self.b.turn()[1], 255)
        self.assertEqual(self.b.get("wAINextEnemySlot"), 3)
        self.assertEqual(self.b.get("wAISwitchCooldown"), 2)
        self.assertEqual(self.b.read_word("wEnemyMonHP"), active_hp)
        # Choose again against the same matchup, without a revealed lethal hit.
        self.b.word("wEnemyMonHP", 150)
        self.assertEqual(self.b.turn()[1], 0)
        self.assertEqual(self.b.get("wAISwitchCooldown"), 1)
        self.assertEqual(self.b.turn()[1], 0)
        self.assertEqual(self.b.get("wAISwitchCooldown"), 0)

    def test_forced_replacement_ignores_cooldown(self):
        self.b.setup(moves=("TACKLE",), hp=0)
        self.b.set("wEnemyPartyCount", 3)
        self.b.set("wAISwitchCooldown", 2)
        self.b.pokemon("wEnemyMon2", types=("FLYING",), moves=("GUST",))
        self.b.pokemon("wEnemyMon3", types=("GROUND",), moves=("EARTHQUAKE",))
        self.b.pokemon("wBattleMon", types=("ELECTRIC",))
        self.b.reveal("THUNDERBOLT")
        for trainer in ("YOUNGSTER", "JUGGLER", "LANCE"):
            with self.subTest(trainer=trainer):
                self.b.set("wTrainerClass", TRAINERS[trainer])
                self.b.set("wAINextEnemySlot", 0)
                self.b.run("AIChooseForcedReplacement", frames=5)
                self.assertEqual(self.b.get("wAINextEnemySlot"), 3)
                self.assertEqual(self.b.get("wAISwitchCooldown"), 2)

    def test_revealed_lethal_attack_does_not_break_cooldown(self):
        self.b.setup(moves=("TACKLE",), types=("WATER",), hp=20)
        self.b.set("wAICount", 0)
        self.b.set("wEnemyPartyCount", 2)
        self.b.pokemon("wEnemyMon2", types=("GROUND",), moves=("EARTHQUAKE",))
        self.b.pokemon("wBattleMon", types=("ELECTRIC",))
        self.b.reveal("THUNDERBOLT")
        self.b.set("wAISwitchCooldown", 2)
        for remaining in (1, 0):
            self.assertEqual(self.b.turn()[1], 0)
            self.assertEqual(self.b.get("wAISwitchCooldown"), remaining)
        self.assertEqual(self.b.turn()[1], 255)
        self.assertEqual(self.b.get("wAINextEnemySlot"), 2)
        self.assertEqual(self.b.get("wAISwitchCooldown"), 2)

    def test_voluntary_switch_requires_evidence_and_a_follow_up_turn(self):
        self.b.setup(moves=("TACKLE",), types=("WATER",), hp=100)
        self.b.set("wAICount", 0)
        self.b.set("wEnemyPartyCount", 2)
        self.b.pokemon("wEnemyMon2", types=("GROUND",), moves=("EARTHQUAKE",))
        self.b.pokemon("wBattleMon", types=("ELECTRIC",))
        self.assertEqual(self.b.turn()[1], 0)

        self.b.reveal("THUNDERBOLT")
        self.b.pokemon("wEnemyMon2", hp=100, types=("NORMAL",), moves=("EARTHQUAKE",),
                       speed=50)
        self.assertEqual(self.b.turn()[1], 0)  # Survives entry, then faints before acting.
        self.b.pokemon("wEnemyMon2", types=("GROUND",), moves=("EARTHQUAKE",))
        self.assertEqual(self.b.turn()[1], 255)
        self.assertEqual(self.b.get("wAINextEnemySlot"), 2)

    def test_accuracy_drop_can_make_sand_attack_the_better_move(self):
        self.b.setup(moves=("QUICK_ATTACK", "SAND_ATTACK"), types=("FLYING",), hp=145)
        self.b.pokemon("wBattleMon", hp=200, types=("ELECTRIC", "GRASS"),
                       moves=("THUNDERBOLT",))
        self.b.reveal("THUNDERBOLT")
        self.assertEqual(self.b.pick(), MOVES["SAND_ATTACK"])

        self.b.array("wPlayerMonStatMods", [7, 7, 7, 7, 7, 1, 7])
        self.assertEqual(self.b.pick(), MOVES["QUICK_ATTACK"])

        self.b.array("wPlayerMonStatMods", [7] * 7)
        self.b.set("wPlayerBattleStatus2", 1)  # X Accuracy.
        self.assertEqual(self.b.pick(), MOVES["QUICK_ATTACK"])

    def test_enemy_sand_attack_drop_ignores_old_failure_roll(self):
        self.b.setup(moves=("SAND_ATTACK",))
        bank, address = SYMBOLS["Moves"]
        effect = self.b.io[bank, address + (MOVES["SAND_ATTACK"] - 1) * 6 + 1]
        self.b.set("wEnemyMoveEffect", effect)
        self.b.set("hWhoseTurn", 1)
        bank, address = SYMBOLS["Random"]
        self.b.io[bank, address:address + 2] = [0xAF, 0xC9]  # xor a / ret
        self.b.run("StatModifierDownEffect", frames=240, interactive=True)
        self.assertEqual(self.b.io[self.b.address("wPlayerMonStatMods") + 5], 6)

    def test_weakened_pokemon_can_stay_to_get_one_more_attack(self):
        self.b.setup(moves=("TACKLE",), types=("WATER",), hp=20, speed=100)
        self.b.set("wAICount", 0)
        self.b.set("wEnemyPartyCount", 2)
        self.b.pokemon("wEnemyMon2", types=("GROUND",), moves=("TACKLE",), attack=30)
        self.b.pokemon("wBattleMon", types=("ELECTRIC",), speed=80)
        self.b.reveal("THUNDERBOLT")

        self.assertEqual(self.b.turn(), (MOVES["TACKLE"], 0))
        self.b.word("wEnemyMonSpeed", 40)
        self.assertEqual(self.b.turn()[1], 255)
        self.assertEqual(self.b.get("wAINextEnemySlot"), 2)

    def test_lavender_rival_replaces_pidgeotto_with_exeggcute_against_dugtrio(self):
        self.b.setup(trainer="RIVAL2")
        self.b.load_trainer("RIVAL2", encounter=4)
        self.b.send_out(1)
        self.b.word("wEnemyMonHP", 0)
        self.b.word("wEnemyMon1HP", 0)
        self.b.pokemon("wBattleMon", hp=60, types=("GROUND",), level=35,
                       attack=74, defense=38, speed=83, moves=("SLASH", "DIG"))
        self.b.reveal("DIG")
        self.b.run("AIChooseForcedReplacement", frames=25)
        self.assertEqual(self.b.get("wAINextEnemySlot"), 3)

        # A revealed Normal attack must leave room for plausible Ground coverage.
        self.b.array("wAIRevealedMoves", [0, 0])
        self.b.reveal("SLASH")
        self.b.set("wPartyCount", 1)
        self.b.run("ReplaceFaintedEnemyMon", frames=480, interactive=True)
        self.assertEqual(self.b.get("wEnemyMonPartyPos"), 2)

    def test_six_member_reserve_search_has_a_frame_budget(self):
        self.b.setup(moves=("TACKLE", "SURF", "POUND", "SLASH"), hp=20, types=("WATER",))
        self.b.set("wEnemyPartyCount", 6)
        self.b.set("wAICount", 0)
        for slot in range(2, 7):
            self.b.pokemon(f"wEnemyMon{slot}", types=("GROUND",),
                           moves=("EARTHQUAKE", "HYPER_BEAM", "SURF", "THUNDERBOLT"))
        self.b.pokemon("wBattleMon", types=("ELECTRIC",))
        self.b.reveal("THUNDERBOLT")
        self.b.reveal("BODY_SLAM")
        self.b.pick()
        self.b.run("AIChooseTrainerAction", frames=30)
        self.assertEqual(self.b.get("wAIAction"), 255)

    def test_real_trainer_rosters_and_move_override_pp(self):
        for trainer, count, item_count in (("YOUNGSTER", 2, 0), ("BROCK", 2, 1),
                                           ("AGATHA", 5, 2), ("LANCE", 5, 2),
                                           ("RIVAL3", 6, 2)):
            with self.subTest(trainer=trainer):
                self.b.load_trainer(trainer)
                self.assertEqual(self.b.get("wEnemyPartyCount"), count)
                self.assertEqual(self.b.get("wAICount"), item_count)
                for slot in range(1, count + 1):
                    moves = self.b.address(f"wEnemyMon{slot}Moves")
                    pp = self.b.address(f"wEnemyMon{slot}PP")
                    bank, table = SYMBOLS["Moves"]
                    for offset in range(4):
                        move = self.b.io[moves + offset]
                        expected = self.b.io[bank, table + (move - 1) * 6 + 5] if move else 0
                        self.assertEqual(self.b.io[pp + offset], expected)
                if trainer == "AGATHA":
                    self.assertEqual(self.b.io[self.b.address("wEnemyMon4Moves") + 2],
                                     MOVES["TOXIC"])
                if trainer == "LANCE":
                    self.assertEqual(self.b.io[self.b.address("wEnemyMon5Moves") + 2],
                                     MOVES["ICE_BEAM"])

    def test_switch_uses_chosen_slot_and_preserves_resources(self):
        self.b.load_trainer("LANCE")
        self.b.send_out(1)
        self.b.word("wEnemyMonHP", 41)
        self.b.set("wEnemyMonStatus", 8)
        self.b.set("wAICount", 1)
        self.b.set("wEnemyMoveListIndex", 0)
        self.b.set("wEnemySelectedMove", self.b.get("wEnemyMonMoves"))
        start_pp = self.b.get("wEnemyMonPP")
        self.b.run("AITrainerSpendPP")
        self.b.set("wAINextEnemySlot", 4)
        self.b.set("wAIAction", 255)
        self.b.set("hWhoseTurn", 1)
        self.b.run("AIExecuteTrainerAction", frames=480, interactive=True)
        self.assertEqual(self.b.get("wEnemyMonPartyPos"), 3)
        self.assertEqual(self.b.get("wAINextEnemySlot"), 0)
        self.assertEqual(self.b.read_word("wEnemyMon1HP"), 41)
        self.assertEqual(self.b.get("wEnemyMon1Status"), 8)
        self.assertEqual(self.b.get("wAICount"), 1)
        self.b.send_out(1)
        self.assertEqual(self.b.get("wEnemyMonPP"), start_pp - 1)

    def test_agatha_puts_target_to_sleep_before_using_dream_eater(self):
        self.b.load_trainer("AGATHA")
        self.b.send_out(5)
        for slot in range(1, 5):
            self.b.word(f"wEnemyMon{slot}HP", 0)
        self.b.pokemon("wBattleMon", hp=320, defense=180, speed=250, moves=("SPLASH",))
        self.b.word("wPartyMon1SpclDef", 180)  # Critical hits read the underlying party stat.
        initial_hp = self.b.read_word("wEnemyMonMaxHP") - 30
        self.b.word("wEnemyMonHP", initial_hp)
        self.b.set("wEnemyBattleStatus2", 1)  # X Accuracy isolates the sleep choice.

        self.assertEqual(self.b.trace_turn("Agatha sleep", 1, "SPLASH"), [
            ("player move", MOVES["SPLASH"]), ("trainer move", MOVES["HYPNOSIS"]),
        ])
        self.assertNotEqual(self.b.get("wBattleMonStatus") & 7, 0)
        self.b.set("wBattleMonStatus", 3)  # Fix the duration so both turns exercise Dream Eater.
        for turn in (2, 3):
            sleep = self.b.get("wBattleMonStatus") & 7
            self.assertGreater(sleep, 1)
            self.assertEqual(self.b.trace_turn("Agatha sleep", turn, "SPLASH"), [
                ("player sleep", sleep), ("trainer move", MOVES["DREAM_EATER"]),
            ])
        self.assertLess(self.b.read_word("wBattleMonHP"), 320)
        self.assertGreater(self.b.read_word("wEnemyMonHP"), initial_hp)

    def test_agatha_switches_into_ground_immunity_then_stays_in(self):
        self.b.load_trainer("AGATHA")
        self.b.send_out(4)
        for slot in (1, 3, 5):
            self.b.word(f"wEnemyMon{slot}HP", 0)
        self.b.set("wAICount", 0)
        self.b.word("wEnemyMonHP", 35)
        self.b.pokemon("wBattleMon", hp=180, types=("GROUND",),
                       moves=("EARTHQUAKE", "SPLASH"), attack=105, speed=150)
        self.b.reveal("EARTHQUAKE")

        self.assertEqual(self.b.trace_turn("Agatha switch", 1, "EARTHQUAKE"), [
            ("trainer switch", 2), ("player move", MOVES["EARTHQUAKE"]),
        ])
        self.assertEqual(self.b.read_word("wEnemyMonHP"), self.b.read_word("wEnemyMonMaxHP"))
        self.assertEqual(self.b.get("wAISwitchCooldown"), 2)
        for turn, move in ((2, "EARTHQUAKE"), (3, "SPLASH")):
            self.b.set("wPlayerConfusedCounter", 1)  # Let any confusion expire before the move.
            actions = self.b.trace_turn("Agatha switch", turn, move, slot=turn - 2)
            self.assertTrue(any(action == "trainer move" for action, _ in actions))
            self.assertEqual(self.b.get("wEnemyMonPartyPos"), 1)
            self.assertEqual(self.b.get("wAISwitchCooldown"), 3 - turn)

    def test_blaine_uses_two_hyper_potions_then_attacks(self):
        self.b.load_trainer("BLAINE")
        self.b.send_out(1)
        for slot in range(2, 5):
            self.b.word(f"wEnemyMon{slot}HP", 0)
        self.b.pokemon("wBattleMon", hp=235, types=("WATER",),
                       moves=("DRAGON_RAGE", "SPLASH"), attack=90, speed=130)
        self.b.word("wEnemyMonHP", 19)
        self.b.reveal("DRAGON_RAGE")

        for turn in (1, 2):
            actions = self.b.trace_turn("Blaine inventory", turn, "DRAGON_RAGE")
            self.assertEqual(actions[0], ("trainer item", ITEMS["HYPER_POTION"]))
            self.assertEqual(self.b.get("wAICount"), 2 - turn)
        actions = self.b.trace_turn("Blaine inventory", 3, "SPLASH", slot=1)
        self.assertTrue(any(action == "trainer move" for action, _ in actions))
        self.assertEqual(self.b.get("wAICount"), 0)

    def test_champion_full_restore_heals_hp_and_burn(self):
        self.b.load_trainer("RIVAL3")
        self.b.send_out(6)
        for slot in range(1, 6):
            self.b.word(f"wEnemyMon{slot}HP", 0)
        self.b.pokemon("wBattleMon", hp=230, moves=("SPLASH",), speed=150)
        self.b.word("wEnemyMonHP", 28)
        self.b.set("wEnemyMonStatus", 0x10)  # Burn.

        self.assertEqual(self.b.trace_turn("Champion recovery", 1, "SPLASH"), [
            ("trainer item", ITEMS["FULL_RESTORE"]), ("player move", MOVES["SPLASH"]),
        ])
        self.assertEqual(self.b.read_word("wEnemyMonHP"), self.b.read_word("wEnemyMonMaxHP"))
        self.assertEqual(self.b.get("wEnemyMonStatus"), 0)
        self.assertEqual(self.b.get("wAICount"), 1)

    def test_wild_battles_skip_trainer_policy_and_pp(self):
        self.b.setup(moves=("TACKLE",))
        self.b.set("wIsInBattle", 1)
        self.b.set("wAIAction", 23)
        self.b.set("wEnemySelectedMove", MOVES["TACKLE"])
        self.b.run("AIPrepareTrainerTurn")
        self.b.run("AITrainerSpendPP")
        self.assertEqual(self.b.get("wAIAction"), 23)
        self.assertEqual(self.b.get("wEnemyMonPP"), 10)


if __name__ == "__main__":
    unittest.main()
