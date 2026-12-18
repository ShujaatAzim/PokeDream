DEF TRAINER_DV_ATTACK  EQU 0
DEF TRAINER_DV_DEFENSE EQU 1
DEF TRAINER_DV_SPEED   EQU 2
DEF TRAINER_DV_SPECIAL EQU 3

DEF TRAINER_EXP_HP              EQU STAT_HEALTH
DEF TRAINER_EXP_ATTACK          EQU STAT_ATTACK
DEF TRAINER_EXP_DEFENSE         EQU STAT_DEFENSE
DEF TRAINER_EXP_SPEED           EQU STAT_SPEED
DEF TRAINER_EXP_SPECIAL_ATTACK  EQU STAT_SPCLATK
DEF TRAINER_EXP_SPECIAL_DEFENSE EQU STAT_SPCLDEF

MACRO trainer_party
	assert !DEF(_trainer_party_count), "Previous trainer_party is still open"
	DEF _trainer_party_count = 0
	DEF _trainer_has_name = 0
	DEF _trainer_party_end EQUS "._trainer_party_end\@"
	db EXTENDED_TRAINER_PARTY, _trainer_party_end - ._trainer_party_payload\@
._trainer_party_payload\@
ENDM

MACRO trainer_name
	assert DEF(_trainer_party_count) && _trainer_party_count == 0 && !_trainer_has_name, "trainer_name must appear once, before the first mon"
	assert CHARLEN(\1) > 0 && CHARLEN(\1) < NAME_LENGTH && STRIN(\1, "@") == 0, "Invalid trainer name"
	DEF _trainer_has_name = 1
	db \1, "@"
ENDM

MACRO mon
	assert DEF(_trainer_party_count), "mon requires a trainer_party"
	IF _trainer_party_count
		_emit_trainer_mon
	ELIF !_trainer_has_name
		db "@"
	ENDC
	DEF _trainer_party_count += 1
	assert _trainer_party_count <= PARTY_LENGTH, "Too many Pokémon in trainer party"
	assert \1 >= 1 && \1 <= MAX_LEVEL, "Invalid trainer Pokémon level"
	assert \2 >= 1 && \2 <= NUM_POKEMON_INDEXES, "Invalid trainer Pokémon species"
	DEF _trainer_mon_level = \1
	DEF _trainer_mon_species = \2
	DEF _trainer_mon_flags = 0
	DEF _trainer_dv_bytes = ATKDEFDV_TRAINER << 8 | SPDSPCDV_TRAINER
	DEF _trainer_dv_mask = 0
	DEF _trainer_exp_mask = 0
ENDM

MACRO moves
	assert DEF(_trainer_party_count) && _trainer_party_count, "moves requires a mon"
	assert !(_trainer_mon_flags & (1 << TRAINER_MON_MOVES_F)), "Duplicate moves"
	assert _NARG >= 1 && _NARG <= NUM_MOVES, "Specify one to four moves"
	DEF _trainer_mon_flags |= 1 << TRAINER_MON_MOVES_F
	FOR _trainer_move_index, NUM_MOVES
		IF _NARG
			assert \1 >= 1 && \1 <= NUM_ATTACKS, "Invalid move"
			DEF _trainer_move_{d:_trainer_move_index} = \1
			SHIFT
		ELSE
			DEF _trainer_move_{d:_trainer_move_index} = 0
		ENDC
	ENDR
ENDM

MACRO nickname
	assert DEF(_trainer_party_count) && _trainer_party_count, "nickname requires a mon"
	assert !(_trainer_mon_flags & (1 << TRAINER_MON_NICKNAME_F)), "Duplicate nickname"
	assert CHARLEN(\1) > 0 && CHARLEN(\1) < NAME_LENGTH && STRIN(\1, "@") == 0, "Invalid Pokémon nickname"
	DEF _trainer_mon_flags |= 1 << TRAINER_MON_NICKNAME_F
	DEF _trainer_mon_nickname EQUS STRFMT("\"%s\"", \1)
ENDM

MACRO dv
	assert DEF(_trainer_party_count) && _trainer_party_count, "dv requires a mon"
	assert \2 >= 0 && \2 <= $f, "DV must be between 0 and 15"
	DEF _trainer_dv_shift = 4 * (3 - TRAINER_DV_\1)
	assert !(_trainer_dv_mask & ($f << _trainer_dv_shift)), "Duplicate DV override"
	DEF _trainer_dv_bytes = (_trainer_dv_bytes & ~($f << _trainer_dv_shift)) | (\2 << _trainer_dv_shift)
	DEF _trainer_dv_mask |= $f << _trainer_dv_shift
	DEF _trainer_mon_flags |= 1 << TRAINER_MON_DVS_F
ENDM

MACRO stat_exp
	assert DEF(_trainer_party_count) && _trainer_party_count, "stat_exp requires a mon"
	assert \2 >= 0 && \2 <= $ffff, "Stat experience must be between 0 and 65535"
	assert !(_trainer_exp_mask & (1 << TRAINER_EXP_\1)), "Duplicate stat experience override"
	DEF _trainer_stat_exp_{d:TRAINER_EXP_\1} = \2
	DEF _trainer_exp_mask |= 1 << TRAINER_EXP_\1
	DEF _trainer_mon_flags |= 1 << TRAINER_MON_STAT_EXP_F
ENDM

MACRO end_trainer_party
	assert DEF(_trainer_party_count) && _trainer_party_count, "Trainer parties must contain at least one mon"
	_emit_trainer_mon
	db 0
_trainer_party_end:
	PURGE _trainer_party_end, _trainer_party_count, _trainer_has_name
ENDM

MACRO _emit_trainer_mon
	db _trainer_mon_level, _trainer_mon_species, _trainer_mon_flags
	IF _trainer_mon_flags & (1 << TRAINER_MON_MOVES_F)
		FOR _trainer_move_index, NUM_MOVES
			db _trainer_move_{d:_trainer_move_index}
		ENDR
	ENDC
	IF _trainer_mon_flags & (1 << TRAINER_MON_NICKNAME_F)
		db _trainer_mon_nickname, "@"
		PURGE _trainer_mon_nickname
	ENDC
	IF _trainer_mon_flags & (1 << TRAINER_MON_DVS_F)
		db HIGH(_trainer_dv_bytes), LOW(_trainer_dv_bytes)
	ENDC
	IF _trainer_mon_flags & (1 << TRAINER_MON_STAT_EXP_F)
		FOR _trainer_stat, 1, NUM_STATS + 1
			IF _trainer_exp_mask & (1 << _trainer_stat)
				db HIGH(_trainer_stat_exp_{d:_trainer_stat}), LOW(_trainer_stat_exp_{d:_trainer_stat})
			ELSE
				db 0, 0
			ENDC
		ENDR
	ENDC
ENDM
