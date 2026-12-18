ReadTrainer:

; don't change any moves in a link battle
	ld a, [wLinkState]
	and a
	ret nz

	ld [wExtendedTrainerParty], a
	ld [wTrainerNameWraps], a
	ld a, "@"
	ld [wTrainerDisplayName], a

; set [wEnemyPartyCount] to 0, [wEnemyPartySpecies] to FF
; XXX first is total enemy pokemon?
; XXX second is species of first pokemon?
	ld hl, wEnemyPartyCount
	xor a
	ld [hli], a
	dec a
	ld [hl], a

; get the pointer to trainer data for this class
	ld a, [wCurOpponent]
	sub OPP_ID_OFFSET + 1 ; convert value from pokemon to trainer
	add a
	ld hl, TrainerDataPointers
	ld c, a
	ld b, 0
	add hl, bc ; hl points to trainer class
	ld a, [hli]
	ld h, [hl]
	ld l, a
	ld a, [wTrainerNo]
	ld b, a
; At this point b contains the trainer number,
; and hl points to the trainer class.
; Our next task is to iterate through the trainers,
; decrementing b each time, until we get to the right one.
.outer
	dec b
	jr z, .IterateTrainer
	ld a, [hl]
	cp EXTENDED_TRAINER_PARTY
	jr nz, .inner
	inc hl
	ld a, [hli]
	ld e, a
	ld d, 0
	add hl, de
	jr .outer
.inner
	ld a, [hli]
	and a
	jr nz, .inner
	jr .outer

; if the first byte of trainer data is FF,
; - each pokemon has a specific level
;      (as opposed to the whole team being of the same level)
; - if [wLoneAttackNo] != 0, one pokemon on the team has a special move
; else the first byte is the level of every pokemon on the team
.IterateTrainer
	ld a, [hli]
	cp EXTENDED_TRAINER_PARTY
	jp z, ReadExtendedTrainerParty
	cp $FF ; is the trainer special?
	jr z, .SpecialTrainer ; if so, check for special moves
	ld [wCurEnemyLevel], a
.LoopTrainerData
	ld a, [hli]
	and a ; have we reached the end of the trainer data?
	jp z, .FinishUp
	ld [wCurPartySpecies], a
	ld a, ENEMY_PARTY_DATA
	ld [wMonDataLocation], a
	push hl
	call AddPartyMon
	pop hl
	jr .LoopTrainerData
.SpecialTrainer
; if this code is being run:
; - each pokemon has a specific level
;      (as opposed to the whole team being of the same level)
; - if [wLoneAttackNo] != 0, one pokemon on the team has a special move
	ld a, [hli]
	and a ; have we reached the end of the trainer data?
	jr z, .AddLoneMove
	ld [wCurEnemyLevel], a
	ld a, [hli]
	ld [wCurPartySpecies], a
	ld a, ENEMY_PARTY_DATA
	ld [wMonDataLocation], a
	push hl
	call AddPartyMon
	pop hl
	jr .SpecialTrainer
.AddLoneMove
; does the trainer have a single monster with a different move?
	ld a, [wLoneAttackNo] ; Brock is 01, Misty is 02, Erika is 04, etc
	and a
	jr z, .AddTeamMove
	dec a
	add a
	ld c, a
	ld b, 0
	ld hl, LoneMoves
	add hl, bc
	ld a, [hli]
	ld d, [hl]
	ld hl, wEnemyMon1Moves + 2
	ld bc, wEnemyMon2 - wEnemyMon1
	call AddNTimes
	ld [hl], d
	jr .FinishUp
.AddTeamMove
	ld a, [wTrainerClass]
	cp RIVAL3
	jr z, .ChampionRival
	ld b, a
	ld hl, TeamMoves
.IterateTeamMoves
	ld a, [hli]
	cp $ff
	jr z, .FinishUp
	cp b
	jr z, .GiveTeamMove
	inc hl
	inc hl
	inc hl
	jr .IterateTeamMoves
.GiveTeamMove
	ld a, [hli]
	ld c, [hl]
	inc hl
	ld d, [hl]
	inc hl
	push hl
	push bc
	push de
	ld hl, wEnemyMon1Moves
	ld bc, wEnemyMon2 - wEnemyMon1
	call AddNTimes
	pop de
	pop bc
	push bc
	ld b, 0
	add hl, bc
	ld [hl], d
	pop bc
	pop hl
	jr .IterateTeamMoves
.ChampionRival ; give moves to his team

; pidgeot
	ld a, SKY_ATTACK
	ld [wEnemyMon1Moves + 2], a

; starter
	ld a, [wRivalStarter]
	cp STARTER3
	ld b, MEGA_DRAIN
	jr z, .GiveStarterMove
	cp STARTER1
	ld b, FIRE_BLAST
	jr z, .GiveStarterMove
	ld b, BLIZZARD ; must be squirtle
.GiveStarterMove
	ld a, b
	ld [wEnemyMon6Moves + 2], a
.FinishUp
	; Initialize PP after the trainer's move overrides have been applied.
	ld a, [wEnemyPartyCount]
	and a
	jr z, .initInventory
	ld hl, wEnemyMon1Moves
.loadPartyPP
	push af
	push hl
	ld de, wEnemyMon1PP - wEnemyMon1Moves - 1
	add hl, de
	ld d, h
	ld e, l
	pop hl
	push hl
	predef LoadMovePPs
	pop hl
	ld bc, wEnemyMon2 - wEnemyMon1
	add hl, bc
	pop af
	dec a
	jr nz, .loadPartyPP
.initInventory
	callfar AIInitTrainerInventory
; clear wAmountMoneyWon addresses
	xor a
	ld de, wAmountMoneyWon
	ld [de], a
	inc de
	ld [de], a
	inc de
	ld [de], a
	ld a, [wCurEnemyLevel]
	ld b, a
.LastLoop
; update wAmountMoneyWon addresses (money to win) based on enemy's level
	ld hl, wTrainerBaseMoney + 1
	ld c, 2 ; wAmountMoneyWon is a 3-byte number
	push bc
	predef AddBCDPredef
	pop bc
	inc de
	inc de
	dec b
	jr nz, .LastLoop ; repeat wCurEnemyLevel times
	ret

ReadExtendedTrainerParty:
	inc hl
	ld a, 1
	ld [wExtendedTrainerParty], a
	call ReadExtendedTrainerName
.nextMon
	ld a, [hli]
	and a
	jp z, ReadTrainer.FinishUp
	ld [wCurEnemyLevel], a
	ld a, [hli]
	ld [wCurPartySpecies], a
	ld a, ENEMY_PARTY_DATA
	ld [wMonDataLocation], a
	call AddPartyMon
	ld a, [hli]
	push af
	bit TRAINER_MON_MOVES_F, a
	call nz, ReadExtendedTrainerMoves
	pop af
	push af
	call ReadExtendedTrainerNickname
	pop af
	push af
	bit TRAINER_MON_DVS_F, a
	call nz, ReadExtendedTrainerDVs
	pop af
	push af
	bit TRAINER_MON_STAT_EXP_F, a
	call nz, ReadExtendedTrainerStatExp
	pop af
	and (1 << TRAINER_MON_DVS_F) | (1 << TRAINER_MON_STAT_EXP_F)
	call nz, RecalculateExtendedTrainerStats
	jr .nextMon

ReadExtendedTrainerName:
	ld a, [hl]
	cp "@"
	jr nz, .named
	inc hl
	ret
.named
	ld de, wNameBuffer
	call CopyTrainerPartyString
	push hl
	ld hl, wTrainerName
	ld de, wTrainerDisplayName
	ld c, TRAINER_DISPLAY_NAME_LENGTH - 1
.copyClass
	ld a, [hli]
	cp "@"
	jr z, .addSpace
	ld [de], a
	inc de
	dec c
	jr .copyClass
.addSpace
	push de
	ld a, " "
	ld [de], a
	inc de
	dec c
	ld hl, wNameBuffer
.copyName
	ld a, [hli]
	cp "@"
	jr z, .terminate
	ld b, a
	ld a, c
	and a
	jr z, .wrapName
	dec c
	ld a, b
	ld [de], a
	inc de
	jr .copyName
.wrapName
	pop de
	ld a, 1
	ld [wTrainerNameWraps], a
	ld a, "@"
	jr .writeTerminator
.terminate
	pop bc
.writeTerminator
	ld [de], a
	ld hl, wNameBuffer
	ld de, wTrainerName
	call CopyTrainerPartyString
	pop hl
	ret

ReadExtendedTrainerMoves:
	ld bc, wEnemyMon1Moves - wEnemyMon1
	call GetLastTrainerMonField
	ld bc, NUM_MOVES
	call CopyData
	push hl
	ld bc, wEnemyMon1PP - wEnemyMon1 - 1
	call GetLastTrainerMonField
	push de
	ld bc, wEnemyMon1Moves - wEnemyMon1
	call GetLastTrainerMonField
	ld h, d
	ld l, e
	pop de
	predef LoadMovePPs
	pop hl
	ret

ReadExtendedTrainerNickname:
	push af
	push hl
	ld a, [wEnemyPartyCount]
	dec a
	ld hl, wEnemyMonNicks
	call SkipFixedLengthTextEntries
	ld d, h
	ld e, l
	pop hl
	pop af
	bit TRAINER_MON_NICKNAME_F, a
	jr nz, CopyTrainerPartyString
	push hl
	push de
	ld a, [wCurPartySpecies]
	ld [wNamedObjectIndex], a
	call GetMonName
	pop de
	ld hl, wNameBuffer
	ld bc, NAME_LENGTH
	call CopyData
	pop hl
	ret

CopyTrainerPartyString:
	ld a, [hli]
	ld [de], a
	inc de
	cp "@"
	jr nz, CopyTrainerPartyString
	ret

ReadExtendedTrainerDVs:
	ld bc, wEnemyMon1DVs - wEnemyMon1
	call GetLastTrainerMonField
	ld bc, 2
	jp CopyData

ReadExtendedTrainerStatExp:
	ld bc, wEnemyMon1HPExp - wEnemyMon1
	call GetLastTrainerMonField
	ld bc, NUM_STATS * 2
	jp CopyData

RecalculateExtendedTrainerStats:
	push hl
	ld a, [wCurPartySpecies]
	ld [wCurSpecies], a
	call GetMonHeader
	ld bc, wEnemyMon1MaxHP - wEnemyMon1
	call GetLastTrainerMonField
	push de
	ld bc, wEnemyMon1HPExp - wEnemyMon1 - 1
	call GetLastTrainerMonField
	ld h, d
	ld l, e
	pop de
	push de
	ld b, 1
	call CalcStats
	ld bc, wEnemyMon1HP - wEnemyMon1
	call GetLastTrainerMonField
	pop hl
	ld bc, 2
	call CopyData
	pop hl
	ret

GetLastTrainerMonField:
	push hl
	push bc
	ld a, [wEnemyPartyCount]
	dec a
	ld hl, wEnemyMons
	ld bc, wEnemyMon2 - wEnemyMon1
	call AddNTimes
	pop bc
	add hl, bc
	ld d, h
	ld e, l
	pop hl
	ret
