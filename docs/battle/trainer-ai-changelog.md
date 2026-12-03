# Trainer Battle AI

PokéDream gives trainers more ways to respond to a battle as it unfolds. They can recognize when a stronger neutral attack is worth using, when a turn spent setting up will pay off, and when a teammate can turn a losing matchup around.

## Move Selection

Trainers compare expected damage and knockout odds using move power, type matchups, same-type bonuses, accuracy, and critical-hit odds. They also consider priority, secondary effects, recoil, and the turns spent charging or recharging. A trainer can use a setup move when it improves a follow-up attack or go for the knockout when the opportunity is already there.

Trainer Pokémon now spend move PP and retain their remaining PP when they switch out. They use Struggle when they have no usable moves.

## Items and Switching

Trainers weigh attacks, items, and switches before turn order is resolved. They are more likely to heal when it buys another useful turn, and their item supply lasts for the whole battle.

Trainers that can switch compare their healthy reserves and look for a clear improvement in the matchup. A voluntary switch starts a two-turn cooldown. The AI can switch during that time if a revealed attack threatens an immediate knockout and a reserve can safely take the hit. Forced replacements after a faint are exempt.

## Boss Battles

Bosses can choose a favorable replacement after a faint. Trainers remember attacks the player has revealed and estimate likely threats from visible battle state. Agatha looks for opportunities to use her team's status moves and immunities, while Lance tries to bring in Dragonite when it can finish the current opponent.

| Trainer | Pokémon | Moveset change |
|---------|---------|----------------|
| Agatha | Arbok | Gains Toxic. |
| Agatha | Final Gengar | Gains Psychic and keeps Hypnosis and Dream Eater. |
| Lance | Aerodactyl | Gains Rock Slide. |
| Lance | Dragonite | Gains Ice Beam. |

| Trainer | Healing items per battle |
|---------|--------------------------|
| Blaine | Two Hyper Potions |
| Lorelei | Two Hyper Potions |
| Agatha | Two Hyper Potions |
| Lance | Two Hyper Potions |
| Champion | Two Full Restores |
