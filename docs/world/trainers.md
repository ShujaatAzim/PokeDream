## Custom trainer parties

In `data/trainers/parties.asm`, replace a trainer's existing row with a
`trainer_party` block to opt into customization. Keep the block in the same
position under its class label: map trainer IDs depend on that order. Both
legacy row formats still work as-is.

```asm
    trainer_party
        trainer_name "AJ"
        mon 11, RATTATA
        mon 12, SANDSHREW
            moves TACKLE, SAND_ATTACK, FISSURE
            nickname "SANDY"
            dv DEFENSE, 10
            dv SPEED, 12
            stat_exp HP, 1024
            stat_exp SPECIAL_DEFENSE, 4096
    end_trainer_party
```

- A party has one to six `mon level, species` entries. Its payout still uses the last listed Pokémon's level.
- `trainer_name` is optional and goes before the first Pokémon, and can be up to 10 characters long. The intro shows the class and name together if they fit; otherwise it puts them on separate lines and scrolls to "wants to battle!" Other battle messages use the personal name. Without it, the existing class or rival name is used. This doesn't change overworld dialogue.
- `moves` replaces the whole moveset with one to four moves. Omit it for the normal level-up moveset. Extended parties don't use the old scripted special-move overrides (like Lance's Dragonite's Barrier) so would need to manually re-add here.
- `nickname` is optional. Both names are limited to ten characters. The battle HUD shows the nickname; "about to use" and "sent out" use the species name.
- `dv` accepts `ATTACK`, `DEFENSE`, `SPEED`, or `SPECIAL` and a value from 0 to 15. Omitted DVs keep the normal trainer defaults (9/8/8/8); HP DV is still derived and both Special stats share a DV (for now).
- `stat_exp` accepts `HP`, `ATTACK`, `DEFENSE`, `SPEED`, `SPECIAL_ATTACK`, or `SPECIAL_DEFENSE` and a value from 0 to 65,535. Omitted fields are zero.
