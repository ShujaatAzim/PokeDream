; unique moves for gym leaders
; this is not automatic! you have to write the index you want to [wLoneAttackNo]
; first. e.g., erika's script writes 4 to [wLoneAttackNo] to get mega drain,
; the fourth entry in the list.
LoneMoves:
	; pokemon index, move to give nth pokemon
	db 1, ROCK_THROW
	db 1, BUBBLEBEAM
	db 2, THUNDERBOLT
	db 2, MEGA_DRAIN
	db 3, TOXIC
	db 3, PSYWAVE
	db 3, FIRE_BLAST
	db 4, FISSURE

; Per-Pokémon coverage for important trainers. Both slots are zero-based.
TeamMoves:
	db LORELEI, 4, 2, BLIZZARD
	db BRUNO,   4, 2, FISSURE
	db AGATHA,  3, 2, TOXIC
	db AGATHA,  4, 1, PSYCHIC_M
	db LANCE,   3, 2, ROCK_SLIDE
	db LANCE,   4, 2, ICE_BEAM
	db -1
