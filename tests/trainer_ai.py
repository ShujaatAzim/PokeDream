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

    def reveal(self, move, power=80):
        self.set("hWhoseTurn", 0)
        self.set("wPlayerMoveNum", MOVES[move])
        self.set("wPlayerMovePower", power)
        self.run("AIObservePlayerAttack")

    def load_trainer(self, trainer):
        number = TRAINERS[trainer]
        self.set("wIsInBattle", 2)
        self.set("wTrainerClass", number)
        self.set("wCurOpponent", 200 + number)
        self.set("wTrainerNo", 1)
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
        self.b.run("AIChooseForcedReplacement", frames=5)
        self.assertEqual(self.b.get("wAINextEnemySlot"), 3)
        self.assertEqual(self.b.get("wAISwitchCooldown"), 2)

    def test_only_a_revealed_emergency_can_break_cooldown(self):
        self.b.setup(moves=("TACKLE",), types=("WATER",), hp=20)
        self.b.set("wAICount", 0)
        self.b.set("wEnemyPartyCount", 2)
        self.b.pokemon("wEnemyMon2", types=("GROUND",), moves=("EARTHQUAKE",))
        self.b.pokemon("wBattleMon", types=("ELECTRIC",))
        self.b.set("wAISwitchCooldown", 2)
        self.assertEqual(self.b.turn()[1], 0)
        self.b.reveal("THUNDERBOLT")
        self.b.set("wBattleMonStatus", 2)
        self.b.set("wAISwitchCooldown", 2)
        self.assertEqual(self.b.turn()[1], 0)
        self.b.set("wBattleMonStatus", 0)
        self.assertEqual(self.b.turn()[1], 255)
        self.assertEqual(self.b.get("wAINextEnemySlot"), 2)
        self.assertEqual(self.b.get("wAISwitchCooldown"), 2)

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

    def test_wild_and_link_skip_trainer_policy_and_pp(self):
        self.b.setup(moves=("TACKLE",))
        for in_battle, link_state in ((1, 0), (2, 4)):
            self.b.set("wIsInBattle", in_battle)
            self.b.set("wLinkState", link_state)
            self.b.set("wAIAction", 23)
            self.b.set("wEnemySelectedMove", MOVES["TACKLE"])
            self.b.run("AIPrepareTrainerTurn")
            self.b.run("AITrainerSpendPP")
            self.assertEqual(self.b.get("wAIAction"), 23)
            self.assertEqual(self.b.get("wEnemyMonPP"), 10)


if __name__ == "__main__":
    unittest.main()
