# Trainer Battle AI Patch Notes

## General

- Trainer classes now have "styles" that affect their rosters and how they battle (NOTES ONLY, SOME NOT YET IMPLEMENTED):
  * Youngsters are inexperienced, and make bad move choices sometimes (using Leer over Tackle when opponent is already at low HP, for example).
  * Lasses have "cuter" Pokémon like they did before, but also favor gentler moves.
  * Team Rocket Grunts favor "sinister" moves and Pokémon and underhanded tactics:
    * Going twice in a row, ignoring speed differences?

## Combat

### Move Selection

- Trainers now weigh expected damage and knockout odds using move power, type matchups, STAB, accuracy, and critical-hit odds. Strong neutral attacks can take priority over weaker super-effective moves.
- Move choices now account for priority, secondary effects, recoil, and the turns spent charging or recharging.
- Trainers use setup moves when they improve a follow-up attack and favor a reliable knockout when one is available.
- Trainers prioritize damaging moves against sleeping, frozen, flinching, or recharging targets whenever an attack can deal damage.
- Trainer Pokémon now spend PP. Remaining PP persists through switches, and Pokémon use Struggle when they run out of usable moves.
- Trainers are smarter with some specific moves:
  * Dream Eater is only used on sleeping Pokémon.
  * Priority moves (Quick Attack, etc) are favored when opponent's Pokémon is low HP.
  * SelfDestruct/Explosion (see next)

##### Selfdestruct and Explosion

- Trainers now weigh the cost of losing the user against the chance of knocking out the opponent. Healthy Pokémon are generally kept in the fight, with an exception when the opposing Pokémon can win the damage race and a sacrifice can reliably remove it.
- Weakened Pokémon are more willing to use either move when they face a likely knockout and can act first. A revealed priority attack that could knock out the user can rule out the trade.
- Trainers favor a reliable regular knockout when available. They also avoid sacrificing their final Pokémon, using these moves against a Substitute, or relying on a critical hit or high damage roll to secure the knockout.

## Trainer Decisions

### Items and Switching

- Trainers choose between attacking, using an item, and switching before turn order is resolved.
- Trainers are more likely to heal when doing so buys another useful turn. Item limits apply to the whole battle.
- All trainers compare their remaining Pokémon to pick a favorable replacement after a faint.
- Trainers that can switch voluntarily compare their healthy reserves and look for a clear matchup improvement.
- Trainers remember revealed attacks and use visible battle conditions to estimate which threats they might face next.
- Voluntary switches start a two-turn cooldown:
  * A trainer can switch during this cooldown if a revealed attack threatens an immediate knockout and a reserve can safely take the hit.
  * Forced replacements after a faint are exempt.

## Boss Battles (WIP)

- Bosses (Gym Leaders, Elite Four, Rival, etc) have "styles" that impact their move choices, Pokémon swaps, etc.
- **Agatha** looks for openings to use status moves and type immunities.
  - Arbok gains Toxic.
  - Her final Gengar gains Psychic and keeps Hypnosis and Dream Eater.
- **Lance** looks for opportunities to bring in Dragonite when it can finish the current opponent.
  - Aerodactyl gains Rock Slide.
  - Dragonite gains Ice Beam.
- **Blaine, Lorelei, Agatha, and Lance** each carry two Hyper Potions per battle.
- **The Champion** carries two Full Restores per battle.
