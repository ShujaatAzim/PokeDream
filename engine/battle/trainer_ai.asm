; Return the highest-scoring usable moves in wAIMoveChoices, with other slots zero.
; Set Z if there are no usable moves.
AIEnemyTrainerChooseMoves:
	ldh a, [hWhoseTurn]
	push af
	ld a, 1
	ldh [hWhoseTurn], a
	ld a, [wCriticalHitOrOHKO]
	push af
	xor a
	ld [wCriticalHitOrOHKO], a
	ld a, [wMoveMissed]
	push af
	ld a, [wDamageMultipliers]
	push af
	ld a, [wMoveType]
	push af
	ld hl, wDamage
	ld a, [hli]
	ld b, a
	ld c, [hl]
	push bc

	ld hl, wEnemyMoveNum
	ld de, wAIEnemyMoveBackup
	ld bc, MOVE_LENGTH
	call CopyData
	xor a
	ld [wMoveMissed], a
	ld hl, wAIBestMoveScore
	ld [hli], a
	ld [hl], a
	ld hl, wAIBestAttackDamage
	ld [hli], a
	ld [hl], a
	ld [wAIBestAttackCategory], a
	ld [wAIScoringStatus], a
	ld hl, wAIMoveDamageValues
	ld bc, 2 * NUM_MOVES
	call FillMemory
	call .clearChoices
	ld c, 0
.moveLoop
	ld b, 0
	ld hl, wEnemyMonMoves
	add hl, bc
	ld a, [hl]
	and a
	jr z, .next
	ld hl, wEnemyMonPP
	add hl, bc
	ld b, a
	ld a, [hl]
	and $3f
	jr z, .next
	ld a, [wEnemyDisabledMove]
	swap a
	and $f
	dec a
	cp c
	jr z, .next

	ld a, c
	ld [wAIMoveScoreSlot], a
	ld a, b
	push bc
	call .readMove
	ld a, [wEnemyMoveEffect]
	cp EXPLODE_EFFECT
	jr nz, .readPower
	ld a, [wAIProbingReserve]
	and a
	jr nz, .lowerScore
	jr .classifyMove ; compare self-KO moves after regular attacks
.readPower
	ld a, [wEnemyMovePower]
.classifyMove
	ld b, a
	; The second pass evaluates moves that need to know our best regular attack.
	ld a, [wAIScoringStatus]
	and a
	ld a, b
	jr nz, .statusPass
	and a
	jr z, .lowerScore
	jr .score
.statusPass
	and a
	jr nz, .lowerScore
.score
	callfar AIScoreEnemyMove ; de = score
	ld a, d
	or e
	jr nz, .compareScore
	ld a, [wEnemyMoveEffect]
	cp EXPLODE_EFFECT
	jr z, .lowerScore ; a rejected sacrifice is never a fallback
.compareScore
	ld hl, wAIBestMoveScore
	ld a, d
	cp [hl]
	jr c, .lowerScore
	jr nz, .newBest
	inc hl
	ld a, e
	cp [hl]
	jr c, .lowerScore
	jr z, .keepMove
	dec hl
.newBest
	ld [hl], d
	inc hl
	ld [hl], e
	call .clearChoices
.keepMove
	pop bc
	ld a, b
	ld b, 0
	ld hl, wAIMoveChoices
	add hl, bc
	ld [hl], a
	jr .next
.lowerScore
	pop bc
.next
	inc c
	ld a, c
	cp NUM_MOVES
	jp nz, .moveLoop
	ld a, [wAIProbingReserve]
	and a
	jr z, .checkStatusPass
	ld a, [wAIForcedReplacement]
	and a
	jr nz, .restore
	ld hl, wAIBestAttackDamage
	ld a, [hli]
	or [hl]
	jr nz, .restore ; status is a fallback if the reserve has no damaging option
.checkStatusPass
	ld a, [wAIScoringStatus]
	and a
	jr nz, .restore

	; Cash in a free turn with damage whenever an attack can connect.
	ld hl, wAIBestMoveScore
	ld a, [hli]
	or [hl]
	jr z, .startStatusPass
	callfar AIPlayerCannotAttack
	jr nz, .restore
.startStatusPass
	ld a, 1
	ld [wAIScoringStatus], a
	ld c, 0
	jp .moveLoop

.restore
	ld hl, wAIEnemyMoveBackup
	ld de, wEnemyMoveNum
	ld bc, MOVE_LENGTH
	call CopyData
	pop bc
	ld hl, wDamage
	ld [hl], b
	inc hl
	ld [hl], c
	pop af
	ld [wMoveType], a
	pop af
	ld [wDamageMultipliers], a
	pop af
	ld [wMoveMissed], a
	pop af
	ld [wCriticalHitOrOHKO], a
	pop af
	ldh [hWhoseTurn], a

	ASSERT NUM_MOVES == 4
	ld hl, wAIMoveChoices
	ld a, [hli]
	or [hl]
	inc hl
	or [hl]
	inc hl
	or [hl]
	ld hl, wAIMoveChoices
	ret

.clearChoices
	xor a
	ld hl, wAIMoveChoices
	ld [hli], a
	ld [hli], a
	ld [hli], a
	ld [hl], a
	ret

.readMove
	dec a
	ld hl, Moves
	ld bc, MOVE_LENGTH
	call AddNTimes
	ld de, wEnemyMoveNum
	ld bc, MOVE_LENGTH
	jp CopyData

; Compact the tied slots so picking among them always takes one draw.
AISelectTrainerMove:
	call AIEnemyTrainerChooseMoves
	ld a, STRUGGLE
	jr z, .store
	ld de, wAIMoveChoices
	ld bc, 0
.compact
	ld a, [hli]
	and a
	jr z, .next
	ld a, c
	ld [de], a
	inc de
	inc b
.next
	inc c
	ld a, c
	cp NUM_MOVES
	jr nz, .compact
	ld a, b
	dec a
	jr z, .choose
	call Random
	ld c, a
	ld a, b
	cp 3
	jr z, .three
	dec a
	and c
	jr .choose
.three
	xor a
	ld b, a
	ld a, c
	cp 85
	jr c, .ordinal
	inc b
	cp 170
	jr c, .ordinal
	inc b
.ordinal
	ld a, b
.choose
	ld c, a
	ld b, 0
	ld hl, wAIMoveChoices
	add hl, bc
	ld a, [hl]
	ld [wEnemyMoveListIndex], a
	ld c, a
	ld hl, wEnemyMonMoves
	add hl, bc
	ld a, [hl]
.store
	ld [wEnemySelectedMove], a
	ret

; Return the estimated value of a status move in de, in HP.
; Carry means the move does not need an accuracy check.
AIGetStatusMoveScore:
	ld a, [wEnemyMoveEffect]
	cp HEAL_EFFECT
	jp z, .heal
	cp SLEEP_EFFECT
	jr z, .sleep
	cp PARALYZE_EFFECT
	jr z, .paralyze
	cp POISON_EFFECT
	jp z, .poison
	cp CONFUSION_EFFECT
	jp z, .confuse
	cp LEECH_SEED_EFFECT
	jp z, .seed
	cp HAZE_EFFECT
	jp z, .haze
	cp REFLECT_EFFECT
	jp z, .reflect
	cp LIGHT_SCREEN_EFFECT
	jp z, .lightScreen
	cp SPLASH_EFFECT
	jp z, .useless
	cp SWITCH_AND_TELEPORT_EFFECT
	jp z, .useless
	cp ATTACK_DOWN1_EFFECT
	jr c, .checkBoost
	cp EVASION_DOWN1_EFFECT + 1
	jr c, .statDrop
	cp ATTACK_DOWN2_EFFECT
	jr c, .checkBoost
	cp EVASION_DOWN2_EFFECT + 1
	jr c, .statDrop
.checkBoost
	cp ATTACK_UP1_EFFECT
	jr c, .fallback
	cp EVASION_UP1_EFFECT + 1
	jp c, .setupOneStage
	cp ATTACK_UP2_EFFECT
	jr c, .fallback
	cp EVASION_UP2_EFFECT + 1
	jp c, .setupTwoStages
.fallback
	ld de, 1 ; use other situational moves mostly as a fallback
	scf
	ret
.statDrop
	jpfar AIStatDropValue

.sleep
	ld a, [wPlayerBattleStatus2]
	bit NEEDS_TO_RECHARGE, a ; sleep bypasses both checks in this case
	jr nz, .halfHPCertain
	ld a, [wBattleMonStatus]
	and a
	jr nz, .useless
	call .targetInvulnerable
	jr nz, .useless
	ld hl, wBattleMonHP
	call .halfHP
	and a
	ret
.halfHPCertain
	ld hl, wBattleMonHP
	call .halfHP
	scf
	ret
.paralyze
	ld a, [wBattleMonStatus]
	and a
	jr nz, .useless
	ld a, [wEnemyMoveType]
	cp ELECTRIC
	jr nz, .quarterHP
	ld a, GROUND
	call .targetHasType
	jr z, .useless
	jr .quarterHP
.poison
	ld a, [wBattleMonStatus]
	and a
	jr nz, .useless
	ld a, POISON
	call .targetHasType
	jr z, .useless
	jr .checkSubstitute
.confuse
	ld a, [wPlayerBattleStatus1]
	bit CONFUSED, a
	jr nz, .useless
.checkSubstitute
	ld a, [wPlayerBattleStatus2]
	bit HAS_SUBSTITUTE_UP, a
	jr nz, .useless
	jr .quarterHP
.seed
	ld a, [wPlayerBattleStatus2]
	bit SEEDED, a
	jr nz, .useless
	ld a, GRASS
	call .targetHasType
	jr z, .useless
.quarterHP
	call .targetInvulnerable
	jr nz, .useless
	ld hl, wBattleMonHP
	call .halfHP
	srl d
	rr e
	and a
	ret
.useless
	ld de, 0
	scf
	ret

.setupOneStage
	sub ATTACK_UP1_EFFECT
	ld c, 1
	jp AIGetSetupScore
.setupTwoStages
	sub ATTACK_UP2_EFFECT
	ld c, 2
	jp AIGetSetupScore

.reflect
	ld a, [wEnemyBattleStatus3]
	bit HAS_REFLECT_UP, a
	jr nz, .useless
	ld a, 1
	ld c, 2
	jp AIGetSetupScore
.lightScreen
	ld a, [wEnemyBattleStatus3]
	bit HAS_LIGHT_SCREEN_UP, a
	jr nz, .useless
	ld a, 4
	ld c, 2
	jp AIGetSetupScore
.haze
	; Do not erase our own useful boosts or cure a status we inflicted.
	ld a, [wBattleMonStatus]
	and a
	jr nz, .useless
	ld hl, wEnemyMonStatMods
	ld b, wEnemyMonEvasionMod + 1 - wEnemyMonStatMods
.ownBoosts
	ld a, [hli]
	cp BASE_STAT_LEVEL + 1
	jr nc, .useless
	dec b
	jr nz, .ownBoosts
	ld hl, wPlayerMonStatMods
	ld b, wPlayerMonEvasionMod + 1 - wPlayerMonStatMods
.targetBoosts
	ld a, [hli]
	cp BASE_STAT_LEVEL + 2
	jp nc, .halfHPCertain
	dec b
	jr nz, .targetBoosts
	jr .useless

.heal
	; Make progress between recovery moves if an alternative is available.
	ld a, [wEnemyUsedMove]
	cp RECOVER
	jp z, .useless
	cp SOFTBOILED
	jp z, .useless
	cp REST
	jp z, .useless
	ld hl, wEnemyMonMaxHP
	call .halfHP
	ld hl, wEnemyMonHP + 1
	ld a, e
	sub [hl]
	dec hl
	ld a, d
	sbc [hl]
	jp c, .useless ; heal at half HP or below
	push de
	ld hl, wEnemyMonSpeed
	ld de, wBattleMonSpeed
	ld c, 2
	call StringCmp
	pop de
	jr c, .afterSpeed
	; Slower recovery can fail before it happens.
	push de
	ld hl, wEnemyMonHP
	ld de, wAIIncomingDamage
	ld c, 2
	call StringCmp
	pop de
	jp nc, .useless
.afterSpeed
	ld a, [wEnemyMoveNum]
	cp REST
	jr nz, .healScore
	push de
	ld hl, wAIIncomingDamage
	ld d, [hl]
	inc hl
	ld e, [hl]
	ld h, d
	ld l, e
	add hl, de
	add hl, de
	ld a, [wEnemyMonMaxHP + 1]
	sub l
	ld a, [wEnemyMonMaxHP]
	sbc h
	pop de
	jp c, .useless ; cannot survive the attack and likely sleep turns
	srl d ; discount the forced sleep turns
	rr e
.healScore
	scf
	ret

.halfHP
	ld a, [hli]
	srl a
	ld d, a
	ld a, [hl]
	rra
	ld e, a
	ret

.targetInvulnerable
	ld a, [wPlayerBattleStatus1]
	bit INVULNERABLE, a
	ret

.targetHasType
	ld hl, wBattleMonType1
	cp [hl]
	ret z
	inc hl
	cp [hl]
	ret

AIGetItemSetupScore:
	ld a, [wAIThreatMove]
	cp GUARD_SPEC
	jr nz, .statItem
	ld a, [wAIStatDropSeen]
	and a
	jp z, AIGetSetupScoreByIndex.no
	ld a, [wEnemyBattleStatus2]
	bit PROTECTED_BY_MIST, a
	jp nz, AIGetSetupScoreByIndex.no
	ld hl, wEnemyMonHP
	ld de, wAIIncomingDamage
	ld c, 2
	call StringCmp
	jp nc, AIGetSetupScoreByIndex.no
	ld hl, wAIBestAttackDamage
	ld d, [hl]
	inc hl
	ld e, [hl]
	ret
.statItem
	ld c, 1
	ld b, 0
	cp X_ATTACK
	jr z, AIGetSetupScoreByIndex
	inc b
	cp X_DEFEND
	jr z, AIGetSetupScoreByIndex
	inc b
	jr AIGetSetupScoreByIndex

; A = stat index, C = stages gained. Score only if the boost has a
; compatible follow-up and we can afford the turn it costs.
AIGetSetupScore:
	ld b, a
AIGetSetupScoreByIndex:
	ld hl, wEnemyMonStatMods
	ld d, 0
	ld e, b
	add hl, de
	ld a, [hl]
	cp BASE_STAT_LEVEL + 1
	jp nc, .no
	ld hl, wAIBestAttackDamage
	ld d, [hl]
	inc hl
	ld e, [hl]
	ld a, d
	or e
	jp z, .no
	push bc
	push de
	ld b, 2
	ld a, [wPlayerBattleStatus2]
	bit NEEDS_TO_RECHARGE, a
	jr nz, .freeTurn
	ld a, [wActionResultOrTookBattleTurn]
	and a
	jr z, .checkSafety
.freeTurn
	dec b
.checkSafety
	ld hl, wAIIncomingDamage
	ld d, [hl]
	inc hl
	ld e, [hl]
	dec b
	jr z, .compare
	sla e
	rl d
.compare
	ld hl, wEnemyMonHP + 1
	ld a, e
	sub [hl]
	dec hl
	ld a, d
	sbc [hl]
	pop de
	pop bc
	jp nc, .no
	ld hl, wBattleMonHP + 1
	ld a, e
	sub [hl]
	dec hl
	ld a, d
	sbc [hl]
	jp nc, .no ; take the knockout
	ld a, b
	cp 2
	jr z, .speed
	cp 1
	jr z, .defense
	cp 4
	jr z, .defense
	and a
	jr z, .attack
	cp 3
	jp nz, .no ; accuracy and evasion boosts use the ordinary fallback
	ld a, [wAIBestAttackCategory]
	cp 2
	jp nz, .no
	jr .offense
.attack
	ld a, [wAIBestAttackCategory]
	cp 1
	jp nz, .no
.offense
	; Prefer a boost that brings a two-hit knockout within reach.
	push de
	call .boosted
	add hl, hl
	ld a, [wBattleMonHP + 1]
	ld c, a
	ld a, l
	sub c
	ld a, [wBattleMonHP]
	ld c, a
	ld a, h
	sbc c
	pop de
	jp c, .no
	jr .reward
.speed
	push bc
	push de
	ld hl, wEnemyMonSpeed
	ld de, wBattleMonSpeed
	ld c, 2
	call StringCmp
	pop de
	pop bc
	jp c, .no ; already faster
	ld a, d
	or e
	jp z, .no
	push de
	ld hl, wEnemyMonSpeed
	ld d, [hl]
	inc hl
	ld e, [hl]
	call .boosted
	ld a, [wBattleMonSpeed + 1]
	ld c, a
	ld a, l
	sub c
	ld a, [wBattleMonSpeed]
	ld c, a
	ld a, h
	sbc c
	pop de
	jp c, .no
	jr .reward
.defense
	ld a, [wAIIncomingCategory]
	cp 1
	jr nz, .specialDefense
	ld a, b
	cp 1
	jp nz, .no
	jr .defensePressure
.specialDefense
	cp 2
	jp nz, .no
	ld a, b
	cp 4
	jp nz, .no
.defensePressure
	; Defensive setup needs a battle that will take more than two hits.
	ld h, d
	ld l, e
	add hl, hl
	ld a, [wBattleMonHP + 1]
	ld c, a
	ld a, l
	sub c
	ld a, [wBattleMonHP]
	ld c, a
	ld a, h
	sbc c
	jp nc, .no
.reward
	ld h, d
	ld l, e
	srl h
	rr l
	add hl, de
	inc hl
	ld d, h
	ld e, l
	scf
	ret
.boosted
	ld h, d
	ld l, e
	dec c
	jr nz, .double
	srl h
	rr l
.double
	add hl, de
	ret
.no
	ld de, 0
	scf
	ret

INCLUDE "data/trainers/pic_pointers_money.asm"

INCLUDE "data/trainers/names.asm"

INCLUDE "engine/battle/misc.asm"

INCLUDE "engine/battle/read_trainer_party.asm"

INCLUDE "data/trainers/special_moves.asm"

INCLUDE "data/trainers/parties.asm"

AIExecuteTrainerAction:
	ld a, [wIsInBattle]
	cp 2
	jr nz, .move
	ld a, [wLinkState]
	cp LINK_STATE_BATTLING
	jr z, .move
	ld a, [wAIAction]
	cp AI_SWITCH_ACTION
	jp z, SwitchEnemyMon
	cp POTION
	jp z, AIUsePotion
	cp SUPER_POTION
	jp z, AIUseSuperPotion
	cp HYPER_POTION
	jp z, AIUseHyperPotion
	cp FULL_RESTORE
	jp z, AIUseFullRestore
	cp FULL_HEAL
	jp z, AIUseFullHeal
	cp X_ATTACK
	jp z, AIUseXAttack
	cp X_DEFEND
	jp z, AIUseXDefend
	cp X_SPEED
	jp z, AIUseXSpeed
	cp GUARD_SPEC
	jp z, AIUseGuardSpec
.move
	and a
	ret

DecrementAICount:
	ld hl, wAICount
	dec [hl]
	scf
	ret

AIPlayRestoringSFX:
	ld a, SFX_HEAL_AILMENT
	jp PlaySoundWaitForCurrent

AIUseFullRestore:
	call AICureStatus
	ld a, FULL_RESTORE
	ld [wAIItem], a
	ld de, wHPBarOldHP
	ld hl, wEnemyMonHP + 1
	ld a, [hld]
	ld [de], a
	inc de
	ld a, [hl]
	ld [de], a
	inc de
	ld hl, wEnemyMonMaxHP + 1
	ld a, [hld]
	ld [de], a
	inc de
	ld [wHPBarMaxHP], a
	ld [wEnemyMonHP + 1], a
	ld a, [hl]
	ld [de], a
	ld [wHPBarMaxHP+1], a
	ld [wEnemyMonHP], a
	jr AIPrintItemUseAndUpdateHPBar

AIUsePotion:
; enemy trainer heals his monster with a potion
	ld a, POTION
	ld b, 20
	jr AIRecoverHP

AIUseSuperPotion:
; enemy trainer heals his monster with a super potion
	ld a, SUPER_POTION
	ld b, 50
	jr AIRecoverHP

AIUseHyperPotion:
; enemy trainer heals his monster with a hyper potion
	ld a, HYPER_POTION
	ld b, 200
	; fallthrough

AIRecoverHP:
; heal b HP and print "trainer used $(a) on pokemon!"
	ld [wAIItem], a
	ld hl, wEnemyMonHP + 1
	ld a, [hl]
	ld [wHPBarOldHP], a
	add b
	ld [hld], a
	ld [wHPBarNewHP], a
	ld a, [hl]
	ld [wHPBarOldHP+1], a
	ld [wHPBarNewHP+1], a
	jr nc, .next
	inc a
	ld [hl], a
	ld [wHPBarNewHP+1], a
.next
	inc hl
	ld a, [hld]
	ld b, a
	ld de, wEnemyMonMaxHP + 1
	ld a, [de]
	dec de
	ld [wHPBarMaxHP], a
	sub b
	ld a, [hli]
	ld b, a
	ld a, [de]
	ld [wHPBarMaxHP+1], a
	sbc b
	jr nc, AIPrintItemUseAndUpdateHPBar
	inc de
	ld a, [de]
	dec de
	ld [hld], a
	ld [wHPBarNewHP], a
	ld a, [de]
	ld [hl], a
	ld [wHPBarNewHP+1], a
	; fallthrough

AIPrintItemUseAndUpdateHPBar:
	call AIPrintItemUse_
	hlcoord 2, 2
	xor a
	ld [wHPBarType], a
	predef UpdateHPBar2
	jp DecrementAICount

SwitchEnemyMon:

; prepare to withdraw the active monster: copy hp, number, and status to roster

	ld a, [wEnemyMonPartyPos]
	ld hl, wEnemyMon1HP
	ld bc, wEnemyMon2 - wEnemyMon1
	call AddNTimes
	ld d, h
	ld e, l
	ld hl, wEnemyMonHP
	ld bc, 4
	call CopyData

	ld hl, AIBattleWithdrawText
	call PrintText

	; This wFirstMonsNotOutYet variable is abused to prevent the player from
	; switching in a new mon in response to this switch.
	ld a, 1
	ld [wFirstMonsNotOutYet], a
	callfar EnemySendOut
	xor a
	ld [wFirstMonsNotOutYet], a

	ld a, [wLinkState]
	cp LINK_STATE_BATTLING
	ret z
	scf
	ret

AIBattleWithdrawText:
	text_far _AIBattleWithdrawText
	text_end

AIUseFullHeal:
	call AIPlayRestoringSFX
	call AICureStatus
	ld a, FULL_HEAL
	jp AIPrintItemUse

AICureStatus:
; cures the status of enemy's active pokemon
	ld a, [wEnemyMonStatus]
	push af
	ld a, [wEnemyMonPartyPos]
	ld hl, wEnemyMon1Status
	ld bc, wEnemyMon2 - wEnemyMon1
	call AddNTimes
	xor a
	ld [hl], a ; clear status in enemy team roster
	ld [wEnemyMonStatus], a ; clear status of active enemy
	ld hl, wEnemyBattleStatus3
	res BADLY_POISONED, [hl]
	pop af
	and (1 << BRN) | (1 << PAR)
	ret z
	callfar AIRecalculateEnemyStats
	ret

AIUseXAccuracy: ; unreferenced
	call AIPlayRestoringSFX
	ld hl, wEnemyBattleStatus2
	set USING_X_ACCURACY, [hl]
	ld a, X_ACCURACY
	jp AIPrintItemUse

AIUseGuardSpec:
	call AIPlayRestoringSFX
	ld hl, wEnemyBattleStatus2
	set PROTECTED_BY_MIST, [hl]
	ld a, GUARD_SPEC
	jp AIPrintItemUse

AIUseDireHit: ; unreferenced
	call AIPlayRestoringSFX
	ld hl, wEnemyBattleStatus2
	set GETTING_PUMPED, [hl]
	ld a, DIRE_HIT
	jp AIPrintItemUse

AIUseXAttack:
	ld b, $A
	ld a, X_ATTACK
	jr AIIncreaseStat

AIUseXDefend:
	ld b, $B
	ld a, X_DEFEND
	jr AIIncreaseStat

AIUseXSpeed:
	ld b, $C
	ld a, X_SPEED
	jr AIIncreaseStat

AIUseXSpAtk:
	ld b, SPCLATK_UP1_EFFECT
	ld a, X_SP_ATK
	jr AIIncreaseStat

AIUseXSpDef:
	ld b, SPCLDEF_UP1_EFFECT
	ld a, X_SP_DEF
	jr AIIncreaseStat
	; fallthrough

AIIncreaseStat:
	ld [wAIItem], a
	push bc
	call AIPrintItemUse_
	pop bc
	ld hl, wEnemyMoveEffect
	ld a, [hld]
	push af
	ld a, [hl]
	push af
	push hl
	ld a, XSTATITEM_DUPLICATE_ANIM
	ld [hli], a
	ld [hl], b
	callfar StatModifierUpEffect
	pop hl
	pop af
	ld [hli], a
	pop af
	ld [hl], a
	jp DecrementAICount

AIPrintItemUse:
	ld [wAIItem], a
	call AIPrintItemUse_
	jp DecrementAICount

AIPrintItemUse_:
; print "x used [wAIItem] on z!"
	ld a, [wAIItem]
	ld [wNamedObjectIndex], a
	call GetItemName
	ld hl, AIBattleUseItemText
	jp PrintText

AIBattleUseItemText:
	text_far _AIBattleUseItemText
	text_end
