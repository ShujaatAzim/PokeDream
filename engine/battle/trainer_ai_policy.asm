; Policy for local trainer battles. The action is committed before move order.
AIIsLocalTrainer:
	ld a, [wIsInBattle]
	cp 2
	jr nz, .no
	ld a, [wLinkState]
	cp LINK_STATE_BATTLING
	jr z, .no
	xor a
	ret
.no
	or 1
	ret

AIGetTrainerProfile:
	ld a, [wTrainerClass]
	dec a
	ld hl, TrainerAIProfiles
	ld bc, 3
	call AddNTimes
	ld a, [hli]
	ret

INCLUDE "data/trainers/ai_pointers.asm"

AIInitTrainerInventory:
	call AIGetTrainerProfile
	inc hl
	ld a, [hl]
	ld [wAICount], a
	ret

AIPrepareTrainerTurn:
	call AIIsLocalTrainer
	ret nz
	xor a
	ld [wAIAction], a
	ld [wAINextEnemySlot], a
	ld [wAIForcedReplacement], a
	ld [wAIProbingReserve], a
	ld hl, wAIBestMoveScore
	ld [hli], a
	ld [hl], a
	ld hl, wAIBestAttackDamage
	ld [hli], a
	ld [hl], a
	jp AIEstimateThreat

; Record announced attacks by player party slot, even when they miss.
AIObservePlayerAttack:
	ldh a, [hWhoseTurn]
	and a
	ret nz
	call AIIsLocalTrainer
	ret nz
	ld a, [wPlayerMovePower]
	and a
	jr z, .statusMove
	ld a, [wPlayerMoveNum]
	cp COUNTER
	ret z
	cp STRUGGLE
	ret z
	ld b, a
	call AIPlayerHistory
	ld a, b
	cp [hl]
	ret z
	ld c, [hl]
	ld [hli], a
	ld [hl], c
	ret
.statusMove
	ld a, [wPlayerMoveEffect]
	cp ATTACK_DOWN1_EFFECT
	ret c
	cp EVASION_DOWN1_EFFECT + 1
	jr c, .statDrop
	cp ATTACK_DOWN2_EFFECT
	ret c
	cp EVASION_DOWN2_EFFECT + 1
	ret nc
.statDrop
	ld a, 1
	ld [wAIStatDropSeen], a
	ret

AIPlayerHistory:
	ld a, [wPlayerMonNumber]
	add a
	ld e, a
	ld d, 0
	ld hl, wAIRevealedMoves
	add hl, de
	ret

AITrainerSpendPP:
	call AIIsLocalTrainer
	ret nz
	ld a, [wEnemySelectedMove]
	cp STRUGGLE
	ret z
	ld a, [wEnemyMoveListIndex]
	ld c, a
	ld b, 0
	ld hl, wEnemyMonPP
	add hl, bc
	ld a, [hl]
	and $3f
	ret z
	dec [hl]
	ld a, [wEnemyBattleStatus3]
	bit TRANSFORMED, a
	ret nz
	push bc
	ld a, [wEnemyMonPartyPos]
	ld hl, wEnemyMon1PP
	ld bc, wEnemyMon2 - wEnemyMon1
	call AddNTimes
	pop bc
	add hl, bc
	dec [hl]
	ret

AIChooseTrainerAction:
	call .choose
	ld a, [wAIAction]
	cp AI_SWITCH_ACTION
	jr z, .switch
	; This is a subsequent turn even if the trainer uses an item or faints.
	ld hl, wAISwitchCooldown
	ld a, [hl]
	and a
	jr z, .committed
	dec [hl]
	jr .committed
.switch
	ld a, [wEnemyMonPartyPos]
	inc a
	ld [wAILastSwitchOut], a
	ld a, AI_SWITCH_COOLDOWN
	ld [wAISwitchCooldown], a
.committed
	ld a, [wAIAction]
	and a
	ret z
	ld a, $ff
	ld [wEnemySelectedMove], a
	xor a
	ld [wEnemyMovePower], a ; Counter must see that no attack was chosen.
	scf
	ret
.choose
	ld a, [wEnemyBattleStatus1]
	and (1 << STORING_ENERGY) | (1 << THRASHING_ABOUT) | (1 << CHARGING_UP) | (1 << USING_TRAPPING_MOVE)
	ret nz
	ld a, [wEnemyBattleStatus2]
	and (1 << NEEDS_TO_RECHARGE) | (1 << USING_RAGE)
	ret nz
	call AIImmediateFinisher
	ret c
	call AIPositionScore
	ld [wAIActiveScore], a
	call AIChooseItem
	call AIGetTrainerProfile
	cp AI_STANDARD
	ret z
	ld a, [wEnemyPartyCount]
	cp 2
	ret c
	ld a, [wAISwitchCooldown]
	and a
	ret nz
	ld a, [wAIActiveScore]
	cp 70 ; stay in a favorable position
	ret nc
	ld b, a
	ld a, [wAIThreatSeen]
	and a
	ld a, 13
	jr nz, .switchCost
	ld a, 39 ; require more upside when the threat is only inferred
.switchCost
	add b
	ld b, a
	ld a, [wEnemyMonStatus]
	and (1 << FRZ) | SLP_MASK
	jr nz, .search
	call AIHasUsefulMoveScore
	jr nc, .search
	ld a, b
	add 6 ; staying in can deal damage or apply useful status now
	ld b, a
	call AICanSurviveNextHit
	jr c, .search
	ld hl, wEnemyMonHP
	ld de, wAIIncomingPriorityDamage
	call AICompareHP
	jr c, .search
	ld a, [wEnemySelectedMove]
	cp QUICK_ATTACK
	jr z, .lastMove
	ld hl, wEnemyMonSpeed
	ld de, wBattleMonSpeed
	call AICompareHP
	jr c, .search
.lastMove
	ld a, b
	add 18 ; act now and bring a reserve in without spending a turn switching
	ld b, a
.search
	push bc
	call AIChooseReserve
	pop bc
	ld a, [wAIReserveSlot]
	and a
	ret z
	ld c, a
	ld a, b
	ld hl, wAIReserveScore
	cp [hl]
	ret nc
	ld a, c
	ld [wAINextEnemySlot], a
	ld a, AI_SWITCH_ACTION
	ld [wAIAction], a
	ret

AIChooseForcedReplacement:
	call AIIsLocalTrainer
	ret nz
	ld a, 1
	ld [wAIForcedReplacement], a
	call AIChooseReserve
	ld a, [wAIReserveSlot]
	ld [wAINextEnemySlot], a
	ret

; Carry if we can finish with the committed attack before being knocked out.
AIImmediateFinisher:
	ld a, [wEnemySelectedMove]
	cp $ff
	jr z, .no
	cp STRUGGLE
	jr z, .no
	ld b, a
	ld a, [wEnemyMonStatus]
	and (1 << FRZ) | SLP_MASK
	jr nz, .no
	ld a, [wPlayerBattleStatus2]
	bit HAS_SUBSTITUTE_UP, a
	jr nz, .no
	ld a, [wEnemyMoveListIndex]
	add a
	ld e, a
	ld d, 0
	ld hl, wAIMoveDamageValues
	add hl, de
	ld d, h
	ld e, l
	ld hl, wBattleMonHP
	call AICompareHP
	jr nc, .no
	ld a, b
	cp QUICK_ATTACK
	jr z, .yes
	ld hl, wEnemyMonSpeed
	ld de, wBattleMonSpeed
	call AICompareHP
	jr nc, .yes
	ld hl, wEnemyMonHP
	ld de, wAIIncomingDamage
	call AICompareHP
	jr nc, .yes
.no
	and a
	ret
.yes
	scf
	ret

AIChooseItem:
	ld a, [wAICount]
	and a
	ret z
	call AIGetTrainerProfile
	ld a, [hl]
	and a
	ret z
	ld [wAIThreatMove], a
	cp FULL_HEAL
	jr z, .cure
	cp FULL_RESTORE
	jr z, .heal
	cp POTION
	jr z, .heal
	cp SUPER_POTION
	jr z, .heal
	cp HYPER_POTION
	jr z, .heal
	; Evaluate stat items with the same matchup checks used by setup moves.
	callfar AIGetItemSetupScore
	ld a, d
	or e
	ret z
	ld hl, wAIBestAttackDamage
	call AICompareDEWithHP
	ret nc
	jr .choose
.cure
	ld a, [wEnemyMonStatus]
	and (1 << FRZ) | (1 << PAR) | SLP_MASK
	ret z
	call AICanSurviveNextHit
	ret nc
	jr .choose
.heal
	ld hl, wEnemyMonMaxHP
	ld de, wEnemyMonHP
	ld c, 2
	call StringCmp
	jr z, .fullHP
	ld a, [wAIThreatMove]
	ld bc, 20
	cp POTION
	jr z, .potentialHP
	ld c, 50
	cp SUPER_POTION
	jr z, .potentialHP
	ld c, 200
	cp HYPER_POTION
	jr z, .potentialHP
	ld bc, 999
.potentialHP
	ld hl, wEnemyMonHP
	ld a, [hli]
	ld l, [hl]
	ld h, a
	push hl
	add hl, bc
	ld a, [wEnemyMonMaxHP]
	ld b, a
	ld a, [wEnemyMonMaxHP + 1]
	ld c, a
	ld a, c
	sub l
	ld a, b
	sbc h
	jr nc, .capped
	ld h, b
	ld l, c
.capped
	ld d, h
	ld e, l
	dec de ; need at least one HP left after the predicted hit
	ld hl, wAIIncomingDamage
	call AICompareDEWithHP
	pop hl
	ret nc ; healing would still lose to the predicted hit
	ld a, [wAIIncomingDamage + 1]
	add a
	ld e, a
	ld a, [wAIIncomingDamage]
	adc a
	ld d, a ; two hits
	ld a, l
	sub e
	ld a, h
	sbc d
	jr c, .choose
	; With little immediate danger, use the item only at or below half HP.
	add hl, hl
	ld a, c
	sub l
	ld a, b
	sbc h
	ret c
	jr .choose
.fullHP
	ld a, [wAIThreatMove]
	cp FULL_RESTORE
	ret nz
	jr .cure
.choose
	ld a, [wAIThreatMove]
	ld [wAIAction], a
	ld hl, wAIActiveScore
	ld a, [hl]
	add 12 ; a useful item raises the bar for switching
	ld [hl], a
	ret

; Carry when our HP exceeds the projected incoming damage.
AICanSurviveNextHit:
	ld de, wAIIncomingDamage
	ld hl, wEnemyMonHP
	call AICompareHP
	ccf
	ret

; Scores are in sixteenths of an HP. Ignore token fallback scores.
AIHasUsefulMoveScore:
	ld hl, wAIBestMoveScore
	ld a, [hli]
	and a
	jr nz, .useful
	ld a, [hl]
	cp 32
	ccf
	ret
.useful
	scf
	ret

; Simulate the entry hit in the backed-up battle struct, then require the
; reserve to survive until its next move. Carry means it can act.
AICanActAfterSwitch:
	ld a, [wActionResultOrTookBattleTurn]
	and a
	jr nz, .checkFollowUp
	call AIPlayerCannotAttack
	jr nz, .checkFollowUp
	call AICanSurviveNextHit
	ret nc
	ld a, [hli]
	ld b, a
	ld a, [hld]
	sub e
	ld c, a
	ld a, b
	sbc d
	ld [hli], a
	ld [hl], c
.checkFollowUp
	call AICanSurviveNextHit
	ret c
	ld hl, wEnemyMonHP
	ld de, wAIIncomingPriorityDamage
	call AICompareHP
	jr c, .tooSlow
	ld hl, wEnemyMonSpeed
	ld de, wBattleMonSpeed
	call AICompareHP
	ccf
	ret
.tooSlow
	and a
	ret

AIChooseReserve:
	xor a
	ld [wAIReserveSlot], a
	ld [wAIReserveScore], a
	ld [wAIProbeSlot], a
	inc a
	ld [wAIProbingReserve], a
	call AIBackUpActive
.loop
	ld a, [wAIProbeSlot]
	ld hl, wEnemyPartyCount
	cp [hl]
	jp nc, .finished
	ld hl, wAIProbeMon + wEnemyMonPartyPos - wEnemyMon
	cp [hl]
	jp z, .next
	call AIPartyMonAddress
	inc hl
	ld a, [hli]
	or [hl]
	jp z, .next
	dec hl
	dec hl
	call AILoadReserve
	call AIEstimateThreat
	ld a, [wAIForcedReplacement]
	and a
	jr nz, .score
	ld a, [wEnemyMonStatus]
	and (1 << FRZ) | SLP_MASK
	jr nz, .next
	call AICanActAfterSwitch
	jr nc, .next
.score
	callfar AIEnemyTrainerChooseMoves
	call AIPositionScore
	ld b, a
	ld a, [wAIForcedReplacement]
	and a
	jr nz, .rank
	ld hl, wAIBestAttackDamage
	ld a, [hli]
	or [hl]
	jr nz, .checkReturn
	call AIHasUsefulMoveScore
	jr nc, .next
	ld a, b
	add 12 ; the reserve can make progress with a status move
	ld b, a
.checkReturn
	ld a, [wAIProbeSlot]
	inc a
	ld hl, wAILastSwitchOut
	cp [hl]
	jr nz, .rank
	ld a, b
	sub 16
	jr c, .next
	ld b, a
.rank
	call AIApplyBossReservePlan
	ld a, [wAIForcedReplacement]
	and a
	call nz, AIAccountForReplacementOrder
	ld hl, wAIReserveScore
	ld a, b
	cp [hl]
	jr c, .next
	jr nz, .newBest
	ld a, [wAIForcedReplacement]
	and a
	jr z, .next
	ld hl, wAIReserveIncomingDamage
	ld de, wAIIncomingDamage
	call AICompareHP
	jr c, .next
.newBest
	ld a, b
	ld [wAIReserveScore], a
	ld hl, wAIIncomingDamage
	ld a, [hli]
	ld [wAIReserveIncomingDamage], a
	ld a, [hl]
	ld [wAIReserveIncomingDamage + 1], a
	ld a, [wAIProbeSlot]
	inc a
	ld [wAIReserveSlot], a
.next
	ld hl, wAIProbeSlot
	inc [hl]
	jp .loop
.finished
	xor a
	ld [wAIProbingReserve], a
	jp AIRestoreActive

; Discount damage a replacement is unlikely to deliver before fainting.
AIAccountForReplacementOrder:
	call AICanSurviveNextHit
	ret c
	ld hl, wEnemyMonHP
	ld de, wAIIncomingPriorityDamage
	call AICompareHP
	jr c, .likelyFaint
	ld hl, wEnemyMonSpeed
	ld de, wBattleMonSpeed
	call AICompareHP
	ret nc
.likelyFaint
	ld b, 1
	ret

AIApplyBossReservePlan:
	ld a, [wTrainerClass]
	cp AGATHA
	jr z, .agatha
	cp LANCE
	ret nz
	ld a, [wAIProbeSlot]
	cp 4
	ret nz
	; Keep Dragonite in reserve until it can finish the current opponent.
	ld hl, wBattleMonHP
	ld de, wAIBestAttackDamage
	call AICompareHP
	ret c
	ld a, b
	sub 8
	ld b, a
	ret
.agatha
	ld a, [wAIThreatSeen]
	and a
	ret z
	ld hl, wAIIncomingDamage
	ld a, [hli]
	or [hl]
	ret nz
	ld a, b
	add 8
	ld b, a
	ret

AIPartyMonAddress:
	ld hl, wEnemyMon1
	ld bc, wEnemyMon2 - wEnemyMon1
	jp AddNTimes

AIBackUpActive:
	ASSERT wAIProbeStages - wAIProbeMon == wEnemyMonPP + NUM_MOVES - wEnemyMon
	ASSERT wAIProbeFlags - wAIProbeStages == wEnemyMonEvasionMod + 1 - wEnemyMonStatMods
	ld hl, wEnemyMon
	ld de, wAIProbeMon
	ld bc, wEnemyMonPP + NUM_MOVES - wEnemyMon
	call CopyData
	ld hl, wEnemyMonStatMods
	ld de, wAIProbeStages
	ld bc, wEnemyMonEvasionMod + 1 - wEnemyMonStatMods
	call CopyData
	ld hl, wEnemyBattleStatus1
	ld de, wAIProbeFlags
	ld bc, 3
	call CopyData
	ld a, [wEnemyDisabledMove]
	ld [de], a
	ret

AIRestoreActive:
	ld hl, wAIProbeMon
	ld de, wEnemyMon
	ld bc, wEnemyMonPP + NUM_MOVES - wEnemyMon
	call CopyData
	ld hl, wAIProbeStages
	ld de, wEnemyMonStatMods
	ld bc, wEnemyMonEvasionMod + 1 - wEnemyMonStatMods
	call CopyData
	ld hl, wAIProbeFlags
	ld de, wEnemyBattleStatus1
	ld bc, 3
	call CopyData
	ld a, [hl]
	ld [wEnemyDisabledMove], a
	ret

AILoadReserve:
	push hl
	ld de, wEnemyMon
	ld bc, wEnemyMonDVs - wEnemyMon
	call CopyData
	pop hl
	push hl
	ld bc, wEnemyMon1Level - wEnemyMon1
	add hl, bc
	ld de, wEnemyMonLevel
	ld bc, wEnemyMonPP - wEnemyMonLevel
	call CopyData
	pop hl
	ld bc, wEnemyMon1PP - wEnemyMon1
	add hl, bc
	ld de, wEnemyMonPP
	ld bc, NUM_MOVES
	call CopyData
	xor a
	ld [wEnemyDisabledMove], a
	ld hl, wEnemyBattleStatus1
	ld [hli], a
	ld [hli], a
	ld [hl], a
	ld hl, wEnemyMonStatMods
	ld a, BASE_STAT_LEVEL
	ld b, wEnemyMonEvasionMod + 1 - wEnemyMonStatMods
	call .fillStages
	jpfar ApplyEnemyTrainerStatusStats
.fillStages
	ld [hli], a
	dec b
	jr nz, .fillStages
	ret

; Health pressure and offensive payoff on a common scale. Getting a full
; turn's worth of damage through matters more than type advantage on paper.
AIPositionScore:
	ld b, 48
	ld hl, wBattleMonHP
	ld de, wAIBestAttackDamage
	call AICompareHP
	jr c, .pressure
	ld b, 32
	ld hl, wBattleMonHP
	call AICanDoHalf
	jr c, .pressure
	ld b, 18
	sla e
	rl d
	ld hl, wBattleMonHP
	call AICompareDEWithHP
	jr c, .pressure
	ld b, 4
	ld a, d
	or e
	jr nz, .pressure
	ld b, 0
.pressure
	ld a, [wEnemyMonStatus]
	and (1 << FRZ) | SLP_MASK
	jr z, .danger
	srl b
.danger
	ld a, b
	add 42
	push af
	call AICanSurviveNextHit
	ld c, 32
	jr nc, .subtract
	call AICanTakeTwoHits
	ld c, 16
	jr nc, .subtract
	ld c, 0
.subtract
	pop af
	sub c
	ld b, a
	ld hl, wEnemyMonSpeed
	ld de, wBattleMonSpeed
	call AICompareHP
	ld a, b
	ret c
	add 5
	ret

AICanTakeTwoHits:
	ld hl, wEnemyMonHP
	ld de, wAIIncomingDamage
	call AILoadHP
	sla e
	rl d
	call AICompareDEWithHP
	ccf
	ret

; HL points to big-endian HP, DE initially points to projected damage.
AICanDoHalf:
	call AILoadHP
	sla e
	rl d
AICompareDEWithHP:
	inc hl
	ld a, e
	sub [hl]
	dec hl
	ld a, d
	sbc [hl]
	; Carry is defined as projected damage reaching or exceeding the limit.
	ccf
	ret

; Carry if the value at DE reaches or exceeds the value at HL.
AICompareHP:
	call AILoadHP
	jr AICompareDEWithHP

AILoadHP:
	ld a, [de]
	inc de
	push af
	ld a, [de]
	ld e, a
	pop af
	ld d, a
	ret

; NZ when a visible condition prevents the player from attacking this turn.
AIPlayerCannotAttack:
	ld a, [wBattleMonStatus]
	and (1 << FRZ) | SLP_MASK
	ret nz
	ld a, [wPlayerBattleStatus2]
	bit NEEDS_TO_RECHARGE, a
	ret nz
	ld a, [wPlayerBattleStatus1]
	bit FLINCHED, a
	ret

; A self-KO is worth considering only when we can trade reliably and
; keeping the user in the matchup is unlikely to pay off.
AIValueSelfKO:
	ld a, [wPlayerBattleStatus2]
	bit HAS_SUBSTITUTE_UP, a
	jr nz, .reject
	call AIPlayerCannotAttack
	jr nz, .reject
	ld a, [wEnemyBattleStatus2]
	bit USING_X_ACCURACY, a
	jr nz, .checkTrade
	ld a, [wEnemyMoveAccuracy] ; already adjusted for accuracy and evasion
	cp 85 percent
	jr c, .reject
.checkTrade
	call .hasReserve
	jr nc, .reject
	call .hasRegularFinisher
	jr c, .reject
	call AICanTakeTwoHits
	jr c, .reject
	call AICanSurviveNextHit
	jr nc, .mustActFirst
	ld hl, wBattleMonHP
	ld de, wAIBestAttackDamage
	call AICanDoHalf
	jr c, .reject ; we can win the damage race with regular attacks
	jr .checkRoll
.mustActFirst
	ld hl, wEnemyMonHP
	ld de, wAIIncomingPriorityDamage
	call AICompareHP
	jr c, .reject
	ld hl, wEnemyMonSpeed
	ld de, wBattleMonSpeed
	call AICompareHP
	jr c, .reject ; do not rely on winning a speed tie
.checkRoll
	; Use the lowest non-critical roll, rounded down as in RandomizeDamage.
	ld de, wAIRawProjectedDamage
	call AILoadHP
	xor a
	ldh [hMultiplicand], a
	ld a, d
	ldh [hMultiplicand + 1], a
	ld a, e
	ldh [hMultiplicand + 2], a
	ld a, 217
	ldh [hMultiplier], a
	call Multiply
	ld a, 255
	ldh [hDivisor], a
	ld b, 4
	call Divide
	ldh a, [hQuotient + 2]
	ld d, a
	ldh a, [hQuotient + 3]
	ld e, a
	ld hl, wBattleMonHP
	call AICompareDEWithHP
	jr nc, .reject
	ld de, wBattleMonHP
	jp AILoadHP
.reject
	ld de, 0
	ret

.hasReserve
	ld a, [wEnemyPartyCount]
	ld b, a
	ld c, 0
	ld hl, wEnemyMon1HP
.reserveLoop
	ld a, c
	cp b
	jr nc, .noReserve
	ld a, [wEnemyMonPartyPos]
	cp c
	jr z, .nextReserve
	ld a, [hli]
	or [hl]
	dec hl
	jr nz, .yesReserve
.nextReserve
	push bc
	ld bc, wEnemyMon2 - wEnemyMon1
	add hl, bc
	pop bc
	inc c
	jr .reserveLoop
.noReserve
	and a
	ret
.yesReserve
	scf
	ret

.hasRegularFinisher
	; Regular attacks have already been scored. Low-accuracy attacks are
	; excluded from these per-slot damage values.
	ld de, wAIMoveDamageValues
	ld b, NUM_MOVES
.regularLoop
	push de
	ld hl, wBattleMonHP
	call AICompareHP
	pop de
	ret c
	inc de
	inc de
	dec b
	jr nz, .regularLoop
	ret

; Estimate a known reply from revealed attacks. With no damaging move
; revealed, infer a modest attack from each of the player's visible types.
AIEstimateThreat:
	ldh a, [hWhoseTurn]
	push af
	xor a
	ldh [hWhoseTurn], a
	ld hl, wDamage
	ld a, [hli]
	ld b, a
	ld c, [hl]
	push bc
	ld a, [wDamageMultipliers]
	push af
	ld a, [wMoveType]
	push af
	ld a, [wMoveMissed]
	push af
	ld a, [wCriticalHitOrOHKO]
	push af
	xor a
	ld [wCriticalHitOrOHKO], a
	ld [wAIThreatSeen], a
	ld [wAIThreatCoveredTypes], a
	ld [wAIIncomingCategory], a
	ld hl, wAIIncomingDamage
	ld [hli], a
	ld [hl], a
	ld hl, wAIIncomingPriorityDamage
	ld [hli], a
	ld [hl], a
	ld hl, wPlayerMoveNum
	ld de, wAIPlayerMoveBackup
	ld bc, MOVE_LENGTH
	call CopyData
	call AIPlayerHistory
	ld a, [hli]
	and a
	jr z, .infer
	ld a, 1
	ld [wAIThreatSeen], a
	ld a, [hld]
	push af
	ld a, [hl]
	call .known
	pop af
	and a
	call nz, .known
	ld a, [wAIForcedReplacement]
	and a
	jr z, .restore
	; A revealed coverage move does not rule out an attack matching the
	; player's type. Account for that possibility when choosing a replacement.
.infer
	ld a, [wBattleMonType1]
	ld c, 1
	call .maybeInfer
	ld a, [wBattleMonType1]
	ld b, a
	ld a, [wBattleMonType2]
	cp b
	ld c, 2
	call nz, .maybeInfer
.restore
	ld hl, wAIPlayerMoveBackup
	ld de, wPlayerMoveNum
	ld bc, MOVE_LENGTH
	call CopyData
	pop af
	ld [wCriticalHitOrOHKO], a
	pop af
	ld [wMoveMissed], a
	pop af
	ld [wMoveType], a
	pop af
	ld [wDamageMultipliers], a
	pop bc
	ld hl, wDamage
	ld [hl], b
	inc hl
	ld [hl], c
	pop af
	ldh [hWhoseTurn], a
	ret
.known
	dec a
	ld hl, Moves
	ld bc, MOVE_LENGTH
	call AddNTimes
	ld de, wPlayerMoveNum
	ld a, BANK(Moves)
	call FarCopyData
	ld a, [wPlayerMoveType]
	ld b, a
	ld hl, wAIThreatCoveredTypes
	ld a, [wBattleMonType1]
	cp b
	jr nz, .checkSecondType
	set 0, [hl]
.checkSecondType
	ld a, [wBattleMonType2]
	cp b
	jr nz, .estimate
	set 1, [hl]
	jr .estimate
.maybeInfer
	ld b, a
	ld a, [wAIThreatCoveredTypes]
	and c
	ret nz
	ld a, b
.inferred
	ld [wPlayerMoveType], a
	xor a
	ld [wPlayerMoveNum], a
	ld [wPlayerMoveEffect], a
	ld a, [wBattleMonLevel]
	add 30
	cp 65
	jr c, .basePower
	ld a, 65
.basePower
	ld [wPlayerMovePower], a
.estimate
	callfar AIEstimatePlayerDamage
	ld a, [wPlayerMoveNum]
	cp QUICK_ATTACK
	jr nz, .compareThreat
	ld hl, wAIIncomingPriorityDamage
	ld [hl], d
	inc hl
	ld [hl], e
.compareThreat
	ld hl, wAIIncomingDamage
	call AICompareDEWithHP
	ret nc
	ld [hl], d
	inc hl
	ld [hl], e
	ld a, [wAIThreatCategory]
	ld [wAIIncomingCategory], a
	ret

; DE is expected damage, capped at the target's available HP. Weight the
; knockout bonus by where that HP falls inside the damage roll.
AIValueAttackOutcome:
	ld a, [wPlayerBattleStatus2]
	bit HAS_SUBSTITUTE_UP, a
	ret nz
	push de
	ld hl, wBattleMonHP
	ld de, wAIRawProjectedDamage
	call AICompareHP
	jp nc, .noKO
	ld a, [wEnemyMoveEffect]
	cp SPECIAL_DAMAGE_EFFECT
	jr z, .certain
	cp SUPER_FANG_EFFECT
	jr z, .certain
	cp OHKO_EFFECT
	jr z, .certain
	ld h, d
	ld l, e
	srl h
	rr l
	srl h
	rr l
	srl h
	rr l
	; Minimum roll is about 85% of maximum: subtract 1/8 and 1/32.
	ld b, h
	ld c, l
	srl h
	rr l
	srl h
	rr l
	add hl, bc
	ld a, e
	sub l
	ld e, a
	ld a, d
	sbc h
	ld d, a
	ld hl, wBattleMonHP
	call AICompareDEWithHP
	jr c, .certain
	pop de
	push de
	ld hl, wBattleMonHP
	call AICompareDEWithHP
	ld hl, wBattleMonHP
	ld a, [hli]
	ld l, [hl]
	ld h, a
	jr c, .likely
	srl h
	rr l
	srl h
	rr l
	jr .add
.likely
	ld d, h
	ld e, l
	srl d
	rr e
	srl d
	rr e
	ld a, l
	sub e
	ld l, a
	ld a, h
	sbc d
	ld h, a
	jr .add
.certain
	ld hl, wBattleMonHP
	ld a, [hli]
	ld l, [hl]
	ld h, a
.add
	pop de
	add hl, de
	ld d, h
	ld e, l
	ld a, [wEnemyMoveNum]
	cp QUICK_ATTACK
	ret nz
	push de
	ld hl, wEnemyMonSpeed
	ld de, wBattleMonSpeed
	call AICompareHP
	pop de
	ret nc
	ld h, d
	ld l, e
	srl h
	rr l
	add hl, de
	ld d, h
	ld e, l
	ret
.noKO
	pop de
	call .criticalBonus
	ld a, [wEnemyMoveEffect]
	cp RECOIL_EFFECT
	jr z, .recoil
	cp DRAIN_HP_EFFECT
	jr z, .drain
	cp DREAM_EATER_EFFECT
	jr z, .drain
	cp FLINCH_SIDE_EFFECT1
	jr z, .flinch
	cp FLINCH_SIDE_EFFECT2
	jr z, .flinch
	cp ATTACK_DOWN_SIDE_EFFECT
	jr c, .checkStatus
	cp ACCURACY_DOWN_SIDE_EFFECT_ALWAYS + 1
	jr c, .statDrop
.checkStatus
	ld b, a
	ld a, [wBattleMonStatus]
	and a
	ret nz
	ld a, b
	cp PARALYZE_SIDE_EFFECT1
	jr z, .sideEffect
	cp PARALYZE_SIDE_EFFECT2
	jr z, .sideEffect
	cp BURN_SIDE_EFFECT1
	jr z, .sideEffect
	cp BURN_SIDE_EFFECT2
	jr z, .sideEffect
	cp FREEZE_SIDE_EFFECT1
	jr z, .sideEffect
	cp POISON_SIDE_EFFECT1
	jr z, .sideEffect
	cp POISON_SIDE_EFFECT2
	ret nz
.sideEffect
	ld hl, wBattleMonHP
	ld a, [hli]
	ld l, [hl]
	ld h, a
	; A small tie breaker for a useful possible status.
REPT 5
	srl h
	rr l
ENDR
	add hl, de
	ld d, h
	ld e, l
	ret
.statDrop
	push de
	call AIStatDropValue
	ld h, d
	ld l, e
	pop de
	add hl, de
	ld d, h
	ld e, l
	ret
.flinch
	push de
	ld hl, wEnemyMonSpeed
	ld de, wBattleMonSpeed
	call AICompareHP
	pop de
	ret c
	jr .sideEffect
.recoil
	ld h, d
	ld l, e
	srl h
	rr l
	srl h
	rr l
	ld a, e
	sub l
	ld e, a
	ld a, d
	sbc h
	ld d, a
	ret
.drain
	push de
	ld hl, wEnemyMonMaxHP
	ld de, wEnemyMonHP
	ld c, 2
	call StringCmp
	pop de
	ret z
	ld h, d
	ld l, e
	srl h
	rr l
	srl h
	rr l
	add hl, de
	ld d, h
	ld e, l
	ret
.criticalBonus
	ld a, [wAICriticalChance]
	and a
	ret z
	ldh [hMultiplier], a
	xor a
	ldh [hMultiplicand], a
	ld a, d
	ldh [hMultiplicand + 1], a
	ld a, e
	ldh [hMultiplicand + 2], a
	call Multiply
	ldh a, [hProduct + 1]
	ld h, a
	ldh a, [hProduct + 2]
	ld l, a
	; Estimate the extra damage of a critical hit from the normal result.
	ld b, h
	ld c, l
	srl b
	rr c
	srl b
	rr c
	ld a, l
	sub c
	ld l, a
	ld a, h
	sbc b
	ld h, a
	add hl, de
	ld d, h
	ld e, l
	ret

; Estimate the payoff of a stat drop in HP. Damaging moves add this to their
; damage, while status moves use it directly.
AIStatDropValue:
	call AIPlayerCannotAttack
	jp nz, .none
	ld a, [wPlayerBattleStatus2]
	bit HAS_SUBSTITUTE_UP, a
	jp nz, .none
	ld a, [wEnemyMoveEffect]
	cp ATTACK_DOWN_SIDE_EFFECT
	jr nc, .secondary
	ld hl, wPlayerBattleStatus2
	bit PROTECTED_BY_MIST, [hl]
	jp nz, .none
	cp ATTACK_DOWN2_EFFECT
	jr nc, .twoStages
	sub ATTACK_DOWN1_EFFECT
	jr .statIndex
.twoStages
	sub ATTACK_DOWN2_EFFECT
	jr .statIndex
.secondary
	sub ATTACK_DOWN_SIDE_EFFECT
.statIndex
	ld c, a
	ld b, 0
	ld hl, wPlayerMonStatMods
	add hl, bc
	ld a, [hl]
	cp 2
	jr c, .none
	ld b, a
	ld de, wBattleMonHP
	ld a, c
	cp MOD_ACCURACY
	jr z, .accuracy
	cp MOD_ATTACK
	jr z, .physicalThreat
	cp MOD_SPCLATK
	jr z, .specialThreat
	cp MOD_DEFENSE
	jr z, .defense
	cp MOD_SPCLDEF
	jr z, .defense
	ld c, 4 ; smaller bonus for Speed and Evasion
	jr .estimate
.defense
	ld c, 3 ; a defensive drop makes follow-up damage more valuable
	jr .estimate
.physicalThreat
	ld a, [wAIIncomingCategory]
	cp 1
	jr nz, .none
	jr .reduceThreat
.specialThreat
	ld a, [wAIIncomingCategory]
	cp 2
	jr nz, .none
	jr .reduceThreat
.accuracy
	ld a, [wPlayerBattleStatus2]
	bit USING_X_ACCURACY, a
	jr nz, .none
.reduceThreat
	; Discounting the next hit matters most against a dangerous opponent.
	push bc
	ld hl, wBattleMonHP
	ld de, wAIIncomingDamage
	call AICompareHP
	pop bc
	ld de, wBattleMonHP
	jr c, .threatValue
	ld de, wAIIncomingDamage
.threatValue
	ld c, 2
.estimate
	call AILoadHP
	ld a, b
	cp BASE_STAT_LEVEL
	jr nc, .checkChance
	inc c ; diminishing returns for repeated drops
.checkChance
	ld a, [wEnemyMoveEffect]
	cp ATTACK_DOWN_SIDE_EFFECT
	jr c, .scale
	cp ACCURACY_DOWN_SIDE_EFFECT_ALWAYS
	jr z, .scale
	inc c
	inc c ; most damaging stat drops have a one-in-three chance
.scale
	srl d
	rr e
	dec c
	jr nz, .scale
	and a ; the move still has to hit
	ret
.none
	ld de, 0
	and a
	ret
