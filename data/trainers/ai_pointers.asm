TrainerAIProfiles:
	table_width 3
	; Decision tier, item, total uses for the battle.
	db AI_STANDARD, 0           , 0 ; YOUNGSTER
	db AI_STANDARD, 0           , 0 ; BUG_CATCHER
	db AI_STANDARD, 0           , 0 ; LASS
	db AI_STANDARD, 0           , 0 ; SAILOR
	db AI_STANDARD, 0           , 0 ; JR_TRAINER_M
	db AI_STANDARD, 0           , 0 ; JR_TRAINER_F
	db AI_TACTICAL, 0           , 0 ; POKEMANIAC
	db AI_STANDARD, 0           , 0 ; SUPER_NERD
	db AI_STANDARD, 0           , 0 ; HIKER
	db AI_STANDARD, 0           , 0 ; BIKER
	db AI_STANDARD, 0           , 0 ; BURGLAR
	db AI_STANDARD, 0           , 0 ; ENGINEER
	db AI_STANDARD, 0           , 0 ; TEAMROCKET
	db AI_STANDARD, 0           , 0 ; FISHER
	db AI_STANDARD, 0           , 0 ; SWIMMER
	db AI_STANDARD, 0           , 0 ; CUE_BALL
	db AI_STANDARD, 0           , 0 ; GAMBLER
	db AI_STANDARD, 0           , 0 ; BEAUTY
	db AI_TACTICAL, 0           , 0 ; PSYCHIC_TR
	db AI_STANDARD, 0           , 0 ; ROCKER
	db AI_TACTICAL, 0           , 0 ; JUGGLER
	db AI_STANDARD, 0           , 0 ; TAMER
	db AI_STANDARD, 0           , 0 ; BIRD_KEEPER
	db AI_TACTICAL, X_ATTACK    , 1 ; BLACKBELT
	db AI_TACTICAL, 0           , 0 ; RIVAL1
	db AI_BOSS    , HYPER_POTION, 1 ; PROF_OAK
	db AI_STANDARD, 0           , 0 ; CHIEF
	db AI_STANDARD, 0           , 0 ; SCIENTIST
	db AI_BOSS    , GUARD_SPEC  , 1 ; GIOVANNI
	db AI_STANDARD, 0           , 0 ; ROCKET
	db AI_TACTICAL, X_ATTACK    , 1 ; COOLTRAINER_M
	db AI_TACTICAL, HYPER_POTION, 1 ; COOLTRAINER_F
	db AI_BOSS    , X_DEFEND    , 1 ; BRUNO
	db AI_TACTICAL, FULL_HEAL   , 1 ; BROCK
	db AI_TACTICAL, X_DEFEND    , 1 ; MISTY
	db AI_BOSS    , X_SPEED     , 1 ; LT_SURGE
	db AI_BOSS    , SUPER_POTION, 1 ; ERIKA
	db AI_BOSS    , X_ATTACK    , 1 ; KOGA
	db AI_BOSS    , HYPER_POTION, 2 ; BLAINE
	db AI_BOSS    , HYPER_POTION, 1 ; SABRINA
	db AI_STANDARD, 0           , 0 ; GENTLEMAN
	db AI_TACTICAL, POTION      , 1 ; RIVAL2
	db AI_BOSS    , FULL_RESTORE, 2 ; RIVAL3
	db AI_BOSS    , HYPER_POTION, 2 ; LORELEI
	db AI_TACTICAL, 0           , 0 ; CHANNELER
	db AI_BOSS    , HYPER_POTION, 2 ; AGATHA
	db AI_BOSS    , HYPER_POTION, 2 ; LANCE
	assert_table_length NUM_TRAINERS
